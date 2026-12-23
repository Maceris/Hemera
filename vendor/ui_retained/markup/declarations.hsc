package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import maps from "std:maps"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import layout from "std:ui/layout"
import ui_retained from "vendor:ui_retained"

/*
 * From a document to Decls: templates expanded, attributes read, and names, types, actions and ids checked. Everything
 * wrong is reported, not only the first thing.
 */

/** What an element is. */
Element :: enum #backed_by(u8) {
    Surface,
    Row,
    Column,
    Overlay,
    Scroll,
    Label,
    Button,
    Checkbox,
    TextInput,
    Spacer,
    View,
    /** Not a node: what's in it, for each element of a list. */
    For,
    DockSpace,
    /** Not a node: an area of a dock-space, for the windows in it to start in. */
    Dock,
    Window,
    Image,
}

/** An element's name in markup. */
NamedElement :: struct {
    name : string,
    element : Element,
}

ELEMENTS :: NamedElement.[
    NamedElement.{name = "surface", element = .Surface},
    NamedElement.{name = "row", element = .Row},
    NamedElement.{name = "column", element = .Column},
    NamedElement.{name = "overlay", element = .Overlay},
    NamedElement.{name = "scroll", element = .Scroll},
    NamedElement.{name = "label", element = .Label},
    NamedElement.{name = "button", element = .Button},
    NamedElement.{name = "checkbox", element = .Checkbox},
    NamedElement.{name = "text-input", element = .TextInput},
    NamedElement.{name = "spacer", element = .Spacer},
    NamedElement.{name = "view", element = .View},
    NamedElement.{name = "for", element = .For},
    NamedElement.{name = "dock-space", element = .DockSpace},
    NamedElement.{name = "dock", element = .Dock},
    NamedElement.{name = "window", element = .Window},
    NamedElement.{name = "image", element = .Image}
]

/** An action's parameter, and what it's given. */
Param :: struct {
    /** Its type. */
    info : ptr[compiler.TypeInfo],
    /** Where it is in the parameters, in bytes. */
    offset : usize,
    /** The expression. */
    expr : u32,
    /** Its name. */
    name : string,
}

/** What an event does: an action, with some of its parameters. */
ActionCall :: struct {
    /** The action's name; empty for nothing. */
    action : string,
    /** Where its parameters are in Code.params. */
    first : u32,
    count : u32,
}

/** An element, compiled: a node, or for a "for", nodes. */
Decl :: struct {
    element : Element,
    /** Its line in the markup. */
    line : usize,
    /** The imported file it's in; empty for the text loaded. */
    file : string,
    /** Its id as written, or made up; unused if id_text is dynamic. */
    id : string,
    /** An id with values in it. */
    id_text : Text,
    /** What it's made with, but text and class; hidden, disabled and checked aren't used. */
    spec : ui_retained.Spec,
    /** A Surface's or a Window's. */
    placement : ui_retained.Placement,
    /** The script that runs for as long as the node's there, for Markup.start_script; empty for none. */
    script : string,
    /** Whether it's a Surface written in an element, which it's attached to unless it's modal. */
    nested : bool,
    /** The selector of the node a Surface is attached to; empty for none. */
    attach : string,
    text : Text,
    /** A Button's image's name. */
    icon : Text,
    class : Text,
    tooltip : Text,
    /** What it is when it's dragged. */
    drag : Text,
    /** What it says of itself then. */
    drag_value : Text,
    /** The kinds of what can be dropped on it. */
    drop : Text,
    /** A width with values in it. */
    width   : Text,
    height  : Text,
    visible : Condition,
    enabled : Condition,
    checked : Condition,
    /** Whether a Button shows the keys that do what clicking it does. */
    keys : bool,
    /** What each event does, by EventKind. */
    calls : ActionCall[ui_retained.EVENT_KINDS],
    /** A For's list. */
    list : u32 = NO_EXPR,
    /** What tells a For's elements apart; NO_EXPR for their indexes. */
    key : u32 = NO_EXPR,
    /** A Dock's, whose number is how many its dock-space has had, itself too. */
    area : ui_retained.DockArea,
    /** That number; 0 for the rest. */
    area_number : u32,
    /** Which of Frame.slots a For's element is in; its index is in the next. */
    slot : usize,
    /** What it's in, or NO_DECL. */
    parent : u32 = NO_DECL,
    /** How many of each Element are in it, those in its "for"s too. */
    counts : u32[ELEMENTS.count],
    /** Its first child, or NO_DECL. */
    first : u32 = NO_DECL,
    /** Its last child, or NO_DECL. */
    last : u32 = NO_DECL,
    /** Its next sibling, or NO_DECL. */
    next : u32 = NO_DECL,
    /** Whether it, or anything in it, may change as the program's data does. */
    dynamic : bool,
}

/** No Decl: an index past every one's. */
NO_DECL : u32 : 0xffff_ffff
/** The most elements in surfaces markup may have, its templates expanded, and counting those too. */
MAX_DECLS :: 10_000

/** A template being expanded; on the heap, as the compiler points to it. */
TemplateUse :: struct {
    name : string,
    /** Where it's used. */
    position : kdl.Position,
    /** The file it's used in, as Compiler.file. */
    file : string,
    /** Its parameters' names and what they were given: views of the document and the code. */
    params : kdl.Property[..],
    /** The node it's used by, whose children take the place of "children". */
    use : ptr[kdl.Node],
    /** The use this one's in, if any. */
    outer : ptr[TemplateUse]?,
}

/** Compile a document into compiler.code, reporting what's wrong. */
compile_document :: fn(compiler : ptr[mut Compiler], document : ptr[kdl.Document]) {
    collect_templates(compiler, document, true)
    compile_children(compiler, &document.nodes, NO_DECL, 0)
    check_ids(compiler, compiler.code.first)
}

/** The most files markup may import, those its imports do too. */
MAX_IMPORTS :: 100

/** Keep a document's templates, and those of the files it imports. */
collect_templates :: fn(compiler : ptr[mut Compiler], document : ptr[kdl.Document], outermost : bool) {
    for &node in document.nodes {
        compiler.where = node.position
        if strings.equal(node.name, "template") {
            compile_template(compiler, node)
        }
        else if strings.equal(node.name, "import") {
            compile_import(compiler, node)
        }
        else if !outermost {
            report(compiler, "%: only import and template can be in a file that's imported", node.name)
        }
    }
}

/** Read `import "controls.kdl"`: the file's templates, once however often it's imported. */
compile_import :: fn(compiler : ptr[mut Compiler], node : ptr[kdl.Node]) {
    if node.arguments.count != 1
        || node.properties.count > 0
        || node.children.count > 0
        || node.arguments[0].kind != .String
        || node.arguments[0].text.count == 0 {
        report(compiler, "import should be like: import \"controls.kdl\"")
        return void
    }
    name :: node.arguments[0].text
    markup :: compiler.markup
    import_file :: markup.import_file or_else compute[ImportFn] {
            report(compiler, "the program imports no files")
            return void
        }
    found :: import_file(markup.import_user, name, compiler.file) or_else compute[Imported] {
            report(compiler, "there's no file % to import", name)
            return void
        }
    for each in compiler.imports {
        if strings.equal(each.name, found.name) {
            return void
        }
    }
    if compiler.imports.count >= MAX_IMPORTS {
        report(compiler, "there are more than % files imported", MAX_IMPORTS)
        return void
    }
    imported :: new(Import)
    imported.name = keep(compiler.code, found.name)
    // Kept even if it's wrong, so it's said once
    runtime.array_add(&compiler.imports, imported)
    match kdl.parse(found.text) {
        case Ok(document) => {
            imported.document = document
            importer :: compiler.file
            compiler.file = imported.name
            collect_templates(compiler, &imported.document, false)
            compiler.file = importer
        }
        case Error(error) => add_issue(markup, error.position, kdl.describe(error.kind), found.name)
    }
}

/** A Decl; the first for a bad index, of which there's always one when this is called. */
decl_at :: fn(code : ptr[mut Code], index : u32) -> ptr[mut Decl] {
    at :: cast[usize](index)
    if at >= code.decls.count {
        if code.decls.count == 0 {
            runtime.array_add(&code.decls, Decl.{})
        }
        return &code.decls[0]
    }
    return &code.decls[at]
}

// ---- Templates

/** Check a template's own line, and keep it. */
compile_template :: fn(compiler : ptr[mut Compiler], node #escaping : ptr[kdl.Node]) {
    compiler.where = node.position
    if node.arguments.count == 0 {
        report(compiler, "a template needs a name")
        return void
    }
    for &argument in node.arguments {
        if argument.kind != .String || argument.text.count == 0 {
            compiler.where = argument.position
            report(compiler, "a template's name and its parameters' should be names")
            return void
        }
        for &other, i in node.arguments {
            twice :: i > 0
                && other.position.offset < argument.position.offset
                && strings.equal(other.text, argument.text)
            if twice || i == 0 && kdl.property(node, argument.text) is_some {
                compiler.where = argument.position
                report(compiler, "the template has two parameters called %", argument.text)
                return void
            }
        }
    }
    name :: node.arguments[0].text
    for each in ELEMENTS {
        if strings.equal(each.name, name) {
            report(compiler, "a template can't be called %, which is markup's own", name)
            return void
        }
    }
    for each in string.["children", "slot", "template", "import"] {
        if strings.equal(each, name) {
            report(compiler, "a template can't be called %, which is markup's own", name)
            return void
        }
    }
    if find_template(compiler, name) is_some {
        report(compiler, "there's already a template called %", name)
        return void
    }
    runtime.array_add(&compiler.templates, Template.{node = node, file = compiler.file})
}

/** A template by its name. */
find_template :: fn(compiler : ptr[Compiler], name : string) -> Template? {
    for each in compiler.templates {
        if each.node.arguments.count > 0 && strings.equal(each.node.arguments[0].text, name) {
            return each
        }
    }
    return null
}

/** Expand a template where it's used, adding what's in it to parent. */
expand_template :: fn(
    compiler : ptr[mut Compiler],
    node #escaping : ptr[kdl.Node],
    found #escaping : Template,
    parent : u32,
    depth : usize
) {
    template :: found.node
    outer := compiler.template
    loop {
        use :: outer or_break
        if strings.equal(use.name, node.name) {
            report(compiler, "the template % uses itself", node.name)
            return void
        }
        outer = use.outer
    }
    use :: new(TemplateUse)
    use^ = TemplateUse.{
        name = node.name,
        position = node.position,
        file = compiler.file,
        use = node,
        outer = compiler.template,
    }
    defer {
        runtime.array_free(&use.params)
        free(use)
    }
    taken :: template.arguments.count - min(template.arguments.count, 1) + template.properties.count
    if node.arguments.count > taken {
        report(compiler, "the template % takes % parameters, not %", node.name, taken, node.arguments.count)
        return void
    }
    // Those that are needed, then those with defaults
    for &argument, i in template.arguments {
        if i > 0 {
            give_parameter(compiler, use, argument.text, i - 1, null)
        }
    }
    for &property, i in template.properties {
        give_parameter(compiler, use, property.name, max(template.arguments.count, 1) - 1 + i, property.value)
    }
    for &property in node.properties {
        known := false
        for &param in use.params {
            known = known || strings.equal(param.name, property.name)
        }
        if !known {
            compiler.where = property.position
            report(compiler, "the template % has no parameter %", node.name, property.name)
        }
    }
    // What it's used with has to go somewhere
    for &child in node.children {
        compiler.where = child.position
        slot :: slot_of(child)
        if !has_slot(&template.children, slot) {
            if slot.count > 0 {
                report(compiler, "the template % has no slot %", node.name, slot)
            }
            else {
                report(compiler, "the template % has nowhere for what's in it: it has no children", node.name)
            }
            break
        }
    }
    kept :: compiler.template
    compiler.template = use
    compiler.file = found.file
    compile_children(compiler, &template.children, parent, depth)
    compiler.template = kept
    compiler.file = use.file
}

/** The slot a node in a template's use is for, `slot name { .. }`; empty for a node that isn't one's. */
slot_of :: fn(node : ptr[kdl.Node]) -> string {
    if !strings.equal(node.name, "slot") || node.arguments.count == 0 {
        return ""
    }
    return node.arguments[0].text
}

/** Whether a template's nodes have `children name`, or for an empty name, `children`, however deep. */
has_slot :: fn(nodes : ptr[kdl.Node[..]], name : string) -> bool {
    for &node in nodes^ {
        if strings.equal(node.name, "children") {
            given :: if node.arguments.count > 0 { node.arguments[0].text } else { "" }
            if strings.equal(given, name) {
                return true
            }
        }
        if has_slot(&node.children, name) {
            return true
        }
    }
    return false
}

/**
 * Compile what a template's used with, where the template has `children`; or `children name`, a slot, with what's in
 * the use's `slot name`s, or what's in the template's own if it has none.
 */
compile_slot :: fn(
    compiler : ptr[mut Compiler],
    node : ptr[kdl.Node],
    use #escaping : ptr[TemplateUse],
    parent : u32,
    depth : usize
) {
    wrong := node.arguments.count > 1 || node.properties.count > 0
    for &argument in node.arguments {
        wrong = wrong || argument.kind != .String || argument.text.count == 0
    }
    if wrong || node.arguments.count == 0 && node.children.count > 0 {
        report(compiler, "it should be children, or children and a slot's name, with what's there if it isn't given")
        return void
    }
    name :: if node.arguments.count > 0 { node.arguments[0].text } else { "" }
    // Written where the template's used, so what's in it is of the template that's in, if any
    file :: compiler.file
    compiler.template = use.outer
    compiler.file = use.file
    given := false
    if name.count == 0 {
        compile_children(compiler, &use.use.children, parent, depth, true)
        given = true
    }
    else {
        for &child in use.use.children {
            if strings.equal(slot_of(child), name) {
                given = true
                compile_children(compiler, &child.children, parent, depth)
            }
        }
    }
    compiler.template = use
    compiler.file = file
    if !given {
        compile_children(compiler, &node.children, parent, depth)
    }
}

/**
 * Give a template's parameter what it's used with: by its name, or by its place among those without one.
 *
 * @param compiler The compiler.
 * @param use The use, whose params it's added to.
 * @param name The parameter's name.
 * @param place Its place among the parameters, from 0.
 * @param otherwise What it is if it's not given; null if it must be.
 */
give_parameter :: fn(
    compiler : ptr[mut Compiler],
    use : ptr[mut TemplateUse],
    name #escaping : string,
    place : usize,
    otherwise #escaping : kdl.Value?
) {
    node :: use.use
    given := otherwise
    if place < node.arguments.count {
        given = substitute(compiler, &node.arguments[place])
    }
    match kdl.property(node, name) {
        case Some(value) => {
            if place < node.arguments.count {
                report(compiler, "% is given twice", name)
            }
            given = substitute(compiler, value)
        }
        case None => {}
    }
    match given {
        case Some(value) => runtime.array_add(&use.params, kdl.Property.{name = name, value = value})
        case None => report(compiler, "the template % needs %", node.name, name)
    }
}

/** Whether a byte can be in a template's parameter's name, after its first. */
is_param_byte :: fn(byte : u8) -> bool {
    return is_letter(byte) || is_digit(byte) || byte == '_' || byte == '-' || byte >= 0x80
}

/**
 * Put a template's parameters in place of their names in a value: "$name" alone is what it was given, whatever that is,
 * and "$name" within text is it as text. "$$" is a "$". The text's the document's or the code's.
 */
substitute :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> kdl.Value {
    result := value^
    bytes :: string_bytes(value.text)
    if value.kind != .String || strings.find(value.text, "$") is_none {
        return result
    }
    text : u8[..]
    defer runtime.array_free(&text)
    at : usize = 0
    loop {
        if at >= bytes.count {
            break
        }
        next :: if at + 1 < bytes.count { bytes[at + 1] } else { cast[u8](0) }
        if bytes[at] != '$' || (next != '$' && !starts_name(next)) {
            runtime.array_add(&text, bytes[at])
            at += 1
            continue
        }
        if next == '$' {
            runtime.array_add(&text, '$')
            at += 2
            continue
        }
        start :: at + 1
        at += 1
        loop {
            if at >= bytes.count || !is_param_byte(bytes[at]) {
                break
            }
            at += 1
        }
        if start > at || at > bytes.count {
            break
        }
        name :: string_of_bytes(bytes[start..<at])
        given :: param_named(compiler, name)
        match given {
            case Some(param) => {
                if start == 1 && at == bytes.count {
                    result = param^
                    result.position = value.position
                    return result
                }
                append_text(&text, text_of_value(param))
            }
            case None => report(compiler, "there's no template parameter % here; $$ is a $ to show", name)
        }
    }
    result.text = keep(compiler.code, string_of_bytes(text))
    return result
}

/** What the template being expanded was given for a parameter. */
param_named :: fn(compiler : ptr[mut Compiler], name : string) -> ptr[kdl.Value]? {
    use :: compiler.template or_return null
    for &param in use.params {
        if strings.equal(param.name, name) {
            return &param.value
        }
    }
    return null
}

/** A value as text: a string's or number's own, true, false, or nothing for null. */
text_of_value :: fn(value : ptr[kdl.Value]) -> string {
    if value.kind == .Bool {
        return if value.boolean { "true" } else { "false" }
    }
    return if value.kind == .Null { "" } else { value.text }
}

// ---- Elements

/** Whether an element's a node by which others are known: not a "for" or "dock", whose nodes are of what it's in. */
is_holder :: fn(element : Element) -> bool {
    return element != .For && element != .Dock
}

/** Whether an element's a surface of the UI's: they're all siblings, whatever they're written in. */
is_surface :: fn(element : Element) -> bool {
    return element == .Surface || element == .Window
}

/** The Decl of the node what's in a Decl goes in, which may be itself; NO_DECL for outermost. */
holder_of :: fn(code : ptr[mut Code], parent : u32) -> u32 {
    holder := parent
    loop {
        if holder == NO_DECL || is_holder(decl_at(code, holder).element) {
            return holder
        }
        holder = decl_at(code, holder).parent
    }
}

/** An element's name in markup. */
name_of :: fn(element : Element) -> string {
    for each in ELEMENTS {
        if each.element == element {
            return each.name
        }
    }
    return ""
}

/** The name of a Decl's element. */
holder_name :: fn(compiler : ptr[mut Compiler], index : u32) -> string {
    return name_of(decl_at(compiler.code, index).element)
}

/** Whether an element can be in a Decl, NO_DECL for outermost; reported if not. */
goes_in :: fn(compiler : ptr[mut Compiler], node : ptr[kdl.Node], element : Element, parent : u32) -> bool {
    if element == .For || element == .Surface {
        return true
    }
    if element == .Dock {
        within :: if parent == NO_DECL { Element.For } else { decl_at(compiler.code, parent).element }
        if within != .DockSpace && within != .Dock {
            report(compiler, "a dock goes right in a dock-space, or in another dock")
        }
        return within == .DockSpace || within == .Dock
    }
    holder :: holder_of(compiler.code, parent)
    if element == .Window {
        fits :: holder == NO_DECL || decl_at(compiler.code, holder).element == .DockSpace
        if !fits {
            report(compiler, "a window is outermost, or in a dock-space, not in a %", holder_name(compiler, holder))
        }
        return fits
    }
    if holder == NO_DECL {
        report(
            compiler,
            "% isn't in a surface: only surface, window, template, import, for and templates of surfaces can be outermost",
            node.name
        )
        return false
    }
    decl :: decl_at(compiler.code, holder)
    if decl.element == .DockSpace {
        report(compiler, "a dock-space has docks and windows in it, not a %", node.name)
        return false
    }
    if !ui_retained.holds_children(decl.spec.kind) || decl.element == .Spacer {
        report(compiler, "a % can't have anything in it but surfaces", name_of(decl.element))
        return false
    }
    return true
}

/**
 * Compile what's in an element, adding it to parent; or for NO_DECL, a document's outermost.
 *
 * @param in_use Whether they're what a template's used with, whose slots are left out.
 */
compile_children :: fn(
    compiler : ptr[mut Compiler],
    nodes : ptr[kdl.Node[..]],
    parent : u32,
    depth : usize,
    in_use : bool = false
) {
    for &node in nodes^ {
        // Read already, by collect_templates
        outermost :: parent == NO_DECL && compiler.template is_none
        if outermost && (strings.equal(node.name, "template") || strings.equal(node.name, "import")) {
            continue
        }
        if in_use && slot_of(node).count > 0 {
            continue
        }
        if compiler.visited > MAX_DECLS {
            // Said already; templates may have any number more
            return void
        }
        compiler.where = node.position
        compiler.attribute = ""
        compiler.visited += 1
        if compiler.visited > MAX_DECLS {
            report(compiler, "there are more than % elements, templates expanded", MAX_DECLS)
            return void
        }
        if strings.equal(node.name, "children") {
            match compiler.template {
                case Some(use) => compile_slot(compiler, node, use, parent, depth)
                case None => report(compiler, "children is only for templates")
            }
            continue
        }
        if strings.equal(node.name, "slot") {
            report(compiler, "slot goes right in what a template's used with, like: slot footer { .. }")
            continue
        }
        element : Element? = null
        for each in ELEMENTS {
            if strings.equal(each.name, node.name) {
                element = each.element
            }
        }
        match element {
            case Some(found) => {
                if !goes_in(compiler, node, found, parent) {
                    continue
                }
                index :: compile_element(compiler, node, found, parent, depth)
                if index != NO_DECL {
                    link_decl(compiler.code, parent, index)
                }
            }
            case None => match find_template(compiler, node.name) {
                case Some(template) => expand_template(compiler, node, template, parent, depth)
                case None => report(compiler, "there's no element or template called %", node.name)
            }
        }
    }
}

/** Add a Decl after its parent's others, or for NO_DECL, the outermost. */
link_decl :: fn(code : ptr[mut Code], parent : u32, index : u32) {
    if parent == NO_DECL {
        if code.last == NO_DECL {
            code.first = index
        }
        else {
            decl_at(code, code.last).next = index
        }
        code.last = index
        return void
    }
    last :: decl_at(code, parent).last
    if last == NO_DECL {
        decl_at(code, parent).first = index
    }
    else {
        decl_at(code, last).next = index
    }
    decl_at(code, parent).last = index
    if decl_at(code, index).dynamic {
        decl_at(code, parent).dynamic = true
    }
}

/** Compile an element and what's in it. Gives its Decl's index, for the caller to link; NO_DECL if it's too deep. */
compile_element :: fn(
    compiler : ptr[mut Compiler],
    node #escaping : ptr[kdl.Node],
    element : Element,
    parent : u32,
    depth : usize
) -> u32 {
    code :: compiler.code
    compiler.attribute = ""
    if depth > ui_retained.MAX_DEPTH {
        report(compiler, "it's more than % deep", ui_retained.MAX_DEPTH)
        return NO_DECL
    }
    index :: cast[u32](code.decls.count)
    decl := Decl.{element = element, line = node.position.line, file = compiler.file, parent = parent}
    decl.nested = element == .Surface && holder_of(code, parent) != NO_DECL
    count :: count_element(code, parent, element)
    match element {
        case .Row => decl.spec.direction = .Row
        case .Overlay => decl.spec.direction = .Overlay
        case .Scroll => decl.spec.kind = .Scroll
        case .Label => decl.spec.kind = .Label
        case .Button => decl.spec.kind = .Button
        case .Checkbox => decl.spec.kind = .Checkbox
        case .TextInput => decl.spec.kind = .TextInput
        case .View => decl.spec.kind = .Immediate
        case .Image => decl.spec.kind = .Image
        case .Spacer => {
            decl.spec.width = layout.grow()
            decl.spec.height = layout.grow()
        }
        case .DockSpace => {
            decl.spec.kind = .DockSpace
            decl.spec.width = layout.grow()
            decl.spec.height = layout.grow()
        }
        case .Dock => decl.area_number = count
        case .Window => {
            decl.placement.window = true
            decl.placement.x = .Center
            decl.placement.y = .Center
            decl.placement.dock_area = area_of(code, parent)
        }
        case _ => {}
    }
    locals :: compiler.locals.count
    if element == .For {
        compile_for(compiler, node, &decl)
    }
    else if element == .Dock {
        compile_dock(compiler, node, &decl)
    }
    else {
        compile_attributes(compiler, node, &decl)
    }
    compiler.attribute = ""
    if decl.id.count == 0 && !decl.id_text.given && is_holder(element) {
        decl.id = made_up_id(compiler, node.name, count)
    }
    decl.dynamic = decl.dynamic || element == .For || decl.text.dynamic || decl.class.dynamic || decl.tooltip.dynamic
    decl.dynamic = decl.dynamic || decl.drag.dynamic || decl.drag_value.dynamic || decl.drop.dynamic
    decl.dynamic = decl.dynamic || decl.width.dynamic || decl.height.dynamic || decl.attach.count > 0
    decl.dynamic = decl.dynamic || decl.visible.expr != NO_EXPR || decl.enabled.expr != NO_EXPR
    decl.dynamic = decl.dynamic || decl.checked.expr != NO_EXPR || decl.icon.dynamic
    decl.dynamic = decl.dynamic || shows_keys(&decl)
    // Its place is kept for it before what's in it is added
    runtime.array_add(&code.decls, decl)
    compile_children(compiler, &node.children, index, if is_holder(element) { depth + 1 } else { depth })
    loop {
        if compiler.locals.count <= locals {
            break
        }
        _ = runtime.pop(&compiler.locals)
    }
    return index
}

/**
 * An id for an element that wasn't given one: its name and which it is of that name in its node, "label-2". Those in
 * "for"s count as in the node the "for"s are in, as that's where their nodes go.
 */
made_up_id :: fn(compiler : ptr[mut Compiler], name : string, count : u32) -> string {
    storage : u8[64]
    text := text_buffer.make(storage[..])
    text_buffer.append_format(&text, "%-%", name, count)
    return keep(compiler.code, text_buffer.as_string(&text))
}

/** Count an element of a kind in the node that holds parent's nodes, and give how many it has now. */
count_element :: fn(code : ptr[mut Code], parent : u32, element : Element) -> u32 {
    holder :: holder_of(code, parent)
    kind :: cast[usize](cast[u8](element))
    if holder == NO_DECL || kind >= ELEMENTS.count {
        return 1
    }
    counts :: &decl_at(code, holder).counts
    counts[kind] += 1
    return counts[kind]
}

/** The number of the dock area what's in a Decl starts in: that of the "dock" it's in, or 0. */
area_of :: fn(code : ptr[mut Code], parent : u32) -> u32 {
    at := parent
    loop {
        if at == NO_DECL {
            return 0
        }
        if decl_at(code, at).element != .For {
            return decl_at(code, at).area_number
        }
        at = decl_at(code, at).parent
    }
}

/** Read `dock left size="25%"`. */
compile_dock :: fn(compiler : ptr[mut Compiler], node : ptr[kdl.Node], decl : ptr[mut Decl]) {
    decl.area.of = area_of(compiler.code, decl.parent)
    if decl.area_number > ui_retained.MAX_DOCK_AREAS {
        report(compiler, "a dock-space has more than % docks", ui_retained.MAX_DOCK_AREAS)
    }
    for &property in node.properties {
        if !strings.equal(property.name, "size") {
            compiler.where = property.position
            report(compiler, "dock has no attribute %", property.name)
        }
    }
    compiler.where = node.position
    side := kdl.Value.{}
    for &argument in node.arguments {
        side = substitute(compiler, argument)
    }
    size := kdl.Value.{}
    match kdl.property(node, "size") {
        case Some(value) => size = substitute(compiler, value)
        case None => {}
    }
    known := node.arguments.count == 1
    match text_of_value(&side) {
        case "left" => decl.area.side = .Left
        case "right" => decl.area.side = .Right
        case "up" => decl.area.side = .Up
        case "down" => decl.area.side = .Down
        case _ => known = false
    }
    axis :: parse_size(text_of_value(&size)) or_else layout.Axis.{}
    decl.area.share = axis.value / 100
    if !known || axis.kind != .Percent || axis.offset != 0 || !(axis.value > 0 && axis.value < 100) {
        report(compiler, "dock should have a side, and a part of what's there, like: dock left size=\"25%%\"")
    }
}

/** Read `for name index in="list" key="expression"`. */
compile_for :: fn(compiler : ptr[mut Compiler], node : ptr[kdl.Node], decl : ptr[mut Decl]) {
    for &property in node.properties {
        if !strings.equal(property.name, "in") && !strings.equal(property.name, "key") {
            compiler.where = property.position
            report(compiler, "for has no attribute %", property.name)
        }
    }
    compiler.where = node.position
    in_value :: kdl.property(node, "in")
    if node.arguments.count == 0 || node.arguments.count > 2 || in_value is_none {
        report(compiler, "for should be like: for item in=\"items\", or for item index in=\"items\"")
        return void
    }
    names : string[2]
    for &argument, i in node.arguments {
        name :: substitute(compiler, argument).text
        if argument.kind != .String || !is_name(name) {
            compiler.where = argument.position
            report(compiler, "for should name each element with letters, digits and _")
            return void
        }
        if i < names.count {
            names[i] = keep(compiler.code, name)
        }
    }
    element := Type.{}
    match in_value {
        case Some(value) => {
            compiler.where = value.position
            compiler.attribute = "in"
            decl.list = expression_of(compiler, value)
            if decl.list != NO_EXPR {
                type :: type_of_expr(compiler.code, decl.list)
                match element_type(type) {
                    case Some(found) => element = found
                    case None => {
                        if type.kind == .List {
                            report(compiler, "elements of this list's type can't be read")
                        }
                        else {
                            report(compiler, "it should be a list, not %", kind_text(type.kind))
                        }
                    }
                }
            }
        }
        case None => {}
    }
    if compiler.locals.count + 2 > MAX_SLOTS {
        report(compiler, "there are more than % for's in one another", MAX_SLOTS / 2)
        return void
    }
    decl.slot = compiler.locals.count
    runtime.array_add(&compiler.locals, Local.{name = names[0], type = element, slot = decl.slot})
    // Kept without a name too, so a slot's always its place in the list
    runtime.array_add(&compiler.locals, Local.{name = names[1], type = .{kind = .Int}, slot = decl.slot + 1})
    match kdl.property(node, "key") {
        case Some(value) => {
            compiler.where = value.position
            compiler.attribute = "key"
            decl.key = expression_of(compiler, value)
            kind :: type_of_expr(compiler.code, decl.key).kind
            if kind == .List || kind == .Struct {
                report(compiler, "it should be text or a number, not %", kind_text(kind))
            }
        }
        case None => {}
    }
}

/** Whether text is a name expressions can use. */
is_name :: fn(text : string) -> bool {
    for byte, i in string_bytes(text) {
        if !starts_name(byte) && (i == 0 || !is_digit(byte)) {
            return false
        }
    }
    return text.count > 0
}

/** Compile a value that's an expression, or a constant. */
expression_of :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> u32 {
    given :: substitute(compiler, value)
    return compile_expression(compiler, text_of_value(&given))
}

/** Report ids two siblings have, which only elements outside a "for" can be known to; and in what's in them. */
check_ids :: fn(compiler : ptr[mut Compiler], first : u32) {
    code :: compiler.code
    compiler.attribute = ""
    // The line each id's on
    lines : maps.HashMap[string, usize, maps.hash_string]
    defer maps.map_free(&lines)
    each := first
    loop {
        if each == NO_DECL {
            break
        }
        decl :: decl_at(code, each)
        if !decl.id_text.dynamic && decl.id.count > 0 {
            match maps.map_get(&lines, decl.id) {
                case Some(line) => {
                    compiler.where = kdl.Position.{line = decl.line, column = 1}
                    compiler.file = decl.file
                    report(compiler, "the id % is already that of line %'s", decl.id, line)
                }
                case None => maps.map_put(&lines, decl.id, decl.line)
            }
        }
        check_ids(compiler, decl.first)
        each = decl.next
    }
}
