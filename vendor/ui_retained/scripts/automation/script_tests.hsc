package ui_retained_scripts_automation

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"
import lua from "vendor:lua"
import lua_host from "vendor:lua/host"
import ui_retained from "vendor:ui_retained"
import ui_retained_automation as automation from "vendor:ui_retained/automation"
import ui_retained_bindings from "vendor:ui_retained/bindings"
import ui_retained_scripts as scripts from "vendor:ui_retained/scripts"

/*
 * A step runs frames, and the frames run the scripts, so a script can't take one itself: it leaves a request with a
 * token and waits, and run, outside the frames, takes the step and posts to the token.
 */

/** What a script asked for. */
RequestKind :: enum {
    Click,
    Hover,
    TypeInto,
    Press,
    Wait,
    WaitText,
    WaitCount,
    /** Its text is what to drop the node on. */
    Drag,
    /** Nothing to do: a failure to record. */
    Failure,
    /** Text for the test's notes. */
    Note,
}

/** A request; its texts are its own. */
Request :: struct {
    kind : RequestKind,
    /** What to post to when it's done; none's for a Failure or a Note. */
    token : lua_host.Token,
    selector : string,
    /** The text to type or wait for, or a Failure's or Note's. */
    text : string,
    /** A Press's. */
    chord : ui_retained_bindings.Chord,
    /** A Wait's. */
    condition : ui_retained.Condition,
    /** A WaitCount's. */
    count : usize,
    /** Where in the script, like "shop_test.lua:4"; empty if that isn't known. */
    place : string,
}

/** What gives a UI's scripts test, and takes their steps. Made by make. */
ScriptTests :: struct {
    scripts : ptr[mut scripts.Scripts],
    /** What's been asked for and not done, in order. */
    requests : Request[..],
    /** The script being run, and why it failed: empty if it hasn't. */
    script : scripts.Script,
    error : string,
    /** The program's own Scripts.ended, told as well while a script's run. */
    ended : scripts.EndedFn?,
    ended_user : rawptr,
}

/**
 * Give a UI's scripts test: those started from now on have it.
 *
 * @param made The scripts, with nothing else named test in them.
 * @return What run takes its steps with, for free_script_tests once the scripts are freed; null if there's no memory.
 */
make :: fn(made #escaping : ptr[mut scripts.Scripts]) -> ptr[mut ScriptTests]? {
    tests :: new(ScriptTests)
    tests.scripts = made
    functions :: lua.luaL_Reg.[
        .{name = "expect", func = test_expect},
        .{name = "expect_eq", func = test_expect_eq},
        .{name = "note", func = test_note}
    ]
    if scripts.add_functions(made, "test", functions, tests) {
        match lua_host.protected(scripts.vm_in(made).L, add_steps_step, tests) {
            case Ok => return tests
            case Error(error) => {
                scripts.problem(made, error.message)
                lua_host.release_host_error(error)
            }
        }
    }
    free(tests)
    return null
}

/** Free what make made; the scripts must have been freed. */
free_script_tests :: fn(tests : ptr[mut ScriptTests]) {
    clear_requests(tests)
    runtime.array_free(&tests.requests)
    ui_retained.free_text(tests.error)
    free(tests)
}

/** Forget what was asked for. */
clear_requests :: fn(tests : ptr[mut ScriptTests]) {
    for &request in tests.requests {
        free_request(request)
    }
    runtime.array_reset(&tests.requests)
}

/** Free a request's texts. */
free_request :: fn(request : ptr[Request]) {
    ui_retained.free_text(request.selector)
    ui_retained.free_text(request.text)
    ui_retained.free_text(request.place)
}

/** The names of test's steps, as RequestKind orders them. */
STEP_NAMES :: string.["click", "hover", "type_into", "press", "wait", "wait_text", "wait_count", "drag"]

/** Makes a step's function: given one that asks for it and gives a token, and await. */
STEP_FUNCTION ::
    \\local ask, await = ...
    \\return function(...)
    \\    return await(ask(...))
    \\end

/** Add test's steps, each a Lua function that asks for it and waits. */
add_steps_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.luaL_checkstack(L, 12, "no room")?
    scripts.push_area(L, "test")?
    area :: lua.lua_gettop(L)
    for name, i in STEP_NAMES {
        if lua.luaL_loadbufferx(L, STEP_FUNCTION, STEP_FUNCTION.count, "=test", "t")? != lua.LUA_OK {
            _ = lua.lua_error(L)?
        }
        // The ScriptTests, which outlives the scripts
        lua.lua_pushlightuserdata(L, cast[rawptr](cast[uintptr](data)))
        lua.lua_pushinteger(L, cast[i64](i))
        lua.lua_pushcclosure(L, ask_step, 2)?
        lua.lua_pushcfunction(L, lua_host.await)
        lua.lua_call(L, 2, 1)?
        lua.lua_setfield(L, area, name)?
    }
    return lua.lua_settop(L, area - 1)
}

/** The ScriptTests a function was made with. */
tests_of :: fn(L : ptr[mut lua.lua_State]) -> ptr[mut ScriptTests] {
    return cast[ptr[mut ScriptTests]](lua.lua_touserdata(L, lua.lua_upvalueindex(1)))
}

/** Where the script is, some calls up from the function called, like "shop_test.lua:4"; the caller frees it. */
place_at :: fn(L : ptr[mut lua.lua_State], level : i32) -> Result[string, lua.Thrown] {
    lua.luaL_where(L, level)?
    // "name:line: ", without its end
    where :: string_bytes(lua.lua_tolstring(L, -1, null)? or_else "")
    text :: ui_retained.copy_text(string_of_bytes(where[0..<max(where.count, 2) - 2]))
    lua.lua_pop(L, 1)?
    return .Ok(text)
}

/** Ask for a step: its arguments are the step's, and its result a token. */
ask_step :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    tests :: tests_of(L)
    kind :: match lua.lua_tointegerx(L, lua.lua_upvalueindex(2), null) {
        case 0 => RequestKind.Click
        case 1 => RequestKind.Hover
        case 2 => RequestKind.TypeInto
        case 3 => RequestKind.Press
        case 4 => RequestKind.Wait
        case 5 => RequestKind.WaitText
        case 6 => RequestKind.WaitCount
        case _ => RequestKind.Drag
    }
    // Everything that may raise first: what's copied after is the request's
    first :: lua.luaL_checkstring(L, 1)?
    request := Request.{kind = kind}
    text := ""
    if kind == .Press {
        request.chord = ui_retained_bindings.parse_chord(first) or_else cast[imgui.ImGuiKeyChord](key_named(first))
        if request.chord == ui_retained_bindings.NO_CHORD {
            return lua.luaL_error(L, "there's no key %s", first)
        }
    }
    else if kind == .TypeInto || kind == .WaitText || kind == .Drag {
        text = lua.luaL_checkstring(L, 2)?
    }
    else if kind == .Wait {
        request.condition = scripts.condition_at(L, 2)?
    }
    else if kind == .WaitCount {
        count :: lua.luaL_checkinteger(L, 2)?
        if count < 0 {
            return lua.luaL_argerror(L, 2, "a count from 0")
        }
        request.count = cast[usize](count)
    }
    request.token = lua_host.new_token_here(L)?
    // The script's line: this was called by the step's function, and that by it
    request.place = place_at(L, 2)?
    request.selector = ui_retained.copy_text(first)
    request.text = ui_retained.copy_text(text)
    runtime.array_add(&tests.requests, request)
    return .Ok(1)
}

/** The key of a name, as ImGui names it; None for none. */
key_named :: fn(name : string) -> imgui.ImGuiKey {
    for each, i in imgui.GKeyNames {
        if strings.equal(each, name) {
            return cast[imgui.ImGuiKey](cast[i32](imgui.ImGuiKey_NamedKey_BEGIN) + cast[i32](i))
        }
    }
    return .None
}

/** Add a failure or a note; text is copied. */
add_said :: fn(L : ptr[mut lua.lua_State], kind : RequestKind, text : string) -> Result[void, lua.Thrown] {
    place :: place_at(L, 1)?
    runtime.array_add(&tests_of(L).requests, Request.{kind = kind, place = place, text = ui_retained.copy_text(text)})
    return .Ok
}

/**
 * test.expect(condition, message): record a failure, with message, if condition is false or nil; gives whether it held.
 */
test_expect :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.luaL_checkany(L, 1)?
    message :: lua.luaL_checkstring(L, 2)?
    held :: lua.lua_toboolean(L, 1) != 0
    if !held {
        add_said(L, .Failure, message)?
    }
    lua.lua_pushboolean(L, if held { 1 } else { 0 })
    return .Ok(1)
}

/** test.expect_eq(value, expected, message): expect they're equal, as ==, saying what they were if not. */
test_expect_eq :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    message :: lua.luaL_checkstring(L, 3)?
    held :: lua.lua_compare(L, 1, 2, lua.LUA_OPEQ)? != 0
    if !held {
        got :: lua.luaL_tolstring(L, 1, null)?
        expected :: lua.luaL_tolstring(L, 2, null)?
        said :: lua.lua_pushfstring(L, "%s: expected %s, got %s", message, expected, got)?
        add_said(L, .Failure, said)?
    }
    lua.lua_pushboolean(L, if held { 1 } else { 0 })
    return .Ok(1)
}

/** test.note(text): add to what's said of the test. */
test_note :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    add_said(L, .Note, lua.luaL_checkstring(L, 1)?)?
    return .Ok(0)
}

/** Keep how the script being run ended: scripts.EndedFn. */
note_ended :: fn(user : rawptr, script : scripts.Script, name : string, error : string) {
    tests :: cast[ptr[mut ScriptTests]](user)
    if script.index == tests.script.index && script.generation == tests.script.generation {
        ui_retained.free_text(tests.error)
        tests.error = ui_retained.copy_text(error)
    }
    match tests.ended {
        case Some(ended) => ended(tests.ended_user, script, name, error)
        case None => {}
    }
}

/**
 * Run a script as a test, taking the steps it asks for, until it ends.
 *
 * @param steps The steps it's run with, in a test's function. The driver's GUI function has to call
 *     ui_retained_scripts.update each frame.
 * @param tests What make made for the UI's scripts.
 * @param name The script, as start's: "shop_test.lua#buys_a_saw". Its source has been set.
 * @param location Where it's run from; the caller's own.
 * @return Ok if it ended by itself with nothing failed. Failed, recorded with the script's line: a step or an expect
 *     failed, it raised an error, there's no such source, or it waited longer than the steps' patience for something
 *     other than a step.
 */
run :: fn(
    steps : ptr[automation.Steps],
    tests #escaping : ptr[mut ScriptTests],
    name : string,
    location := #caller_location
) -> testing.Outcome {
    t :: &steps.ctx.t
    made :: tests.scripts
    clear_requests(tests)
    ui_retained.free_text(tests.error)
    tests.error = ""
    match scripts.start(made, name) {
        case Ok(script) => tests.script = script
        case Error => {
            testing.note(t, "there's no source for %", name)
            testing.fail(t, "a script to run", location)
            return .Error(.Failed)
        }
    }
    tests.ended = made.ended
    tests.ended_user = made.ended_user
    made.ended = note_ended
    made.ended_user = tests
    outcome :: take_steps(steps, tests, name, location)
    scripts.stop(made, tests.script)
    waited := cast[f32](0)
    loop {
        // Until it's ended, while this is still told of it
        if !scripts.is_running(made, tests.script) {
            break
        }
        if !automation.another_frame(steps, &waited) {
            break
        }
    }
    made.ended = tests.ended
    made.ended_user = tests.ended_user
    clear_requests(tests)
    return outcome
}

/** Take the steps the script asks for until it ends or one fails: run's outcome. */
take_steps :: fn(
    steps : ptr[automation.Steps],
    tests : ptr[mut ScriptTests],
    name : string,
    location : runtime.SourceCodeLocation
) -> testing.Outcome {
    t :: &steps.ctx.t
    failed := false
    waited := cast[f32](0)
    loop {
        if tests.requests.count > 0 {
            request := tests.requests[0]
            runtime.array_remove(&tests.requests, 0)
            defer free_request(&request)
            outcome :: take_step(steps, &request, location)
            if request.kind == .Failure {
                failed = true
            }
            else if outcome is_error {
                testing.note(t, "asked for at %", request.place)
                return .Error(.Failed)
            }
            else if request.kind != .Note {
                finish_step(tests.scripts, request.token)
            }
            waited = 0
            continue
        }
        if !scripts.is_running(tests.scripts, tests.script) {
            break
        }
        if !automation.another_frame(steps, &waited) {
            testing.note(t, "% waited % s for something other than a step", name, waited)
            testing.fail(t, "a script to end", location)
            return .Error(.Failed)
        }
    }
    if tests.error.count > 0 {
        testing.note(t, "%", tests.error)
        testing.fail(t, "a script to end without an error", location)
        failed = true
    }
    return if failed { .Error(.Failed) } else { .Ok }
}

/** Let the script go on from a step. */
finish_step :: fn(made : ptr[mut scripts.Scripts], token : lua_host.Token) {
    done #release := lua_host.Value.Bool(true)
    match lua_host.post(scripts.vm_in(made), token, &done) {
        case Ok => {}
        // The script's ended, or never awaited it
        case Error(error) => lua_host.release_host_error(error)
    }
}

/** Take a step; a Failure's recorded, and a Note added. */
take_step :: fn(
    steps : ptr[automation.Steps],
    request : ptr[Request],
    location : runtime.SourceCodeLocation
) -> testing.Outcome {
    t :: &steps.ctx.t
    match request.kind {
        case .Click => return automation.click(steps, request.selector, location)
        case .Hover => return automation.hover(steps, request.selector, location)
        case .TypeInto => return automation.type_into(steps, request.selector, request.text, location)
        case .Press => automation.press_chord(steps, request.chord)
        case .Wait => return automation.wait(steps, request.selector, request.condition, location)
        case .WaitText => return automation.wait_text(steps, request.selector, request.text, location)
        case .WaitCount => return automation.wait_count(steps, request.selector, request.count, location)
        case .Drag => return automation.drag(steps, request.selector, request.text, location)
        case .Failure => {
            testing.note(t, "%: %", request.place, request.text)
            testing.fail(t, "a script's expectation", location)
        }
        case .Note => testing.note(t, "%: %", request.place, request.text)
    }
    return .Ok
}
