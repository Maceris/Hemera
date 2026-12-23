package ui_retained_markup

import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import layout from "std:ui/layout"
import ui_retained from "vendor:ui_retained"

/*
 * What's made of Decls: an Instance for each node, for each "for", and for each of a "for"'s elements. refresh goes
 * over those that may change, and load over all of them; either way an Instance is brought up to date from its Decl and
 * the program's data, and made if it isn't yet.
 *
 * Loading again starts the Instances over but not the nodes: one with the id path and kind that's wanted is taken over
 * from the Instance that had it, and what's left over in the end is removed.
 */

/** A node, a "for", or an element of one. */
Instance :: struct {
    /** Whether it's one now, not a free place. */
    alive : bool,
    /** What it's made from: for a "for"'s element, the "for". */
    decl : u32,
    /** The Instance it's in, or NO_INSTANCE. */
    parent : u32,
    /** What's in it: for a "for" its elements, in order; for the rest one for each Decl in its Decl, in order. */
    children : u32[..],
    /** Its node; the zero Handle until it's made, and for a "for" and its elements. */
    node : ui_retained.Handle,
    /** Whether it's a "for"'s element. */
    is_element : bool,
    /** For an element, its key as text, its own. */
    key : string,
    /** For an element, where it is in the list. */
    index : usize,
    /** What the markup last gave a TextInput: only something else replaces what's typed. A hash. */
    given_text : u64,
    /** What the markup last gave, for what constants only set once: hidden, disabled and checked, a bit each. */
    given_states : u32,
    /** Its on-click as append_call writes it, its own; empty if it hasn't been worked out, or can't be. */
    call_text : string,
    /** What the parameters in call_text were. A hash. */
    call_params : u64,
}

/** No Instance: an index past every one's. */
NO_INSTANCE : u32 : 0xffff_ffff

/** The most problems said between loads. */
MAX_PROBLEMS :: 100

/** Given_states' bits. */
HIDDEN : u32 : 1
DISABLED : u32 : 2
CHECKED : u32 : 4
/** Instance.given_states: it has a script. */
SCRIPTED : u32 : 8

/** An Instance; a scratch one for a bad index. Good until the next is made. */
instance_at :: fn(markup : ptr[mut Markup], index : u32) -> ptr[mut Instance] {
    at :: cast[usize](index)
    if at < markup.instances.count {
        return &markup.instances[at]
    }
    markup.spare = Instance.{}
    return &markup.spare
}

/** Make an Instance, without its node. */
new_instance :: fn(markup : ptr[mut Markup], decl : u32, parent : u32, is_element : bool = false) -> u32 {
    made := Instance.{alive = true, decl = decl, parent = parent, is_element = is_element}
    if markup.free.count > 0 {
        index :: runtime.pop(&markup.free)
        // A free place keeps its list, empty, for the next to have it
        made.children = instance_at(markup, index).children
        instance_at(markup, index)^ = made
        return index
    }
    runtime.array_add(&markup.instances, made)
    return cast[u32](markup.instances.count - 1)
}

/** Free an Instance and what's in it, and remove their nodes from the UI. */
drop_instance :: fn(markup : ptr[mut Markup], index : u32) {
    loop {
        if instance_at(markup, index).children.count == 0 {
            break
        }
        drop_instance(markup, runtime.pop(&instance_at(markup, index).children))
    }
    gone :: instance_at(markup, index)
    if gone.node.generation != 0 {
        _ = ui_retained.remove(markup.ui, gone.node)
    }
    ui_retained.free_text(gone.key)
    ui_retained.free_text(gone.call_text)
    children := gone.children
    gone^ = Instance.{children = children}
    runtime.array_add(&markup.free, index)
}

/** Free a list of Instances, not their nodes. */
free_instances :: fn(instances : ptr[mut Instance[..]]) {
    for &each in instances^ {
        ui_retained.free_text(each.key)
        ui_retained.free_text(each.call_text)
        runtime.array_free(&each.children)
    }
    runtime.array_free(instances)
}

/** Bring everything a Decl is of up to date. Its nodes go after the sibling after, which is moved on to its last. */
update :: fn(markup : ptr[mut Markup], index : u32, parent : ui_retained.Handle, after : ptr[mut ui_retained.Handle]) {
    ui :: markup.ui
    decl_index :: instance_at(markup, index).decl
    decl :: decl_at(&markup.code, decl_index)
    if decl.element == .For {
        update_for(markup, index, parent, after)
        return void
    }
    if decl.element == .Dock {
        if instance_at(markup, index).children.count == 0 {
            add_children(markup, index, decl)
        }
        update_children(markup, index, parent, after)
        return void
    }
    node := instance_at(markup, index).node
    is_new := node.generation == 0
    if is_new {
        node = make_node(markup, index, parent)
        if node.generation == 0 {
            return void
        }
    }
    else if ui_retained.index_of(ui, node) == ui_retained.NO_NODE {
        // The program removed it; it's made again only by loading again
        return void
    }
    if is_new || decl.dynamic {
        apply(markup, index, is_new)
        if is_new {
            add_children(markup, index, decl)
        }
        inner := ui_retained.Handle.{}
        update_children(markup, index, node, &inner)
    }
    if !is_surface(decl.element) {
        _ = ui_retained.move_after(ui, node, after^)
        after^ = node
    }
}

/** Make an Instance in another for each Decl in its Decl. */
add_children :: fn(markup : ptr[mut Markup], index : u32, decl : ptr[Decl]) {
    child := decl.first
    loop {
        if child == NO_DECL {
            break
        }
        made :: new_instance(markup, child, index)
        runtime.array_add(&instance_at(markup, index).children, made)
        child = decl_at(&markup.code, child).next
    }
}

/** Bring each Instance in another up to date, in order. */
update_children :: fn(
    markup : ptr[mut Markup],
    index : u32,
    parent : ui_retained.Handle,
    after : ptr[mut ui_retained.Handle]
) {
    i : usize = 0
    loop {
        children :: &instance_at(markup, index).children
        if i >= children.count {
            break
        }
        update(markup, children[i], parent, after)
        i += 1
    }
}

/** Bring a "for" up to date: an element for each of its list's, matched by key, in the list's order. */
update_for :: fn(
    markup : ptr[mut Markup],
    index : u32,
    parent : ui_retained.Handle,
    after : ptr[mut ui_retained.Handle]
) {
    decl :: decl_at(&markup.code, instance_at(markup, index).decl)
    list := evaluate(&markup.code, decl.list, &markup.frame)
    count :: if list.kind == .List { list.count } else { cast[usize](0) }
    for i in cast[usize](0)..<count {
        key :: enter_element(markup, decl, list, i)
        element :: element_for(markup, index, i, key)
        instance_at(markup, element).index = i
        update_children(markup, element, parent, after)
    }
    loop {
        if instance_at(markup, index).children.count <= count {
            break
        }
        drop_instance(markup, runtime.pop(&instance_at(markup, index).children))
    }
}

/** Put a list's element in the frame, for what's in its "for", and give its key: good until the next is asked for. */
enter_element :: fn(markup : ptr[mut Markup], decl : ptr[Decl], list #escaping : Value, i : usize) -> string {
    if decl.slot < MAX_SLOTS - 1 {
        markup.frame.slots[decl.slot] = element_at(list, i)
        markup.frame.slots[decl.slot + 1] = int_value(bit_cast[i64](cast[u64](i)))
    }
    runtime.array_reset(&markup.key)
    if decl.key == NO_EXPR {
        append_value(&markup.key, int_value(bit_cast[i64](cast[u64](i))), -1)
    }
    else {
        append_value(&markup.key, evaluate(&markup.code, decl.key, &markup.frame), -1)
    }
    return string_of_bytes(markup.key)
}

/** A "for"'s element of a key, put in place i of its elements: found from there on, or made. */
element_for :: fn(markup : ptr[mut Markup], index : u32, i : usize, key : string) -> u32 {
    children := &instance_at(markup, index).children
    for at in i..<children.count {
        found :: if at < children.count { children[at] } else { NO_INSTANCE }
        if strings.equal(instance_at(markup, found).key, key) {
            if at < children.count && i < children.count {
                children[at] = children[i]
                children[i] = found
            }
            return found
        }
    }
    decl_index :: instance_at(markup, index).decl
    made :: new_instance(markup, decl_index, index, true)
    instance_at(markup, made).key = ui_retained.copy_text(key)
    add_children(markup, made, decl_at(&markup.code, decl_index))
    // The one that was there goes last: it may yet be wanted further on
    children = &instance_at(markup, index).children
    last :: children.count
    runtime.array_add(children, made)
    if i < last {
        children[last] = children[i]
        children[i] = made
    }
    return made
}

// ---- Nodes

/**
 * Write an Instance's id into markup.id: as written, with the keys of the "for" elements it's right in after it. A
 * surface in an element has the element's path before it, with dots, as surfaces' ids are all siblings; a window in a
 * dock space, which the user may take out of it, doesn't, but has the keys of every "for" it's in.
 *
 * @param parent The node it's in; none's for outermost.
 */
write_id :: fn(markup : ptr[mut Markup], index : u32, parent : ui_retained.Handle) {
    instance :: instance_at(markup, index)
    decl :: decl_at(&markup.code, instance.decl)
    if decl.id_text.given {
        render(&markup.code, decl.id_text, &markup.frame, &markup.text)
        runtime.array_reset(&markup.id)
        append_id(&markup.id, string_of_bytes(markup.text))
        return void
    }
    runtime.array_reset(&markup.id)
    if decl.nested {
        ui_retained.append_path(markup.ui, parent, &markup.id)
        for &byte in markup.id {
            if byte^ == '/' {
                byte^ = '.'
            }
        }
        runtime.array_add(&markup.id, '.')
    }
    append_text(&markup.id, decl.id)
    append_keys(markup, instance.parent, decl.element == .Window)
}

/** Add the keys of the "for" elements from index out to the first that's in a node, or if all, all; outermost first. */
append_keys :: fn(markup : ptr[mut Markup], index : u32, all : bool) {
    if index == NO_INSTANCE {
        return void
    }
    if !instance_at(markup, index).is_element {
        if all {
            append_keys(markup, instance_at(markup, index).parent, true)
        }
        return void
    }
    loops :: instance_at(markup, instance_at(markup, index).parent).parent
    append_keys(markup, loops, all)
    runtime.array_add(&markup.id, '.')
    append_id(&markup.id, instance_at(markup, index).key)
}

/** Add text to an id, each byte an id can't have as "_" and two hexadecimal digits. */
append_id :: fn(into : ptr[mut u8[..]], text : string) {
    hex :: "0123456789abcdef"
    for byte in string_bytes(text) {
        if is_param_byte(byte) || byte == '.' {
            runtime.array_add(into, byte)
        }
        else {
            runtime.array_add(into, '_')
            digits :: string_bytes(hex)
            high :: cast[usize](byte >> 4)
            low :: cast[usize](byte & 15)
            runtime.array_add(into, if high < digits.count { digits[high] } else { '0' })
            runtime.array_add(into, if low < digits.count { digits[low] } else { '0' })
        }
    }
}

/** The Instance a node is, of those with it in by_node; NO_INSTANCE for none. */
owner_of :: fn(instances : ptr[Instance[..]], by_node : ptr[u32[..]], node : ui_retained.Handle) -> u32 {
    at :: cast[usize](node.index)
    if at >= by_node.count {
        return NO_INSTANCE
    }
    index :: by_node[at]
    owner :: cast[usize](index)
    if owner >= instances.count || !instances[owner].alive || instances[owner].node.index != node.index {
        return NO_INSTANCE
    }
    return if instances[owner].node.generation == node.generation { index } else { NO_INSTANCE }
}

/** Remember that a node is an Instance's. */
own :: fn(markup : ptr[mut Markup], index : u32, node : ui_retained.Handle) {
    instance_at(markup, index).node = node
    loop {
        if markup.by_node.count > cast[usize](node.index) {
            break
        }
        runtime.array_add(&markup.by_node, NO_INSTANCE)
    }
    at :: cast[usize](node.index)
    if at < markup.by_node.count {
        markup.by_node[at] = index
    }
}

/** Give an Instance its node: one it had before the markup was loaded again, or a new one. None's if it can't. */
make_node :: fn(markup : ptr[mut Markup], index : u32, parent : ui_retained.Handle) -> ui_retained.Handle {
    ui :: markup.ui
    decl :: decl_at(&markup.code, instance_at(markup, index).decl)
    write_id(markup, index, parent)
    id :: string_of_bytes(markup.id)
    if markup.old_instances.count > 0 {
        above :: if is_surface(decl.element) { ui_retained.NO_NODE } else { ui_retained.index_of(ui, parent) }
        existing :: ui_retained.handle_of(ui, ui_retained.child_named(ui, above, id))
        old :: owner_of(&markup.old_instances, &markup.old_by_node, existing)
        if old != NO_INSTANCE && owner_of(&markup.instances, &markup.by_node, existing) == NO_INSTANCE {
            spec :: &ui_retained.node_at(ui, existing.index).spec
            window :: ui_retained.node_at(ui, existing.index).placement.window
            same :: spec.kind == decl.spec.kind && window == decl.placement.window
            if same && spec.capacity == decl.spec.capacity {
                own(markup, index, existing)
                _ = ui_retained.set_spec(ui, existing, decl.spec)
                at :: cast[usize](old)
                if at < markup.old_instances.count {
                    instance :: instance_at(markup, index)
                    instance.given_text = markup.old_instances[at].given_text
                    instance.given_states = markup.old_instances[at].given_states
                }
                return existing
            }
            _ = ui_retained.remove(ui, existing)
        }
    }
    made := ui_retained.Handle.{}
    if is_surface(decl.element) {
        match ui_retained.add_surface(ui, id, decl.placement, decl.spec) {
            case Ok(handle) => made = handle
            case Error(why) => problem(markup, decl, "the % % can't be made: %", name_of(decl.element), id, why)
        }
    }
    else {
        match ui_retained.add(ui, parent, id, decl.spec) {
            case Ok(handle) => made = handle
            case Error(.DUPLICATE_ID) => problem(markup, decl, "there are two of the id %: are keys unique?", id)
            case Error(why) => problem(markup, decl, "% can't be made: %", id, why)
        }
    }
    if made.generation != 0 {
        own(markup, index, made)
        instance_at(markup, index).given_text = hash_of("")
        instance_at(markup, index).given_states = 0
    }
    return made
}

/** FNV-1a. */
hash_of :: fn(text : string) -> u64 {
    hash : u64 = 0xcbf2_9ce4_8422_2325
    for byte in string_bytes(text) {
        hash = (hash ~ cast[u64](byte)) * 0x100_0000_01b3
    }
    return hash
}

/** Whether a condition holds now. */
holds :: fn(markup : ptr[mut Markup], condition : Condition, otherwise : bool) -> bool {
    if !condition.given {
        return otherwise
    }
    if condition.expr == NO_EXPR {
        return condition.constant
    }
    return is_true(evaluate(&markup.code, condition.expr, &markup.frame))
}

/**
 * Bring a node up to date with its Decl and the program's data.
 *
 * @param markup The markup.
 * @param index Its Instance.
 * @param is_new Whether it's just been made or taken over: what can't change by itself is set too.
 */
apply :: fn(markup : ptr[mut Markup], index : u32, is_new : bool) {
    ui :: markup.ui
    code :: &markup.code
    frame :: &markup.frame
    decl :: decl_at(code, instance_at(markup, index).decl)
    node :: instance_at(markup, index).node
    if is_surface(decl.element) {
        apply_surface(markup, index, node, is_new)
    }
    if is_new && decl.element == .DockSpace {
        apply_docks(markup, decl, node)
    }
    titled :: decl.element == .Window || !ui_retained.holds_children(decl.spec.kind)
    if decl.text.dynamic || is_new && titled {
        render(code, decl.text, frame, &markup.text)
        text :: string_of_bytes(markup.text)
        if decl.element != .TextInput {
            _ = ui_retained.set_text(ui, node, text)
        }
        else {
            // Only what the program changed replaces what's typed, and not with the same
            hash :: hash_of(text)
            if instance_at(markup, index).given_text != hash {
                instance_at(markup, index).given_text = hash
                if !strings.equal(ui_retained.text_of(ui, node), text) {
                    _ = ui_retained.set_text(ui, node, text)
                }
            }
        }
    }
    if decl.icon.dynamic || is_new {
        render(code, decl.icon, frame, &markup.text)
        _ = ui_retained.set_icon(ui, node, string_of_bytes(markup.text))
    }
    if decl.class.dynamic || is_new {
        render(code, decl.class, frame, &markup.text)
        class :: string_of_bytes(markup.text)
        plain :: if is_surface(decl.element) { name_of(decl.element) } else { "" }
        _ = ui_retained.set_class(ui, node, if class.count > 0 { class } else { plain })
    }
    keys :: if shows_keys(decl) { keys_of_click(markup, index, decl) } else { "" }
    if decl.keys || is_new {
        _ = ui_retained.set_hint(ui, node, if decl.keys { keys } else { "" })
    }
    if decl.tooltip.dynamic || is_new || shows_keys(decl) {
        render(code, decl.tooltip, frame, &markup.text)
        if keys.count > 0 && markup.text.count > 0 {
            append_text(&markup.text, " (")
            append_text(&markup.text, keys)
            append_text(&markup.text, ")")
        }
        match ui_retained.set_tooltip(ui, node, string_of_bytes(markup.text)) {
            case Ok => {}
            case Error(why) => problem(markup, decl, "the tooltip can't be made: %", why)
        }
    }
    if decl.drag.dynamic || decl.drag_value.dynamic || is_new {
        apply_drag(markup, decl, node)
    }
    if decl.drop.dynamic || is_new {
        render(code, decl.drop, frame, &markup.text)
        _ = ui_retained.set_drop(ui, node, string_of_bytes(markup.text))
    }
    if decl.width.dynamic || decl.height.dynamic {
        spec :: &ui_retained.node_at(ui, node.index).spec
        width := spec.width
        height := spec.height
        update_size(markup, decl, decl.width, &decl.spec.width, &width)
        update_size(markup, decl, decl.height, &decl.spec.height, &height)
        if !same_axis(width, spec.width) || !same_axis(height, spec.height) {
            _ = ui_retained.set_size(ui, node, width, height)
        }
    }
    // A constant's set once, and again only if the markup's changed: the program may have changed it since
    given :: instance_at(markup, index).given_states
    states := given
    hidden :: !holds(markup, decl.visible, true)
    if is_new || decl.visible.expr != NO_EXPR {
        states = if hidden { states | HIDDEN } else { states & ~HIDDEN }
        if decl.visible.expr != NO_EXPR || (states ~ given) & HIDDEN != 0 {
            _ = ui_retained.set_hidden(ui, node, hidden)
        }
    }
    disabled :: !holds(markup, decl.enabled, true)
    if is_new || decl.enabled.expr != NO_EXPR {
        states = if disabled { states | DISABLED } else { states & ~DISABLED }
        if decl.enabled.expr != NO_EXPR || (states ~ given) & DISABLED != 0 {
            _ = ui_retained.set_disabled(ui, node, disabled)
        }
    }
    checked :: holds(markup, decl.checked, false)
    if is_new || decl.checked.expr != NO_EXPR {
        states = if checked { states | CHECKED } else { states & ~CHECKED }
        if decl.checked.expr != NO_EXPR || (states ~ given) & CHECKED != 0 {
            _ = ui_retained.set_checked(ui, node, checked)
        }
    }
    instance_at(markup, index).given_states = states
    if is_new {
        self :: markup.self or_return void
        apply_script(markup, index, decl.script, node)
        for call, i in decl.calls {
            kind :: match i {
                case 0 => ui_retained.EventKind.Clicked
                case 1 => ui_retained.EventKind.Changed
                case 2 => ui_retained.EventKind.Submitted
                case 3 => ui_retained.EventKind.Closed
                case _ => ui_retained.EventKind.Dropped
            }
            ui_retained.unbind(ui, node, kind)
            if call.action.count > 0 {
                _ = ui_retained.bind_filled(ui, node, kind, call.action, fill_params, self)
            }
        }
    }
}

/** Say what a node is when it's dragged, and what it says of itself. */
apply_drag :: fn(markup : ptr[mut Markup], decl : ptr[Decl], node : ui_retained.Handle) {
    render(&markup.code, decl.drag, &markup.frame, &markup.text)
    kind :: ui_retained.copy_text(string_of_bytes(markup.text))
    defer ui_retained.free_text(kind)
    render(&markup.code, decl.drag_value, &markup.frame, &markup.text)
    _ = ui_retained.set_drag(markup.ui, node, kind, string_of_bytes(markup.text))
}

/** Say what script a node has, if it has one or had. */
apply_script :: fn(markup : ptr[mut Markup], index : u32, script : string, node : ui_retained.Handle) {
    instance :: instance_at(markup, index)
    if script.count == 0 && (instance.given_states & SCRIPTED) == 0 {
        return void
    }
    instance.given_states = if script.count > 0 {
        instance.given_states | SCRIPTED
    }
    else {
        instance.given_states & ~SCRIPTED
    }
    match markup.start_script {
        case Some(start) => start(markup.start_script_user, node, script)
        case None => {}
    }
}

/** Say how a dock space is split, from the "dock"s in it. */
apply_docks :: fn(markup : ptr[mut Markup], decl : ptr[Decl], node : ui_retained.Handle) {
    areas : ui_retained.DockArea[..]
    defer runtime.array_free(&areas)
    add_docks(markup, decl, &areas)
    if !ui_retained.set_dock_areas(markup.ui, node, areas) {
        problem(markup, decl, "its docks can't be used")
    }
}

/** Add the areas of the "dock"s in a Decl, in the order they're numbered. */
add_docks :: fn(markup : ptr[mut Markup], decl : ptr[Decl], areas : ptr[mut ui_retained.DockArea[..]]) {
    child := decl.first
    loop {
        if child == NO_DECL {
            return void
        }
        inner :: decl_at(&markup.code, child)
        if inner.element == .Dock {
            runtime.array_add(areas, inner.area)
            add_docks(markup, inner, areas)
        }
        child = inner.next
    }
}

/** Set a surface's place, and find the node it's attached to if that's gone. */
apply_surface :: fn(markup : ptr[mut Markup], index : u32, node : ui_retained.Handle, is_new : bool) {
    ui :: markup.ui
    decl :: decl_at(&markup.code, instance_at(markup, index).decl)
    if decl.attach.count == 0 {
        if is_new {
            placed := decl.placement
            if decl.element == .Window {
                placed.dock = node_around(markup, index)
            }
            else if decl.nested && !placed.modal {
                placed.attached = node_around(markup, index)
            }
            _ = ui_retained.set_placement(ui, node, placed)
        }
        return void
    }
    attached := ui_retained.node_at(ui, node.index).placement.attached
    if !is_new && ui_retained.index_of(ui, attached) != ui_retained.NO_NODE {
        return void
    }
    // Until it's found, attached to a node that never was, so it isn't shown
    placement := decl.placement
    placement.attached = ui_retained.Handle.{index = ui_retained.NO_NODE, generation = 1}
    found :: ui_retained.find(ui, decl.attach)
    if found.count > 0 {
        placement.attached = found.node
    }
    else if !markup.building {
        problem(markup, decl, "there's no node % to attach to", decl.attach)
    }
    if is_new || found.count > 0 {
        _ = ui_retained.set_placement(ui, node, placement)
    }
}

/** The node an Instance is in: none's for outermost. */
node_around :: fn(markup : ptr[mut Markup], index : u32) -> ui_retained.Handle {
    at := instance_at(markup, index).parent
    loop {
        if at == NO_INSTANCE || instance_at(markup, at).node.generation != 0 {
            return instance_at(markup, at).node
        }
        at = instance_at(markup, at).parent
    }
}

/** Work out a size with values in it, keeping the least and most the markup gives. */
update_size :: fn(
    markup : ptr[mut Markup],
    decl : ptr[Decl],
    text : Text,
    limits : ptr[layout.Axis],
    axis : ptr[mut layout.Axis]
) {
    if !text.dynamic {
        return void
    }
    render(&markup.code, text, &markup.frame, &markup.text)
    match parse_size(string_of_bytes(markup.text)) {
        case Some(size) => {
            axis^ = size
            if size.kind != .Fixed {
                axis.min = limits.min
                axis.max = limits.max
            }
        }
        case None => problem(markup, decl, "\"%\" isn't a size", string_of_bytes(markup.text))
    }
}

/** Whether two sizes are the same. */
same_axis :: fn(a : layout.Axis, b : layout.Axis) -> bool {
    return a.kind == b.kind && a.value == b.value && a.offset == b.offset && a.min == b.min && a.max == b.max
}

// ---- Events

/** Works out an action's parameters: ui_retained.ParamsFill, given the Markup. */
fill_params :: fn(
    user : rawptr,
    ui : ptr[mut ui_retained.Ui],
    event : ui_retained.Event,
    action : ptr[ui_retained.Action],
    params : rawptr
) -> bool {
    markup :: cast[ptr[mut Markup]](user)
    code :: &markup.code
    index :: owner_of(&markup.instances, &markup.by_node, event.node)
    if index == NO_INSTANCE {
        return false
    }
    decl :: decl_at(code, instance_at(markup, index).decl)
    // An event earlier in the frame may have taken what this one's about out of its list
    if !enter_scope(markup, instance_at(markup, index).parent) {
        return false
    }
    markup.frame.event_text = ui_retained.text_of(ui, event.node)
    markup.frame.event_checked = ui_retained.node_at(ui, event.node.index).checked
    markup.frame.event_value = ui_retained.drag_value(ui, event.dragged)
    defer {
        markup.frame.event_text = ""
        markup.frame.event_value = ""
    }
    for text in markup.event_texts {
        ui_retained.free_text(text)
    }
    runtime.array_reset(&markup.event_texts)
    call :: decl.calls[ui_retained.kind_index(event.kind)]
    for i in cast[usize](call.first)..<cast[usize](call.first) + cast[usize](call.count) {
        if i >= code.params.count {
            break
        }
        param :: &code.params[i]
        value := evaluate(code, param.expr, &markup.frame)
        if value.kind == .Null && !takes_kind(param.info, .Null) {
            problem(markup, decl, "% wasn't run: its % is null", action.name, param.name)
            return false
        }
        if value.kind == .Text {
            // The action's to have what it was then, even if it changes what that's from
            value.text = ui_retained.copy_text(value.text)
            runtime.array_add(&markup.event_texts, value.text)
        }
        if !write_value(param.info, params + param.offset, value) {
            problem(markup, decl, "% wasn't run: its % can't hold what it was given", action.name, param.name)
            return false
        }
    }
    return true
}

/** Put the elements of the "for"s an Instance is in into the frame; false if one isn't in its list any more. */
enter_scope :: fn(markup : ptr[mut Markup], index : u32) -> bool {
    if index == NO_INSTANCE {
        return true
    }
    if !enter_scope(markup, instance_at(markup, index).parent) {
        return false
    }
    if !instance_at(markup, index).is_element {
        return true
    }
    decl :: decl_at(&markup.code, instance_at(markup, index).decl)
    list := evaluate(&markup.code, decl.list, &markup.frame)
    count :: if list.kind == .List { list.count } else { cast[usize](0) }
    // Most often where it was
    at :: instance_at(markup, index).index
    if at < count && strings.equal(enter_element(markup, decl, list, at), instance_at(markup, index).key) {
        return true
    }
    if decl.key == NO_EXPR {
        return false
    }
    for i in cast[usize](0)..<count {
        if strings.equal(enter_element(markup, decl, list, i), instance_at(markup, index).key) {
            return true
        }
    }
    return false
}

/**
 * Say what went wrong as the UI ran, which a load can't know: with runtime.log_error, and in Markup.problems. Each is
 * said once until the next load, as most come again each frame, and no more than MAX_PROBLEMS.
 */
problem :: fn(markup : ptr[mut Markup], decl : ptr[Decl], format : string, values : any...) {
    storage : u8[512]
    text := text_buffer.make(storage[..])
    text_buffer.append_format(&text, "%:%: ", if decl.file.count > 0 { decl.file } else { markup.name }, decl.line)
    text_buffer.append_format(&text, format, values)
    said :: text_buffer.as_string(&text)
    for before in markup.problems {
        if strings.equal(said, before) {
            return void
        }
    }
    if markup.problems.count >= MAX_PROBLEMS {
        return void
    }
    runtime.array_add(&markup.problems, ui_retained.copy_text(said))
    runtime.log_error("%", said)
}
