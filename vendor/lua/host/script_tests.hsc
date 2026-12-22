package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * Tests of script.hsc in the retained UI's shape (plan L6): scripts that run, fail with their place, run in budget
 * slices (mid-metamethod, inside pcall, in their own coroutines), wait on tokens and tags with posts early and late,
 * close with their to-be-closed variables, start at labels and named functions, reload, and 10k of them suspended;
 * the ready queue, stale ids, the inspector's queries, and the L6 review's regressions. Expected results are C Lua
 * 5.5.1's (lua.exe of the reference build) where the script's own result is checked.
 */

/** Stops the test program: a setup step that can't fail did. */
setup_failed :: fn(message : string, location := #caller_location) #never_returns {
    context.assertion_handler(location, message)
}

/** Stops the test program on error, a setup step that can't fail. */
stop_on :: fn(error : HostError, location := #caller_location) #never_returns {
    message := error.message
    compiler.forget(error) // the program stops
    context.assertion_handler(location, message)
}

/** What the test host functions reach through ScriptContext.app. */
TestApp :: struct {
    /** How many times count_close ran. */
    closes : int,
    /** The last token ask made. */
    asked : Token,
}

/** The step registering the test globals: await and token as script.hsc gives them, and the test host functions. */
test_globals_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_register(L, "await", await)?
    lua.lua_register(L, "token", token_function)?
    lua.lua_register(L, "where_am_i", where_am_i)?
    lua.lua_register(L, "run_other", run_other)?
    lua.lua_register(L, "count_close", count_close)?
    lua.lua_register(L, "ask", ask)?
    return .Ok
}

/**
 * A host function telling whether the ScriptContext pushed around the run names the thread calling it: true in a
 * script's own thread, false elsewhere, nil outside any run.
 */
where_am_i :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    match script_context() {
        case None => lua.lua_pushnil(L)
        case Some(found) => {
            same := false
            match found.thread {
                case Some(thread) => same = thread == L && found.vm == vm_of(L) && found.script != null
                case None => {}
            }
            lua.lua_pushboolean(L, if same { 1 } else { 0 })
        }
    }
    return .Ok(1)
}

/** A host function running the script named by its two integer arguments (index, generation): "ran" or the error. */
run_other :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    index := lua.luaL_checkinteger(L, 1)?
    generation := lua.luaL_checkinteger(L, 2)?
    id := ScriptId.{index = cast[u32](index), generation = cast[u32](generation)}
    result := run(vm_of(L), id, 1000)
    match compiler.take(&result) {
        case Ok(step) => {
            release_step(step)
            _ = lua.lua_pushstring(L, "ran")?
        }
        case Error(error) => {
            // the message copied out, so the error is released before anything can raise
            text : u8[128]
            count : usize = 0
            for b in string_bytes(error.message) {
                if count < text.count {
                    text[count] = b
                    count += 1
                }
            }
            release_host_error(error)
            _ = lua.lua_pushlstring(L, bytes_string(text[..<count]), count)?
        }
    }
    return .Ok(1)
}

/** A host function counting its calls in the TestApp (ScriptContext.app); nothing without one. */
count_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    found := script_context() or_return .Ok(0)
    if found.app != null {
        cast[ptr[mut TestApp]](found.app).closes += 1
    }
    return .Ok(0)
}

/** A host function as ui.ask: a token for the running script, kept in the TestApp, given to the script. */
ask :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    token := new_token_here(L)?
    found := script_context() or_return .Ok(1)
    if found.app != null {
        cast[ptr[mut TestApp]](found.app).asked = token
    }
    return .Ok(1)
}

/** A Vm with options and the test globals in its global table. */
script_vm_with :: fn(options : VmOptions) -> Vm {
    match open_vm(options) {
        case Ok(vm) => {
            match protected(vm.L, test_globals_step, null) {
                case Ok => {}
                case Error(error) => stop_on(error)
            }
            return vm
        }
        case Error(error) => stop_on(error)
    }
}

/** A Vm with the default libraries and the test globals in its global table. */
script_vm :: fn() -> Vm {
    return script_vm_with(VmOptions.{seed = 7})
}

/** source loaded as chunk name, pinned; the test program stops if it doesn't load. */
chunk :: fn(vm : ptr[mut Vm], source : string, name : string) -> Ref {
    match load_text(vm, source, name) {
        case Ok(ref) => return ref
        case Error(error) => stop_on(error)
    }
}

/** A script of source (chunk name) with no arguments; the program stops if it can't be made. */
script_of :: fn(vm : ptr[mut Vm], source : string, name : string) -> ScriptId {
    function #release := chunk(vm, source, name)
    made := new_script(vm, &function)
    match compiler.take(&made) {
        case Ok(script) => return script
        case Error(error) => stop_on(error)
    }
}

/** run, an error (the script not run) given as a Failed step with its message: for tests that check steps. */
run_step :: fn(vm : ptr[mut Vm], id : ScriptId, budget : i64?) -> Step {
    result := run(vm, id, budget)
    match compiler.take(&result) {
        case Ok(step) => {
            return step
        }
        case Error(error) => {
            step := failed_step(error.kind, error.message, context.allocator)
            release_host_error(error)
            return step
        }
    }
}

/** What a Step is, as one word: awaiting, tag, budget, yielded, finished or failed. */
step_kind :: fn(step : ptr[Step]) -> string {
    match step^ {
        case Awaiting(_) => return "awaiting"
        case AwaitingTag(_) => return "tag"
        case OutOfBudget => return "budget"
        case Stopped => return "stopped"
        case Yielded(_) => return "yielded"
        case Finished(_) => return "finished"
        case Failed(_) => return "failed"
    }
}

/** How many values a Finished or Yielded step holds; 0 for the others. */
value_count :: fn(step : ptr[Step]) -> usize {
    match step^ {
        case Yielded(values) => return values.count
        case Finished(values) => return values.count
        case _ => return 0
    }
}

/** The slot of values index names: from 0, or from the end when negative (-1 the last); -1 when there's none. */
slot_of :: fn(count : usize, index : int) -> int {
    slot := if index < 0 { cast[int](count) + index } else { index }
    if slot < 0 || slot >= cast[int](count) {
        return -1
    }
    return slot
}

/** The integer at index of values (slot_of); -999999 when it isn't one. */
int_in :: fn(values : Value[], index : int) -> i64 {
    slot := slot_of(values.count, index)
    if slot < 0 || cast[usize](slot) >= values.count {
        return -999999
    }
    match values[cast[usize](slot)] {
        case Int(i) => return i
        case _ => return -999999
    }
}

/** The string at index of values (slot_of); "(none)" or "(not a string)" otherwise. */
text_in :: fn(values : Value[], index : int) -> string {
    slot := slot_of(values.count, index)
    if slot < 0 || cast[usize](slot) >= values.count {
        return "(none)"
    }
    match values[cast[usize](slot)] {
        case String(copy) => return copy.text
        case _ => return "(not a string)"
    }
}

/** The boolean at index of values (slot_of) as 1 or 0; -1 when it isn't one. */
bool_in :: fn(values : Value[], index : int) -> i32 {
    slot := slot_of(values.count, index)
    if slot < 0 || cast[usize](slot) >= values.count {
        return -1
    }
    match values[cast[usize](slot)] {
        case Bool(b) => return if b { 1 } else { 0 }
        case _ => return -1
    }
}

/** The integer at index of a Finished or Yielded step's values (slot_of); -999999 when there's none. */
int_at :: fn(step : ptr[Step], index : int) -> i64 {
    match step^ {
        case Yielded(values) => return int_in(values[..], index)
        case Finished(values) => return int_in(values[..], index)
        case _ => return -999999
    }
}

/** The string at index of a Finished or Yielded step's values (slot_of); "(none)" when there's none. */
text_at :: fn(step : ptr[Step], index : int) -> string {
    match step^ {
        case Yielded(values) => return text_in(values[..], index)
        case Finished(values) => return text_in(values[..], index)
        case _ => return "(none)"
    }
}

/** The boolean at index of a Finished or Yielded step's values (slot_of) as 1 or 0; -1 when there's none. */
bool_at :: fn(step : ptr[Step], index : int) -> i32 {
    match step^ {
        case Yielded(values) => return bool_in(values[..], index)
        case Finished(values) => return bool_in(values[..], index)
        case _ => return -1
    }
}

/** The text of a step's first value when it's a string; "(none)" otherwise. */
first_text :: fn(step : ptr[Step]) -> string {
    return text_at(step, 0)
}

/** The text of a step's last value when it's a string; "(none)" otherwise. */
last_text :: fn(step : ptr[Step]) -> string {
    return text_at(step, -1)
}

/** The integer of a step's first value; -999999 when it isn't one. */
first_int :: fn(step : ptr[Step]) -> i64 {
    return int_at(step, 0)
}

/** A step's first value as 1 (true) or 0 (false); -1 when it isn't a boolean. */
first_bool :: fn(step : ptr[Step]) -> i32 {
    return bool_at(step, 0)
}

/** The token a Yielded step's first value holds; the program stops when it isn't one. */
first_token :: fn(vm : ptr[mut Vm], step : ptr[Step]) -> Token {
    match step^ {
        case Yielded(values) => {
            if values.count == 0 {
                setup_failed("no value")
            }
            return token_of(vm, &values[0]) or_else setup_failed("not a token")
        }
        case _ => setup_failed("not a yield")
    }
}

/** A script of function called with a Yielded step's values. */
script_with_values :: fn(vm : ptr[mut Vm], function : ptr[Ref], step : ptr[Step]) -> Result[ScriptId, HostError] {
    match step^ {
        case Yielded(values) => return new_script(vm, function, values[..])
        case _ => return new_script(vm, function)
    }
}

/** A Failed step's message; "(not failed)" otherwise. */
failure_message :: fn(step : ptr[Step]) -> string {
    match step^ {
        case Failed(failure) => return failure.message
        case _ => return "(not failed)"
    }
}

/** A Failed step's place; "(not failed)" otherwise. */
failure_where :: fn(step : ptr[Step]) -> string {
    match step^ {
        case Failed(failure) => return failure.where
        case _ => return "(not failed)"
    }
}

/** A Failed step's traceback; "(not failed)" otherwise. */
failure_traceback :: fn(step : ptr[Step]) -> string {
    match step^ {
        case Failed(failure) => return failure.traceback
        case _ => return "(not failed)"
    }
}

/** The token an Awaiting step names; a zero token otherwise. */
step_token :: fn(step : ptr[Step]) -> Token {
    match step^ {
        case Awaiting(token) => return token
        case _ => return Token.{}
    }
}

/** The tag an AwaitingTag step names; "" otherwise. */
step_tag :: fn(step : ptr[Step]) -> string {
    match step^ {
        case AwaitingTag(name) => return name.text
        case _ => return ""
    }
}

/** A script of function called with the integer n. */
int_script :: fn(vm : ptr[mut Vm], function : ptr[Ref], n : i64) -> Result[ScriptId, HostError] {
    arguments := Value.[.Int(n)]
    made := new_script(vm, function, arguments[..])
    compiler.forget(arguments) // integers hold nothing
    return made
}

/** Whether result is an error; what it holds is released. */
refused_ref :: fn(result #escaping : Result[Ref, HostError]) -> bool {
    held := result
    match compiler.take(&held) {
        case Ok(ref) => {
            release_ref(ref)
            return false
        }
        case Error(error) => {
            release_host_error(error)
            return true
        }
    }
}

/** The message of result's error, released; "(ok)" when it succeeded. */
error_text :: fn(result #escaping : Result[void, HostError]) -> string {
    held := result
    match compiler.take(&held) {
        case Ok => return "(ok)"
        case Error(error) => {
            // the message is a test's literal or Lua's: copy out what's needed before release
            text := if has_text(error.message, "budget exceeded") {
                "budget exceeded"
            }
            else if error.message == "" {
                "(empty)"
            }
            else {
                "(error)"
            }
            release_host_error(error)
            return text
        }
    }
}

/** Whether posting the integer n to token fails; an error is released. */
post_int_refused :: fn(vm : ptr[mut Vm], token : Token, n : i64) -> bool {
    value := Value.Int(n)
    result := post(vm, token, &value)
    compiler.forget(value)
    held := result
    match compiler.take(&held) {
        case Ok(_) => return false
        case Error(error) => {
            release_host_error(error)
            return true
        }
    }
}

/** Posts the integer n to the tag; the test program stops on an error. */
tag_int :: fn(vm : ptr[mut Vm], name : string, n : i64) -> usize {
    value := Value.Int(n)
    result := post_tag(vm, name, &value)
    compiler.forget(value)
    held := result
    match compiler.take(&held) {
        case Ok(count) => return count
        case Error(error) => stop_on(error)
    }
}

/** Whether text holds part. */
has_text :: fn(text : string, part : string) -> bool {
    return last_index_of(text, part) >= 0
}

/** What run_out did: its last step and how many OutOfBudget steps came before it. */
RunOut :: struct #owned(release_run_out) {
    step : Step,
    slices : i32,
}

/** Gives back what a RunOut holds. */
release_run_out :: fn(out #escaping : RunOut) {
    held := out
    release_step(compiler.take(&held.step))
    compiler.forget(held)
}

/** Runs script with budget again and again while it runs out of budget (at most limit times), giving the last step. */
run_out :: fn(vm : ptr[mut Vm], script : ScriptId, budget : i64?, limit : i32 = 1000000) -> RunOut {
    slices : i32 = 0
    loop {
        step := run_step(vm, script, budget)
        if step_kind(&step) != "budget" || slices >= limit {
            return RunOut.{step = compiler.take(&step), slices = slices}
        }
        release_step(step)
        slices += 1
    }
}

/** Posts value to token, the test stopping if it fails; gives what post did. */
post_ok :: fn(vm : ptr[mut Vm], token : Token, value : Value) -> Posted {
    held := value
    defer release_value(compiler.take(&held))
    match post(vm, token, &held) {
        case Ok(posted) => return posted
        case Error(error) => stop_on(error)
    }
}

/** The id at index of list; ScriptId.{} (no script) past its end. */
id_at :: fn(list : ScriptId[], index : usize) -> ScriptId {
    if index >= list.count {
        return ScriptId.{}
    }
    return list[index]
}

/** The status of script, or Finished for a stale one (tests compare it with what they expect). */
status_of :: fn(vm : ptr[mut Vm], script : ScriptId) -> ScriptStatus {
    return script_status(vm, script) or_else ScriptStatus.Finished
}

runs_a_script_to_its_end #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local a = ... return 1 + 2, 'x', where_am_i()", "s")
    testing.expect_eq(t, status_of(&vm, script), ScriptStatus.Ready, "ready before its first run")
    step #release := run_step(&vm, script, null)
    testing.expect_eq(t, step_kind(&step), "finished", "it returns")
    testing.require_eq(t, value_count(&step), 3, "three values")?
    testing.expect_eq(t, first_int(&step), 3, "1 + 2")
    testing.expect_eq(t, text_at(&step, 1), "x", "a string")
    testing.expect_eq(t, bool_at(&step, 2), 1, "the ScriptContext names the script's thread")
    testing.expect_eq(t, status_of(&vm, script), ScriptStatus.Finished, "finished")
    again #release := run_step(&vm, script, null)
    testing.expect_eq(t, failure_message(&again), "cannot resume dead script", "a finished script can't run again")
    close_script(&vm, script)?
    return .Ok
}

passes_arguments_and_reports_errors_with_place #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local n = ...\nlocal function f(x)\n  if x > 2 then error('too big: ' .. x) end\n  return x\nend\nlocal r = f(n) return r"
    function #release := chunk(&vm, source, "game.lua")
    fine := int_script(&vm, &function, 2)?
    step #release := run_step(&vm, fine, 10000)
    testing.expect_eq(t, first_int(&step), 2, "it got its argument")
    close_script(&vm, fine)?
    bad := int_script(&vm, &function, 5)?
    failed #release := run_step(&vm, bad, 10000)
    // lua.exe: game.lua:3: too big: 5
    testing.expect_eq(t, failure_message(&failed), "game.lua:3: too big: 5", "Lua's message, with name and line")
    testing.expect_eq(t, failure_where(&failed), "game.lua:3", "where: the innermost Lua function's line")
    testing.expect(t, has_text(failure_traceback(&failed), "stack traceback:"), "a traceback")
    testing.expect(t, has_text(failure_traceback(&failed), "game.lua:6:"), "down to the chunk")
    testing.expect_eq(t, status_of(&vm, bad), ScriptStatus.Failed, "failed")
    close_script(&vm, bad)?
    return .Ok
}

/** A chunk calling every metamethod, pcall, a to-be-closed variable and a coroutine of its own, as one string. */
METAMETHOD_SCRIPT : string :
    \\local function work(n) local s = 0 for i = 1, n do s = s + i end return s end
    \\local mt = {}
    \\mt.__add = function(a, b) return a.v + b.v + work(10) end
    \\mt.__index = function(t, k) return k .. work(5) end
    \\mt.__newindex = function(t, k, v) rawset(t, k, v * work(3)) end
    \\mt.__concat = function(a, b) return "c" .. work(4) end
    \\mt.__lt = function(a, b) return work(6) > 0 end
    \\mt.__le = function(a, b) return work(6) < 0 end
    \\mt.__eq = function(a, b) return work(7) > 0 end
    \\mt.__len = function(a) return work(8) end
    \\mt.__unm = function(a) return -work(9) end
    \\mt.__call = function(self, x) return x + work(2) end
    \\local a = setmetatable({v = 1}, mt)
    \\local b = setmetatable({v = 2}, mt)
    \\local r = {}
    \\r[#r + 1] = a + b
    \\r[#r + 1] = a.foo
    \\a.bar = 2
    \\r[#r + 1] = rawget(a, "bar")
    \\r[#r + 1] = a .. b
    \\r[#r + 1] = tostring(a < b)
    \\r[#r + 1] = tostring(a <= b)
    \\r[#r + 1] = tostring(a == b)
    \\r[#r + 1] = #a
    \\r[#r + 1] = -a
    \\r[#r + 1] = a(100)
    \\local ok, v = pcall(work, 20)
    \\r[#r + 1] = tostring(ok) .. v
    \\local ok2, e = pcall(function() work(10) error("late") end)
    \\r[#r + 1] = tostring(ok2) .. e
    \\local ok3, e3 = pcall(function() return a + nil end)
    \\r[#r + 1] = tostring(ok3)
    \\local s = 0
    \\for _, x in ipairs({1, 2, 3, 4}) do s = s + x end
    \\r[#r + 1] = s
    \\do
    \\  local closed = 0
    \\  do local x <close> = setmetatable({}, {__close = function() closed = work(3) end}) work(5) end
    \\  r[#r + 1] = closed
    \\end
    \\local co = coroutine.wrap(function() for i = 1, 3 do coroutine.yield(i * work(2)) end end)
    \\r[#r + 1] = co() + co() + co()
    \\r[#r + 1] = select("#", table.unpack({1, 2, 3}))
    \\r[#r + 1] = string.rep("x", 3, work(1) .. "")
    \\return table.concat(r, ",")

/** METAMETHOD_SCRIPT's result in lua.exe, its chunk named "mm". */
METAMETHOD_RESULT : string : "58,foo15,12,c10,true,false,true,36,-45,103,true210,falsemm:29: late,false,10,6,18,3,x1x1x"

/* A budget of 1, 7 and 50 steps a run slices the script everywhere, its results as C Lua's with no budget. */
slices_mid_metamethod_and_inside_pcall #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    budgets :: i64.[1, 7, 50]
    for budget in budgets {
        script := script_of(&vm, METAMETHOD_SCRIPT, "mm")
        out #release := run_out(&vm, script, budget)
        testing.expect_eq(t, step_kind(&out.step), "finished", "it ends")
        testing.expect_eq(t, first_text(&out.step), METAMETHOD_RESULT, "C Lua's result")
        testing.expect_gt(t, out.slices, 3, "in many slices")
        close_script(&vm, script)?
    }
    whole := script_of(&vm, METAMETHOD_SCRIPT, "mm")
    once #release := run_out(&vm, whole, null)
    testing.expect_eq(t, once.slices, 0, "no budget, one run")
    testing.expect_eq(t, first_text(&once.step), METAMETHOD_RESULT, "the same result")
    close_script(&vm, whole)?
    return .Ok
}

/* A long loop under a budget of 1000 steps a run takes about its instructions over 1000 runs. */
slices_a_loop_by_its_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local s = 0 for i = 1, 100000 do s = s + i end return s", "loop")
    out #release := run_out(&vm, script, 1000)
    testing.expect_eq(t, first_int(&out.step), 5000050000, "the sum")
    // the loop is 2 instructions an iteration (FORLOOP and ADD): about 200000 instructions, 200 slices of 1000
    testing.expect_gt(t, out.slices, 150, "about 200 slices")
    testing.expect_lt(t, out.slices, 250, "about 200 slices")
    close_script(&vm, script)?
    return .Ok
}

/** Stops scripts at the lines asked for, and keeps those it's asked of. */
LineStops :: struct {
    /** Bit n for line n. */
    stops : u32,
    /** The lines, as digits. */
    seen : u8[..],
    chunk_right : bool = true,
}

stop_at :: fn(app : rawptr, script : ScriptId, chunk : string, line : i32) -> bool {
    lines := cast[ptr[mut LineStops]](app)
    lines.chunk_right = lines.chunk_right && strings.equal(chunk, "stops")
    runtime.array_add(&lines.seen, '0' + cast[u8](line))
    return line > 0 && line < 32 && ((lines.stops >> cast[u32](line)) & 1) != 0
}

stops_at_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    lines :: new(LineStops)
    lines.stops = 1 << 3
    vm #release := script_vm_with(VmOptions.{seed = 7, app = lines})
    set_line_hook(&vm, stop_at)
    good := script_of(&vm, "local a, b = 1.5, 'its'\nlocal c = {}\ndo local d = nil end\nreturn #b + 4", "stops")
    first #release := run_step(&vm, good, 1000)
    testing.expect_eq(t, step_kind(&first), "stopped", "it stops at line 3")
    testing.expect_eq(t, string_of_bytes(lines.seen), "123", "having been asked at each")
    testing.expect(t, is_stopped(&vm, good) && !is_runnable(&vm, good), "and isn't ready")
    again #release := run_step(&vm, good, 1000)
    testing.expect_eq(t, step_kind(&again), "stopped", "running it does nothing")
    testing.expect_eq(t, string_of_bytes(lines.seen), "123", "nothing at all")
    locals : LocalVariable[..]
    locals_of(&vm, good, &locals)
    testing.expect_eq(t, locals.count, 3, "a, b and c are in scope, d isn't yet")
    for each, i in LocalVariable.[
        .{name = "a", value = "1.5"},
        .{name = "b", value = "\"its\""},
        .{name = "c", value = "table"}
    ] {
        if i < locals.count {
            found := locals[i]
            testing.expect_eq(t, found.name, each.name, "its name")
            testing.expect_eq(t, found.value, each.value, "its value")
        }
    }
    free_locals(&locals)
    continue_script(&vm, good)
    testing.expect(t, is_runnable(&vm, good), "continued, it's ready")
    last #release := run_step(&vm, good, 1000)
    testing.expect_eq(t, first_int(&last), 7, "and goes on from there to its end")
    testing.expect_eq(t, string_of_bytes(lines.seen), "1234", "not asked of the line again")
    testing.expect(t, lines.chunk_right, "each by its chunk's name")
    locals_of(&vm, good, &locals)
    testing.expect_eq(t, locals.count, 0, "one that isn't stopped has no locals to give")
    close_script(&vm, good)?
    // One stopped can be closed, and with no hook nothing's asked
    other := script_of(&vm, "local a = 1\na = 2\nreturn a", "stops")
    lines.stops = 1 << 2
    held #release := run_step(&vm, other, 1000)
    testing.expect_eq(t, step_kind(&held), "stopped", "another stops")
    close_script(&vm, other)?
    set_line_hook(&vm, null)
    runtime.array_reset(&lines.seen)
    free_running := script_of(&vm, "local a = 1\na = 3\nreturn a", "stops")
    ended #release := run_step(&vm, free_running, 1000)
    testing.expect_eq(t, first_int(&ended), 3, "with no hook it runs through")
    testing.expect_eq(t, lines.seen.count, 0, "asking nothing")
    close_script(&vm, free_running)?
    runtime.array_free(&lines.seen)
    return .Ok
}

/*
 * A coroutine of the script that runs past the budget goes on on the reserve and raises "budget exceeded" when that's
 * spent: no way out of the budget, and pcall can't catch it then, so the script fails. A generator crossing a
 * slice's end yields at the next count of the script itself.
 */
coroutines_run_on_the_reserve #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local co = coroutine.wrap(function() local n = 0 while true do n = n + 1 end end)\nlocal ok, e = pcall(co)\nreturn tostring(ok) .. ' ' .. e"
    script := script_of(&vm, source, "esc")
    out #release := run_out(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&out.step), "failed", "the budget's end can't be caught")
    testing.expect(t, has_text(failure_message(&out.step), "budget exceeded"), "budget exceeded")
    close_script(&vm, script)?
    generator :: "local function gen() return coroutine.wrap(function() for i = 1, 300 do coroutine.yield(i) end end) end\nlocal s = 0\nfor v in gen() do s = s + v end\nreturn s"
    script2 := script_of(&vm, generator, "gen")
    out2 #release := run_out(&vm, script2, 100)
    testing.expect_eq(t, first_int(&out2.step), 45150, "a generator over many slices")
    testing.expect_gt(t, out2.slices, 5, "in many slices")
    close_script(&vm, script2)?
    return .Ok
}

/* The library check: a long string.find stops the script with "budget exceeded"; a short one fits the reserve. */
library_calls_raise_past_the_reserve #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local s = string.rep('a', 20000)\nlocal ok, e = pcall(string.find, s, '.-b')\nreturn 'caught'"
    script := script_of(&vm, source, "lib")
    out #release := run_out(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&out.step), "failed", "not caught")
    testing.expect(t, has_text(failure_message(&out.step), "budget exceeded"), "budget exceeded")
    close_script(&vm, script)?
    small := script_of(&vm, "return (string.find(string.rep('a', 1000) .. 'b', '.-b'))", "small")
    out2 #release := run_out(&vm, small, 1000)
    testing.expect_eq(t, first_int(&out2.step), 1, "a short match fits the reserve")
    close_script(&vm, small)?
    return .Ok
}

/* coroutine.yield on the script's own thread gives Yielded with its values; the next run goes on. */
plain_yields_reach_the_host #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local x = coroutine.yield(5, 'a') return x == nil", "y")
    first #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&first), "yielded", "it yields to the host")
    testing.expect_eq(t, first_int(&first), 5, "its values")
    testing.expect(t, is_runnable(&vm, script), "and can go on")
    second #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&second), "finished", "it ends")
    testing.expect_eq(t, first_bool(&second), 1, "the yield returned nothing")
    close_script(&vm, script)?
    return .Ok
}

/* A token posted late: the script waits, the post delivers, and the next run returns the value from await. */
posts_late_to_a_waiting_script #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local t = token() local v = await(t) return v .. '!'", "late")
    step #release := run_step(&vm, script, 1000)
    testing.require_eq(t, step_kind(&step), "awaiting", "it awaits its token")?
    token := step_token(&step)
    testing.expect(t, token.script == script, "the token is its own")
    testing.expect_eq(t, status_of(&vm, script), ScriptStatus.AwaitingToken, "awaiting")
    testing.expect(t, !is_runnable(&vm, script), "not runnable")
    still #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&still), "awaiting", "running it again gives the same wait, nothing run")
    testing.expect_eq(t, runnable_count(&vm), 0, "nothing runnable")
    answer := string_value("yes")?
    testing.expect_eq(t, post_ok(&vm, token, answer), Posted.Delivered, "delivered")
    testing.expect(t, is_runnable(&vm, script), "runnable now")
    testing.expect_eq(t, runnable_count(&vm), 1, "one runnable")
    done #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, first_text(&done), "yes!", "await returned the value")
    testing.expect(t, post_int_refused(&vm, token, 1), "a token takes one value")
    close_script(&vm, script)?
    return .Ok
}

/* A token posted early waits in the token; await returns it at once, without yielding. */
posts_early_into_the_mailbox #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local t = token() coroutine.yield(t) local v = await(t) return v + 1", "early")
    first #release := run_step(&vm, script, 1000)
    testing.require_eq(t, step_kind(&first), "yielded", "it gives the host its token")?
    made := first_token(&vm, &first)
    testing.expect(t, made.script == script, "its own")
    testing.expect_eq(t, post_ok(&vm, made, Value.Int(41)), Posted.Held, "held in the token")
    testing.expect(t, post_int_refused(&vm, made, 0), "a second post to the same token is refused")
    done #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&done), "finished", "await didn't wait")
    testing.expect_eq(t, first_int(&done), 42, "it returned the posted value")
    close_script(&vm, script)?
    testing.expect(t, post_int_refused(&vm, made, 1), "its script is closed")
    return .Ok
}

/* Closing a script: a token holding a value, and one never posted, both refuse posts after. */
closing_drops_the_mailbox #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local a, b = token(), token() coroutine.yield(a, b) await('never')", "drop")
    first #release := run_step(&vm, script, 1000)
    testing.require_eq(t, value_count(&first), 2, "two tokens")?
    held := first_token(&vm, &first)
    unposted := Token.{vm = held.vm, id = held.id + 1, script = held.script}
    big := string_value("a value kept in Lua")?
    defer release_value(compiler.take(&big))
    testing.expect_eq(t, post(&vm, held, &big)?, Posted.Held, "held")
    waiting #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "it waits")
    close_script(&vm, script)?
    testing.expect(t, post_int_refused(&vm, unposted, 1), "the script is closed")
    testing.expect(t, post_int_refused(&vm, held, 1), "nor the token posted to")
    return .Ok
}

/* await errors: another script's token, a token awaited twice, a wrong argument, a tag name too long. */
await_refuses_what_it_cannot_wait_on #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    owner := script_of(&vm, "local t = token() coroutine.yield(t) await(t) return pcall(await, t)", "owner")
    first #release := run_step(&vm, owner, 1000)
    testing.require_eq(t, value_count(&first), 1, "the token")?
    function #release := chunk(&vm, "local t = ... return pcall(await, t)", "other")
    other := script_with_values(&vm, &function, &first)?
    stolen #release := run_step(&vm, other, 1000)
    testing.expect_eq(t, last_text(&stolen), "await: the token belongs to another script", "another's token")
    close_script(&vm, other)?
    wrong := new_script(&vm, &function)?
    nothing #release := run_step(&vm, wrong, 1000)
    testing.expect(t, has_text(last_text(&nothing), "token or tag name expected"), "a wrong argument")
    close_script(&vm, wrong)?
    testing.expect_eq(t, post_ok(&vm, first_token(&vm, &first), Value.Int(1)), Posted.Held, "held")
    again #release := run_step(&vm, owner, 1000)
    testing.expect_eq(t, last_text(&again), "await: the token was awaited already", "awaited twice")
    close_script(&vm, owner)?
    outside := script_of(
        &vm,
        "local ok, e = pcall(table.sort, {1, 2, 3}, function(a, b) await('x') return a < b end) return e",
        "sort"
    )
    sorted #release := run_step(&vm, outside, 1000)
    testing.expect(
        t,
        has_text(first_text(&sorted), "attempt to yield across a C-call boundary"),
        "no await in a comparator"
    )
    close_script(&vm, outside)?
    long := script_of(&vm, "return pcall(await, string.rep('t', 257))", "long")
    refused #release := run_step(&vm, long, 1000)
    testing.expect_eq(
        t,
        last_text(&refused),
        "bad argument #1 to 'await' (tag name longer than 256 bytes)",
        "a tag name past MAX_TAG_BYTES"
    )
    close_script(&vm, long)?
    return .Ok
}

/* Tags reach every script waiting on them, and only those; a script that awaits later misses the post. */
posts_tags_to_many_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    function #release := chunk(&vm, "local n = ... local v = await('game.turn') return v * n", "turn")
    scripts : ScriptId[..]
    defer runtime.array_free(&scripts)
    for i in 1..=100 {
        script := int_script(&vm, &function, cast[i64](i))?
        step #release := run_step(&vm, script, 1000)
        testing.expect_eq(t, step_tag(&step), "game.turn", "it awaits the tag")
        runtime.array_add(&scripts, script)
    }
    late := int_script(&vm, &function, 1000)?
    defer drop_script(&vm, late)
    woken : ScriptId[..]
    defer runtime.array_free(&woken)
    three #release := Value.Int(3)
    testing.expect_eq(t, post_tag(&vm, "game.turn", &three, &woken)?, 100, "every waiting script got it")
    testing.require_eq(t, woken.count, 100, "each listed")?
    testing.expect(
        t,
        id_at(woken[..], 0) == id_at(scripts[..], 0) && id_at(woken[..], 99) == id_at(scripts[..], 99),
        "in the order they waited"
    )
    testing.expect_eq(t, tag_int(&vm, "game.turn", 3), 0, "the tag isn't kept")
    total : i64 = 0
    for script in scripts {
        step #release := run_step(&vm, script, 1000)
        total += first_int(&step)
        close_script(&vm, script)?
    }
    testing.expect_eq(t, total, 3 * 5050, "each got 3")
    waiting #release := run_step(&vm, late, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "the late script waits for the next post")
    testing.expect_eq(t, tag_int(&vm, "game.turn", 3), 1, "which reaches it")
    done #release := run_step(&vm, late, 1000)
    testing.expect_eq(t, first_int(&done), 3000, "3 * 1000")
    return .Ok
}

/* await inside the script's own coroutine yields to that coroutine's resumer, as coroutine.yield does. */
await_in_a_coroutine_yields_to_its_resumer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local co = coroutine.wrap(function() local v = await('x') return 'got ' .. tostring(v) end)\nlocal first = co()\nlocal second = co(7)\nreturn first .. ' ' .. second"
    script := script_of(&vm, source, "co")
    step #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, first_text(&step), "x got 7", "the coroutine's resumer got the tag, then resumed it")
    close_script(&vm, script)?
    return .Ok
}

/* close_script runs the pending to-be-closed variables of a waiting script; a failing __close is its error. */
closing_runs_to_be_closed_variables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local x <close> = setmetatable({}, {__close = function() closed_by_host = where_am_i() end})\nawait('never')"
    script := script_of(&vm, source, "tbc")
    step #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&step), "tag", "it waits")
    close_script(&vm, script)?
    check := script_of(&vm, "return closed_by_host", "check")
    checked #release := run_step(&vm, check, 1000)
    testing.expect_eq(t, first_bool(&checked), 1, "the __close ran, with the script's ScriptContext")
    close_script(&vm, check)?
    testing.expect_eq(t, tag_int(&vm, "never", 0), 0, "a closed script no longer waits on its tag")
    failing := script_of(
        &vm,
        "local x <close> = setmetatable({}, {__close = function() error('in close', 0) end})\nawait('never')",
        "bad"
    )
    waiting #release := run_step(&vm, failing, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "it waits")
    match close_script(&vm, failing) {
        case Ok => testing.fail(t, "the __close's error is close_script's")
        case Error(error) => {
            testing.expect_eq(t, error.message, "in close", "its message")
            release_host_error(error)
        }
    }
    return .Ok
}

/* Starting at a label of the chunk, and at a function the chunk defines. */
starts_at_labels_and_named_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "do return 'top' end\n::intro::\ndo return 'intro' end\n::outro::\nreturn 'outro'"
    at_outro #release := load_text_at(&vm, source, "flow", "outro")?
    script := new_script(&vm, &at_outro)?
    step #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, first_text(&step), "outro", "started at ::outro::")
    close_script(&vm, script)?
    testing.expect(t, refused_ref(load_text_at(&vm, source, "flow", "nowhere")), "a label that isn't there")
    testing.expect(t, refused_ref(load_text_at(&vm, source, "flow", "x; os.exit()")), "a label that isn't a name")
    testing.expect(t, refused_ref(load_text_at(&vm, source, "flow", "end")), "a reserved word")
    library := script_of(&vm, "dialog = {} function dialog.intro(who) return 'hello ' .. who end", "lib")
    defined #release := run_step(&vm, library, 1000)
    close_script(&vm, library)?
    globals := global_table(&vm)
    defer release_ref(globals)
    intro #release := function_named(&vm, &globals, "dialog.intro")?
    arguments := Value.[string_value("ada")?]
    defer compiler.forget(arguments)
    defer release_value(compiler.take(&arguments[0]))
    named := new_script(&vm, &intro, arguments[..])?
    greeted #release := run_step(&vm, named, 1000)
    testing.expect_eq(t, first_text(&greeted), "hello ada", "started at dialog.intro")
    close_script(&vm, named)?
    testing.expect(t, refused_ref(function_named(&vm, &globals, "dialog.outro")), "no such function")
    testing.expect(t, refused_ref(function_named(&vm, &globals, "nothing.here")), "nil along the way")
    return .Ok
}

/** A Ref to vm's global table. */
global_table :: fn(vm : ptr[mut Vm]) -> Ref {
    L := vm.L
    lua.lua_pushglobaltable(L)
    match new_ref(L, -1) {
        case Ok(ref) => {
            restore_top(L, -2)
            return ref
        }
        case Error(error) => stop_on(error)
    }
}

/* Hot reload: scripts started on the old chunk finish on it, new ones run the new chunk. */
reloads_while_old_scripts_finish #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    old := script_of(&vm, "local v = await('go') return 'old ' .. v", "ui.lua")
    waiting #release := run_step(&vm, old, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "the old one waits")
    new := script_of(&vm, "local v = await('go') return 'new ' .. v", "ui.lua")
    waiting2 #release := run_step(&vm, new, 1000)
    go := string_value("now")?
    defer release_value(compiler.take(&go))
    testing.expect_eq(t, post_tag(&vm, "go", &go)?, 2, "both waiting")
    a #release := run_step(&vm, old, 1000)
    b #release := run_step(&vm, new, 1000)
    testing.expect_eq(t, first_text(&a), "old now", "the old chunk")
    testing.expect_eq(t, first_text(&b), "new now", "the new chunk")
    close_script(&vm, old)?
    close_script(&vm, new)?
    return .Ok
}

/* 10k scripts suspended in await: the bytes each (in Lua, and the host's record), and that they all resume. */
suspends_ten_thousand_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(CountingAllocator)
    defer runtime.free(counter)
    allocator := counting_allocator(counter)
    vm #release := script_vm_with(VmOptions.{seed = 7, allocator = allocator})
    function #release := chunk(&vm, "local n = ... local v = await('wake') return v + n", "many")
    collect_garbage(&vm)?
    before := memory_usage(&vm)
    host_before := counter.bytes - cast[i64](before)
    count :: 10000
    scripts : ScriptId[..]
    defer runtime.array_free(&scripts)
    runtime.array_reserve(&scripts, count)
    for i in 0..<count {
        script := int_script(&vm, &function, cast[i64](i))?
        step #release := run_step(&vm, script, 1000)
        runtime.array_add(&scripts, script)
    }
    collect_garbage(&vm)?
    after := memory_usage(&vm)
    host_after := counter.bytes - cast[i64](after)
    each := (after - before) / count
    host_each := (host_after - host_before) / count
    runtime.log_info("% suspended scripts: % bytes in Lua, % each", count, after - before, each)
    runtime.log_info(
        "host side: % bytes, % each (ScriptRecord % bytes, pages of %)",
        host_after - host_before,
        host_each,
        size_of(ScriptRecord),
        SCRIPT_PAGE
    )
    testing.expect_lt(t, each, 2048, "about a kilobyte each")
    testing.expect_lt(t, host_each, 128, "the host's record only")
    testing.expect_eq(t, tag_int(&vm, "wake", 1), count, "every one woken")
    testing.expect_eq(t, runnable_count(&vm), count, "every one ready")
    total : i64 = 0
    for script in scripts {
        step #release := run_step(&vm, script, 1000)
        total += first_int(&step)
        close_script(&vm, script)?
    }
    testing.expect_eq(t, total, cast[i64](count) + cast[i64](count) * cast[i64](count - 1) / 2, "each resumed")
    return .Ok
}

/* The ready queue: new scripts, posts, tags and runs ending Ready fill it in order; first_ready drains it. */
ready_queue_orders_runnable_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    a := script_of(&vm, "local t = token() coroutine.yield(t) return await(t)", "a")
    b := script_of(&vm, "return await('go')", "b")
    c := script_of(&vm, "local s = 0 for i = 1, 5000 do s = s + i end return s", "c")
    testing.expect_eq(t, runnable_count(&vm), 3, "three new scripts")
    testing.expect(t, (first_ready(&vm) or_else ScriptId.{}) == a, "in the order made")
    first #release := run_step(&vm, a, 100)
    testing.expect(t, (first_ready(&vm) or_else ScriptId.{}) == b, "a ran: it's queued behind c")
    token := first_token(&vm, &first)
    waiting #release := run_step(&vm, b, 100)
    testing.expect_eq(t, runnable_count(&vm), 2, "b waits: c and a")
    sliced #release := run_step(&vm, c, 100)
    testing.expect_eq(t, step_kind(&sliced), "budget", "c is out of budget")
    testing.expect(t, (first_ready(&vm) or_else ScriptId.{}) == a, "a, then c again")
    awaiting #release := run_step(&vm, a, 100)
    testing.expect_eq(t, step_kind(&awaiting), "awaiting", "a awaits its token")
    testing.expect(t, (first_ready(&vm) or_else ScriptId.{}) == c, "only c")
    testing.expect_eq(t, post_ok(&vm, token, Value.Int(1)), Posted.Delivered, "a gets its value")
    testing.expect_eq(t, tag_int(&vm, "go", 2), 1, "b gets its tag")
    testing.expect_eq(t, runnable_count(&vm), 3, "all three")
    order : ScriptId[..]
    defer runtime.array_free(&order)
    loop {
        next := first_ready(&vm) or_break
        runtime.array_add(&order, next)
        step #release := run_step(&vm, next, 100000)
        testing.expect_eq(t, step_kind(&step), "finished", "each finishes")
    }
    testing.require_eq(t, order.count, 3, "drained")?
    testing.expect(
        t,
        id_at(order[..], 0) == c && id_at(order[..], 1) == a && id_at(order[..], 2) == b,
        "in the order they became ready"
    )
    close_script(&vm, a)?
    close_script(&vm, b)?
    close_script(&vm, c)?
    testing.expect_eq(t, script_count(&vm), 0, "none open")
    return .Ok
}

/* A closed script's id is stale: every function refuses it, and a new script in its slot has another id. */
stale_ids_are_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    old := script_of(&vm, "return 1", "old")
    close_script(&vm, old)?
    new := script_of(&vm, "return 2", "new")
    testing.expect_eq(t, new.index, old.index, "the slot is reused")
    testing.expect(t, new != old, "with another generation")
    testing.expect(t, script_status(&vm, old) is_none, "no status")
    testing.expect(t, !is_runnable(&vm, old), "not runnable")
    stale #release := run_step(&vm, old, 1000)
    testing.expect(t, has_text(failure_message(&stale), "no such script"), "run refuses it")
    testing.expect_eq(t, error_text(close_script(&vm, old)), "(error)", "close refuses it")
    drop_script(&vm, old) // ignored
    testing.expect(t, script_status(&vm, ScriptId.{}) is_none, "ScriptId.{} is no script")
    fresh #release := run_step(&vm, new, 1000)
    testing.expect_eq(t, first_int(&fresh), 2, "the new script runs")
    close_script(&vm, new)?
    return .Ok
}

/* The inspector's queries: the awaited token or tag, and the tokens a script holds. */
inspector_queries #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(
        &vm,
        "local a, b = token(), token() coroutine.yield(a, b) local v = await(a) return await('t')",
        "i"
    )
    first #release := run_step(&vm, script, 1000)
    a := first_token(&vm, &first)
    b := Token.{vm = a.vm, id = a.id + 1, script = a.script}
    testing.expect(t, script_awaited_token(&vm, script) is_none, "nothing awaited yet")
    testing.expect_eq(t, post_ok(&vm, b, Value.Int(2)), Posted.Held, "b held")
    pending : PendingToken[..]
    defer runtime.array_free(&pending)
    script_pending_tokens(&vm, script, &pending)?
    testing.require_eq(t, pending.count, 2, "two pending")?
    posted_count := 0
    for entry in pending {
        if entry.posted {
            posted_count += 1
            testing.expect(t, entry.token == b, "b is the posted one")
        }
    }
    testing.expect_eq(t, posted_count, 1, "one posted")
    awaiting #release := run_step(&vm, script, 1000)
    testing.expect(t, (script_awaited_token(&vm, script) or_else Token.{}) == a, "awaits a")
    testing.expect_eq(t, post_ok(&vm, a, Value.Int(1)), Posted.Delivered, "a delivered")
    tagged #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, script_awaited_tag(&vm, script) or_else "", "t", "awaits t")
    testing.expect(t, script_awaited_token(&vm, script) is_none, "no token")
    close_script(&vm, script)?
    testing.expect(t, script_awaited_tag(&vm, script) is_none, "stale")
    return .Ok
}

/* ui.ask's shape: a host function makes a token for the running script (new_token_here), which the host posts to. */
host_functions_make_tokens #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app := runtime.new(TestApp)
    defer runtime.free(app)
    vm #release := script_vm_with(VmOptions.{seed = 7, app = cast[rawptr](app)})
    script := script_of(&vm, "return 'answer: ' .. await(ask())", "ask")
    step #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&step), "awaiting", "it awaits")
    testing.expect(t, step_token(&step) == app.asked, "the token ask made")
    answer := string_value("yes")?
    testing.expect_eq(t, post_ok(&vm, app.asked, answer), Posted.Delivered, "delivered")
    done #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, first_text(&done), "answer: yes", "await returned it")
    close_script(&vm, script)?
    outside := script_of(&vm, "return pcall(ask)", "outside")
    other #release := run_step(&vm, outside, 1000)
    testing.expect_eq(t, first_bool(&other), 1, "a script can ask")
    close_script(&vm, outside)?
    return .Ok
}

/** Source returning (or yielding) n tables, n its argument; how is "return" or "coroutine.yield". */
MANY_TABLES :: "local n, yield = ... local t = {} for i = 1, n do t[i] = {} end if yield then return 'done', coroutine.yield(table.unpack(t)) end return table.unpack(t)"

/** Runs MANY_TABLES with n tables, returned or yielded; how many values the host got. */
many_tables :: fn(t : ptr[mut testing.T], vm : ptr[mut Vm], n : i64, yield : bool) -> usize {
    function #release := chunk(vm, MANY_TABLES, "many")
    arguments := Value.[.Int(n), .Bool(yield)]
    made := new_script(vm, &function, arguments[..])
    compiler.forget(arguments) // they hold nothing
    script := made or_else setup_failed("no script")
    step #release := run_step(vm, script, null)
    expected := if yield { "yielded" } else { "finished" }
    testing.expect_eq(t, step_kind(&step), expected, "it gives them back")
    count := value_count(&step)
    if yield {
        last #release := run_step(vm, script, null)
        testing.expect_eq(t, first_text(&last), "done", "and goes on")
    }
    drop_script(vm, script)
    return count
}

/* The api review's crash_run_30 and the sandbox review's P8: many results, returned or yielded, never abort. */
many_results_never_abort #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    counts :: i64.[21, 30, 255, 5000]
    for n in counts {
        testing.expect_eq(t, many_tables(t, &vm, n, false), cast[usize](n), "returned")
        testing.expect_eq(t, many_tables(t, &vm, n, true), cast[usize](n), "yielded")
    }
    ints := script_of(&vm, "return 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21", "ints")
    step #release := run_step(&vm, ints, 1000)
    testing.expect_eq(t, value_count(&step), 21, "21 integers")
    testing.expect_eq(t, int_at(&step, -1), 21, "the last")
    close_script(&vm, ints)?
    functions := script_of(
        &vm,
        "local t = {} for i = 1, 300 do t[i] = function() return i end end return table.unpack(t)",
        "functions"
    )
    many #release := run_step(&vm, functions, null)
    testing.expect_eq(t, value_count(&many), 300, "300 functions")
    close_script(&vm, functions)?
    return .Ok
}

/* The sandbox review's P7: a Step's string copies are bounded; the rest come back as Refs. */
step_strings_are_bounded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(
        &vm,
        "local s = string.rep('x', 1 << 22) return 'short', s, s, s, s, s, s, s, s, s, s, s, s, s, s, s, s",
        "results"
    )
    step #release := run_step(&vm, script, null)
    copied : usize = 0
    refs := 0
    match step {
        case Finished(values) => {
            for &value in values {
                match value^ {
                    case String(copy) => copied += copy.text.count
                    case Ref(ref) => {
                        refs += 1
                        testing.expect_eq(t, value_type(value), lua.LUA_TSTRING, "a Ref to the string")
                    }
                    case _ => {}
                }
            }
        }
        case _ => testing.fail(t, "it should finish")
    }
    testing.expect_eq(t, value_count(&step), 17, "every value")
    testing.expect_lt(t, copied, STEP_STRING_BYTES + 1, "at most STEP_STRING_BYTES copied")
    testing.expect_eq(t, refs, 16, "the 4 MB strings as Refs")
    testing.expect_eq(t, first_text(&step), "short", "short strings copied")
    close_script(&vm, script)?
    long := script_of(&vm, "error(string.rep('e', 1 << 21), 0)", "long")
    failed #release := run_step(&vm, long, null)
    testing.expect_eq(t, failure_message(&failed).count, STEP_STRING_BYTES, "a message cut to STEP_STRING_BYTES")
    close_script(&vm, long)?
    return .Ok
}

/*
 * The scripts review's P7, the api review's review_tokens_outside_the_cap and the sandbox review's P6: tokens a script
 * makes and drops cost the host nothing and leave nothing behind; kept, they're under the cap.
 */
tokens_are_under_the_cap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counter := runtime.new(CountingAllocator)
    defer runtime.free(counter)
    allocator := counting_allocator(counter)
    vm #release := script_vm_with(VmOptions.{seed = 7, allocator = allocator})
    collect_garbage(&vm)?
    set_memory_cap(&vm, memory_usage(&vm) + 512 * 1024)
    script := script_of(
        &vm,
        "for i = 1, 300000 do token() end coroutine.yield('made') local kept = {} while true do kept[#kept + 1] = token() end",
        "tokens"
    )
    host_before := counter.bytes - cast[i64](memory_usage(&vm))
    made #release := run_step(&vm, script, null)
    testing.expect_eq(t, first_text(&made), "made", "300000 tokens made and dropped")
    collect_garbage(&vm)?
    host_after := counter.bytes - cast[i64](memory_usage(&vm))
    runtime.log_info("host bytes outside Lua: % before, % after 300000 tokens", host_before, host_after)
    testing.expect_lt(t, host_after - host_before, 4096, "tokens cost the host nothing")
    pending : PendingToken[..]
    defer runtime.array_free(&pending)
    script_pending_tokens(&vm, script, &pending)?
    testing.expect_eq(t, pending.count, 0, "dropped tokens are gone")
    kept #release := run_step(&vm, script, null)
    testing.expect(t, has_text(failure_message(&kept), "not enough memory"), "tokens kept hit the cap")
    set_memory_cap(&vm, null)
    close_script(&vm, script)?
    return .Ok
}

/* The api review's review_token_of_another_vm: a token of one Vm is refused by another. */
tokens_of_another_vm_are_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    one #release := script_vm()
    two #release := script_vm()
    script_one := script_of(&one, "return await(token())", "one")
    script_two := script_of(&two, "return await(token())", "two")
    step_one #release := run_step(&one, script_one, 1000)
    step_two #release := run_step(&two, script_two, 1000)
    token_one := step_token(&step_one)
    testing.expect_eq(t, token_one.id, step_token(&step_two).id, "the same id in each")
    testing.expect(t, post_int_refused(&two, token_one, 5), "Vm two refuses Vm one's token")
    testing.expect_eq(t, status_of(&two, script_two), ScriptStatus.AwaitingToken, "two still waits")
    testing.expect_eq(t, post_ok(&one, token_one, Value.Int(5)), Posted.Delivered, "Vm one takes it")
    close_script(&one, script_one)?
    close_script(&two, script_two)?
    return .Ok
}

/*
 * The scripts review's P4 and the api review's review_close_failed_script: closing a Failed script is Ok, its
 * __close getting its error as coroutine.close gives it; only a __close raising anew is close_script's error.
 */
closing_a_failed_script #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    plain := script_of(&vm, "error('boom')", "f")
    step #release := run_step(&vm, plain, 1000)
    testing.expect_eq(t, failure_message(&step), "f:1: boom", "fails")
    testing.expect_eq(t, error_text(close_script(&vm, plain)), "(ok)", "closing it is Ok")
    seen := script_of(
        &vm,
        "local x <close> = setmetatable({}, {__close = function(_, e) seen_error = e end}) error('boom', 0)",
        "seen"
    )
    failed #release := run_step(&vm, seen, 1000)
    testing.expect_eq(t, error_text(close_script(&vm, seen)), "(ok)", "closing it is Ok")
    check := script_of(&vm, "return seen_error", "check")
    checked #release := run_step(&vm, check, 1000)
    // lua.exe: coroutine.close of a coroutine dead with 'boom' calls __close(x, 'boom')
    testing.expect_eq(t, first_text(&checked), "boom", "the __close got the script's error")
    close_script(&vm, check)?
    anew := script_of(
        &vm,
        "local x <close> = setmetatable({}, {__close = function() error('again', 0) end}) error('boom', 0)",
        "anew"
    )
    failed2 #release := run_step(&vm, anew, 1000)
    match close_script(&vm, anew) {
        case Ok => testing.fail(t, "a __close raising anew is close_script's error")
        case Error(error) => {
            testing.expect_eq(t, error.message, "again", "its message")
            release_host_error(error)
        }
    }
    return .Ok
}

/* The scripts review's P3 and the sandbox review's P5: close_script runs __close under a budget. */
closing_runs_under_a_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(
        &vm,
        "local x <close> = setmetatable({}, {__close = function() while true do end end}) await('never')",
        "spin"
    )
    step #release := run_step(&vm, script, 1000)
    testing.expect_eq(t, step_kind(&step), "tag", "waits")
    testing.expect_eq(t, error_text(close_script(&vm, script)), "budget exceeded", "the __close is stopped")
    testing.expect(t, script_status(&vm, script) is_none, "closed either way")
    yields := script_of(
        &vm,
        "local x <close> = setmetatable({}, {__close = function() await('again') end}) await('never')",
        "y"
    )
    waiting #release := run_step(&vm, yields, 1000)
    testing.expect_eq(t, error_text(close_script(&vm, yields)), "(error)", "a __close can't wait")
    testing.expect_eq(t, tag_int(&vm, "again", 1), 0, "nothing waits on 'again'")
    return .Ok
}

/* The scripts review's P8: a post to a Finished or Failed script that isn't closed yet is refused. */
posts_to_ended_scripts_are_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    for ending in string.["return 1", "error('x')"] {
        source := if ending == "return 1" {
            "local t = token() coroutine.yield(t) return 1"
        }
        else {
            "local t = token() coroutine.yield(t) error('x')"
        }
        script := script_of(&vm, source, "dead")
        first #release := run_step(&vm, script, 1000)
        made := first_token(&vm, &first)
        done #release := run_step(&vm, script, 1000)
        testing.expect(t, post_int_refused(&vm, made, 5), "an ended script takes no posts")
        close_script(&vm, script)?
    }
    return .Ok
}

/* The scripts review's P6: a budget near i64's top doesn't overflow. */
huge_budgets_run #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local s = 0 for i = 1, 100000 do s = s + i end return s", "huge")
    step #release := run_step(&vm, script, 9223372036854775807)
    testing.expect_eq(t, first_int(&step), 5000050000, "an all but unlimited budget finishes")
    close_script(&vm, script)?
    return .Ok
}

/* The scripts review's P9: await through pcall, a metamethod, a Lua for-iterator and a __close, under budget 1. */
awaits_everywhere #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local r = {}\nlocal ok, v = pcall(await, 'a') r[#r+1] = tostring(ok) .. v\nlocal p = setmetatable({}, {__index = function(t, k) return await(k) end}) r[#r+1] = p.b\nfor x in function(s, i) if i == nil then return await('c') end end do r[#r+1] = x end\ndo local y <close> = setmetatable({}, {__close = function() r[#r+1] = await('d') end}) end\nreturn table.concat(r, ',')"
    script := script_of(&vm, source, "aw")
    names :: string.["a", "b", "c", "d"]
    for name in names {
        out #release := run_out(&vm, script, 1)
        testing.require_eq(t, step_kind(&out.step), "tag", "it waits")?
        value := string_value(name)?
        testing.expect_eq(t, post_tag(&vm, name, &value)?, 1, "one waiter")
        release_value(value)
    }
    out #release := run_out(&vm, script, 1)
    testing.expect_eq(t, first_text(&out.step), "truea,b,c,d", "every await returned its value")
    close_script(&vm, script)?
    return .Ok
}

/* The scripts review's P11: tags to many, a third closed while awaiting; the rest still get it. */
tags_with_closed_waiters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    function #release := chunk(&vm, "local v = await('t') return v", "tw")
    scripts : ScriptId[..]
    defer runtime.array_free(&scripts)
    for i in 0..<1000 {
        script := new_script(&vm, &function)?
        step #release := run_step(&vm, script, 1000)
        runtime.array_add(&scripts, script)
    }
    for script, i in scripts {
        if i % 3 == 1 {
            close_script(&vm, script)?
        }
    }
    testing.expect_eq(t, tag_int(&vm, "t", 9), 667, "every one still waiting")
    for script, i in scripts {
        if i % 3 != 1 {
            close_script(&vm, script)?
        }
    }
    return .Ok
}

/* A run from a host function while a script runs is an error; both scripts stay as they were. */
nested_runs_are_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    other := script_of(&vm, "return 'other'", "other")
    function #release := chunk(&vm, "local i, g = ... return run_other(i, g), where_am_i()", "outer")
    arguments := Value.[.Int(cast[i64](other.index)), .Int(cast[i64](other.generation))]
    made := new_script(&vm, &function, arguments[..])
    compiler.forget(arguments)
    outer := made?
    step #release := run_step(&vm, outer, 1000)
    testing.expect_eq(t, first_text(&step), "cannot run a script while another runs", "refused")
    testing.expect_eq(t, bool_at(&step, 1), 1, "the outer run goes on")
    testing.expect_eq(t, status_of(&vm, other), ScriptStatus.Ready, "the other is still ready")
    ran #release := run_step(&vm, other, 1000)
    testing.expect_eq(t, first_text(&ran), "other", "and runs later")
    close_script(&vm, outer)?
    close_script(&vm, other)?
    return .Ok
}

/* Results that don't fit in the host give a Memory error; the script is as the run left it. */
results_without_memory_keep_the_status #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "coroutine.yield('a', 'b') return 'c', 'd'", "oom")
    yielded := run(&vm, script, 1000, runtime.FAILING_ALLOCATOR)
    testing.expect(t, is_failure(yielded), "a yield's values don't fit")
    testing.expect_eq(t, status_of(&vm, script), ScriptStatus.Ready, "it yielded: ready")
    finished := run(&vm, script, 1000, runtime.FAILING_ALLOCATOR)
    testing.expect(t, is_failure(finished), "a return's values don't fit")
    testing.expect_eq(t, status_of(&vm, script), ScriptStatus.Finished, "it finished")
    close_script(&vm, script)?
    return .Ok
}

/** Whether result is an error; what it holds is released. */
is_failure :: fn(result #escaping : Result[Step, HostError]) -> bool {
    held := result
    match compiler.take(&held) {
        case Ok(step) => {
            release_step(step)
            return false
        }
        case Error(error) => {
            release_host_error(error)
            return true
        }
    }
}

/* A post_tag that fails part way says who got it: the scripts reached are in woken, and ready; the rest wait. */
post_tag_failing_part_way #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    function #release := chunk(&vm, "return #await('big')", "big")
    scripts : ScriptId[..]
    defer runtime.array_free(&scripts)
    for i in 0..<3 {
        script := new_script(&vm, &function)?
        step #release := run_step(&vm, script, 1000)
        runtime.array_add(&scripts, script)
    }
    collect_garbage(&vm)?
    bytes, failure :: runtime.new_array(u8, 100000)
    testing.require(t, failure == null, "memory")?
    defer runtime.free_array(bytes)
    for index in 0..<bytes.count {
        bytes[index] = cast[u8]('x')
    }
    big := string_value(bytes_string(bytes))?
    defer release_value(compiler.take(&big))
    set_memory_cap(&vm, memory_usage(&vm) + 150000)
    woken : ScriptId[..]
    defer runtime.array_free(&woken)
    posted := post_tag(&vm, "big", &big, &woken)
    match compiler.take(&posted) {
        case Ok(_) => testing.fail(t, "the second copy can't fit")
        case Error(error) => {
            testing.expect_eq(t, error.kind, HostErrorKind.Memory, "out of memory")
            release_host_error(error)
        }
    }
    set_memory_cap(&vm, null)
    testing.require_eq(t, woken.count, 1, "one got it")?
    testing.expect(t, id_at(woken[..], 0) == id_at(scripts[..], 0), "the first waiter")
    testing.expect_eq(t, status_of(&vm, id_at(scripts[..], 0)), ScriptStatus.Ready, "ready")
    testing.expect_eq(t, status_of(&vm, id_at(scripts[..], 1)), ScriptStatus.AwaitingTag, "the rest wait")
    got #release := run_step(&vm, id_at(scripts[..], 0), 1000)
    testing.expect_eq(t, first_int(&got), 100000, "its copy")
    for script in scripts {
        close_script(&vm, script)?
    }
    return .Ok
}

/* close_vm closes the scripts still open, running their __close with a ScriptContext. */
close_vm_closes_open_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app := runtime.new(TestApp)
    defer runtime.free(app)
    vm := script_vm_with(VmOptions.{seed = 7, app = cast[rawptr](app)})
    for i in 0..<3 {
        script := script_of(
            &vm,
            "local x <close> = setmetatable({}, {__close = function() count_close() end}) await('never')",
            "open"
        )
        step #release := run_step(&vm, script, 1000)
    }
    unstarted := script_of(&vm, "return 1", "unstarted")
    _ = unstarted
    close_vm(vm)
    testing.expect_eq(t, app.closes, 3, "each __close ran")
    return .Ok
}
