package ui_retained_markup

import runtime from "base:runtime"
import ui_retained from "vendor:ui_retained"

/*
 * The keys that do what an element's on-click does, for its tooltip, and for a button with keys=#true. They're found by
 * the call as text, which is written again only when what's in it changes.
 */

/** Whether a Decl shows the keys of its on-click: a button that says so, or anything with a tooltip. */
shows_keys :: fn(decl : ptr[Decl]) -> bool {
    return decl.calls[0].action.count > 0 && (decl.keys || decl.tooltip.given)
}

/** Add a value to a hash. */
hash_value :: fn(hash : u64, value : Value) -> u64 {
    prime : u64 : 0x100_0000_01b3
    number :: match value.kind {
        case .Bool => if value.boolean {
            cast[u64](1)
        }
        else {
            cast[u64](0)
        }
        case .Int => cast[u64](bit_cast[u128](value.integer)) ~ cast[u64](bit_cast[u128](value.integer) >> 64)
        case .Float => bit_cast[u64](value.float)
        case .Text => hash_of(value.text)
        case _ => cast[u64](0)
    }
    return ((hash ~ cast[u64](cast[u32](value.kind))) * prime ~ number) * prime
}

/** The keys that do what an Instance's on-click would do now; empty for none. Good until they change. */
keys_of_click :: fn(markup : ptr[mut Markup], index : u32, decl : ptr[Decl]) -> string {
    ui :: markup.ui
    if ui.keys is_none {
        return ""
    }
    code :: &markup.code
    call :: decl.calls[0]
    first :: cast[usize](call.first)
    hash := hash_of(call.action)
    for i in first..<first + cast[usize](call.count) {
        if i < code.params.count {
            hash = hash_value(hash, evaluate(code, code.params[i].expr, &markup.frame))
        }
    }
    made :: instance_at(markup, index)
    if made.call_text.count == 0 || made.call_params != hash {
        text : u8[..]
        defer runtime.array_free(&text)
        write_click(markup, call, &text)
        ui_retained.free_text(made.call_text)
        made.call_text = ui_retained.copy_text(string_of_bytes(text))
        made.call_params = hash
    }
    if made.call_text.count == 0 {
        return ""
    }
    return ui_retained.keys_of(ui, "", made.call_text) or_else ""
}

/**
 * Write a call as append_call does, with its parameters as they are now; nothing if it couldn't run with them. For
 * action.run it's the call of the action that runs, as a menu made from data has it.
 */
write_click :: fn(markup : ptr[mut Markup], call : ActionCall, into : ptr[mut u8[..]]) {
    code :: &markup.code
    actions :: markup.ui.actions or_return void
    at :: cast[usize](ui_retained.find_action(actions, call.action))
    if at >= actions.list.count {
        return void
    }
    action := actions.list[at]
    params :: action.copy_params(action.defaults)
    defer action.free_params(params)
    first :: cast[usize](call.first)
    for i in first..<first + cast[usize](call.count) {
        if i >= code.params.count {
            break
        }
        param :: &code.params[i]
        if !write_value(param.info, params + param.offset, evaluate(code, param.expr, &markup.frame)) {
            return void
        }
    }
    if action.params == ui_retained.RunParams {
        name :: cast[ptr[ui_retained.RunParams]](params).name
        inner :: cast[usize](ui_retained.find_action(actions, name))
        if inner < actions.list.count {
            run := actions.list[inner]
            _ = append_call(into, &run, run.defaults)
        }
        return void
    }
    if !append_call(into, &action, params) {
        runtime.array_reset(into)
    }
}
