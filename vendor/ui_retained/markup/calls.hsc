package ui_retained_markup

import compiler from "base:compiler"
import runtime from "base:runtime"
import reflection from "std:reflection"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import ui_retained from "vendor:ui_retained"

/*
 * Actions as text, both ways: what one was run with, for a log or a recording, and running one that's been typed, as a
 * command palette does.
 */

/** How a call's written. */
CallSyntax :: enum #backed_by(u8) {
    /** As markup has it, and run_call takes: layer.show(name: 'Water', shown: true) */
    Markup,
    /** As a script has it: layer.show{name = "Water", shown = true}, an action with no dot in actions. */
    Lua,
}

/**
 * Add an action and its parameters to text. A parameter that's its default is left out.
 *
 * @param into The text.
 * @param action The action.
 * @param params A value of its parameters' type.
 * @param syntax How it's written.
 * @return Whether that's all of it: false if a parameter that isn't its default can't be written as text, like a list,
 *     and was left out.
 */
append_call :: fn(
    into : ptr[mut u8[..]],
    action : ptr[ui_retained.Action],
    params : rawptr,
    syntax : CallSyntax = .Markup
) -> bool {
    lua :: syntax == .Lua
    if lua && strings.find(action.name, ".") is_none {
        append_text(into, "actions.")
    }
    append_text(into, action.name)
    runtime.array_add(into, if lua { '{' } else { '(' })
    whole := true
    any_written := false
    append_fields(into, base_of(type_info_of(action.params)), params, action.defaults, lua, &whole, &any_written)
    runtime.array_add(into, if lua { '}' } else { ')' })
    return whole
}

/** Add a struct's fields that aren't their defaults, those of structs it's using with them. */
append_fields :: fn(
    into : ptr[mut u8[..]],
    info : ptr[compiler.TypeInfo],
    data : rawptr,
    defaults : rawptr,
    lua : bool,
    whole : ptr[mut bool],
    any_written : ptr[mut bool]
) {
    if info.variant != .STRUCT {
        return void
    }
    for &member in cast[ptr[compiler.TypeInfoStruct]](info).members {
        at :: data + member.offset
        default :: defaults + member.offset
        type :: base_of(member.member_type)
        if member.is_using && type.variant == .STRUCT {
            append_fields(into, type, at, default, lua, whole, any_written)
            continue
        }
        value :: read_value(type, at)
        if !takes_kind(type, value.kind) {
            whole^ = whole^ && same_bytes(at, default, type.size)
            continue
        }
        before :: read_value(type, default)
        if value.kind == before.kind && (value.kind == .Null || values_equal(value, before)) {
            continue
        }
        if any_written^ {
            append_text(into, ", ")
        }
        any_written^ = true
        append_text(into, member.name)
        append_text(into, if lua { " = " } else { ": " })
        append_literal(into, value, lua)
    }
}

/** Whether two places hold the same bytes. */
same_bytes :: fn(a : rawptr, b : rawptr, size : usize) -> bool {
    for i in cast[usize](0)..<size {
        if reflection.read_unsigned(a + i, 1) != reflection.read_unsigned(b + i, 1) {
            return false
        }
    }
    return true
}

/** Add a value as an expression, or a script, has it; a list or a struct is null. */
append_literal :: fn(into : ptr[mut u8[..]], value : Value, lua : bool) {
    match value.kind {
        case .Text => if lua {
            append_lua_text(into, value.text)
        }
        else {
            append_quoted(into, value.text)
        }
        case .Bool, .Int => append_value(into, value, -1)
        case .Float => {
            if value.float != value.float || value.float - value.float != 0 {
                // Neither has a literal for what isn't finite
                append_text(into, if lua { "0/0" } else { "null" })
            }
            else {
                append_value(into, value, -1)
            }
        }
        case _ => append_text(into, if lua { "nil" } else { "null" })
    }
}

/** Add text in the quotes an expression has it in. */
append_quoted :: fn(into : ptr[mut u8[..]], text : string) {
    runtime.array_add(into, '\'')
    for byte in string_bytes(text) {
        if byte == '\'' || byte == '\\' {
            runtime.array_add(into, '\\')
        }
        runtime.array_add(into, byte)
    }
    runtime.array_add(into, '\'')
}

/** Add text in the quotes Lua has it in. */
append_lua_text :: fn(into : ptr[mut u8[..]], text : string) {
    runtime.array_add(into, '"')
    for byte in string_bytes(text) {
        if byte == '"' || byte == '\\' {
            runtime.array_add(into, '\\')
            runtime.array_add(into, byte)
        }
        else if byte < ' ' || byte == 0x7f {
            // Always three digits, as a digit may come after
            storage : u8[8]
            escaped := text_buffer.make(storage[..])
            text_buffer.append_format(&escaped, "\\%{03}", cast[u32](byte))
            append_text(into, text_buffer.as_string(&escaped))
        }
        else {
            runtime.array_add(into, byte)
        }
    }
    runtime.array_add(into, '"')
}

/**
 * Add what an action takes, for people: "name: text, shown: true or false". Nothing for one with no parameters. One
 * that can't be written as text is left out.
 */
append_parameters :: fn(into : ptr[mut u8[..]], action : ptr[ui_retained.Action]) {
    written := false
    append_field_names(into, base_of(type_info_of(action.params)), &written)
}

/** Add a struct's fields and their types, those of structs it's using with them. */
append_field_names :: fn(into : ptr[mut u8[..]], info : ptr[compiler.TypeInfo], written : ptr[mut bool]) {
    if info.variant != .STRUCT {
        return void
    }
    for &member in cast[ptr[compiler.TypeInfoStruct]](info).members {
        type :: base_of(member.member_type)
        if member.is_using && type.variant == .STRUCT {
            append_field_names(into, type, written)
            continue
        }
        named :: match optional_of(type) {
            case Some(optional) => base_of(optional.payload)
            case None => type
        }
        what :: if takes_kind(named, .Bool) {
            "true or false"
        }
        else if takes_kind(named, .Int) {
            if named.variant == .INTEGER {
                "whole number"
            }
            else {
                "number"
            }
        }
        else if takes_kind(named, .Text) {
            "text"
        }
        else {
            continue
        }
        if written^ {
            append_text(into, ", ")
        }
        written^ = true
        append_text(into, member.name)
        append_text(into, ": ")
        if named.variant != .ENUM {
            append_text(into, what)
            continue
        }
        for name, i in cast[ptr[compiler.TypeInfoEnum]](named).members {
            if i > 0 {
                append_text(into, " or ")
            }
            append_quoted(into, name)
        }
    }
}

/** A program with no data, for text that's to name none. */
NoData :: struct {}

/**
 * Run an action written as markup has it: "graph.save" or "layer.show(name: 'Water', shown: true)". Its parameters are
 * expressions of literals: there's no data or event for them to name.
 *
 * @param ui The UI whose actions it's one of, and that it's called from (Call.ui); its event is none.
 * @param text The call.
 * @param error Where why it couldn't be run, or failed, goes; null for nowhere.
 * @return Whether it ran and succeeded.
 */
run_call :: fn(
    ui #escaping : ptr[mut ui_retained.Ui],
    text : string,
    error : ptr[mut ui_retained.ActionError]? = null
) -> bool {
    none :: new(NoData)
    defer free(none)
    markup :: make(ui, none, "call")
    defer free_call(markup)
    compiler :: new(Compiler)
    defer free(compiler)
    compiler.markup = markup
    compiler.code = &markup.code
    // No names but the literals'
    compiler.model = null
    call :: compile_call(compiler, text, false)
    if markup.issues.count > 0 {
        return say_why(error, markup.issues[0].message)
    }
    actions :: ui.actions or_return say_why(error, "there are no actions")
    index :: ui_retained.find_action(actions, call.action)
    at :: cast[usize](index)
    if at >= actions.list.count {
        return say_why(error, "there's no action to run")
    }
    if !ui_retained.is_enabled(actions, index) {
        return say_why(error, "it can't run now")
    }
    if at >= actions.list.count {
        return false
    }
    // A copy: an action that registers another moves the list
    action := actions.list[at]
    params :: action.copy_params(action.defaults)
    defer action.free_params(params)
    for &param in markup.code.params {
        value :: evaluate(&markup.code, param.expr, &markup.frame)
        if !write_value(param.info, params + param.offset, value) {
            if error is_some {
                why := ui_retained.action_error("% can't be what it's given", param.name)
                _ = say_why(error, ui_retained.error_message(&why))
            }
            return false
        }
    }
    made := ui_retained.Call.{app = actions.app, ui = ui}
    return ui_retained.run_action(actions, index, &made, params, error)
}

/** Free what run_call made; not free_markup, as the UI's surfaces are none of its. */
free_call :: fn(markup : ptr[mut Markup]) {
    free_issues(markup)
    free_code(&markup.code)
    free(markup)
}

/** Put why into error, if it's wanted. Always false, for a caller to give too. */
say_why :: fn(error : ptr[mut ui_retained.ActionError]?, why : string) -> bool {
    match error {
        case Some(target) => target^ = ui_retained.action_error("%", why)
        case None => {}
    }
    return false
}
