package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import math from "std:math"
import strings from "std:strings"
import layout from "std:ui/layout"
import ui_retained from "vendor:ui_retained"

/*
 * Attributes: each of an element's properties, read into its Decl.
 */

/** Which elements have an attribute: bits, one for each Element. */
bit :: fn(element : Element) -> u32 {
    return cast[u32](1) << cast[u32](cast[u8](element))
}

/** An attribute's name, and which elements have it. */
Attribute :: struct {
    name : string,
    elements : u32,
}

/** Every element but For and Dock. */
EVERY : u32 : 0xd7ff
/** Those that hold others. */
BOXES : u32 : 0x401f
/** Those in the layout of others. */
PLACED : u32 : 0x97fe
/** Surface and Window. */
SURFACES : u32 : 0x4001
/** Those with text. */
TEXTS : u32 : 0x1e0
/** Those with padding: BOXES, TEXTS and Image. */
PADDED : u32 : 0xc1ff
/** Those that can be dragged: Row, Column, Overlay, Label, Button, Checkbox and Image. */
DRAGGED : u32 : 0x80ee

ATTRIBUTES :: Attribute.[
    Attribute.{name = "id", elements = EVERY},
    Attribute.{name = "class", elements = EVERY},
    Attribute.{name = "width", elements = EVERY},
    Attribute.{name = "height", elements = EVERY},
    Attribute.{name = "min-width", elements = EVERY},
    Attribute.{name = "max-width", elements = EVERY},
    Attribute.{name = "min-height", elements = EVERY},
    Attribute.{name = "max-height", elements = EVERY},
    Attribute.{name = "anchor-x", elements = PLACED},
    Attribute.{name = "anchor-y", elements = PLACED},
    Attribute.{name = "shift-x", elements = EVERY},
    Attribute.{name = "shift-y", elements = EVERY},
    Attribute.{name = "visible", elements = EVERY},
    Attribute.{name = "enabled", elements = EVERY},
    Attribute.{name = "tooltip", elements = 0x87fe},
    Attribute.{name = "drag", elements = DRAGGED},
    Attribute.{name = "drag-value", elements = DRAGGED},
    Attribute.{name = "drop", elements = EVERY},
    Attribute.{name = "on-drop", elements = EVERY},
    Attribute.{name = "keys", elements = 0x40},
    Attribute.{name = "icon", elements = 0x40},
    Attribute.{name = "fit", elements = 0x8000},
    Attribute.{name = "script", elements = EVERY},
    Attribute.{name = "padding", elements = PADDED},
    Attribute.{name = "padding-x", elements = PADDED},
    Attribute.{name = "padding-y", elements = PADDED},
    Attribute.{name = "gap", elements = BOXES},
    Attribute.{name = "align-x", elements = BOXES},
    Attribute.{name = "align-y", elements = BOXES},
    Attribute.{name = "text", elements = TEXTS},
    Attribute.{name = "title", elements = 0x4000},
    Attribute.{name = "checked", elements = 0x80},
    Attribute.{name = "capacity", elements = 0x100},
    Attribute.{name = "on-click", elements = 0x40},
    Attribute.{name = "on-change", elements = 0x180},
    Attribute.{name = "on-submit", elements = 0x100},
    Attribute.{name = "on-close", elements = SURFACES},
    Attribute.{name = "x", elements = SURFACES},
    Attribute.{name = "y", elements = SURFACES},
    Attribute.{name = "layer", elements = SURFACES},
    Attribute.{name = "modal", elements = 1},
    Attribute.{name = "closes", elements = SURFACES},
    Attribute.{name = "closes-on-click", elements = 1},
    Attribute.{name = "focus", elements = SURFACES},
    Attribute.{name = "attach", elements = 1},
    Attribute.{name = "at-x", elements = 1},
    Attribute.{name = "at-y", elements = 1},
    Attribute.{name = "from-x", elements = 1},
    Attribute.{name = "from-y", elements = 1}
]

/** Read an element's arguments and properties. */
compile_attributes :: fn(compiler : ptr[mut Compiler], node : ptr[kdl.Node], decl : ptr[mut Decl]) {
    has_text :: (bit(decl.element) & TEXTS) != 0 || decl.element == .Image
    for &argument, i in node.arguments {
        compiler.where = argument.position
        given :: substitute(compiler, argument)
        if given.kind == .Null {
            // As if it weren't there: a template's parameter that wasn't given
            continue
        }
        if i > 0 {
            report(compiler, "a % takes only one value without a name", node.name)
            break
        }
        if is_surface(decl.element) {
            decl.id = id_of_value(compiler, &given)
        }
        else if decl.element == .View {
            set_view(compiler, decl, text_of_value(&given))
        }
        else if has_text {
            if decl.element == .Image {
                // A name, not to be looked up as a text
                note_source(compiler, "image", &given)
                decl.text = compile_text(compiler, text_of_value(&given))
            }
            else {
                note_source(compiler, "text", &given)
                decl.text = text_of_attribute(compiler, &given)
            }
        }
        else {
            report(compiler, "a % takes no value without a name", node.name)
        }
    }
    if is_surface(decl.element) && !decl.nested && node.arguments.count == 0 && kdl.property(node, "id") is_none {
        report(compiler, "a % needs an id, like: % \"menu\"", name_of(decl.element), name_of(decl.element))
    }
    if decl.element == .View && node.arguments.count == 0 {
        report(compiler, "a view needs the name of one the program registered")
    }
    if decl.element == .Image && node.arguments.count == 0 {
        report(compiler, "an image needs the name of one, like: image \"dice\"")
    }
    for &property in node.properties {
        compiler.where = property.value.position
        compiler.attribute = property.name
        elements : u32 = 0
        for each in ATTRIBUTES {
            if strings.equal(each.name, property.name) {
                elements = each.elements
            }
        }
        if (elements & bit(decl.element)) == 0 {
            compiler.where = property.position
            compiler.attribute = ""
            report(compiler, "% has no attribute %", node.name, property.name)
            continue
        }
        value :: substitute(compiler, &property.value)
        if value.kind == .Null {
            continue
        }
        note_source(compiler, property.name, &value)
        compile_attribute(compiler, decl, property.name, &value)
    }
    compiler.where = node.position
    compiler.attribute = ""
    if decl.calls[4].action.count > 0 && !decl.drop.given {
        report(compiler, "on-drop needs drop, the kinds of what can be dropped on it")
    }
    if decl.drag_value.given && !decl.drag.given {
        report(compiler, "drag-value needs drag, what it is")
    }
    apply_limits(compiler, decl, node)
}

/** Keep what an attribute of the Decl being read was given, for the inspector, if it's text: that may have values. */
note_source :: fn(compiler : ptr[mut Compiler], name : string, value : ptr[kdl.Value]) {
    if value.kind == .String {
        code :: compiler.code
        source :: Source.{
            decl = cast[u32](code.decls.count),
            attribute = keep(code, name),
            text = keep(code, text_of_value(value)),
        }
        runtime.array_add(&code.sources, source)
    }
}

/** Read one attribute, which the element has. */
compile_attribute :: fn(compiler : ptr[mut Compiler], decl : ptr[mut Decl], name : string, value : ptr[kdl.Value]) {
    spec :: &decl.spec
    float :: &decl.placement.float
    match name {
        case "id" => {
            if value.kind == .String && strings.find(value.text, "{") is_some {
                decl.id_text = compile_text(compiler, value.text)
                if is_surface(decl.element) {
                    report(compiler, "a %'s id can't have values in it", name_of(decl.element))
                }
            }
            else {
                decl.id = id_of_value(compiler, value)
            }
        }
        case "class" => decl.class = compile_text(compiler, text_of_value(value))
        case "width" => size_of_value(compiler, value, &spec.width, &decl.width)
        case "height" => size_of_value(compiler, value, &spec.height, &decl.height)
        case "anchor-x" => spec.anchor_x = align_of_value(compiler, value)
        case "anchor-y" => spec.anchor_y = align_of_value(compiler, value)
        case "shift-x" => {
            spec.shift_x = number_of_value(compiler, value, true)
            float.shift_x = spec.shift_x
        }
        case "shift-y" => {
            spec.shift_y = number_of_value(compiler, value, true)
            float.shift_y = spec.shift_y
        }
        case "visible" => decl.visible = condition_of_value(compiler, value)
        case "enabled" => decl.enabled = condition_of_value(compiler, value)
        case "checked" => decl.checked = condition_of_value(compiler, value)
        case "tooltip" => decl.tooltip = text_of_attribute(compiler, value)
        case "drag" => decl.drag = compile_text(compiler, text_of_value(value))
        case "drag-value" => decl.drag_value = compile_text(compiler, text_of_value(value))
        case "drop" => decl.drop = compile_text(compiler, text_of_value(value))
        case "icon" => decl.icon = compile_text(compiler, text_of_value(value))
        case "fit" => match text_of_value(value) {
            case "contain" => spec.fit = .Contain
            case "cover" => spec.fit = .Cover
            case "stretch" => spec.fit = .Stretch
            case _ => report(compiler, "it should be contain, cover or stretch, not %", text_of_value(value))
        }
        case "keys" => decl.keys = bool_of_value(compiler, value)
        case "title" => decl.text = text_of_attribute(compiler, value)
        case "text" => {
            if decl.text.given {
                report(compiler, "it's given twice")
            }
            decl.text = text_of_attribute(compiler, value)
        }
        case "padding" => {
            // The narrower names win, whichever's written first
            pixels :: number_of_value(compiler, value, false)
            if spec.padding_x is_none {
                spec.padding_x = pixels
            }
            if spec.padding_y is_none {
                spec.padding_y = pixels
            }
        }
        case "padding-x" => spec.padding_x = number_of_value(compiler, value, false)
        case "padding-y" => spec.padding_y = number_of_value(compiler, value, false)
        case "gap" => spec.gap = number_of_value(compiler, value, false)
        case "align-x" => spec.align_x = align_of_value(compiler, value)
        case "align-y" => spec.align_y = align_of_value(compiler, value)
        case "capacity" => {
            capacity :: kdl.as_u64(value) or_else 0
            if capacity == 0 || capacity > 0x100_0000 {
                report(compiler, "it should be a whole number of bytes from 1 to 16777216")
            }
            else {
                spec.capacity = cast[usize](capacity)
            }
        }
        case "on-click" => decl.calls[0] = call_of_value(compiler, value)
        case "on-change" => decl.calls[1] = call_of_value(compiler, value)
        case "on-submit" => decl.calls[2] = call_of_value(compiler, value)
        case "on-close" => decl.calls[3] = call_of_value(compiler, value)
        case "on-drop" => decl.calls[4] = call_of_value(compiler, value)
        case "x" => decl.placement.x = align_of_value(compiler, value)
        case "y" => decl.placement.y = align_of_value(compiler, value)
        case "layer" => match text_of_value(value) {
            case "background" => decl.placement.layer = .Background
            case "normal" => decl.placement.layer = .Normal
            case "front" => decl.placement.layer = .Front
            case _ => report(compiler, "it should be background, normal or front, not %", text_of_value(value))
        }
        case "modal" => decl.placement.modal = bool_of_value(compiler, value)
        case "closes" => decl.placement.closes = bool_of_value(compiler, value)
        case "closes-on-click" => decl.placement.closes_clicked = bool_of_value(compiler, value)
        case "focus" => decl.placement.focus = bool_of_value(compiler, value)
        case "script" => {
            decl.script = keep(compiler.code, text_of_value(value))
            if compiler.markup.start_script is_none {
                report(compiler, "the program runs no scripts")
            }
        }
        case "attach" => {
            decl.attach = keep(compiler.code, text_of_value(value))
            if decl.nested {
                report(compiler, "a surface in an element is attached to that")
            }
        }
        case "at-x" => float.at_x = align_of_value(compiler, value)
        case "at-y" => float.at_y = align_of_value(compiler, value)
        case "from-x" => float.from_x = align_of_value(compiler, value)
        case "from-y" => float.from_y = align_of_value(compiler, value)
        // Used once the sizes are read, whichever's written first: apply_limits
        case "min-width", "max-width", "min-height", "max-height" => _ = number_of_value(compiler, value, false)
        case _ => report(compiler, "it isn't read")
    }
}

/** Put the least and most sizes in, which a width or height written after them would lose. */
apply_limits :: fn(compiler : ptr[mut Compiler], decl : ptr[mut Decl], node : ptr[kdl.Node]) {
    for &property in node.properties {
        value :: substitute(compiler, &property.value)
        if value.kind != .Number || !(value.number >= 0) {
            continue
        }
        pixels :: cast[f32](value.number)
        match property.name {
            case "min-width" => decl.spec.width.min = pixels
            case "max-width" => decl.spec.width.max = pixels
            case "min-height" => decl.spec.height.min = pixels
            case "max-height" => decl.spec.height.max = pixels
            case _ => {}
        }
    }
}

// ---- Values

/** A number of pixels. */
number_of_value :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value], negative : bool) -> f32 {
    if value.kind != .Number || !math.is_finite(value.number) || (!negative && value.number < 0) {
        report(compiler, if negative { "it should be a number" } else { "it should be a number, not below 0" })
        return 0
    }
    return cast[f32](value.number)
}

/** #true or #false. */
bool_of_value :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> bool {
    if value.kind != .Bool {
        report(compiler, "it should be #true or #false")
    }
    return value.kind == .Bool && value.boolean
}

/** start, center or end. */
align_of_value :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> layout.Align {
    match text_of_value(value) {
        case "start" => return .Start
        case "center" => return .Center
        case "end" => return .End
        case _ => {
            report(compiler, "it should be start, center or end, not %", text_of_value(value))
            return .Start
        }
    }
}

/** An id, for good. */
id_of_value :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> string {
    text :: text_of_value(value)
    if !ui_retained.is_id(text) {
        report(compiler, "an id has only letters, digits, _, - and ., not \"%\"", text)
        return ""
    }
    return keep(compiler.code, text)
}

/** Text with values in it; "@KEY" is the program's text for KEY, in its language, and "@@" starts with an "@". */
text_of_attribute :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> Text {
    text := text_of_value(value)
    match strings.cut_prefix(text, "@") {
        case Some(key) => {
            text = key
            if !strings.starts_with(key, "@") {
                match translated(compiler.markup, key) {
                    case Some(found) => text = found
                    case None => report(compiler, "there's no text for @%", key)
                }
            }
        }
        case None => {}
    }
    return compile_text(compiler, text)
}

/** #true, #false, or an expression that's true or false. */
condition_of_value :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> Condition {
    if value.kind == .Bool {
        return Condition.{given = true, constant = value.boolean}
    }
    if value.kind != .String {
        report(compiler, "it should be #true, #false or an expression in quotes")
        return Condition.{given = true}
    }
    expr :: compile_expression(compiler, value.text)
    kind :: type_of_expr(compiler.code, expr).kind
    if kind != .Bool && kind != .Null {
        report(compiler, "it should be true or false, not %", kind_text(kind))
    }
    return Condition.{given = true, expr = expr}
}

/** A size: into axis, or if it has values in it, into text. */
size_of_value :: fn(
    compiler : ptr[mut Compiler],
    value : ptr[kdl.Value],
    axis : ptr[mut layout.Axis],
    text : ptr[mut Text]
) {
    written :: text_of_value(value)
    if value.kind == .String && strings.find(written, "{") is_some {
        text^ = compile_text(compiler, written)
        return void
    }
    match parse_size(written) {
        case Some(size) => axis^ = size
        case None => report(compiler, "it should be a number, fit, grow, grow(2), 50%% or 100%%-20, not %", written)
    }
}

/**
 * Read a size: "120" pixels, "fit", "grow", "grow(2)" with a weight, "50%" of the parent's, or "100%-20" and "50%+4"
 * with pixels off or on. Null if it isn't one.
 */
parse_size :: fn(text : string) -> layout.Axis? {
    match text {
        case "fit" => return layout.fit()
        case "grow" => return layout.grow()
        case _ => {}
    }
    match strings.cut_prefix(text, "grow(") {
        case Some(rest) => {
            end :: strings.find(rest, ")") or_return null
            weight :: math.parse[f32](strings.slice(rest, 0, end)) or_return null
            return if end + 1 == rest.count && weight > 0 && math.is_finite(weight) {
                layout.grow(weight)
            }
            else {
                null
            }
        }
        case None => {}
    }
    match strings.find(text, "%") {
        case Some(end) => {
            part :: math.parse[f32](strings.slice(text, 0, end)) or_return null
            offset : f32 = 0
            rest :: strings.slice(text, end + 1, text.count)
            if rest.count > 0 {
                if !strings.starts_with(rest, "+") && !strings.starts_with(rest, "-") {
                    return null
                }
                offset = math.parse[f32](rest) or_return null
            }
            if !(part >= 0) || !math.is_finite(part) || !math.is_finite(offset) {
                return null
            }
            return layout.percent(part, offset)
        }
        case None => {}
    }
    pixels :: math.parse[f32](text) or_return null
    return if pixels >= 0 && math.is_finite(pixels) { layout.fixed(pixels) } else { null }
}

/** Find a view's function. */
set_view :: fn(compiler : ptr[mut Compiler], decl : ptr[mut Decl], name : string) {
    for &view in compiler.markup.views {
        if strings.equal(view.name, name) {
            decl.spec.immediate = view.run
            decl.spec.user = view.user
            return void
        }
    }
    report(compiler, "the program has no view called %", name)
}

/** An action and its parameters: "graph.save" or "graph.add(kind: 'mill', x: 2)". */
call_of_value :: fn(compiler : ptr[mut Compiler], value : ptr[kdl.Value]) -> ActionCall {
    return compile_call(compiler, text_of_value(value), true)
}

/** Compile an action and its parameters, which may use event if it's one's; its action is empty if it's wrong. */
compile_call :: fn(compiler : ptr[mut Compiler], text : string, in_event : bool) -> ActionCall {
    code :: compiler.code
    open :: strings.find(text, "(") or_else text.count
    name :: strings.trim(strings.slice(text, 0, open))
    call := ActionCall.{first = cast[u32](code.params.count)}
    actions :: compiler.markup.ui.actions or_return call
    index :: cast[usize](ui_retained.find_action(actions, name))
    if index >= actions.list.count {
        report(compiler, "there's no action called %", name)
        return call
    }
    info :: base_of(type_info_of(actions.list[index].params))
    call.action = keep(code, name)
    if open >= text.count {
        return call
    }
    parser := Parser.{compiler = compiler, bytes = string_bytes(text), at = open + 1, start = code.exprs.count}
    compiler.in_event = in_event
    defer compiler.in_event = false
    if !take(&parser, ")") {
        loop {
            compile_param(&parser, name, info, cast[usize](call.first))
            if parser.failed || take(&parser, ")") {
                break
            }
            if !take(&parser, ",") {
                _ = fault(&parser, "there should be a , or ) after a parameter")
            }
        }
    }
    skip_spaces(&parser)
    if !parser.failed && parser.at < parser.bytes.count {
        _ = fault(&parser, "there's more after the action's )")
    }
    call.count = cast[u32](code.params.count) - call.first
    return call
}

/** Read one of an action's parameters, "name: value". */
compile_param :: fn(parser : ptr[mut Parser], action : string, info #escaping : ptr[compiler.TypeInfo], first : usize) {
    code :: parser.compiler.code
    name :: take_name(parser)
    if parser.failed || name.count == 0 || !take(parser, ":") {
        _ = fault(parser, "a parameter should be like name: value")
        return void
    }
    for &param, i in code.params {
        if i >= first && strings.equal(param.name, name) {
            _ = fault(parser, "% is given twice", name)
        }
    }
    parser.start = code.exprs.count
    expr :: parse_expression(parser)
    if parser.failed {
        return void
    }
    found :: find_field(info, name)
    if found is_none {
        _ = fault(parser, "% has no parameter %", action, name)
    }
    field :: found or_return void
    type :: type_at(parser, expr)
    if !takes_kind(field.info, type.kind) {
        _ = fault(parser, "%'s % can't be %", action, name, kind_text(type.kind))
        return void
    }
    if type.kind == .Text {
        check_member(parser, type_of_info(field.info) or_else Type.{}, expr)
    }
    if !parser.failed {
        kept :: keep(code, name)
        runtime.array_add(&code.params, Param.{info = field.info, offset = field.offset, expr = expr, name = kept})
    }
}
