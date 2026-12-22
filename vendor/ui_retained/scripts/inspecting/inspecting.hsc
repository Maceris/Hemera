/**
 * Shows a UI's scripts (vendor:ui_retained/scripts) in its inspector (vendor:ui_retained/inspector), which knows no
 * Lua: connect one to the other.
 */
package ui_retained_scripts_inspecting

import runtime from "base:runtime"
import tiers from "std:tiers"
import lua_host from "vendor:lua/host"
import ui_retained from "vendor:ui_retained"
import ui_retained_inspector as inspecting from "vendor:ui_retained/inspector"
import ui_retained_scripts from "vendor:ui_retained/scripts"

/** The package's tier: Allocating, as what it joins is. */
PACKAGE_TIER :: tiers.Tier.Allocating

/**
 * Have an inspector show scripts, stop them at lines and let them go on. The scripts must outlive it, or disconnect.
 */
connect :: fn(inspector : ptr[mut inspecting.Inspector], scripts #escaping : ptr[mut ui_retained_scripts.Scripts]) {
    inspector.scripts = inspecting.ScriptTools.{
        user = scripts,
        list = list_scripts,
        locals = list_locals,
        source = source_of,
        file_of = file_of,
        resume = resume_script,
        end = end_script,
        stops = stops_at,
        set_stop = set_stop,
    }
}

/** Undo connect. Breakpoints on lines stay, and scripts stopped at one: ui_retained_scripts.resume is for those. */
disconnect :: fn(inspector : ptr[mut inspecting.Inspector]) {
    inspector.scripts = null
}

/** The scripts a function of ScriptTools was given. */
scripts_of :: fn(user : rawptr) -> ptr[mut ui_retained_scripts.Scripts] {
    return cast[ptr[mut ui_retained_scripts.Scripts]](user)
}

/** A script as one number, never 0. */
key_of :: fn(script : ui_retained_scripts.Script) -> i64 {
    return cast[i64](script.generation & 0x7fff_ffff) << 32 | cast[i64](script.index)
}

/** The script a key's of. */
script_of :: fn(key : i64) -> ui_retained_scripts.Script {
    return .{index = cast[u32](key & 0xffff_ffff), generation = cast[u32](key >> 32)}
}

/** What a script's waiting for, for people. */
say_wait :: fn(inspector : ptr[mut inspecting.Inspector], each : ptr[ui_retained_scripts.Listed]) -> string {
    wait :: each.wait
        or_return if each.tag.count > 0 {
            inspecting.say(inspector, "waits for a post of %", each.tag)
        }
        else {
            "waits for the program"
        }
    return match wait.kind {
        case .Event => inspecting.say(inspector, "waits for % of %", wait.event, wait.selector)
        case .Condition => inspecting.say(inspector, "waits for % to be %", wait.selector, wait.condition)
        case .Answer => inspecting.say(inspector, "waits for an answer to %", wait.selector)
        case .Press => inspecting.say(inspector, "waits for % to be pressed", wait.selector)
        case .Time => "waits for a time"
    }
}

/** ScriptTools.list. */
list_scripts :: fn(user : rawptr, inspector : ptr[mut inspecting.Inspector], into : ptr[mut inspecting.ScriptRow[..]]) {
    listed : ui_retained_scripts.Listed[..]
    defer runtime.array_free(&listed)
    ui_retained_scripts.list(scripts_of(user), &listed)
    for &each in listed {
        state :: match each.state {
            case .Starting => "starts"
            case .Ready => "runs"
            case .Stopped => if each.action.count > 0 {
                inspecting.say(inspector, "held before %, at line %", each.action, each.line)
            }
            else {
                inspecting.say(inspector, "stopped at line %", each.line)
            }
            case .Waiting => say_wait(inspector, each)
            case .Stopping => "ends"
        }
        runtime.array_add(
            into,
            inspecting.ScriptRow.{
                key = key_of(each.script),
                name = inspecting.say_all(inspector, each.name),
                state = state,
                stopped = each.state == .Stopped,
                source = inspecting.say_all(inspector, each.source),
                line = cast[i64](each.line),
            }
        )
    }
}

/** ScriptTools.locals. */
list_locals :: fn(
    user : rawptr,
    inspector : ptr[mut inspecting.Inspector],
    key : i64,
    into : ptr[mut inspecting.Fact[..]]
) {
    locals : lua_host.LocalVariable[..]
    ui_retained_scripts.locals_of(scripts_of(user), script_of(key), &locals)
    for &local in locals {
        inspecting.add_fact(into, inspecting.say_all(inspector, local.name), inspecting.say_all(inspector, local.value))
    }
    lua_host.free_locals(&locals)
}

/** ScriptTools.source. */
source_of :: fn(user : rawptr, name : string) -> string? {
    scripts :: scripts_of(user)
    at :: ui_retained_scripts.source_at(scripts, name)
    return if at < scripts.sources.count { scripts.sources[at].text } else { null }
}

/** ScriptTools.file_of. */
file_of :: fn(name : string) -> string {
    file, entry :: ui_retained_scripts.split_name(name)
    return file
}

/** ScriptTools.resume. */
resume_script :: fn(user : rawptr, key : i64, step : bool) {
    ui_retained_scripts.resume(scripts_of(user), script_of(key), step)
}

/** ScriptTools.end. */
end_script :: fn(user : rawptr, key : i64) {
    ui_retained_scripts.stop(scripts_of(user), script_of(key))
}

/** ScriptTools.stops. */
stops_at :: fn(user : rawptr, source : string, line : u32) -> bool {
    return ui_retained_scripts.has_breakpoint(scripts_of(user), source, line)
}

/** ScriptTools.set_stop. */
set_stop :: fn(user : rawptr, source : string, line : u32, on : bool) {
    ui_retained_scripts.set_breakpoint(scripts_of(user), source, line, on)
}
