package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * Tests of script.hsc in the retained UI's shape (plan L6): scripts that run, fail with their place, run in budget
 * slices (mid-metamethod, inside pcall, in their own coroutines), wait on tokens and tags with posts early and late,
 * close with their to-be-closed variables, start at labels and named functions, reload, and 10k of them suspended.
 * Expected results are C Lua 5.5.1's (lua.exe of the reference build) where the script's own result is checked.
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

/** The step registering the test globals: await and token as script.hsc gives them, and where_am_i. */
test_globals_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_register(L, "await", await)?
    lua.lua_register(L, "token", token_function)?
    lua.lua_register(L, "where_am_i", where_am_i)?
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

/** A Vm with the default libraries and the test globals (await, token, where_am_i) in its global table. */
script_vm :: fn() -> Vm {
    match open_vm(VmOptions.{seed = 7}) {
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

/** source loaded as chunk name, pinned; the test program stops if it doesn't load. */
chunk :: fn(vm : ptr[mut Vm], source : string, name : string) -> Ref {
    match load_text(vm, source, name) {
        case Ok(ref) => return ref
        case Error(error) => stop_on(error)
    }
}

/** A script of source (chunk name) with no arguments; the program stops if it can't be made. */
script_of :: fn(vm : ptr[mut Vm], source : string, name : string) -> Script {
    function #release := chunk(vm, source, name)
    match new_script(vm, &function) {
        case Ok(script) => return script
        case Error(error) => stop_on(error)
    }
}

/** What a Step is, as one word: awaiting, tag, budget, yielded, finished or failed. */
step_kind :: fn(step : ptr[Step]) -> string {
    match step^ {
        case Awaiting(_) => return "awaiting"
        case AwaitingTag(_) => return "tag"
        case OutOfBudget => return "budget"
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
script_with_values :: fn(vm : ptr[mut Vm], function : ptr[Ref], step : ptr[Step]) -> Result[Script, HostError] {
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
awaited_token :: fn(step : ptr[Step]) -> Token {
    match step^ {
        case Awaiting(token) => return token
        case _ => return Token.{}
    }
}

/** The tag an AwaitingTag step names; "" otherwise. */
awaited_tag :: fn(step : ptr[Step]) -> string {
    match step^ {
        case AwaitingTag(name) => return name.text
        case _ => return ""
    }
}

/** A script of function called with the integer n. */
int_script :: fn(vm : ptr[mut Vm], function : ptr[Ref], n : i64) -> Result[Script, HostError] {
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

/** A Script handle for record, for a test that keeps records in a list (Script[..] holds owners). */
script_at :: fn(record : ptr[mut ScriptRecord]) -> Script {
    return Script.{record = record}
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
run_out :: fn(vm : ptr[mut Vm], script : ptr[Script], budget : i64?, limit : i32 = 1000000) -> RunOut {
    slices : i32 = 0
    loop {
        step := run(vm, script, budget)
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

runs_a_script_to_its_end #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local a = ... return 1 + 2, 'x', where_am_i()", "s")
    testing.expect_eq(t, script_status(&script), ScriptStatus.Ready, "ready before its first run")
    step #release := run(&vm, &script, null)
    testing.expect_eq(t, step_kind(&step), "finished", "it returns")
    testing.require_eq(t, value_count(&step), 3, "three values")?
    testing.expect_eq(t, first_int(&step), 3, "1 + 2")
    testing.expect_eq(t, text_at(&step, 1), "x", "a string")
    testing.expect_eq(t, bool_at(&step, 2), 1, "the ScriptContext names the script's thread")
    testing.expect_eq(t, script_status(&script), ScriptStatus.Finished, "finished")
    again #release := run(&vm, &script, null)
    testing.expect_eq(t, failure_message(&again), "cannot resume dead script", "a finished script can't run again")
    close_script(script)?
    return .Ok
}

passes_arguments_and_reports_errors_with_place #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local n = ...\nlocal function f(x)\n  if x > 2 then error('too big: ' .. x) end\n  return x\nend\nlocal r = f(n) return r"
    function #release := chunk(&vm, source, "game.lua")
    fine := int_script(&vm, &function, 2)?
    step #release := run(&vm, &fine, 10000)
    testing.expect_eq(t, first_int(&step), 2, "it got its argument")
    close_script(fine)?
    bad := int_script(&vm, &function, 5)?
    failed #release := run(&vm, &bad, 10000)
    // lua.exe: game.lua:3: too big: 5
    testing.expect_eq(t, failure_message(&failed), "game.lua:3: too big: 5", "Lua's message, with name and line")
    testing.expect_eq(t, failure_where(&failed), "game.lua:3", "where: the innermost Lua function's line")
    testing.expect(t, has_text(failure_traceback(&failed), "stack traceback:"), "a traceback")
    testing.expect(t, has_text(failure_traceback(&failed), "game.lua:6:"), "down to the chunk")
    testing.expect_eq(t, script_status(&bad), ScriptStatus.Failed, "failed")
    close_script(bad)?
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
        out #release := run_out(&vm, &script, budget)
        testing.expect_eq(t, step_kind(&out.step), "finished", "it ends")
        testing.expect_eq(t, first_text(&out.step), METAMETHOD_RESULT, "C Lua's result")
        testing.expect_gt(t, out.slices, 3, "in many slices")
        close_script(script)?
    }
    whole := script_of(&vm, METAMETHOD_SCRIPT, "mm")
    once #release := run_out(&vm, &whole, null)
    testing.expect_eq(t, once.slices, 0, "no budget, one run")
    testing.expect_eq(t, first_text(&once.step), METAMETHOD_RESULT, "the same result")
    close_script(whole)?
    return .Ok
}

/* A long loop under a budget of 1000 steps a run takes about its instructions over 1000 runs. */
slices_a_loop_by_its_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local s = 0 for i = 1, 100000 do s = s + i end return s", "loop")
    out #release := run_out(&vm, &script, 1000)
    testing.expect_eq(t, first_int(&out.step), 5000050000, "the sum")
    // the loop is 2 instructions an iteration (FORLOOP and ADD): about 200000 instructions, 200 slices of 1000
    testing.expect_gt(t, out.slices, 150, "about 200 slices")
    testing.expect_lt(t, out.slices, 250, "about 200 slices")
    close_script(script)?
    return .Ok
}

/*
 * A coroutine of the script that runs past the budget goes on on the reserve and raises "budget exceeded" when that's
 * spent: no way out of the budget. A generator crossing a slice's end yields at the next count of the script itself.
 */
coroutines_run_on_the_reserve #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local co = coroutine.wrap(function() local n = 0 while true do n = n + 1 end end)\nlocal ok, e = pcall(co)\nreturn tostring(ok) .. ' ' .. e"
    script := script_of(&vm, source, "esc")
    out #release := run_out(&vm, &script, 1000)
    testing.expect_eq(t, step_kind(&out.step), "finished", "the script goes on after its coroutine fails")
    testing.expect_eq(t, first_text(&out.step), "false esc:1: budget exceeded", "the coroutine raised at its loop")
    close_script(script)?
    generator :: "local function gen() return coroutine.wrap(function() for i = 1, 300 do coroutine.yield(i) end end) end\nlocal s = 0\nfor v in gen() do s = s + v end\nreturn s"
    script2 := script_of(&vm, generator, "gen")
    out2 #release := run_out(&vm, &script2, 100)
    testing.expect_eq(t, first_int(&out2.step), 45150, "a generator over many slices")
    testing.expect_gt(t, out2.slices, 5, "in many slices")
    close_script(script2)?
    return .Ok
}

/* The library check: a long string.find and table.sort raise "budget exceeded", which pcall catches. */
library_calls_raise_past_the_reserve #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local s = string.rep('a', 20000)\nlocal ok, e = pcall(string.find, s, '.-b')\nlocal t = {} for i = 1, 100000 do t[i] = (i * 7919) % 100003 end\nlocal ok2, e2 = pcall(table.sort, t)\nreturn tostring(ok) .. ' ' .. e .. ' ' .. tostring(ok2) .. ' ' .. e2"
    script := script_of(&vm, source, "lib")
    out #release := run_out(&vm, &script, 1000)
    testing.expect_eq(t, first_text(&out.step), "false budget exceeded false budget exceeded", "both raise")
    close_script(script)?
    small := script_of(&vm, "return (string.find(string.rep('a', 1000) .. 'b', '.-b'))", "small")
    out2 #release := run_out(&vm, &small, 1000)
    testing.expect_eq(t, first_int(&out2.step), 1, "a short match fits the reserve")
    close_script(small)?
    return .Ok
}

/* coroutine.yield on the script's own thread gives Yielded with its values; the next run goes on. */
plain_yields_reach_the_host #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local x = coroutine.yield(5, 'a') return x == nil", "y")
    first #release := run(&vm, &script, 1000)
    testing.expect_eq(t, step_kind(&first), "yielded", "it yields to the host")
    testing.expect_eq(t, first_int(&first), 5, "its values")
    testing.expect(t, is_runnable(&script), "and can go on")
    second #release := run(&vm, &script, 1000)
    testing.expect_eq(t, step_kind(&second), "finished", "it ends")
    testing.expect_eq(t, first_bool(&second), 1, "the yield returned nothing")
    close_script(script)?
    return .Ok
}

/* A token posted late: the script waits, the post delivers, and the next run returns the value from await. */
posts_late_to_a_waiting_script #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local t = token() local v = await(t) return v .. '!'", "late")
    step #release := run(&vm, &script, 1000)
    testing.require_eq(t, step_kind(&step), "awaiting", "it awaits its token")?
    token := awaited_token(&step)
    testing.expect_eq(t, token.script, script_id(&script), "the token is its own")
    testing.expect_eq(t, script_status(&script), ScriptStatus.AwaitingToken, "awaiting")
    testing.expect(t, !is_runnable(&script), "not runnable")
    still #release := run(&vm, &script, 1000)
    testing.expect_eq(t, step_kind(&still), "awaiting", "running it again gives the same wait, nothing run")
    testing.expect_eq(t, runnable_count(&vm), 0, "nothing runnable")
    answer := string_value("yes")?
    testing.expect_eq(t, post_ok(&vm, token, answer), Posted.Delivered, "delivered")
    testing.expect(t, is_runnable(&script), "runnable now")
    testing.expect_eq(t, runnable_count(&vm), 1, "one runnable")
    done #release := run(&vm, &script, 1000)
    testing.expect_eq(t, first_text(&done), "yes!", "await returned the value")
    testing.expect(t, post_int_refused(&vm, token, 1), "a token takes one value")
    close_script(script)?
    return .Ok
}

/* A token posted early waits in the mailbox; await returns it at once, without yielding. */
posts_early_into_the_mailbox #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "local t = token() coroutine.yield(t) local v = await(t) return v + 1", "early")
    first #release := run(&vm, &script, 1000)
    testing.require_eq(t, step_kind(&first), "yielded", "it gives the host its token")?
    made := first_token(&vm, &first)
    testing.expect_eq(t, made.script, script_id(&script), "its own")
    testing.expect_eq(t, post_ok(&vm, made, Value.Int(41)), Posted.Held, "held in the mailbox")
    testing.expect(t, post_int_refused(&vm, made, 0), "a second post to the same token is refused")
    done #release := run(&vm, &script, 1000)
    testing.expect_eq(t, step_kind(&done), "finished", "await didn't wait")
    testing.expect_eq(t, first_int(&done), 42, "it returned the posted value")
    close_script(script)?
    testing.expect(t, post_int_refused(&vm, made, 1), "its script is closed")
    return .Ok
}

/* Closing a script drops its mailbox: a token holding a value, and one never posted, both refuse posts after. */
closing_drops_the_mailbox #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    script := script_of(&vm, "await('never')", "drop")
    step #release := run(&vm, &script, 1000)
    held := new_token(&vm, &script)?
    unposted := new_token(&vm, &script)?
    big := string_value("a value kept in Lua")?
    defer release_value(compiler.take(&big))
    testing.expect_eq(t, post(&vm, held, &big)?, Posted.Held, "held")
    close_script(script)?
    testing.expect(t, post_int_refused(&vm, unposted, 1), "the script is closed")
    testing.expect(t, post_int_refused(&vm, held, 1), "nor the token posted to")
    return .Ok
}

/* await errors: another script's token, a token awaited twice, a wrong argument. */
await_refuses_what_it_cannot_wait_on #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    owner := script_of(&vm, "local t = token() coroutine.yield(t) await(t) return pcall(await, t)", "owner")
    first #release := run(&vm, &owner, 1000)
    testing.require_eq(t, value_count(&first), 1, "the token")?
    function #release := chunk(&vm, "local t = ... return pcall(await, t)", "other")
    other := script_with_values(&vm, &function, &first)?
    stolen #release := run(&vm, &other, 1000)
    testing.expect_eq(t, last_text(&stolen), "await: the token belongs to another script", "another's token")
    close_script(other)?
    wrong := new_script(&vm, &function)?
    nothing #release := run(&vm, &wrong, 1000)
    testing.expect(t, has_text(last_text(&nothing), "token or tag name expected"), "a wrong argument")
    close_script(wrong)?
    testing.expect_eq(t, post_ok(&vm, first_token(&vm, &first), Value.Int(1)), Posted.Held, "held")
    again #release := run(&vm, &owner, 1000)
    testing.expect_eq(t, last_text(&again), "await: the token was awaited already", "awaited twice")
    close_script(owner)?
    outside := script_of(
        &vm,
        "local ok, e = pcall(table.sort, {1, 2, 3}, function(a, b) await('x') return a < b end) return e",
        "sort"
    )
    sorted #release := run(&vm, &outside, 1000)
    testing.expect(
        t,
        has_text(first_text(&sorted), "attempt to yield across a C-call boundary"),
        "no await in a comparator"
    )
    close_script(outside)?
    return .Ok
}

/* Tags reach every script waiting on them, and only those; a script that awaits later misses the post. */
posts_tags_to_many_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    function #release := chunk(&vm, "local n = ... local v = await('game.turn') return v * n", "turn")
    records : ptr[mut ScriptRecord][..]
    defer runtime.array_free(&records)
    for i in 1..=100 {
        script := int_script(&vm, &function, cast[i64](i))?
        step #release := run(&vm, &script, 1000)
        testing.expect_eq(t, awaited_tag(&step), "game.turn", "it awaits the tag")
        runtime.array_add(&records, script.record)
        compiler.forget(script) // closed through records below
    }
    late := int_script(&vm, &function, 1000)?
    defer drop_script(late)
    testing.expect_eq(t, tag_int(&vm, "game.turn", 3), 100, "every waiting script got it")
    testing.expect_eq(t, tag_int(&vm, "game.turn", 3), 0, "the tag isn't kept")
    total : i64 = 0
    for record in records {
        script := script_at(record)
        step #release := run(&vm, &script, 1000)
        total += first_int(&step)
        close_script(script)?
    }
    testing.expect_eq(t, total, 3 * 5050, "each got 3")
    waiting #release := run(&vm, &late, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "the late script waits for the next post")
    testing.expect_eq(t, tag_int(&vm, "game.turn", 3), 1, "which reaches it")
    done #release := run(&vm, &late, 1000)
    testing.expect_eq(t, first_int(&done), 3000, "3 * 1000")
    return .Ok
}

/* await inside the script's own coroutine yields to that coroutine's resumer, as coroutine.yield does. */
await_in_a_coroutine_yields_to_its_resumer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local co = coroutine.wrap(function() local v = await('x') return 'got ' .. tostring(v) end)\nlocal first = co()\nlocal second = co(7)\nreturn first .. ' ' .. second"
    script := script_of(&vm, source, "co")
    step #release := run(&vm, &script, 1000)
    testing.expect_eq(t, first_text(&step), "x got 7", "the coroutine's resumer got the tag, then resumed it")
    close_script(script)?
    return .Ok
}

/* close_script runs the pending to-be-closed variables of a waiting script; a failing __close is its error. */
closing_runs_to_be_closed_variables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    source :: "local x <close> = setmetatable({}, {__close = function() closed_by_host = true end})\nawait('never')"
    script := script_of(&vm, source, "tbc")
    step #release := run(&vm, &script, 1000)
    testing.expect_eq(t, step_kind(&step), "tag", "it waits")
    close_script(script)?
    check := script_of(&vm, "return closed_by_host", "check")
    checked #release := run(&vm, &check, 1000)
    testing.expect_eq(t, first_bool(&checked), 1, "the __close ran")
    close_script(check)?
    testing.expect_eq(t, tag_int(&vm, "never", 0), 0, "a closed script no longer waits on its tag")
    failing := script_of(
        &vm,
        "local x <close> = setmetatable({}, {__close = function() error('in close', 0) end})\nawait('never')",
        "bad"
    )
    waiting #release := run(&vm, &failing, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "it waits")
    match close_script(failing) {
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
    step #release := run(&vm, &script, 1000)
    testing.expect_eq(t, first_text(&step), "outro", "started at ::outro::")
    close_script(script)?
    testing.expect(t, refused_ref(load_text_at(&vm, source, "flow", "nowhere")), "a label that isn't there")
    testing.expect(t, refused_ref(load_text_at(&vm, source, "flow", "x; os.exit()")), "a label that isn't a name")
    testing.expect(t, refused_ref(load_text_at(&vm, source, "flow", "end")), "a reserved word")
    library := script_of(&vm, "dialog = {} function dialog.intro(who) return 'hello ' .. who end", "lib")
    defined #release := run(&vm, &library, 1000)
    close_script(library)?
    globals := global_table(&vm)
    defer release_ref(globals)
    intro #release := function_named(&vm, &globals, "dialog.intro")?
    arguments := Value.[string_value("ada")?]
    defer compiler.forget(arguments)
    defer release_value(compiler.take(&arguments[0]))
    named := new_script(&vm, &intro, arguments[..])?
    greeted #release := run(&vm, &named, 1000)
    testing.expect_eq(t, first_text(&greeted), "hello ada", "started at dialog.intro")
    close_script(named)?
    testing.expect(t, refused_ref(function_named(&vm, &globals, "dialog.outro")), "no such function")
    testing.expect(t, refused_ref(function_named(&vm, &globals, "nothing.here")), "nil along the way")
    return .Ok
}

/** The step pushing the global table. */
globals_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.lua_pushglobaltable(L)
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
    waiting #release := run(&vm, &old, 1000)
    testing.expect_eq(t, step_kind(&waiting), "tag", "the old one waits")
    new := script_of(&vm, "local v = await('go') return 'new ' .. v", "ui.lua")
    waiting2 #release := run(&vm, &new, 1000)
    go := string_value("now")?
    defer release_value(compiler.take(&go))
    testing.expect_eq(t, post_tag(&vm, "go", &go)?, 2, "both waiting")
    a #release := run(&vm, &old, 1000)
    b #release := run(&vm, &new, 1000)
    testing.expect_eq(t, first_text(&a), "old now", "the old chunk")
    testing.expect_eq(t, first_text(&b), "new now", "the new chunk")
    close_script(old)?
    close_script(new)?
    return .Ok
}

/* 10k scripts suspended in await: the bytes each, and that they all resume. */
suspends_ten_thousand_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    vm #release := script_vm()
    function #release := chunk(&vm, "local n = ... local v = await('wake') return v + n", "many")
    collect_garbage(&vm)?
    before := memory_usage(&vm)
    count :: 10000
    records : ptr[mut ScriptRecord][..]
    defer runtime.array_free(&records)
    for i in 0..<count {
        script := int_script(&vm, &function, cast[i64](i))?
        step #release := run(&vm, &script, 1000)
        runtime.array_add(&records, script.record)
        compiler.forget(script) // closed through records below
    }
    collect_garbage(&vm)?
    after := memory_usage(&vm)
    each := (after - before) / count
    testing.note(t, "% suspended scripts: % bytes in Lua, % each", count, after - before, each)
    testing.expect_lt(t, each, 2048, "about a kilobyte each")
    testing.expect_eq(t, tag_int(&vm, "wake", 1), count, "every one woken")
    total : i64 = 0
    for record in records {
        script := script_at(record)
        step #release := run(&vm, &script, 1000)
        total += first_int(&step)
        close_script(script)?
    }
    testing.expect_eq(t, total, cast[i64](count) + cast[i64](count) * cast[i64](count - 1) / 2, "each resumed")
    return .Ok
}
