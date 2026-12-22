package lua_host

import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import lua from "vendor:lua"

/*
 * Stopping scripts at a line, for a debugger: the host is asked at each line a script gets to, and one it stops there
 * is out of the ready queue, everything it has as it was, until continue_script. A host function can stop the script
 * that called it too (stop_in_call).
 */

/**
 * Asked before a script runs a line, whether to stop it there. Not for a line in a coroutine the script made, or where
 * the script can't be stopped, like in table.sort's comparison. It mustn't use the Vm.
 *
 * @param app The Vm's app (VmOptions.app).
 * @param script The script.
 * @param chunk The name its text was loaded with (load_text), cut to 59 bytes; good for the call.
 * @param line The line, from 1.
 */
LineFn :: alias fn(app : rawptr, script : ScriptId, chunk : string, line : i32) -> bool

/** The host's line hook (HostState.lines). */
LineHook :: struct {
    /** Null for none. */
    run : LineFn?,
    /** Set when a script's yielded because run said to stop it; the run that did reads and clears it. */
    stopped : bool,
}

/**
 * Have a function asked at each line of the scripts run after this; it slows them while it's set.
 *
 * @param vm The Vm.
 * @param run The function; null for none.
 */
set_line_hook :: fn(vm : ptr[mut Vm], run : LineFn?) {
    vm.host.lines.run = run
}

/** Whether a script can be stopped at what L runs now: not in a coroutine it made, or in table.sort's comparison. */
can_stop :: fn(L : ptr[mut lua.lua_State]) -> bool {
    host :: host_of(L)
    return host.scripts.running != 0 && host.budget.yielder == L && lua.lua_isyieldable(L) != 0
}

/**
 * Stop the script that called a host function, before it does anything: a host function returns this. When the script's
 * let go on, by continue_script, then is called with the arguments the function was, and gives what it would have.
 *
 * @param L The function's.
 * @param then What's left to do.
 * @return Always an error, which the host takes as stopping: raised as one of the script's own unless can_stop.
 */
stop_in_call :: fn(L : ptr[mut lua.lua_State], then : lua.lua_KFunction) -> Result[i32, lua.Thrown] {
    host_of(L).lines.stopped = can_stop(L)
    return lua.lua_yieldk(L, 0, 0, then)
}

/**
 * Where the script that called a host function is: the innermost of its own functions.
 *
 * @param L The function's.
 * @param chunk Where the name its text was loaded with is written, as LineFn is given it.
 * @return The line, from 1; 0 if no function of a script's called it.
 */
calling_line :: fn(L : ptr[mut lua.lua_State], chunk : ptr[mut text_buffer.TextBuffer]) -> Result[i32, lua.Thrown] {
    ar := lua.lua_Debug.{}
    level : i32 = 1
    loop {
        if lua.lua_getstack(L, level, &ar) == 0 {
            return .Ok(0)
        }
        _ = lua.lua_getinfo(L, "Sl", &ar)?
        if ar.currentline > 0 {
            text_buffer.append(chunk, short_name(&ar))
            return .Ok(ar.currentline)
        }
        level += 1
    }
}

/** A line's hook: whether to stop the script whose thread L is, here. */
stops_at_line :: fn(L : ptr[mut lua.lua_State], ar : ptr[mut lua.lua_Debug]) -> Result[bool, lua.Thrown] {
    host :: host_of(L)
    run :: host.lines.run or_return .Ok(false)
    state :: &host.scripts
    if !can_stop(L) {
        return .Ok(false)
    }
    _ = lua.lua_getinfo(L, "Sl", ar)?
    index :: state.running - 1
    id :: ScriptId.{index = index, generation = record_at(state, index).generation}
    if !run(host.app, id, short_name(ar), ar.currentline) {
        return .Ok(false)
    }
    host.lines.stopped = true
    return .Ok(true)
}

/** A chunk's name from what lua_getinfo's S filled in; good while ar is. */
short_name :: fn(ar : ptr[lua.lua_Debug]) -> string {
    bytes :: ar.short_src[..]
    for byte, i in bytes {
        if byte == 0 && i <= bytes.count {
            return string_of_bytes(bytes[0..<i])
        }
    }
    return string_of_bytes(bytes)
}

/** Whether a script is stopped, at a line or in a call (Step.Stopped). */
is_stopped :: fn(vm : ptr[mut Vm], id : ScriptId) -> bool {
    status :: script_status(vm, id) or_return false
    return status == .Stopped
}

/** Let a stopped script go on, from where it is, when it's run; nothing if it isn't stopped. */
continue_script :: fn(vm : ptr[mut Vm], id : ScriptId) {
    if is_stopped(vm, id) {
        make_ready(&vm.host.scripts, id.index, 0)
    }
}

/** A local variable of a stopped script, as text. */
LocalVariable :: struct {
    name : string,
    /** A number, a boolean, nil, text in quotes (its first 80 bytes), or for anything else its type, like "table". */
    value : string,
}

/**
 * The locals of the function a script's stopped in, those in scope at its line, the outermost first.
 *
 * @param vm The Vm.
 * @param id The script; one that isn't stopped has none.
 * @param into They're added to it: for free_locals.
 */
locals_of :: fn(vm : ptr[mut Vm], id : ScriptId, into : ptr[mut LocalVariable[..]]) {
    if !is_stopped(vm, id) {
        return void
    }
    record :: find_record(&vm.host.scripts, id) or_return void
    thread :: thread_of(record)
    ar := lua.lua_Debug.{}
    // Stopped in a call, the innermost are the host's and Lua's own functions
    level : i32 = 0
    loop {
        if lua.lua_getstack(thread, level, &ar) == 0 {
            return void
        }
        match lua.lua_getinfo(thread, "l", &ar) {
            case Ok => {}
            case Error(thrown) => {
                lua.Thrown_release(thrown)
                return void
            }
        }
        if ar.currentline > 0 {
            break
        }
        level += 1
    }
    match lua.lua_checkstack(thread, 1) {
        case Ok(room) => if room == 0 {
            return void
        }
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            return void
        }
    }
    // More than a function can have
    for n in cast[i32](1)..<256 {
        name :: lua.lua_getlocal(thread, &ar, n) or_break
        // Those with no name are the VM's own, like "(for state)"
        if !strings.starts_with(name, "(") {
            storage : u8[128]
            text := text_buffer.make(storage[..])
            describe_value(thread, &text)
            made :: LocalVariable.{
                name = strings.clone(name) or_else "",
                value = strings.clone(text_buffer.as_string(&text)) or_else "",
            }
            runtime.array_add(into, made)
        }
        match lua.lua_settop(thread, -2) {
            case Ok => {}
            case Error(thrown) => lua.Thrown_release(thrown)
        }
    }
}

/** The most bytes of a text describe_value gives. */
SHOWN_TEXT :: 80

/** Write the value on L's top, as LocalVariable.value is; it runs none of the script's code. */
describe_value :: fn(L : ptr[mut lua.lua_State], text : ptr[mut text_buffer.TextBuffer]) {
    kind :: lua.lua_type(L, -1)
    if kind == lua.LUA_TNIL {
        text_buffer.append(text, "nil")
    }
    else if kind == lua.LUA_TBOOLEAN {
        text_buffer.append(text, if lua.lua_toboolean(L, -1) != 0 { "true" } else { "false" })
    }
    else if kind == lua.LUA_TNUMBER {
        if lua.lua_isinteger(L, -1) != 0 {
            text_buffer.append_signed(text, lua.lua_tointegerx(L, -1, null))
        }
        else {
            text_buffer.append_format(text, "%", lua.lua_tonumberx(L, -1, null))
        }
    }
    else if kind == lua.LUA_TSTRING {
        // A string already, so it isn't converted, which could raise
        whole := ""
        match lua.lua_tolstring(L, -1, null) {
            case Ok(found) => whole = found or_else ""
            case Error(thrown) => lua.Thrown_release(thrown)
        }
        bytes :: string_bytes(whole)
        end := bytes.count
        if end > SHOWN_TEXT {
            end = SHOWN_TEXT
            // Not in the middle of a character
            loop {
                if end == 0 || end >= bytes.count || (bytes[end] & 0xC0) != 0x80 {
                    break
                }
                end -= 1
            }
        }
        text_buffer.append(text, "\"")
        text_buffer.append(text, strings.slice(whole, 0, end))
        text_buffer.append(text, if whole.count > SHOWN_TEXT { "...\"" } else { "\"" })
    }
    else {
        text_buffer.append(text, lua.lua_typename(L, kind))
    }
}

/** Free locals_of's variables and their list. */
free_locals :: fn(locals : ptr[mut LocalVariable[..]]) {
    for &each in locals^ {
        strings.free_string(each.name)
        strings.free_string(each.value)
    }
    runtime.array_free(locals)
}
