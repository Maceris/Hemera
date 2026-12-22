package ui_retained_scripts

import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import lua from "vendor:lua"
import lua_host from "vendor:lua/host"
import ui_retained from "vendor:ui_retained"

/*
 * Stopping scripts at a line, for a debugger, like the inspector: the rest of the program, and the other scripts, go on
 * meanwhile, and what the script has can be seen (locals_of). What it's waiting for isn't given up, but a script can
 * only be stopped while it runs, so not while it waits.
 *
 * One that's about to run an action the UI holds (Ui.hold_call) is stopped there too, unless it's where it can't be,
 * like in a coroutine it made: the action runs then.
 */

/** A line scripts stop at before running it. */
Breakpoint :: struct {
    /** The source's name, as set_source was given it. */
    source : string,
    /** From 1. */
    line : u32,
}

/**
 * Have scripts stop at a line, or no longer. Those stopped there already stay so. While there are any, scripts run
 * slower.
 *
 * @param scripts The scripts.
 * @param source The source's name, "shop.lua"; there needn't be one yet. A name past 59 bytes isn't stopped in.
 * @param line The line, from 1. One with nothing to run, like a comment, never stops any.
 * @param on Whether to stop.
 */
set_breakpoint :: fn(scripts : ptr[mut Scripts], source : string, line : u32, on : bool) {
    for &each, i in scripts.breakpoints {
        if each.line == line && strings.equal(each.source, source) {
            if !on {
                ui_retained.free_text(each.source)
                runtime.array_remove(&scripts.breakpoints, i)
            }
            return void
        }
    }
    if on {
        runtime.array_add(&scripts.breakpoints, Breakpoint.{source = ui_retained.copy_text(source), line = line})
    }
}

/** Whether scripts stop at a line. */
has_breakpoint :: fn(scripts : ptr[Scripts], source : string, line : u32) -> bool {
    for &each in scripts.breakpoints {
        if each.line == line && strings.equal(each.source, source) {
            return true
        }
    }
    return false
}

/**
 * Let a stopped script go on, from where it is, in the next update: the action it's held before runs then.
 *
 * @param scripts The scripts.
 * @param script The script; nothing happens if it isn't stopped.
 * @param step Whether it stops again at the next line it gets to, in whatever function that is.
 */
resume :: fn(scripts : ptr[mut Scripts], script : Script, step : bool = false) {
    index :: run_of(scripts, script)
    if index == NO_RUN || run_at(scripts, index).stopped_line == 0 {
        return void
    }
    run :: run_at(scripts, index)
    run.stopped_line = 0
    ui_retained.free_text(run.stopped_action)
    run.stopped_action = ""
    run.step = step
    lua_host.continue_script(vm_in(scripts), run.id)
}

/** Add a stopped script's locals to into, for lua_host.free_locals; none for one that isn't stopped. */
locals_of :: fn(scripts : ptr[mut Scripts], script : Script, into : ptr[mut lua_host.LocalVariable[..]]) {
    index :: run_of(scripts, script)
    if index != NO_RUN && run_at(scripts, index).loaded {
        lua_host.locals_of(vm_in(scripts), run_at(scripts, index).id, into)
    }
}

/** Have Lua ask of each line, if a script may stop at one: only then, as it takes time. */
watch_lines :: fn(scripts : ptr[mut Scripts]) {
    any_steps := false
    for &run in scripts.runs {
        any_steps = any_steps || (run.alive && run.step)
    }
    if any_steps || scripts.breakpoints.count > 0 {
        lua_host.set_line_hook(vm_in(scripts), stops_at)
    }
    else {
        lua_host.set_line_hook(vm_in(scripts), null)
    }
}

/** Whether a script stops at a line: lua_host.LineFn, given the Scripts. */
stops_at :: fn(app : rawptr, id : lua_host.ScriptId, chunk : string, line : i32) -> bool {
    scripts :: cast[ptr[mut Scripts]](app)
    index :: run_of_id(scripts, id)
    // What calls a script's function by its name isn't the program's to see
    if index == NO_RUN || line <= 0 || source_at(scripts, chunk) >= scripts.sources.count {
        return false
    }
    run :: run_at(scripts, index)
    at :: cast[u32](line)
    if !run.step && !has_breakpoint(scripts, chunk, at) {
        return false
    }
    run.step = false
    ui_retained.free_text(run.stopped_source)
    run.stopped_source = ui_retained.copy_text(chunk)
    run.stopped_line = at
    return true
}

/**
 * Whether the script that's calling an action is to stop before it runs, by the UI's hold_call: where it is is kept.
 */
holds_call :: fn(
    scripts : ptr[mut Scripts],
    L : ptr[mut lua.lua_State],
    action : ptr[ui_retained.Action]
) -> Result[bool, lua.Thrown] {
    hold :: scripts.ui.hold_call or_return .Ok(false)
    if !lua_host.can_stop(L) {
        return .Ok(false)
    }
    id :: lua_host.running_script(vm_in(scripts)) or_return .Ok(false)
    index :: run_of_id(scripts, id)
    if index == NO_RUN {
        return .Ok(false)
    }
    storage : u8[64]
    chunk := text_buffer.make(storage[..])
    line :: lua_host.calling_line(L, &chunk)?
    if line <= 0 || !hold(scripts.ui.hold_user, scripts.ui, action, run_at(scripts, index).name) {
        return .Ok(false)
    }
    run :: run_at(scripts, index)
    run.step = false
    ui_retained.free_text(run.stopped_source)
    ui_retained.free_text(run.stopped_action)
    run.stopped_source = ui_retained.copy_text(text_buffer.as_string(&chunk))
    run.stopped_action = ui_retained.copy_text(action.name)
    run.stopped_line = cast[u32](line)
    return .Ok(true)
}

/** Free the breakpoints. */
free_breakpoints :: fn(scripts : ptr[mut Scripts]) {
    for &each in scripts.breakpoints {
        ui_retained.free_text(each.source)
    }
    runtime.array_free(&scripts.breakpoints)
}
