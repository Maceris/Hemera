package ui_retained_markup

import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import strings from "std:strings"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"

/*
 * Theme files: ui_retained's Theme, tokens and rules in the order they're applied.
 *
 *     base default
 *     token accent "#3e70ce"
 *     token overlay "#000000aa"
 *     style button class=primary background=accent text="#ffffff" corner=4
 *     style button class=primary states="hovered held" background=accent.hovered
 *     style box class=menu time=0.15
 *     style box class=menu states="appearing leaving" opacity=0 move-y=-6
 */

/** A font themes can name. */
NamedFont :: struct {
    /** Its name. */
    name : string,
    /** The font, of the context's atlas. */
    font : ptr[mut imgui.ImFont],
}

/**
 * Register a font, for style's font="name", before loading a theme that has it.
 *
 * @param markup The markup.
 * @param name Its name, which must last as long as the markup.
 * @param font The font; it must outlive the UI's use of the theme.
 */
register_font :: fn(markup : ptr[mut Markup], name #escaping : string, font #escaping : ptr[mut imgui.ImFont]) {
    runtime.array_add(&markup.fonts, NamedFont.{name = name, font = font})
}

/**
 * Load a theme for the whole UI, in place of the one it has, which is freed. With anything wrong in it, nothing
 * changes, and Markup.issues says what. It's to be one markup alone that loads a UI's themes.
 *
 * What's in it is over ui_retained.default_theme, or, with "base none", over nothing. "token name colour" is a colour
 * by its name; "style kind" a rule, for the nodes of a kind if it's named, a class= and states= if they're given, those
 * separated by spaces: checked, focused, hovered, held, disabled, appearing, leaving,
 * dragged, accepting, targeted. A colour is a token's name, or
 * "#rrggbb" or "#rrggbbaa"; image= is the name of one of the UI's images; lengths are pixels.
 *
 * @param markup The markup.
 * @param text The text, KDL 2.0; not needed after.
 * @return Whether it was loaded.
 */
load_theme :: fn(markup : ptr[mut Markup], text : string) -> bool {
    free_issues(markup)
    // Its texts are the code's until the theme's in use
    compiler :: new(Compiler)
    defer free(compiler)
    compiler.markup = markup.self or_return false
    compiler.code = &compiler.markup.next
    theme := ui_retained.default_theme()
    match kdl.parse(text) {
        case Ok(document) => {
            read := document
            for &node in read.nodes {
                compiler.where = node.position
                compiler.attribute = ""
                match node.name {
                    case "base" => {
                        match name_argument(node, 0) {
                            case "none" => {
                                ui_retained.free_theme(&theme)
                                theme = ui_retained.Theme.{}
                            }
                            case "default" => {}
                            case _ => report(compiler, "base should be default or none")
                        }
                        if theme_has_more(&read, node) {
                            report(compiler, "base should be first")
                        }
                    }
                    case "token" => read_token(compiler, &theme, node)
                    case "style" => read_style(compiler, &theme, node)
                    case _ => report(compiler, "a theme has base, token and style, not %", node.name)
                }
            }
            check_tokens(compiler, &theme, &read)
            kdl.free_document(&read)
        }
        case Error(error) => add_issue(markup, error.position, kdl.describe(error.kind))
    }
    if markup.issues.count > 0 {
        ui_retained.free_theme(&theme)
        free_code(&markup.next)
        return false
    }
    ui_retained.free_theme(&markup.ui.theme)
    markup.ui.theme = theme
    ui_retained.invalidate(markup.ui)
    free_texts(&markup.theme_texts)
    markup.theme_texts = markup.next.texts
    no_texts : string[..]
    markup.next.texts = no_texts
    free_code(&markup.next)
    return true
}

/** Whether a node isn't a document's first. */
theme_has_more :: fn(document : ptr[kdl.Document], node : ptr[kdl.Node]) -> bool {
    return document.nodes.count > 0 && document.nodes[0].position.offset != node.position.offset
}

/** One of a node's arguments, as text; empty if there's none. */
name_argument :: fn(node : ptr[kdl.Node], index : usize) -> string {
    value :: kdl.argument(node, index) or_return ""
    return text_of_value(value)
}

/** Read `token name colour`. */
read_token :: fn(compiler : ptr[mut Compiler], theme : ptr[mut ui_retained.Theme], node : ptr[kdl.Node]) {
    name :: name_argument(node, 0)
    if name.count == 0 || node.arguments.count != 2 || node.properties.count > 0 {
        report(compiler, "a token should be like: token accent \"#3e70ce\"")
        return void
    }
    match parse_colour(name_argument(node, 1)) {
        case Some(colour) => {
            ui_retained.set_token(theme, keep(compiler.code, name), ui_retained.Paint.{colour = colour})
        }
        case None => report(compiler, "a token's colour should be like \"#3e70ce\" or \"#3e70ceff\"")
    }
}

/** Read "#rrggbb" or "#rrggbbaa", as imgui.im_col32 makes colours; null if it's neither. */
parse_colour :: fn(text : string) -> u32? {
    digits :: strings.cut_prefix(text, "#") or_return null
    for byte in string_bytes(digits) {
        // parse_unsigned takes more than digits
        if !is_letter(byte) && !is_digit(byte) {
            return null
        }
    }
    value :: strings.parse_unsigned(digits, 16) or_return null
    if digits.count == 6 {
        return colour_of(value, 255)
    }
    return if digits.count == 8 { colour_of(value >> 8, cast[u32](value & 255)) } else { null }
}

/** A colour of 0xrrggbb and an alpha. */
colour_of :: fn(rgb : u64, alpha : u32) -> u32 {
    r :: cast[u32]((rgb >> 16) & 255)
    g :: cast[u32]((rgb >> 8) & 255)
    b :: cast[u32](rgb & 255)
    return imgui.im_col32(r, g, b, alpha)
}

/** Read `style kind class=.. states=.. background=..`. */
read_style :: fn(compiler : ptr[mut Compiler], theme : ptr[mut ui_retained.Theme], node : ptr[kdl.Node]) {
    rule := ui_retained.Rule.{}
    if node.arguments.count > 1 {
        report(compiler, "a style is for one kind, or for all without one")
    }
    if node.arguments.count > 0 {
        rule.kind = kind_named(name_argument(node, 0))
        if rule.kind is_none {
            report(compiler, "there's no kind of node called %", name_argument(node, 0))
        }
    }
    style :: &rule.style
    layout_attribute := ""
    for &property in node.properties {
        value :: &property.value
        text :: text_of_value(value)
        compiler.where = value.position
        compiler.attribute = property.name
        match property.name {
            case "class" => rule.class = keep(compiler.code, text)
            case "states" => rule.states = states_of(compiler, text)
            case "background" => style.background = paint_of(compiler, text)
            case "border" => style.border = paint_of(compiler, text)
            case "text" => style.text = paint_of(compiler, text)
            case "tint" => style.tint = paint_of(compiler, text)
            case "image" => style.image = keep(compiler.code, text)
            case "opacity" => style.opacity = number_of_value(compiler, value, false)
            case "zoom" => style.zoom = number_of_value(compiler, value, false)
            case "turn" => style.turn = number_of_value(compiler, value, true)
            case "move-x" => style.move_x = number_of_value(compiler, value, true)
            case "move-y" => style.move_y = number_of_value(compiler, value, true)
            case "time" => style.time = number_of_value(compiler, value, false)
            case "ease" => style.ease = ease_of(compiler, text)
            case "corner" => style.corner = number_of_value(compiler, value, false)
            case "border-width" => style.border_width = number_of_value(compiler, value, false)
            case "padding" => {
                pixels :: number_of_value(compiler, value, false)
                style.padding_x = style.padding_x or_else pixels
                style.padding_y = style.padding_y or_else pixels
            }
            case "padding-x" => style.padding_x = number_of_value(compiler, value, false)
            case "padding-y" => style.padding_y = number_of_value(compiler, value, false)
            case "gap" => style.gap = number_of_value(compiler, value, false)
            case "text-size" => style.text_size = number_of_value(compiler, value, false)
            case "font" => {
                for &each in compiler.markup.fonts {
                    if strings.equal(each.name, text) {
                        style.font = each.font
                    }
                }
                if style.font is_none {
                    report(compiler, "the program has no font called %", text)
                }
            }
            case _ => {
                compiler.where = property.position
                compiler.attribute = ""
                report(compiler, "style has no attribute %", property.name)
            }
        }
        match property.name {
            case "padding", "padding-x", "padding-y", "gap", "text-size", "font" => layout_attribute = property.name
            case _ => {}
        }
    }
    compiler.attribute = ""
    compiler.where = node.position
    if rule.states != ui_retained.States_None && layout_attribute.count > 0 {
        report(compiler, "a style for states can't set %, which would move things", layout_attribute)
    }
    ui_retained.add_rule(theme, rule)
}

/** A colour, or a token's name. */
paint_of :: fn(compiler : ptr[mut Compiler], text : string) -> ui_retained.Paint {
    if strings.starts_with(text, "#") {
        match parse_colour(text) {
            case Some(colour) => return ui_retained.Paint.{colour = colour}
            case None => report(compiler, "a colour should be like \"#3e70ce\" or \"#3e70ceff\", not \"%\"", text)
        }
        return ui_retained.Paint.{}
    }
    if text.count == 0 {
        report(compiler, "it should be a colour or a token's name")
    }
    return ui_retained.Paint.{token = keep(compiler.code, text)}
}

/** How a look changes, by its name. */
ease_of :: fn(compiler : ptr[mut Compiler], text : string) -> ui_retained.Ease {
    match text {
        case "out" => return .Out
        case "linear" => return .Linear
        case "in" => return .In
        case "in-out" => return .InOut
        case "back" => return .Back
        case "bounce" => return .Bounce
        case _ => {}
    }
    report(compiler, "it should be out, in, in-out, linear, back or bounce, not %", text)
    return .Out
}

/** Read states separated by spaces. */
states_of :: fn(compiler : ptr[mut Compiler], text : string) -> ui_retained.States {
    states := ui_retained.States_None
    start : usize = 0
    bytes :: string_bytes(text)
    for i in cast[usize](0)..=bytes.count {
        if i < bytes.count && bytes[i] != ' ' {
            continue
        }
        name :: strings.slice(text, start, i)
        start = i + 1
        match name {
            case "" => {}
            case "checked" => states |= ui_retained.States_Checked
            case "focused" => states |= ui_retained.States_Focused
            case "hovered" => states |= ui_retained.States_Hovered
            case "held" => states |= ui_retained.States_Held
            case "disabled" => states |= ui_retained.States_Disabled
            case "appearing" => states |= ui_retained.States_Appearing
            case "leaving" => states |= ui_retained.States_Leaving
            case "dragged" => states |= ui_retained.States_Dragged
            case "accepting" => states |= ui_retained.States_Accepting
            case "targeted" => states |= ui_retained.States_Targeted
            case _ => report(compiler, "there's no state called %", name)
        }
    }
    if states == ui_retained.States_None {
        report(compiler, "it should have at least one state")
    }
    return states
}

/** A kind of node by its name in selectors. */
kind_named :: fn(name : string) -> ui_retained.NodeKind? {
    for kind in ui_retained.NodeKind.[
        .Box,
        .Scroll,
        .Label,
        .Button,
        .Checkbox,
        .TextInput,
        .Immediate,
        .DockSpace,
        .Image
    ] {
        if strings.equal(ui_retained.kind_name(kind), name) {
            return kind
        }
    }
    return null
}

/** Report tokens that styles name and the theme hasn't. */
check_tokens :: fn(compiler : ptr[mut Compiler], theme : ptr[ui_retained.Theme], document : ptr[kdl.Document]) {
    compiler.attribute = ""
    for &node in document.nodes {
        if !strings.equal(node.name, "style") {
            continue
        }
        for name in string.["background", "border", "text", "tint"] {
            value :: kdl.property(node, name) or_continue
            text :: text_of_value(value)
            known := text.count == 0 || strings.starts_with(text, "#")
            for &token in theme.tokens {
                known = known || strings.equal(token.name, text)
            }
            if !known {
                compiler.where = value.position
                report(compiler, "there's no token called %", text)
            }
        }
    }
}
