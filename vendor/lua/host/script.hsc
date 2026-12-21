package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import maps from "std:maps"
import strings from "std:strings"
import lua from "vendor:lua"

/*
 * Scripts: Lua threads that run a slice at a time under a budget, wait on tokens and tags for as long as they like,
 * and are closed when the host is done with them (plan 3.2; the retained UI proposal's section 4).
 *
 * A script is a thread made with lua_newthread on the Vm's main thread, pinned by a Ref, its function and arguments
 * on its stack until the first run. Suspended, it's only heap data in the Lua state (its stack and CallInfos) and
 * a small record in the host, with no Hemera frame anywhere, so it can wait forever and costs about a kilobyte.
 *
 * Budgets. run(vm, script, budget) gives the script `budget` steps: one per VM instruction, which a count hook
 * charges a slice at a time, and one per library step (a pattern's item, a byte compared, a sort's comparison),
 * which luai_budgetcheck charges in the library. Both charge the state's one count (lua_setbudget), so a coroutine of
 * the script charges it too. Once the budget is spent the hook yields the script, and run reports OutOfBudget; the
 * next run goes on from the very instruction it stopped at, inside metamethods, pcall and to-be-closed variables
 * alike. Where the script can't yield (inside a coroutine of its own, or a Lua function a library function calls, such
 * as table.sort's comparator) it runs on a reserve, as big as the budget again (at least BUDGET_RESERVE_MIN), and
 * yields at the first count where it can; once the reserve is spent too, it raises "budget exceeded" there, as a long
 * library call does. A run so takes at most its budget plus the reserve.
 *
 * Awaits. `await(token)` and `await("tag")` (await, a host function the host puts where scripts see it) yield the
 * script until the host posts a value (post, post_tag), which await then returns. A token is made for one script
 * (new_token), and a value posted before the script awaits it waits in the script's mailbox, so it's never lost; a
 * tag is a name every script awaiting it gets the next post_tag's value under, and a post_tag reaches only the
 * scripts already waiting.
 */

/** How many instructions the count hook lets run between two charges: the budget's grain, at most. */
BUDGET_SLICE : i32 : 1000

/**
 * The smallest reserve a budget gets: the steps a script may take past its budget where it can't yield (in its own
 * coroutine, or a Lua function a library function calls) before "budget exceeded" is raised there.
 */
BUDGET_RESERVE_MIN : i64 : 100000

/** The name of the tokens' metatable in the registry, and their __name in messages. */
TOKEN_TYPE_NAME :: "lua_host.Token"

/** Where a script is. */
ScriptStatus :: enum {
    /** It can run: it hasn't started, ran out of budget, yielded, or has the value it awaited. */
    Ready,
    /** It's running: run is resuming it (seen from host functions it calls). */
    Running,
    /** It's waiting on a token (Step.Awaiting) that has no value yet. */
    AwaitingToken,
    /** It's waiting on a tag (Step.AwaitingTag). */
    AwaitingTag,
    /** It returned (Step.Finished); it can't run again. */
    Finished,
    /** It raised an error that nothing caught (Step.Failed); it can't run again. */
    Failed,
}

/**
 * A token: what a script awaits a single value on. Unique per new_token call, never reused within its Vm, and
 * belonging to the one script it was made for. A plain value: copying it is fine, since the token's state is the
 * script's.
 */
Token :: struct {
    /** The token's id in its Vm, from 1. */
    id : u64,
    /** The id of the script it belongs to (script_id). */
    script : u64,
}

/** Why a running script last yielded: set by whoever yields it, read by run. */
YieldKind :: enum {
    /** coroutine.yield on the script's own thread, or nothing yet. */
    Plain,
    /** The count hook: the budget is spent. */
    Budget,
    /** await, on a token or a tag. */
    Await,
}

/**
 * What the host keeps for one script, on the heap from the Vm's allocator so its address is stable (a Script and
 * ScriptContext.script point at it). Owned only because it holds the pin; close_script takes it apart and frees it.
 */
ScriptRecord :: struct #owned(forget_script_record) #unrestricted {
    host : ptr[mut HostState],
    /** The script's id in its Vm, from 1, never reused. */
    id : u64,
    /** The script's thread. */
    thread : ptr[mut lua.lua_State],
    /** The Ref pinning thread in the registry. */
    pin : Ref,
    status : ScriptStatus,
    /** The values on thread's top for the next resume: the arguments at first, then 1 for a delivered value. */
    nargs : i32,
    /** The token it awaits, while AwaitingToken; 0 otherwise. */
    awaited : u64,
    /** The tag it awaits, while AwaitingTag: its TagWaiters' name, valid while it's waiting; "" otherwise. */
    tag : string,
    /** The previous and next script awaiting the same tag, by id; 0 at either end. */
    tag_previous : u64,
    tag_next : u64,
    /**
     * The tokens made for it that it hasn't awaited yet, each with whether it holds a posted value (the value is in
     * ScriptsState.mail, under the token's id): its mailbox.
     */
    tokens : maps.HashMap[u64, bool, maps.hash_integer[u64]],
}

/** ScriptRecord's release function, never called: close_script takes a record apart field by field. */
forget_script_record :: fn(record : ScriptRecord) {
    compiler.forget(record)
}

/** A tag's waiting list: the first script waiting, by id, and the last, where new waiters go; and the tag's name. */
TagWaiters :: struct {
    first : u64,
    last : u64,
    /** The tag's name: the same copy as its key in ScriptsState.tags, from the Vm's allocator. */
    name : string,
}

/** What a Vm keeps for its scripts (HostState.scripts). */
ScriptsState :: struct {
    /** Every open script's record, by id: made by new_script, removed by close_script. */
    records : maps.HashMap[u64, ptr[mut ScriptRecord], maps.hash_integer[u64]],
    /** The last script id given; ids start at 1. */
    last_script : u64,
    /** The last token id given; ids start at 1. */
    last_token : u64,
    /**
     * The scripts waiting on each tag, for the tags some script awaits: the keys are copies from the Vm's allocator.
     */
    tags : maps.HashMap[string, TagWaiters, maps.hash_string],
    /**
     * A registry reference to the mail table: the values posted to tokens before their scripts awaited them.
     * LUA_NOREF until open_scripts_state makes it, so close_scripts_state is safe after an open_vm that failed earlier.
     */
    mail : i32 = lua.LUA_NOREF,
    /** The record of the script run is resuming; null between runs. */
    running : ptr[mut ScriptRecord]?,
    /** Why the running script last yielded. */
    yield_kind : YieldKind,
    /**
     * The running script's reserve (the file's comment): the state's budget at or under it means the budget is spent.
     */
    reserve : i64,
    /** The ScriptContext pushed around each run; here so that it outlives the run's frame, as a context's data must. */
    context : ScriptContext,
}

/**
 * The host's handle to a script: what run, close_script and new_token take. Owned: close_script ends it, closing
 * the thread; dropping it (drop_script) closes it too, reporting a failing __close to context.logger. A Script must
 * be closed before its Vm (close_vm asserts it).
 */
Script :: struct #owned(drop_script) {
    record : ptr[mut ScriptRecord],
}

/**
 * A script's failure: Lua's message and the thread's traceback, as a HostError has them, and where it was raised.
 * Owned: release_script_failure gives the strings back.
 */
ScriptFailure :: struct #owned(release_script_failure) #unrestricted {
    kind : HostErrorKind,
    /** Lua's message, as HostError.message: "name:line: text" for an error raised in Lua code with a position. */
    message : string,
    /** "stack traceback:" and the thread's frames when it failed, as luaL_traceback writes them; "" without memory. */
    traceback : string,
    /**
     * The innermost Lua function's place when it was raised, "name:line" (the script's chunk name and the line), or
     * "" when no Lua function was running (a failure of the host's before the script ran).
     */
    where : string,
    /** Where the strings came from. */
    allocator : runtime.Allocator,
}

/** Gives back failure's strings. */
release_script_failure :: fn(failure : ScriptFailure) {
    strings.free_string(failure.message, failure.allocator)
    strings.free_string(failure.traceback, failure.allocator)
    strings.free_string(failure.where, failure.allocator)
    compiler.forget(failure)
}

/** What a run came to. Owned when it holds values, a tag or a failure: release_step gives them back. */
Step :: union {
    /** The script awaits this token, which has no value yet; it runs again once post gives it one. */
    Awaiting(Token),
    /** The script awaits the tag (a copy of its name); it runs again once post_tag reaches it. */
    AwaitingTag(StringCopy),
    /** The budget is spent; the next run goes on where it stopped. */
    OutOfBudget,
    /** The script called coroutine.yield on its own thread, with these values; the next run goes on, giving it none. */
    Yielded(Value[..]),
    /** The script returned these values. */
    Finished(Value[..]),
    /** The script raised an error nothing caught; its to-be-closed variables are still open until close_script. */
    Failed(ScriptFailure),
}

/** Gives back what step holds. */
release_step :: fn(step #escaping : Step) {
    held := step
    match compiler.take(&held) {
        case AwaitingTag(name) => release_string_copy(name)
        case Yielded(values) => release_values(values)
        case Finished(values) => release_values(values)
        case Failed(failure) => release_script_failure(failure)
        case _ => {}
    }
}

/** A Yielded step holding values. */
yielded_step :: fn(values #escaping : Value[..]) -> Step {
    held := values
    return .Yielded(compiler.take(&held)) // Hemera: a union literal doesn't move an owner (hemera_issues)
}

/** A Finished step holding values. */
finished_step :: fn(values #escaping : Value[..]) -> Step {
    held := values
    return .Finished(compiler.take(&held)) // Hemera: a union literal doesn't move an owner (hemera_issues)
}

/** open_scripts_state's step: the token metatable and the mail table, the latter pinned in the registry. */
open_scripts_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    _ = lua.luaL_newmetatable(L, TOKEN_TYPE_NAME)?
    lua.lua_pushboolean(L, 0)
    lua.lua_setfield(L, -2, "__metatable")? // scripts can't read or change it
    lua.lua_pushcfunction(L, token_eq)
    lua.lua_setfield(L, -2, "__eq")?
    lua.lua_pushcfunction(L, token_tostring)
    lua.lua_setfield(L, -2, "__tostring")?
    lua.lua_pop(L, 1)?
    lua.lua_createtable(L, 0, 0)?
    cast[ptr[mut i32]](data)^ = lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)?
    return .Ok
}

/** Sets up vm's HostState.scripts: no scripts, the token metatable, the mail table. An error fails open_vm. */
open_scripts_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    host := vm.host
    host.scripts = ScriptsState.{
        mail = lua.LUA_NOREF,
        yield_kind = .Plain,
        context = ScriptContext.{vm = &host.vm, thread = null, script = null, app = host.app},
    }
    mail : i32 = lua.LUA_NOREF
    protected(vm.L, open_scripts_step, cast[rawptr](&mail), host.allocator)?
    host.scripts.mail = mail
    return .Ok
}

/**
 * Releases what vm's HostState.scripts holds; close_vm calls it before the Lua state closes. Every Script must have
 * been closed (asserted): a Script outliving its Vm is a bug, as a Ref is.
 */
close_scripts_state :: fn(vm : ptr[mut Vm]) {
    host := vm.host
    state := &host.scripts
    assert(state.records.count == 0, "a Script outlived its Vm: every Script is closed before close_vm")
    push_context closing (allocator = host.allocator) {
        maps.map_free(&state.records)
        at : usize = 0
        loop {
            entry := maps.map_next(&state.tags, &at) or_break
            strings.free_string(entry.key)
        }
        maps.map_free(&state.tags)
    }
    if state.mail >= 0 {
        match lua.luaL_unref(vm.L, lua.LUA_REGISTRYINDEX, state.mail) {
            case Ok => {}
            case Error(thrown) => lua.Thrown_release(thrown) // Unreachable: unref allocates nothing
        }
        state.mail = lua.LUA_NOREF
    }
}

/** new_script's request, through the protected step. */
NewScriptRequest :: struct #scoped {
    function : ptr[Ref],
    arguments : Value[],
    /** The thread made, left on the main thread's top. */
    thread : ptr[mut lua.lua_State]?,
}

/** new_script's step on the main thread: a thread, left on top, with the function and arguments on its stack. */
new_script_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[mut NewScriptRequest]](data)
    arguments := request.arguments
    count := cast[i32](arguments.count)
    lua.luaL_checkstack(L, count + 2, "too many arguments")?
    thread := lua.lua_newthread(L)?
    request.thread = thread
    push_ref(L, request.function)
    for index in 0..<arguments.count {
        push_value(L, &arguments[index])?
    }
    lua.luaL_checkstack(thread, count + 1, "too many arguments")?
    lua.lua_xmove(L, thread, count + 1)
    return .Ok
}

/**
 * Makes a script that will call function with arguments, starting at its first run. Nothing runs yet.
 *
 * @param function The script's body: a function (a loaded chunk, or one from function_named), or a value with
 *     __call. Not kept: the script's thread holds the value.
 * @param arguments What the body is called with, in order; copied into Lua, so the caller keeps them.
 * @param allocator Where an error's copies come from.
 * @return The script, the caller's to close (close_script); a Memory error when the thread or its record don't fit.
 */
new_script :: fn(
    vm : ptr[mut Vm],
    function : ptr[Ref],
    arguments : Value[] = Value.[],
    allocator := context.allocator
) -> Result[Script, HostError] {
    host := vm.host
    L := vm.L
    base := lua.lua_gettop(L)
    request := NewScriptRequest.{function = function, arguments = arguments, thread = null}
    protected(L, new_script_step, cast[rawptr](&request), allocator, base)?
    defer restore_top(L, base)
    thread := lua.lua_tothread(L, -1) or_else {
        return .Error(make_host_error(.Runtime, "no thread was made", "", allocator))
    }
    pin := new_ref(L, -1, allocator)?
    record, failure :: runtime.new_aligned(ScriptRecord, align_of(ScriptRecord), host.allocator)
    if failure != null {
        release_ref(pin)
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    state := &host.scripts
    id := state.last_script + 1
    record^ = ScriptRecord.{
        host = host,
        id = id,
        thread = thread,
        pin = pin,
        status = .Ready,
        nargs = cast[i32](arguments.count),
        awaited = 0,
        tag = "",
        tag_previous = 0,
        tag_next = 0,
    }
    grown : runtime.AllocatorError? = null
    push_context adding (allocator = host.allocator) {
        grown = maps.map_try_put(&state.records, id, record)
    }
    if grown != null {
        release_ref(compiler.take(&record.pin))
        runtime.free_aligned(record, align_of(ScriptRecord), host.allocator)
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    state.last_script = id
    script := Script.{record = record}
    return .Ok(compiler.take(&script)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/** script's id in its Vm: from 1, never reused, the one its tokens name. */
script_id :: fn(script : ptr[Script]) -> u64 {
    return script.record.id
}

/** Where script is (ScriptStatus). */
script_status :: fn(script : ptr[Script]) -> ScriptStatus {
    return script.record.status
}

/** Whether script can run (Ready): run would resume it rather than give back what it's waiting on. */
is_runnable :: fn(script : ptr[Script]) -> bool {
    return script.record.status == .Ready
}

/** How many of vm's open scripts can run (Ready). */
runnable_count :: fn(vm : ptr[mut Vm]) -> usize {
    count : usize = 0
    at : usize = 0
    loop {
        entry := maps.map_next(&vm.host.scripts.records, &at) or_break
        if entry.value^.status == .Ready {
            count += 1
        }
    }
    return count
}

/**
 * Runs script till it yields, waits, returns or fails, or its budget is spent.
 *
 * A script awaiting a token or tag that has no value yet isn't resumed: run gives back what it awaits. Around the
 * resume, a ScriptContext (vm, the thread, the record, the app) is pushed for the host functions it calls.
 *
 * @param budget The steps it may take (the file's comment: instructions and library steps), 1 or more (less counts
 *     as 1); null for no limit, which only trusted scripts should get.
 * @param allocator Where the Step's values and copies come from.
 * @return What it came to (Step), the caller's to release (release_step). A script that's Finished or Failed gives
 *     Failed, "cannot resume dead script"; so does a run while another script runs (from a host function), "cannot
 *     run a script while another runs", which leaves both as they were.
 */
run :: fn(vm : ptr[mut Vm], script : ptr[Script], budget : i64?, allocator := context.allocator) -> Step {
    record := script.record
    host := record.host
    assert(host == vm.host, "a Script run in another Vm")
    state := &host.scripts
    thread := record.thread
    if record.status == .AwaitingToken {
        return .Awaiting(Token.{id = record.awaited, script = record.id})
    }
    if record.status == .AwaitingTag {
        match strings.clone(record.tag, allocator) {
            case Ok(text) => return .AwaitingTag(StringCopy.{text = text, allocator = allocator})
            case Error(_) => return failed_step(.Memory, "not enough memory", allocator)
        }
    }
    if state.running is_some {
        return failed_step(.Runtime, "cannot run a script while another runs", allocator)
    }
    if record.status != .Ready {
        return failed_step(.Runtime, "cannot resume dead script", allocator)
    }
    L := vm.L
    if budget is_some {
        steps := budget or_else 1
        if steps < 1 {
            steps = 1
        }
        reserve := if steps > BUDGET_RESERVE_MIN { steps } else { BUDGET_RESERVE_MIN }
        state.reserve = reserve
        lua.lua_setbudget(L, steps + reserve)
        slice := if steps < cast[i64](BUDGET_SLICE) { cast[i32](steps) } else { BUDGET_SLICE }
        lua.lua_sethook(thread, budget_hook, lua.LUA_MASKCOUNT, slice)
    }
    else {
        state.reserve = 0
        lua.lua_setbudget(L, lua.LUA_NOBUDGET)
        lua.lua_sethook(thread, null, 0, 0)
    }
    nargs := record.nargs
    record.nargs = 0
    record.status = .Running
    state.running = record
    state.yield_kind = .Plain
    state.context = ScriptContext.{vm = &host.vm, thread = thread, script = cast[rawptr](record), app = host.app}
    nresults : i32 = 0
    status : i32 = lua.LUA_ERRRUN
    node := runtime.extension_node(&state.context)
    push_context running (extensions = &node) {
        match lua.lua_resume(thread, null, nargs, &nresults) {
            case Ok(result) => status = result
            case Error(thrown) => {
                lua.Thrown_release(thrown)
                status = LUA_RAISED
            }
        }
    }
    state.running = null
    state.context.thread = null
    state.context.script = null
    lua.lua_setbudget(L, lua.LUA_NOBUDGET)
    if status == lua.LUA_YIELD {
        kind := state.yield_kind
        if kind == .Budget {
            record.status = .Ready
            return .OutOfBudget
        }
        if kind == .Await {
            // await set the status to AwaitingToken or AwaitingTag, and yielded nothing
            return run(vm, script, budget, allocator)
        }
        record.status = .Ready
        match read_results(thread, nresults, allocator) {
            case Ok(values) => return yielded_step(values)
            case Error(error) => return failed_from(error, allocator)
        }
    }
    if status == lua.LUA_OK {
        record.status = .Finished
        match read_results(thread, nresults, allocator) {
            case Ok(values) => return finished_step(values)
            case Error(error) => return failed_from(error, allocator)
        }
    }
    record.status = .Failed
    if status == LUA_RAISED {
        return failed_step(.Runtime, "a raise passed through to the thread's base level", allocator)
    }
    return failure_of(vm, thread, status, allocator)
}

/**
 * The count results on top of thread, as Values, popped.
 *
 * @return The values, the caller's; a Memory error when one has no memory (they're popped either way).
 */
read_results :: fn(
    thread : ptr[mut lua.lua_State],
    count : i32,
    allocator : runtime.Allocator
) -> Result[Value[..], HostError] {
    top := lua.lua_gettop(thread)
    values := read_values(thread, top - count + 1, allocator)
    restore_top(thread, top - count)
    return values
}

/** A string copy from allocator: text's; "" when there's no memory for it. */
copy_or_empty :: fn(text : string, allocator : runtime.Allocator) -> string {
    match strings.clone(text, allocator) {
        case Ok(copy) => return copy
        case Error(_) => return ""
    }
}

/** A Failed step of kind with message, no traceback and no place. */
failed_step :: fn(kind : HostErrorKind, message : string, allocator : runtime.Allocator) -> Step {
    return .Failed(
        ScriptFailure.{
            kind = kind,
            message = copy_or_empty(message, allocator),
            traceback = "",
            where = "",
            allocator = allocator,
        }
    )
}

/** A Failed step from a HostError of the host's own (reading results): its kind, message and traceback. */
failed_from :: fn(error : HostError, allocator : runtime.Allocator) -> Step {
    kind := error.kind
    message := copy_or_empty(error.message, allocator)
    traceback := copy_or_empty(error.traceback, allocator)
    release_host_error(error)
    return .Failed(
        ScriptFailure.{kind = kind, message = message, traceback = traceback, where = "", allocator = allocator}
    )
}

/** luaL_traceback's request, through the protected step. */
TracebackRequest :: struct #scoped {
    thread : ptr[mut lua.lua_State],
}

/** failure_of's step on the main thread: the dead thread's traceback, pushed. */
traceback_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[TracebackRequest]](data)
    lua.luaL_traceback(L, request.thread, null, 0)?
    return .Ok
}

/**
 * The Failed step for thread, dead with status and its error object on top: Lua's message (error_at), the thread's
 * traceback at the error (a dead thread's CallInfos stay as they were when it died), and where (innermost_place).
 * The error object is popped.
 */
failure_of :: fn(
    vm : ptr[mut Vm],
    thread : ptr[mut lua.lua_State],
    status : i32,
    allocator : runtime.Allocator
) -> Step {
    error := error_at(thread, -1, status, allocator)
    restore_top(thread, -2)
    kind := error.kind
    message := copy_or_empty(error.message, allocator)
    release_host_error(error)
    place : u8[80]
    count := innermost_place(thread, &place)
    where := if count == 0 { "" } else { copy_or_empty(string_of(&place[0], count), allocator) }
    L := vm.L
    base := lua.lua_gettop(L)
    request := TracebackRequest.{thread = thread}
    traceback := ""
    match protected(L, traceback_step, cast[rawptr](&request), allocator, base) {
        case Ok => traceback = copy_or_empty(lua_string_at(L, -1), allocator)
        case Error(traceback_error) => release_host_error(traceback_error) // no memory: no traceback
    }
    restore_top(L, base)
    return .Failed(
        ScriptFailure.{kind = kind, message = message, traceback = traceback, where = where, allocator = allocator}
    )
}

/**
 * Writes "short_src:line" of the innermost Lua function on thread's stack (a dead thread's too: its CallInfos stay)
 * into place, cut to fit.
 *
 * @return The bytes written; 0 when no Lua function with a line is on the stack.
 */
innermost_place :: fn(thread : ptr[mut lua.lua_State], place : ptr[mut u8[80]]) -> usize {
    level : i32 = 0
    ar : lua.lua_Debug
    loop {
        if lua.lua_getstack(thread, level, &ar) == 0 {
            return 0
        }
        got : i32 = 0
        match lua.lua_getinfo(thread, "Sl", &ar) {
            case Ok(result) => got = result
            case Error(thrown) => lua.Thrown_release(thrown)
        }
        if got != 0 && ar.currentline > 0 {
            break
        }
        level += 1
    }
    count : usize = 0
    for b in ar.short_src {
        if b == 0 || count >= place.count {
            break
        }
        place[count] = b
        count += 1
    }
    digits : u8[12]
    n : usize = 0
    line := ar.currentline
    loop #at_least_once {
        if n < digits.count {
            digits[n] = cast[u8]('0') + cast[u8](line % 10)
            n += 1
        }
        line /= 10
    }
    while line > 0
    if count < place.count {
        place[count] = cast[u8](':')
        count += 1
    }
    loop {
        if n == 0 || count >= place.count {
            break
        }
        n -= 1
        place[count] = digits[n]
        count += 1
    }
    return count
}

/**
 * The budget's count hook (LUA_MASKCOUNT, every slice instructions) on a script's thread and the coroutines it makes
 * (lua_newthread copies the hook): charges the slice to the state's budget. Once only the reserve is left, it yields
 * the script's own thread where it can (OutOfBudget); elsewhere it lets the code go on on the reserve, and raises
 * "budget exceeded" once that's spent. With no budget (LUA_NOBUDGET: a coroutine resumed outside a budgeted run) it
 * does nothing.
 */
budget_hook :: fn(L : ptr[mut lua.lua_State], ar : ptr[mut lua.lua_Debug]) -> Result[void, lua.Thrown] {
    budget := lua.lua_getbudget(L)
    if budget < 0 {
        return .Ok
    }
    left := budget - cast[i64](lua.lua_gethookcount(L))
    if left < 0 {
        left = 0
    }
    lua.lua_setbudget(L, left)
    state := &host_of(L).scripts
    if left > state.reserve {
        return .Ok
    }
    running := state.running or_return .Ok
    if running.thread == L && lua.lua_isyieldable(L) != 0 {
        state.yield_kind = .Budget
        _ = lua.lua_yield(L, 0)?
        return .Ok
    }
    if left > 0 {
        return .Ok
    }
    lua.luaL_where(L, 0)?
    _ = lua.lua_pushstring(L, "budget exceeded")?
    lua.lua_concat(L, 2)?
    _ = lua.lua_error(L)?
    return .Ok
}

/** A token's userdata: what a script holds (lua_host.Token). */
TokenData :: struct {
    id : u64,
    script : u64,
}

/**
 * Pushes token onto L's stack as a new userdata of the token metatable (TOKEN_TYPE_NAME). For a host function (an
 * action giving a script a token): raises a memory error as any push.
 */
push_token :: fn(L : ptr[mut lua.lua_State], token : Token) -> Result[void, lua.Thrown] {
    room := lua.lua_newuserdatauv(L, size_of(TokenData), 0)?
    if room.count == 0 || room.count < size_of(TokenData) {
        _ = lua.luaL_error(L, "not enough memory")? // Unreachable: the userdata has the size asked
        return .Ok
    }
    data := cast[ptr[mut TokenData]](cast[rawptr](&room[0]))
    data^ = TokenData.{id = token.id, script = token.script}
    lua.luaL_setmetatable(L, TOKEN_TYPE_NAME)?
    return .Ok
}

/** The token at index of L's stack, or null when the value there isn't one. */
token_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[Token?, lua.Thrown] {
    p := lua.luaL_testudata(L, index, TOKEN_TYPE_NAME)?
    if p == null {
        return .Ok(null)
    }
    data := cast[ptr[TokenData]](p)
    return .Ok(Token.{id = data.id, script = data.script})
}

/** The tokens' __eq: two userdata of the same token are equal. */
token_eq :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    a := token_at(L, 1)?
    b := token_at(L, 2)?
    same := a is_some && b is_some && (a or_else Token.{}).id == (b or_else Token.{}).id
    lua.lua_pushboolean(L, if same { 1 } else { 0 })
    return .Ok(1)
}

/** The tokens' __tostring: "token <id>". */
token_tostring :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    found := token_at(L, 1)?
    token := found or_else Token.{}
    _ = lua.lua_pushfstring(L, "token %I", cast[lua.lua_Integer](token.id))?
    return .Ok(1)
}

/**
 * Makes a token for script: a value it can await once, which post gives a value. Its mailbox keeps the token till
 * the script awaits it (or closes).
 *
 * @return The token; a Memory error when the mailbox can't grow.
 */
new_token :: fn(vm : ptr[mut Vm], script : ptr[Script], allocator := context.allocator) -> Result[Token, HostError] {
    return new_token_for(vm, script.record, allocator)
}

/** new_token's work, for the record of a script. */
new_token_for :: fn(
    vm : ptr[mut Vm],
    record : ptr[mut ScriptRecord],
    allocator : runtime.Allocator
) -> Result[Token, HostError] {
    host := record.host
    assert(host == vm.host, "a Script of another Vm")
    state := &host.scripts
    id := state.last_token + 1
    grown : runtime.AllocatorError? = null
    push_context adding (allocator = host.allocator) {
        grown = maps.map_try_put(&record.tokens, id, false)
    }
    if grown != null {
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    state.last_token = id
    return .Ok(Token.{id = id, script = record.id})
}

/**
 * A host function giving the running script a fresh token (new_token): `local t = token()`, which the script can
 * pass to the host (an action) and later await. Raises "no script is running" outside a run, and a memory error.
 */
token_function :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    host := host_of(L)
    record := host.scripts.running or_else {
        return lua.luaL_error(L, "no script is running")
    }
    match new_token_for(&host.vm, record, host.allocator) {
        case Ok(token) => push_token(L, token)?
        case Error(error) => {
            release_host_error(error)
            return lua.luaL_error(L, "not enough memory")
        }
    }
    return .Ok(1)
}

/** What post did with its value. */
Posted :: enum {
    /** The script was waiting on the token: it has the value, and is runnable. */
    Delivered,
    /** The script wasn't waiting on it yet: the value waits in its mailbox, and await will return it at once. */
    Held,
}

/** post's mail request, through the protected step: mail[token] = the value. */
MailRequest :: struct #scoped {
    mail : i32,
    token : u64,
    value : ptr[Value],
}

/** Stores the request's value in the mail table, under the token's id. */
mail_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[MailRequest]](data)
    lua.luaL_checkstack(L, 2, "no room")?
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](request.mail))
    push_value(L, request.value)?
    lua.lua_rawseti(L, -2, cast[lua.lua_Integer](request.token))?
    lua.lua_pop(L, 1)?
    return .Ok
}

/**
 * Gives token its value: the script awaiting it gets it, or, before it awaits, its mailbox keeps it. A token takes
 * one value.
 *
 * @param value Copied into Lua; the caller keeps it.
 * @param allocator Where an error's copies come from.
 * @return What was done with it; a Runtime error when token's script is closed, the token was already awaited, or it
 *     already has a value; a Memory error when the value doesn't fit (nothing changes then).
 */
post :: fn(
    vm : ptr[mut Vm],
    token : Token,
    value : ptr[Value],
    allocator := context.allocator
) -> Result[Posted, HostError] {
    host := vm.host
    state := &host.scripts
    record := maps.map_get(&state.records, token.script) or_else {
        return .Error(make_host_error(.Runtime, "the token's script is closed", "", allocator))
    }
    posted := maps.map_get(&record.tokens, token.id) or_else {
        return .Error(make_host_error(.Runtime, "the token was awaited already, or isn't its script's", "", allocator))
    }
    if posted {
        return .Error(make_host_error(.Runtime, "the token has a value already", "", allocator))
    }
    if record.status == .AwaitingToken && record.awaited == token.id {
        push_values(vm, record.thread, view_of(value, 1), allocator)?
        _ = maps.map_remove(&record.tokens, token.id)
        record.awaited = 0
        record.nargs = 1
        record.status = .Ready
        return .Ok(.Delivered)
    }
    L := vm.L
    request := MailRequest.{mail = state.mail, token = token.id, value = value}
    protected(L, mail_step, cast[rawptr](&request), allocator, lua.lua_gettop(L))?
    push_context marking (allocator = host.allocator) {
        maps.map_put(&record.tokens, token.id, true) // the key is there: nothing grows
    }
    return .Ok(.Held)
}

/**
 * Gives every script awaiting the tag named name the value, each its own copy in Lua, and makes them runnable. A
 * script that isn't waiting on it yet doesn't get it: tags aren't kept.
 *
 * @param value Copied into Lua for each script; the caller keeps it.
 * @param allocator Where an error's copies come from.
 * @return How many scripts got it; a Memory error when a copy doesn't fit, after those already reached got theirs (the
 *     rest still wait).
 */
post_tag :: fn(
    vm : ptr[mut Vm],
    name : string,
    value : ptr[Value],
    allocator := context.allocator
) -> Result[usize, HostError] {
    host := vm.host
    state := &host.scripts
    waiters := maps.map_get(&state.tags, name) or_else {
        return .Ok(0)
    }
    count : usize = 0
    id := waiters.first
    loop {
        if id == 0 {
            break
        }
        record := maps.map_get(&state.records, id) or_break
        next := record.tag_next
        push_values(vm, record.thread, view_of(value, 1), allocator)?
        unlink_tag(state, record)
        record.nargs = 1
        record.status = .Ready
        count += 1
        id = next
    }
    return .Ok(count)
}

/**
 * Takes record off its tag's waiting list, freeing the tag's name when no one waits on it any more; record's tag is
 * then "".
 */
unlink_tag :: fn(state : ptr[mut ScriptsState], record : ptr[mut ScriptRecord]) {
    host := record.host
    waiters := maps.map_get_pointer(&state.tags, record.tag) or_else {
        record.tag = ""
        return void
    }
    if record.tag_previous == 0 {
        waiters.first = record.tag_next
    }
    else {
        match maps.map_get(&state.records, record.tag_previous) {
            case Some(previous) => previous.tag_next = record.tag_next
            case None => {}
        }
    }
    if record.tag_next == 0 {
        waiters.last = record.tag_previous
    }
    else {
        match maps.map_get(&state.records, record.tag_next) {
            case Some(next) => next.tag_previous = record.tag_previous
            case None => {}
        }
    }
    if waiters.first == 0 {
        name := waiters.name
        push_context removing (allocator = host.allocator) {
            _ = maps.map_remove(&state.tags, name)
        }
        strings.free_string(name, host.allocator)
    }
    record.tag = ""
    record.tag_previous = 0
    record.tag_next = 0
}

/**
 * Puts record at the end of the waiting list of the tag named name, copying the name for the tags map when it's the
 * first waiter. Raises a memory error.
 */
link_tag :: fn(
    L : ptr[mut lua.lua_State],
    state : ptr[mut ScriptsState],
    record : ptr[mut ScriptRecord],
    name : string
) -> Result[void, lua.Thrown] {
    host := record.host
    match maps.map_get_pointer(&state.tags, name) {
        case Some(waiters) => {
            match maps.map_get(&state.records, waiters.last) {
                case Some(last) => last.tag_next = record.id
                case None => {}
            }
            record.tag_previous = waiters.last
            record.tag_next = 0
            waiters.last = record.id
            record.tag = waiters.name
            return .Ok
        }
        case None => {}
    }
    key := copy_or_empty(name, host.allocator)
    if key.count != name.count {
        _ = lua.luaL_error(L, "not enough memory")?
        return .Ok
    }
    grown : runtime.AllocatorError? = null
    push_context adding (allocator = host.allocator) {
        grown = maps.map_try_put(&state.tags, key, TagWaiters.{first = record.id, last = record.id, name = key})
    }
    if grown != null {
        strings.free_string(key, host.allocator)
        _ = lua.luaL_error(L, "not enough memory")?
        return .Ok
    }
    record.tag = key
    record.tag_previous = 0
    record.tag_next = 0
    return .Ok
}

/** await's step for a token posted early: pushes mail[token] and clears it. */
take_mail :: fn(L : ptr[mut lua.lua_State], mail : i32, token : u64) -> Result[void, lua.Thrown] {
    lua.luaL_checkstack(L, 3, "no room")?
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](mail))
    _ = lua.lua_rawgeti(L, -1, cast[lua.lua_Integer](token))
    lua.lua_pushnil(L)
    lua.lua_rawseti(L, -3, cast[lua.lua_Integer](token))?
    lua.lua_remove(L, -2)?
    return .Ok
}

/**
 * The host function scripts wait with: `local v = await(token)` or `local v = await("tag.name")`. On the script's own
 * thread it yields the script to the host till the token (post) or the tag (post_tag) has a value, and returns it; a
 * token posted before the await returns its value at once, without yielding. A token can be awaited once, by the
 * script it was made for.
 *
 * Anywhere else (in a coroutine the script made) it yields that coroutine to its resumer with its arguments, as
 * coroutine.yield does: the host never sees it. Outside any script it raises "attempt to yield from outside a
 * coroutine", and where the script can't yield (a Lua function a library function calls, such as a table.sort
 * comparator) "attempt to yield across a C-call boundary".
 *
 * Raises "bad argument #1 to 'await' (token or tag name expected, got ...)" for anything else, and an error for a
 * token of another script ("await: the token belongs to another script") or one already awaited ("await: the token
 * was awaited already").
 */
await :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    host := host_of(L)
    state := &host.scripts
    running := state.running or_else {
        return lua.lua_yield(L, lua.lua_gettop(L))
    }
    if running.thread != L {
        return lua.lua_yield(L, lua.lua_gettop(L))
    }
    found := token_at(L, 1)?
    if found is_some {
        token := found or_else Token.{}
        if token.script != running.id {
            return lua.luaL_error(L, "await: the token belongs to another script")
        }
        posted := maps.map_get(&running.tokens, token.id) or_else {
            return lua.luaL_error(L, "await: the token was awaited already")
        }
        if posted {
            take_mail(L, state.mail, token.id)?
            _ = maps.map_remove(&running.tokens, token.id)
            return .Ok(1)
        }
        if lua.lua_isyieldable(L) == 0 {
            return lua.lua_yield(L, 0) // raises why it can't
        }
        running.status = .AwaitingToken
        running.awaited = token.id
        state.yield_kind = .Await
        return lua.lua_yield(L, 0)
    }
    if lua.lua_type(L, 1) != lua.LUA_TSTRING {
        return lua.luaL_typeerror(L, 1, "token or tag name")
    }
    if lua.lua_isyieldable(L) == 0 {
        return lua.lua_yield(L, 0) // raises why it can't
    }
    link_tag(L, state, running, lua_string_at(L, 1))?
    running.status = .AwaitingTag
    state.yield_kind = .Await
    return lua.lua_yield(L, 0)
}

/** The status lua_closethread gave thread as a result: an error with the message closing raised. */
close_result :: fn(
    thread : ptr[mut lua.lua_State],
    status : i32,
    allocator : runtime.Allocator
) -> Result[void, HostError] {
    if status == lua.LUA_OK {
        return .Ok
    }
    if status == LUA_RAISED {
        return .Error(make_host_error(.Runtime, "a raise passed through to the thread's base level", "", allocator))
    }
    error := error_at(thread, -1, status, allocator)
    return .Error(compiler.take(&error)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/**
 * Closes script: its thread's pending to-be-closed variables are closed (lua_closethread, as coroutine.close), its
 * mailbox's values dropped, and its tokens and the thread freed. A post to its tokens afterwards is an error.
 *
 * Not from inside the script's own run (asserted): a host function the script calls can't close it; close it once run
 * has returned.
 *
 * @param allocator Where an error's copies come from.
 * @return An error raised by a __close (the rest are still closed, as lua_closethread does); the script is closed
 *     either way.
 */
close_script :: fn(script : Script, allocator := context.allocator) -> Result[void, HostError] {
    record := script.record
    compiler.forget(script)
    host := record.host
    state := &host.scripts
    vm := &host.vm
    assert(record.status != .Running, "a script closed from inside its own run: close it once run returns")
    status : i32 = lua.LUA_OK
    match lua.lua_closethread(record.thread, vm.L) {
        case Ok(result) => status = result
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            status = LUA_RAISED
        }
    }
    result := close_result(record.thread, status, allocator)
    if record.status == .AwaitingTag {
        unlink_tag(state, record)
    }
    // the mailbox: drop the values posted early
    L := vm.L
    at : usize = 0
    loop {
        entry := maps.map_next(&record.tokens, &at) or_break
        if entry.value^ {
            _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](state.mail))
            lua.lua_pushnil(L)
            match lua.lua_rawseti(L, -2, cast[lua.lua_Integer](entry.key)) {
                case Ok => {}
                case Error(thrown) => lua.Thrown_release(thrown) // Unreachable: clearing a key allocates nothing
            }
            restore_top(L, -2)
        }
    }
    push_context closing (allocator = host.allocator) {
        maps.map_free(&record.tokens)
        _ = maps.map_remove(&state.records, record.id)
    }
    release_ref(compiler.take(&record.pin))
    runtime.free_aligned(record, align_of(ScriptRecord), host.allocator)
    return result
}

/** Script's release when dropped: close_script, a failing __close logged to context.logger as a warning. */
drop_script :: fn(script : Script) {
    match close_script(script) {
        case Ok => {}
        case Error(error) => {
            runtime.log_warn("closing a Lua script: %", error.message)
            release_host_error(error)
        }
    }
}

/*
 * Where a script starts (proposal 4, "goto"): at a label of its chunk, or at a function it defines.
 */

/** Lua's reserved words, which can't be a label's name. */
LUA_RESERVED_WORDS :: string.[
    "and", "break", "do", "else", "elseif", "end", "false", "for", "function", "global", "goto", "if", "in",
    "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while"
]

/** Whether text is a Lua name (letters, digits and '_', not starting with a digit) and no reserved word. */
is_lua_name :: fn(text : string) -> bool {
    bytes := string_bytes(text)
    if bytes.count == 0 {
        return false
    }
    for b, index in bytes {
        letter := (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || b == '_'
        digit := b >= '0' && b <= '9'
        if !letter && !(digit && index > 0) {
            return false
        }
    }
    for word in LUA_RESERVED_WORDS {
        if word == text {
            return false
        }
    }
    return true
}

/**
 * Compiles source as load_text does, but starting at its label `::label::`: the chunk runs as if `goto label` came
 * first, on the first line, so line numbers stay the source's. Lua's rules for goto hold: the label must be visible
 * at the chunk's top level (not inside a block or function), and the jump may not enter the scope of a local, so the
 * locals declared before the label at top level make it a syntax error ("jumps into the scope of local").
 *
 * @param label The label's name: a Lua name, not a reserved word.
 * @param env The chunk's _ENV, as load_text's; null for the global table.
 * @param allocator Where the text put together and an error's copies come from.
 * @return The function, pinned; a Syntax error for a label that isn't a name, or isn't there ("no visible label"), or
 *     the source's own; a Memory error.
 */
load_text_at :: fn(
    vm : ptr[mut Vm],
    source : string,
    name : string,
    label : string,
    env : ptr[Ref]? = null,
    allocator := context.allocator
) -> Result[Ref, HostError] {
    if !is_lua_name(label) {
        return .Error(make_host_error(.Syntax, "not a label's name", "", allocator))
    }
    head := "goto "
    count := head.count + label.count + 1 + source.count
    text, failure :: runtime.new_array(u8, count, allocator)
    if failure != null {
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    defer runtime.free_array(text, allocator)
    at : usize = 0
    for piece in string.[head, label, ";", source] {
        for b in string_bytes(piece) {
            if at < text.count {
                text[at] = b
                at += 1
            }
        }
    }
    return load_text(vm, bytes_string(text), name, env, allocator)
}

/** function_named's request, through the protected step. */
NamedRequest :: struct #scoped {
    table : ptr[Ref],
    path : string,
    /** The value found's type. */
    kind : i32,
}

/** function_named's step: the value at the request's path, left on top. */
named_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[mut NamedRequest]](data)
    lua.luaL_checkstack(L, 2, "no room")?
    push_ref(L, request.table)
    bytes := string_bytes(request.path)
    start : usize = 0
    for index in 0..=bytes.count {
        if index == bytes.count || bytes[index] == '.' {
            if lua.lua_type(L, -1) == lua.LUA_TNIL {
                break
            }
            if start <= index && index <= bytes.count {
                _ = lua.lua_getfield(L, -1, bytes_string(bytes[start..<index]))?
                lua.lua_remove(L, -2)?
            }
            start = index + 1
        }
    }
    request.kind = lua.lua_type(L, -1)
    return .Ok
}

/**
 * The function at path in table: a name ("main"), or names through nested tables ("dialog.intro"), each read as
 * `t.name` reads it (__index included), for new_script to start at (proposal 4: starting "by naming a function").
 * Typically table is a chunk's env after the chunk ran and defined its functions.
 *
 * @param table A table (or any value indexing works on).
 * @param allocator Where an error's copies come from.
 * @return The function, pinned; a Runtime error "no function <path>" when the value there isn't a function (nil
 *     along the way included), or what an __index raised; a Memory error.
 */
function_named :: fn(
    vm : ptr[mut Vm],
    table : ptr[Ref],
    path : string,
    allocator := context.allocator
) -> Result[Ref, HostError] {
    L := vm.L
    base := lua.lua_gettop(L)
    request := NamedRequest.{table = table, path = path, kind = lua.LUA_TNIL}
    protected(L, named_step, cast[rawptr](&request), allocator, base)?
    defer restore_top(L, base)
    if request.kind != lua.LUA_TFUNCTION {
        message : u8[120]
        count : usize = 0
        for piece in string.["no function ", path] {
            for b in string_bytes(piece) {
                if count < message.count {
                    message[count] = b
                    count += 1
                }
            }
        }
        return .Error(make_host_error(.Runtime, string_of(&message[0], count), "", allocator))
    }
    return new_ref(L, -1, allocator)
}

/** token_of's request, through the protected step. */
TokenOfRequest :: struct #scoped {
    value : ptr[Value],
    token : Token?,
}

/** token_of's step: the value pushed and read as a token. */
token_of_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[mut TokenOfRequest]](data)
    lua.luaL_checkstack(L, 1, "no room")?
    push_value(L, request.value)?
    request.token = token_at(L, -1)?
    return .Ok
}

/**
 * The token a Value holds: a Ref to a token's userdata (a script's `token()`, given to the host as an action's
 * argument or a yielded value).
 *
 * @return The token; null when value isn't one (or there's no memory to look).
 */
token_of :: fn(vm : ptr[mut Vm], value : ptr[Value]) -> Token? {
    L := vm.L
    base := lua.lua_gettop(L)
    request := TokenOfRequest.{value = value, token = null}
    match protected(L, token_of_step, cast[rawptr](&request), context.allocator, base) {
        case Ok => {}
        case Error(error) => release_host_error(error)
    }
    restore_top(L, base)
    return request.token
}
