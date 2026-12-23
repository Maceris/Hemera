package ui_retained_markup

import runtime from "base:runtime"
import strings from "std:strings"
import ui_retained from "vendor:ui_retained"

/*
 * Where a node's from, and what it's bound to: for tools, like the inspector.
 */

/** Where a node's element is written. */
Origin :: struct {
    /** The file, as in Issue.file; the markup's name for the text loaded. Good until the next load. */
    file : string,
    /** From 1. */
    line : usize,
}

/** An attribute of a node's element, and what it is now. */
Binding :: struct {
    /** Its name; "text" for a value without a name. Good until the next load, as source is. */
    attribute : string,
    /** What the markup gives it, like "Gold: {gold}". */
    source : string,
    /** What that's worked out to now, for free_bindings; empty for what isn't worked out, like an action or an id. */
    value : string,
}

/** Where a node's element is written; null for a node that isn't the markup's. */
origin_of :: fn(markup : ptr[mut Markup], node : ui_retained.Handle) -> Origin? {
    index :: owner_of(&markup.instances, &markup.by_node, node)
    if index == NO_INSTANCE {
        return null
    }
    decl :: decl_at(&markup.code, instance_at(markup, index).decl)
    return Origin.{file = if decl.file.count > 0 { decl.file } else { markup.name }, line = decl.line}
}

/** Add a node's element's attributes that were given text to into, for free_bindings; none for another's node. */
add_bindings :: fn(markup : ptr[mut Markup], node : ui_retained.Handle, into : ptr[mut Binding[..]]) {
    index :: owner_of(&markup.instances, &markup.by_node, node)
    if index == NO_INSTANCE {
        return void
    }
    at :: instance_at(markup, index).decl
    decl :: decl_at(&markup.code, at)
    there :: enter_scope(markup, instance_at(markup, index).parent)
    for &source in markup.code.sources {
        if source.decl != at {
            continue
        }
        made := Binding.{attribute = source.attribute, source = source.text}
        if there {
            made.value = value_now(markup, decl, source.attribute)
        }
        runtime.array_add(into, made)
    }
}

/** An attribute's value now, copied; empty for one that isn't worked out. */
value_now :: fn(markup : ptr[mut Markup], decl : ptr[Decl], attribute : string) -> string {
    condition :: match attribute {
        case "visible" => decl.visible
        case "enabled" => decl.enabled
        case "checked" => decl.checked
        case _ => Condition.{}
    }
    if condition.given {
        return ui_retained.copy_text(if holds(markup, condition, false) { "true" } else { "false" })
    }
    text :: match attribute {
        case "text", "title", "image" => decl.text
        case "icon" => decl.icon
        case "class" => decl.class
        case "tooltip" => decl.tooltip
        case "drag" => decl.drag
        case "drag-value" => decl.drag_value
        case "drop" => decl.drop
        case "width" => decl.width
        case "height" => decl.height
        case "id" => decl.id_text
        case _ => Text.{}
    }
    if !text.dynamic {
        return ""
    }
    render(&markup.code, text, &markup.frame, &markup.text)
    return ui_retained.copy_text(string_of_bytes(markup.text))
}

/** Free add_bindings' values and the list. */
free_bindings :: fn(bindings : ptr[mut Binding[..]]) {
    for &each in bindings^ {
        ui_retained.free_text(each.value)
    }
    runtime.array_free(bindings)
}
