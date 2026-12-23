package ui_retained

import runtime from "base:runtime"
import strings from "std:strings"

/*
 * Selectors: nodes named by text, for tests, tools and, over time, markup and scripts. A selector is steps separated by
 * "/", each a node in the one before it, the first a surface: "main-menu/buttons/play". "//" steps over any number of
 * nodes between: "main-menu//play" is any "play" in the surface, "//play" any in any. A step is an id, "text=" and the
 * node's whole text, "class=" and its class, "kind=" and its kind ("kind=button"), or "*" for any node. Prefer ids:
 * texts change with languages.
 */

/** What a selector found. */
Found :: struct {
    /** The first node that fits, in the tree's order; none's if none does. */
    node : Handle,
    /** How many fit. */
    count : usize,
}

/** Find the nodes a selector names, hidden ones too. A selector that's empty or ends with "/" finds none. */
find :: fn(ui : ptr[mut Ui], selector : string) -> Found {
    found := Found.{}
    for index in cast[u32](0)..<cast[u32](ui.nodes.count) {
        // The pool's order isn't the tree's, but only which is first depends on it
        if node_at(ui, index).alive && fits(ui, index, string_bytes(selector)) {
            if found.count == 0 || comes_before(ui, index, found.node.index) {
                found.node = handle_of(ui, index)
            }
            found.count += 1
        }
    }
    return found
}

/** Add a node's selector to into: its path of ids, which names it alone. Nothing if it's gone. */
append_path :: fn(ui : ptr[mut Ui], node : Handle, into : ptr[mut u8[..]]) {
    index :: index_of(ui, node)
    if index == NO_NODE {
        return void
    }
    above :: node_at(ui, index).parent
    if above != NO_NODE {
        append_path(ui, handle_of(ui, above), into)
        runtime.array_add(into, '/')
    }
    for byte in string_bytes(node_at(ui, index).id) {
        runtime.array_add(into, byte)
    }
}

/** Whether a node's the one a selector's last step names, and the nodes it's in its other steps. */
fits :: fn(ui : ptr[mut Ui], index : u32, selector : u8[]) -> bool {
    // The last step starts after the last "/"
    start := selector.count
    loop {
        if start == 0 || (start <= selector.count && selector[start - 1] == '/') {
            break
        }
        start -= 1
    }
    if start > selector.count || !step_fits(node_at(ui, index), selector[start..<selector.count]) {
        return false
    }
    parent := node_at(ui, index).parent
    if start == 0 {
        // The first step: a surface
        return parent == NO_NODE
    }
    if start >= 2 && selector[start - 2] == '/' {
        // Any number of nodes between, but the step itself
        if start == 2 {
            return true
        }
        loop {
            if parent == NO_NODE {
                return false
            }
            if fits(ui, parent, selector[0..<start - 2]) {
                return true
            }
            parent = node_at(ui, parent).parent
        }
    }
    return parent != NO_NODE && fits(ui, parent, selector[0..<start - 1])
}

/** Whether a node fits one step. */
step_fits :: fn(made : ptr[Node], bytes : u8[]) -> bool {
    step :: string_of_bytes(bytes)
    if step.count == 0 {
        return false
    }
    if strings.equal(step, "*") {
        return true
    }
    match strings.cut_prefix(step, "text=") {
        case Some(text) => return strings.equal(made.text, text)
        case None => {}
    }
    match strings.cut_prefix(step, "class=") {
        case Some(class) => return strings.equal(made.class, class)
        case None => {}
    }
    match strings.cut_prefix(step, "kind=") {
        case Some(kind) => return strings.equal(kind_name(made.spec.kind), kind)
        case None => {}
    }
    return strings.equal(made.id, step)
}

/** What a node can be asked or waited to be. All but Absent need the selector to name exactly one node. */
Condition :: enum {
    /** In the tree, hidden or not. */
    Present,
    /** Nowhere in the tree. */
    Absent,
    /** Shown: laid out, neither it nor what it's in hidden. */
    Shown,
    /** In the tree and not shown. */
    Hidden,
    /** Shown and usable; not one on its way out. */
    Enabled,
    /** Shown and not usable. */
    Disabled,
    /** A Checkbox, checked. */
    Checked,
    /** A Checkbox, not checked. */
    Unchecked,
    /** The one the keyboard acts on: a TextInput being edited, or a control under the navigation cursor. */
    Focused,
    /** Shown, and nothing in the UI on its way to another look. */
    Still,
}

/** Whether a selector's node is as a condition says, now. */
holds :: fn(ui : ptr[mut Ui], selector : string, condition : Condition) -> bool {
    found :: find(ui, selector)
    if condition == .Absent {
        return found.count == 0
    }
    if found.count != 1 {
        return false
    }
    node :: get(ui, found.node) or_return false
    disabled :: (node.states & States_Disabled) != 0
    leaving :: (node.states & States_Leaving) != 0
    // Laid out, and with a rectangle, so submitted
    shown :: node.shown && node.rect.max.x > node.rect.min.x
    return match condition {
        case .Present => true
        case .Absent => false
        case .Shown => shown
        case .Hidden => !node.shown && !ui.dirty
        case .Enabled => shown && !disabled && !leaving
        case .Disabled => shown && disabled
        case .Checked => node.spec.kind == .Checkbox && node.checked
        case .Unchecked => node.spec.kind == .Checkbox && !node.checked
        case .Focused => (node.states & States_Focused) != 0
        case .Still => shown && !ui.moving && !ui.dirty
    }
}

/** A kind's name in selectors. */
kind_name :: fn(kind : NodeKind) -> string {
    return match kind {
        case .Box => "box"
        case .Scroll => "scroll"
        case .Label => "label"
        case .Button => "button"
        case .Checkbox => "checkbox"
        case .TextInput => "text-input"
        case .Immediate => "immediate"
        case .DockSpace => "dock-space"
        case .Image => "image"
    }
}

/** Whether a node comes before another in the tree, going into each node before its next sibling. */
comes_before :: fn(ui : ptr[mut Ui], a : u32, b : u32) -> bool {
    // Up to the same depth, then to the same parent
    x := a
    y := b
    loop {
        if node_at(ui, x).depth <= node_at(ui, b).depth {
            break
        }
        x = node_at(ui, x).parent
    }
    loop {
        if node_at(ui, y).depth <= node_at(ui, x).depth {
            break
        }
        y = node_at(ui, y).parent
    }
    if x == y {
        // One's in the other: the shallower's first
        return node_at(ui, a).depth < node_at(ui, b).depth
    }
    loop {
        if node_at(ui, x).parent == node_at(ui, y).parent {
            break
        }
        x = node_at(ui, x).parent
        y = node_at(ui, y).parent
    }
    if node_at(ui, x).parent == NO_NODE {
        for index in ui.surfaces {
            if index == x || index == y {
                return index == x
            }
        }
        return false
    }
    after := node_at(ui, x).next
    loop {
        if after == NO_NODE || after == y {
            break
        }
        after = node_at(ui, after).next
    }
    return after == y
}
