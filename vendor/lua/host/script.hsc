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
 * The Vm owns its scripts; the host names one by a ScriptId, a plain value (an index and a generation) that goes
 * stale once its script is closed: every function taking one checks it, and refuses a stale one. A script is a thread
 * made with lua_newthread on the Vm's main thread, pinned in the registry, its function and arguments on its stack
 * until the first run. Suspended, it's only heap data in the Lua state (its stack and CallInfos) and a small record in
 * the host (ScriptRecord, in pages the Vm keeps), with no Hemera frame anywhere, so it can wait forever and costs about
 * a kilobyte. close_vm closes the scripts still open.
 *
 * The ready queue. The scripts that can run (Ready) are queued in the order they became ready: new_script, a post
 * delivering a token's value, a post_tag waking its waiters, and a run ending in OutOfBudget or a plain yield put the
 * script at the end. The host drains it with first_ready and run (runnable_count says how many), so it never scans
 * the scripts that wait.
 *
 * Budgets (budget.hsc). run(vm, script, budget) runs the script under a budget of `budget` steps, its own thread the
 * budget's yielder: once the budget is spent the script is yielded where it can be, and run reports OutOfBudget; the
 * next run goes on from the very instruction it stopped at, inside metamethods, pcall and to-be-closed variables
 * alike. close_script runs the script's pending __close handlers under a budget too (CLOSE_BUDGET by default), where
 * nothing can yield.
 *
 * Awaits. `await(token)` and `await("tag")` (await, a host function the host puts where scripts see it) yield the
 * script until the host posts a value (post, post_tag), which await then returns. A token is made for one script
 * (token(), or new_token_here in a host function) and is a userdata the script holds; a value posted before the
 * script awaits it waits in the token, so it's never lost while the script can still await it. A token's state lives
 * in Lua, under the memory cap: once the script drops the token (it's collected), the token and any value posted to it
 * are gone, and a post to it is refused. A tag is a name every script awaiting it gets the next post_tag's value
 * under; a post_tag reaches only the scripts waiting on the tag at the moment it's posted, and isn't kept for a script
 * that awaits it later.
 *
 * What a run gives the host is bounded: a Step's values take at most STEP_STRING_BYTES of string copies (a longer
 * string comes back as a Ref, its bytes staying in Lua), and its values array at most a Value per slot of the
 * thread's stack, which the cap bounds; an error message is cut to STEP_STRING_BYTES; a tag's name is at most
 * MAX_TAG_BYTES. The host's own memory per script is its ScriptRecord (size_of(ScriptRecord) bytes, in pages).
 */

/** The budget close_script gives a script's __close handlers by default, in steps (plus the reserve, as a run's). */
CLOSE_BUDGET : i64 : 100000

/**
 * The most bytes of string copies one Step holds: its values' strings together, and a failure's message on its own. A
 * value string that would go past it comes back as a Ref to the Lua string; a longer message is cut.
 */
STEP_STRING_BYTES : usize : 1048576

/** The longest tag name await takes, in bytes. */
MAX_TAG_BYTES : usize : 256

/** How many script records one page holds: the Vm allocates records a page at a time. */
SCRIPT_PAGE : u32 : 64

/** The name of the tokens' metatable in the registry, and their __name in messages. */
TOKEN_TYPE_NAME :: "lua_host.Token"

/**
 * A script of a Vm, as the host names it: a plain value, copied freely. It's good from new_script until close_script;
 * after that it's stale, and every function refuses it (a slot's generation changes when its script closes, so a new
 * script in the same slot has another id; a slot reused 2^32 times wraps). ScriptId.{} is never a script. Ids of two
 * Vms can be equal: an id is only meaningful with its own Vm.
 */
ScriptId :: struct {
    /** The script's slot in its Vm. */
    index : u32,
    /** The slot's generation when the script was made: from 1. */
    generation : u32,
}

/** Where a script is. */
ScriptStatus :: enum {
    /**
     * It can run: it hasn't started, ran out of budget, yielded, or has the value it awaited. It's in the ready queue.
     */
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
 * A token: what a script awaits a single value on. Unique per token made, never reused within its Vm, and belonging
 * to the one script it was made for. A plain value naming the token, whose state is in Lua (the file's comment).
 */
Token :: struct #unrestricted {
    /** The Vm's HostState: a token is refused by any other Vm. Null only in Token.{}, which is no token. */
    vm : ptr[mut HostState]?,
    /** The token's id in its Vm, from 1. */
    id : u64,
    /** The script it belongs to. */
    script : ScriptId,
}

/** Why a running script last yielded, other than for its budget: set by await, read by run. */
YieldKind :: enum {
    /** coroutine.yield on the script's own thread, or nothing yet. */
    Plain,
    /** await, on a token or a tag. */
    Await,
}

/**
 * What the host keeps for one script, in a page of the Vm's (ScriptsState.pages), so its address is stable while the
 * script is open (ScriptContext.script points at it). A free slot has no thread.
 */
ScriptRecord :: struct #unrestricted {
    /** The script's thread; null while the slot is free. */
    thread : ptr[mut lua.lua_State]?,
    /** The tag it awaits, while AwaitingTag: its TagWaiters' name, valid while it's waiting; "" otherwise. */
    tag : string,
    /** The token it awaits, while AwaitingToken; 0 otherwise. */
    awaited : u64,
    /** The registry reference pinning thread. */
    pin : i32,
    /** The slot's generation: the ScriptId's; bumped when the script closes. */
    generation : u32,
    /** The values on thread's top for the next resume: the arguments at first, then 1 for a delivered value. */
    nargs : i32,
    /** The previous and next script awaiting the same tag, as slot index + 1; 0 at either end. */
    tag_previous : u32,
    tag_next : u32,
    /**
     * The previous and next script in the ready queue, as slot index + 1; 0 at either end. A free slot's ready_next is
     * the next free slot.
     */
    ready_previous : u32,
    ready_next : u32,
    status : ScriptStatus,
    /** Whether it's in the ready queue (exactly while Ready). */
    queued : bool,
}

/** A page of script records, allocated whole from the Vm's allocator and never moved. */
ScriptPage :: struct #unrestricted {
    records : ScriptRecord[SCRIPT_PAGE],
}

/** A tag's waiting list: the first script waiting and the last, where new waiters go, as slot index + 1; its name. */
TagWaiters :: struct {
    first : u32,
    last : u32,
    /** The tag's name: the same copy as its key in ScriptsState.tags, from the Vm's allocator. */
    name : string,
}

/** What a Vm keeps for its scripts (HostState.scripts). */
ScriptsState :: struct {
    /** The record pages: slot i is pages[i / SCRIPT_PAGE].records[i % SCRIPT_PAGE]. Each from the Vm's allocator. */
    pages : ptr[mut ScriptPage][..],
    /** The slots handed out so far (the rest of the last page is unused). */
    count : u32,
    /** The first free slot, as index + 1; 0 when none is free. */
    free : u32,
    /** How many scripts are open. */
    open : usize,
    /** The ready queue's first and last script, as slot index + 1; 0 when it's empty. */
    ready_first : u32,
    ready_last : u32,
    /** How many scripts are in the ready queue. */
    ready_count : usize,
    /** The last token id given; ids start at 1. */
    last_token : u64,
    /**
     * The scripts waiting on each tag, for the tags some script awaits: the keys are copies from the Vm's allocator.
     */
    tags : maps.HashMap[string, TagWaiters, maps.hash_string],
    /**
     * A registry reference to the tokens table: token id to the token's userdata, its values weak, so a token the
     * script dropped leaves it when collected. LUA_NOREF until open_scripts_state makes it.
     */
    tokens : i32 = lua.LUA_NOREF,
    /** The script run (or close_script) is resuming or closing, as slot index + 1; 0 between them. */
    running : u32,
    /** Why the running script last yielded, when not for its budget. */
    yield_kind : YieldKind,
    /** The ScriptContext pushed around each run; here so that it outlives the run's frame, as a context's data must. */
    context : ScriptContext,
}

/**
 * A script's failure: Lua's message and the thread's traceback, as a HostError has them, and where it was raised.
 * Owned: release_script_failure gives the strings back.
 */
ScriptFailure :: struct #owned(release_script_failure) #unrestricted {
    kind : HostErrorKind,
    /**
     * Lua's message, as HostError.message: "name:line: text" for an error raised in Lua code with a position. Cut to
     * STEP_STRING_BYTES bytes (possibly inside a UTF-8 sequence).
     */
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
    /**
     * The script called coroutine.yield on its own thread, with these values (bounded: the file's comment); the next
     * run goes on, giving it none.
     */
    Yielded(Value[..]),
    /** The script returned these values (bounded: the file's comment). */
    Finished(Value[..]),
    /**
     * The script raised an error nothing caught; its to-be-closed variables are still open until close_script, which
     * closes them with this error.
     */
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

/** A step as a successful Result. */
ok_step :: fn(step #escaping : Step) -> Result[Step, HostError] {
    held := step
    return .Ok(compiler.take(&held)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/** open_scripts_state's step: the token metatable, and the tokens table, its reference into data (an i32). */
open_scripts_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    lua.luaL_checkstack(L, 3, "no room")?
    _ = lua.luaL_newmetatable(L, TOKEN_TYPE_NAME)?
    lua.lua_pushboolean(L, 0)
    lua.lua_setfield(L, -2, "__metatable")? // scripts can't read or change it
    lua.lua_pushcfunction(L, token_tostring)
    lua.lua_setfield(L, -2, "__tostring")?
    lua.lua_pop(L, 1)?
    lua.lua_createtable(L, 0, 0)?
    lua.lua_createtable(L, 0, 1)?
    _ = lua.lua_pushstring(L, "v")?
    lua.lua_setfield(L, -2, "__mode")?
    _ = lua.lua_setmetatable(L, -2)?
    cast[ptr[mut i32]](data)^ = lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)?
    return .Ok
}

/** Sets up vm's HostState.scripts: no scripts, the token metatable, the tokens table. An error fails open_vm. */
open_scripts_state :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    host := vm.host
    host.scripts = ScriptsState.{
        tokens = lua.LUA_NOREF,
        yield_kind = .Plain,
        context = ScriptContext.{vm = &host.vm, thread = null, script = null, app = host.app},
    }
    tokens : i32 = lua.LUA_NOREF
    protected(vm.L, open_scripts_step, cast[rawptr](&tokens), host.allocator)?
    host.scripts.tokens = tokens
    return .Ok
}

/**
 * Closes the scripts of vm still open, as drop_script does (each __close under CLOSE_BUDGET, a failure logged to
 * context.logger as a warning), and releases what HostState.scripts holds. close_vm calls it first, before the other
 * parts close and before the Lua state does; not from inside a run (asserted). Safe after an open_vm that failed
 * before open_scripts_state.
 */
close_scripts_state :: fn(vm : ptr[mut Vm]) {
    host := vm.host
    state := &host.scripts
    assert(state.running == 0, "close_vm from inside a script's run")
    index : u32 = 0
    loop {
        if index >= state.count {
            break
        }
        record := record_at(state, index)
        if record.thread is_some {
            drop_script(vm, ScriptId.{index = index, generation = record.generation})
        }
        index += 1
    }
    for page in state.pages {
        runtime.free_aligned(page, align_of(ScriptPage), host.allocator)
    }
    push_context closing (allocator = host.allocator) {
        runtime.array_free(&state.pages)
        at : usize = 0
        loop {
            entry := maps.map_next(&state.tags, &at) or_break
            strings.free_string(entry.key)
        }
        maps.map_free(&state.tags)
    }
    state.count = 0
    state.free = 0
    if state.tokens >= 0 {
        match lua.luaL_unref(vm.L, lua.LUA_REGISTRYINDEX, state.tokens) {
            case Ok => {}
            case Error(thrown) => lua.Thrown_release(thrown) // Unreachable: unref allocates nothing
        }
        state.tokens = lua.LUA_NOREF
    }
}

/** The record of slot index, which must be below state.count. */
record_at :: fn(state : ptr[mut ScriptsState], index : u32) -> ptr[mut ScriptRecord] {
    page_index := cast[usize](index / SCRIPT_PAGE)
    slot := cast[usize](index % SCRIPT_PAGE)
    // Bounds: index is below state.count, so its page was allocated
    assert(page_index < state.pages.count && slot < cast[usize](SCRIPT_PAGE), "a script slot past the pages")
    page := state.pages[page_index]
    return &page.records[slot]
}

/** The record of the open script id names; null when id is stale (closed) or no script's. */
find_record :: fn(state : ptr[mut ScriptsState], id : ScriptId) -> ptr[mut ScriptRecord]? {
    if id.generation == 0 || id.index >= state.count {
        return null
    }
    record := record_at(state, id.index)
    if record.thread is_none || record.generation != id.generation {
        return null
    }
    return record
}

/** record's thread: the record must be an open script's. */
thread_of :: fn(record : ptr[ScriptRecord]) -> ptr[mut lua.lua_State] {
    return bit_cast[ptr[mut lua.lua_State]](record.thread)
}

/** The error for a ScriptId that names no open script. */
no_script_error :: fn(allocator : runtime.Allocator) -> HostError {
    return make_host_error(.Runtime, "no such script: it's closed, or not this Vm's", "", allocator)
}

/**
 * A free slot for a new script, its record's generation kept (1 for a new slot); null when a new page or the pages
 * array has no memory. The record's other fields are the caller's to set.
 */
take_slot :: fn(state : ptr[mut ScriptsState], allocator : runtime.Allocator) -> u32? {
    if state.free != 0 {
        index := state.free - 1
        state.free = record_at(state, index).ready_next
        return index
    }
    if state.count % SCRIPT_PAGE == 0 {
        page, failure :: runtime.new_aligned(ScriptPage, align_of(ScriptPage), allocator)
        if failure != null {
            return null
        }
        grown : runtime.AllocatorError? = null
        push_context adding (allocator = allocator) {
            grown = runtime.array_try_add(&state.pages, page)
        }
        if grown != null {
            runtime.free_aligned(page, align_of(ScriptPage), allocator)
            return null
        }
    }
    index := state.count
    state.count += 1
    record_at(state, index).generation = 1
    return index
}

/** Gives slot index back: its record is free (no thread), its generation bumped so its old ScriptId is stale. */
free_slot :: fn(state : ptr[mut ScriptsState], index : u32) {
    record := record_at(state, index)
    record.thread = null
    record.status = .Finished
    record.tag = ""
    record.generation += 1
    if record.generation == 0 {
        record.generation = 1
    }
    record.ready_next = state.free
    state.free = index + 1
}

/** Puts slot index at the end of the ready queue (it must not be in it). */
ready_push :: fn(state : ptr[mut ScriptsState], index : u32) {
    record := record_at(state, index)
    record.queued = true
    record.ready_next = 0
    record.ready_previous = state.ready_last
    if state.ready_last == 0 {
        state.ready_first = index + 1
    }
    else {
        record_at(state, state.ready_last - 1).ready_next = index + 1
    }
    state.ready_last = index + 1
    state.ready_count += 1
}

/** Takes slot index out of the ready queue, if it's in it. */
ready_remove :: fn(state : ptr[mut ScriptsState], index : u32) {
    record := record_at(state, index)
    if !record.queued {
        return void
    }
    if record.ready_previous == 0 {
        state.ready_first = record.ready_next
    }
    else {
        record_at(state, record.ready_previous - 1).ready_next = record.ready_next
    }
    if record.ready_next == 0 {
        state.ready_last = record.ready_previous
    }
    else {
        record_at(state, record.ready_next - 1).ready_previous = record.ready_previous
    }
    record.ready_previous = 0
    record.ready_next = 0
    record.queued = false
    state.ready_count -= 1
}

/** Makes slot index Ready, with nargs values on its thread for the next resume, at the end of the ready queue. */
make_ready :: fn(state : ptr[mut ScriptsState], index : u32, nargs : i32) {
    record := record_at(state, index)
    record.nargs = nargs
    record.status = .Ready
    if !record.queued {
        ready_push(state, index)
    }
}

/** new_script's request, through the protected step. */
NewScriptRequest :: struct #scoped {
    function : ptr[Ref],
    arguments : Value[],
    /** The registry reference pinning the thread made. */
    pin : i32,
}

/**
 * new_script's step on the main thread: a thread with the function and arguments on its stack, pinned in the
 * registry.
 */
new_script_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[mut NewScriptRequest]](data)
    arguments := request.arguments
    count := cast[i32](arguments.count)
    lua.luaL_checkstack(L, count + 2, "too many arguments")?
    thread := lua.lua_newthread(L)?
    push_ref(L, request.function)
    for index in 0..<arguments.count {
        push_value(L, &arguments[index])?
    }
    lua.luaL_checkstack(thread, count + 1, "too many arguments")?
    lua.lua_xmove(L, thread, count + 1)
    request.pin = lua.luaL_ref(L, lua.LUA_REGISTRYINDEX)? // pops the thread
    return .Ok
}

/**
 * Makes a script that will call function with arguments, starting at its first run; it's Ready, at the end of the
 * ready queue. Nothing runs yet. Allowed from a host function, during another script's run.
 *
 * @param function The script's body: a function (a loaded chunk, or one from function_named), or a value with
 *     __call. Not kept: the script's thread holds the value.
 * @param arguments What the body is called with, in order; copied into Lua, so the caller keeps them.
 * @param allocator Where an error's copies come from.
 * @return The script's id, good until close_script (or close_vm); a Memory error when the thread or its record don't
 *     fit.
 */
new_script :: fn(
    vm : ptr[mut Vm],
    function : ptr[Ref],
    arguments : Value[] = Value.[],
    allocator := context.allocator
) -> Result[ScriptId, HostError] {
    host := vm.host
    state := &host.scripts
    L := vm.L
    index := take_slot(state, host.allocator) or_else {
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    base := lua.lua_gettop(L)
    request := NewScriptRequest.{function = function, arguments = arguments, pin = lua.LUA_NOREF}
    match protected(L, new_script_step, cast[rawptr](&request), allocator, base) {
        case Ok => {}
        case Error(error) => {
            free_slot(state, index)
            return failed[ScriptId](error)
        }
    }
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](request.pin))
    thread := lua.lua_tothread(L, -1)
    restore_top(L, base)
    record := record_at(state, index)
    record.thread = thread
    record.pin = request.pin
    record.awaited = 0
    record.tag = ""
    record.tag_previous = 0
    record.tag_next = 0
    record.queued = false
    state.open += 1
    make_ready(state, index, cast[i32](arguments.count))
    return .Ok(ScriptId.{index = index, generation = record.generation})
}

/** Where the script id names is (ScriptStatus); null when id is stale. */
script_status :: fn(vm : ptr[mut Vm], id : ScriptId) -> ScriptStatus? {
    record := find_record(&vm.host.scripts, id) or_return null
    return record.status
}

/** Whether the script id names can run (Ready): run would resume it. False for a stale id. */
is_runnable :: fn(vm : ptr[mut Vm], id : ScriptId) -> bool {
    record := find_record(&vm.host.scripts, id) or_return false
    return record.status == .Ready
}

/** How many of vm's scripts can run (Ready): the ready queue's length. */
runnable_count :: fn(vm : ptr[mut Vm]) -> usize {
    return vm.host.scripts.ready_count
}

/**
 * The first script of the ready queue: the one ready the longest. It stays in the queue until run resumes it; a run
 * that ends Ready again (OutOfBudget, a plain yield) puts it at the end, so running first_ready again and again goes
 * round the ready scripts in turn.
 *
 * @return Its id; null when no script is ready.
 */
first_ready :: fn(vm : ptr[mut Vm]) -> ScriptId? {
    state := &vm.host.scripts
    if state.ready_first == 0 {
        return null
    }
    index := state.ready_first - 1
    return ScriptId.{index = index, generation = record_at(state, index).generation}
}

/** How many scripts of vm are open: made and not yet closed. */
script_count :: fn(vm : ptr[mut Vm]) -> usize {
    return vm.host.scripts.open
}

/** The script being run or closed now (seen from a host function it calls); null between runs. */
running_script :: fn(vm : ptr[mut Vm]) -> ScriptId? {
    state := &vm.host.scripts
    if state.running == 0 {
        return null
    }
    index := state.running - 1
    return ScriptId.{index = index, generation = record_at(state, index).generation}
}

/** The token the script id names awaits (AwaitingToken); null when it awaits none, or id is stale. */
script_awaited_token :: fn(vm : ptr[mut Vm], id : ScriptId) -> Token? {
    record := find_record(&vm.host.scripts, id) or_return null
    if record.status != .AwaitingToken {
        return null
    }
    return Token.{vm = vm.host, id = record.awaited, script = id}
}

/**
 * The tag the script id names awaits (AwaitingTag): a view of the Vm's copy of its name, good until the script stops
 * waiting on it (a post_tag reaching it, or close_script); null when it awaits none, or id is stale.
 */
script_awaited_tag :: fn(vm : ptr[mut Vm], id : ScriptId) -> string? {
    record := find_record(&vm.host.scripts, id) or_return null
    if record.status != .AwaitingTag {
        return null
    }
    return record.tag
}

/** A token a script holds and hasn't awaited yet (script_pending_tokens). */
PendingToken :: struct #unrestricted {
    token : Token,
    /** Whether it has a value posted, waiting for the await. */
    posted : bool,
}

/** script_pending_tokens' request, through the protected step. */
PendingRequest :: struct #scoped {
    host      : ptr[mut HostState],
    script    : ScriptId,
    out       : ptr[mut PendingToken[..]],
    allocator : runtime.Allocator,
}

/** script_pending_tokens' step: walks the tokens table, adding the script's to the request's array. */
pending_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[PendingRequest]](data)
    lua.luaL_checkstack(L, 3, "no room")?
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](request.host.scripts.tokens))
    lua.lua_pushnil(L)
    loop {
        if lua.lua_next(L, -2)? == 0 {
            break
        }
        raw := lua.lua_touserdata(L, -1)
        if raw != null {
            token_data := cast[ptr[TokenData]](raw)
            if token_data.script == request.script && token_data.state != .Taken {
                pending := PendingToken.{
                    token = Token.{vm = host_of(L), id = token_data.id, script = token_data.script},
                    posted = token_data.state == .Posted,
                }
                failure : runtime.AllocatorError? = null
                push_context adding (allocator = request.allocator) {
                    failure = runtime.array_try_add(request.out, pending)
                }
                if failure != null {
                    _ = lua.luaL_error(L, "not enough memory")?
                }
            }
        }
        lua.lua_pop(L, 1)?
    }
    lua.lua_pop(L, 1)?
    return .Ok
}

/**
 * Adds to tokens the tokens the script id names holds and hasn't awaited, in no particular order: what an inspector
 * shows. A token the script dropped may still be listed until the collector clears it.
 *
 * @param tokens Where they're added; grown from allocator when it has no allocator yet.
 * @param allocator Where the array grows from, and an error's copies.
 * @return A Runtime error for a stale id; a Memory error when the array can't grow (those added so far stay).
 */
script_pending_tokens :: fn(
    vm : ptr[mut Vm],
    id : ScriptId,
    tokens : ptr[mut PendingToken[..]],
    allocator := context.allocator
) -> Result[void, HostError] {
    if find_record(&vm.host.scripts, id) is_none {
        return .Error(no_script_error(allocator))
    }
    L := vm.L
    request := PendingRequest.{host = vm.host, script = id, out = tokens, allocator = allocator}
    protected(L, pending_step, cast[rawptr](&request), allocator, lua.lua_gettop(L))?
    return .Ok
}

/**
 * Runs the script id names till it yields, waits, returns or fails, or its budget is spent.
 *
 * A script awaiting a token or tag that has no value yet isn't resumed: run gives back what it awaits. Around the
 * resume, a ScriptContext (vm, the thread, the record, the app) is pushed for the host functions it calls. The script
 * leaves the ready queue, and goes back to its end when the run ends Ready (OutOfBudget, Yielded).
 *
 * @param budget The steps it may take (budget.hsc: instructions, library steps and allocation), 1 or more (less
 *     counts as 1, more than BUDGET_STEPS_MAX as that); null for no limit, which only trusted scripts should get.
 * @param allocator Where the Step's values and copies, and an error's, come from.
 * @return What it came to (Step), the caller's to release (release_step). An error, with nothing changed, for a stale
 *     id (Runtime), a run while a script runs (from a host function: Runtime, "cannot run a script while another
 *     runs"), and a Finished or Failed script (Runtime, "cannot resume dead script"). A Memory error when the
 *     results don't fit in the host: the script is then as the run left it (Finished, or Ready after a yield), its
 *     values dropped.
 */
run :: fn(vm : ptr[mut Vm], id : ScriptId, budget : i64?, allocator := context.allocator) -> Result[Step, HostError] {
    host := vm.host
    state := &host.scripts
    record := find_record(state, id) or_else {
        return .Error(no_script_error(allocator))
    }
    if record.status == .AwaitingToken {
        return .Ok(.Awaiting(Token.{vm = host, id = record.awaited, script = id}))
    }
    if record.status == .AwaitingTag {
        return awaiting_tag_step(record.tag, allocator)
    }
    if state.running != 0 {
        return .Error(make_host_error(.Runtime, "cannot run a script while another runs", "", allocator))
    }
    if record.status != .Ready {
        return .Error(make_host_error(.Runtime, "cannot resume dead script", "", allocator))
    }
    thread := thread_of(record)
    ready_remove(state, id.index)
    nargs := record.nargs
    record.nargs = 0
    record.status = .Running
    state.running = id.index + 1
    state.yield_kind = .Plain
    state.context = ScriptContext.{vm = &host.vm, thread = thread, script = cast[rawptr](record), app = host.app}
    nresults : i32 = 0
    status : i32 = lua.LUA_ERRRUN
    start_budget(vm, thread, budget, true)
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
    end_budget(vm, thread)
    out_of_budget := take_budget_yield(vm)
    state.running = 0
    state.context.thread = null
    state.context.script = null
    if status == lua.LUA_YIELD {
        if out_of_budget {
            make_ready(state, id.index, 0)
            return .Ok(.OutOfBudget)
        }
        if state.yield_kind == .Await {
            // await set the status to AwaitingToken or AwaitingTag, and yielded nothing
            if record.status == .AwaitingToken {
                return .Ok(.Awaiting(Token.{vm = host, id = record.awaited, script = id}))
            }
            return awaiting_tag_step(record.tag, allocator)
        }
        make_ready(state, id.index, 0)
        values := read_results(thread, nresults, allocator)?
        return ok_step(yielded_step(values))
    }
    if status == lua.LUA_OK {
        record.status = .Finished
        values := read_results(thread, nresults, allocator)?
        return ok_step(finished_step(values))
    }
    record.status = .Failed
    if status == LUA_RAISED {
        return ok_step(failed_step(.Runtime, "a raise passed through to the thread's base level", allocator))
    }
    return ok_step(failure_of(vm, thread, status, allocator))
}

/** An AwaitingTag step with a copy of name. */
awaiting_tag_step :: fn(name : string, allocator : runtime.Allocator) -> Result[Step, HostError] {
    match strings.clone(name, allocator) {
        case Ok(text) => return .Ok(.AwaitingTag(StringCopy.{text = text, allocator = allocator}))
        case Error(_) => return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
}

/**
 * The count results on top of thread (finished, or suspended in a yield), as Values, popped: strings copied up to
 * STEP_STRING_BYTES in all, the rest of them and every other non-plain value as Refs.
 *
 * @return The values, the caller's; a Memory error when one has no memory (they're popped either way).
 */
read_results :: fn(
    thread : ptr[mut lua.lua_State],
    count : i32,
    allocator : runtime.Allocator
) -> Result[Value[..], HostError] {
    top := lua.lua_gettop(thread)
    defer restore_top(thread, top - count)
    /*
     * The values may lie past the frame's top (a finished thread's base frame has LUA_MINSTACK slots): room above
     * them makes every index valid, and gives new_ref its slot.
     */
    if !has_room(thread, lua.LUA_MINSTACK) {
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    values : Value[..]
    match read_bounded(thread, top - count + 1, top, &values, allocator) {
        case Ok => {}
        case Error(error) => {
            release_values(values)
            return failed[Value[..]](error)
        }
    }
    return .Ok(compiler.take(&values)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/** read_results' work: the values from first to top of L added to values, strings copied up to STEP_STRING_BYTES. */
read_bounded :: fn(
    L : ptr[mut lua.lua_State],
    first : i32,
    top : i32,
    values : ptr[mut Value[..]],
    allocator : runtime.Allocator
) -> Result[void, HostError] {
    if top < first {
        return .Ok
    }
    reserved : runtime.AllocatorError? = null
    push_context reading (allocator = allocator) {
        reserved = runtime.array_try_reserve(values, cast[usize](top - first + 1))
    }
    if reserved != null {
        return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
    }
    copied : usize = 0
    index := first
    loop {
        if index > top {
            break
        }
        as_ref := false
        if lua.lua_type(L, index) == lua.LUA_TSTRING {
            length := cast[usize](lua.lua_rawlen(L, index))
            if length > STEP_STRING_BYTES - copied {
                as_ref = true
            }
            else {
                copied += length
            }
        }
        if as_ref {
            ref := new_ref(L, index, allocator)?
            value := value_of_ref(compiler.take(&ref))
            runtime.array_add(values, compiler.take(&value)) // within the capacity reserved: no allocation
        }
        else {
            value := read_value(L, index, allocator)?
            runtime.array_add(values, compiler.take(&value)) // within the capacity reserved: no allocation
        }
        index += 1
    }
    return .Ok
}

/** A Ref Value holding ref. */
value_of_ref :: fn(ref #escaping : Ref) -> Value {
    held := ref
    return .Ref(compiler.take(&held)) // Hemera: a union literal doesn't move an owner (hemera_issues)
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
 * The Failed step for thread, dead with status and its error object on top: Lua's message (cut to
 * STEP_STRING_BYTES), the thread's traceback at the error (a dead thread's CallInfos stay as they were when it died),
 * and where (innermost_place). The error object stays on the thread, for close_script to close its to-be-closed
 * variables with, as coroutine.close does.
 */
failure_of :: fn(
    vm : ptr[mut Vm],
    thread : ptr[mut lua.lua_State],
    status : i32,
    allocator : runtime.Allocator
) -> Step {
    kind := error_kind(status)
    message := ""
    if lua.lua_type(thread, -1) == lua.LUA_TSTRING {
        text := string_bytes(lua_string_at(thread, -1))
        if text.count > STEP_STRING_BYTES {
            text = text[..<STEP_STRING_BYTES]
        }
        message = copy_or_empty(bytes_string(text), allocator)
    }
    else {
        error := error_at(thread, -1, status, allocator)
        message = copy_or_empty(error.message, allocator)
        release_host_error(error)
    }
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

/** Where a token is: waiting for its value or its await, holding a posted value, or done (awaited, or given). */
TokenState :: enum {
    Pending,
    Posted,
    Taken,
}

/**
 * A token's userdata: what a script holds (lua_host.Token), one per token, kept in the tokens table (weakly) while
 * pending or posted. Its user value 1 is the posted value, while Posted.
 */
TokenData :: struct {
    id : u64,
    script : ScriptId,
    state : TokenState,
}

/**
 * For a host function running in a script's run (an action giving the script something to await, as ui.ask): makes
 * a token for the running script and pushes its userdata onto L's stack, which the host function gives the script
 * (it must reach the script: a token nothing in Lua holds is dropped). The host posts to it (post) once it has the
 * value. Also what `token()` does.
 *
 * Raises "no script is running" outside a run (in close_script's __close handlers it makes a token of the closing
 * script, which no post reaches); raises a memory error.
 *
 * @return The token, also on top of L.
 */
new_token_here :: fn(L : ptr[mut lua.lua_State]) -> Result[Token, lua.Thrown] {
    host := host_of(L)
    state := &host.scripts
    if state.running == 0 {
        _ = lua.luaL_error(L, "no script is running")?
        return .Ok(Token.{}) // Unreachable: luaL_error raises
    }
    index := state.running - 1
    script := ScriptId.{index = index, generation = record_at(state, index).generation}
    id := state.last_token + 1
    state.last_token = id // spent even when what follows raises: no two userdata share an id
    lua.luaL_checkstack(L, 3, "no room")?
    room := lua.lua_newuserdatauv(L, size_of(TokenData), 1)?
    if room.count == 0 || room.count < size_of(TokenData) {
        _ = lua.luaL_error(L, "not enough memory")? // Unreachable: the userdata has the size asked
        return .Ok(Token.{})
    }
    data := cast[ptr[mut TokenData]](cast[rawptr](&room[0]))
    data^ = TokenData.{id = id, script = script, state = .Pending}
    lua.luaL_setmetatable(L, TOKEN_TYPE_NAME)?
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](state.tokens))
    lua.lua_pushvalue(L, -2)
    lua.lua_rawseti(L, -2, cast[lua.lua_Integer](id))?
    lua.lua_pop(L, 1)?
    return .Ok(Token.{vm = host, id = id, script = script})
}

/**
 * Pushes token's userdata onto L's stack (for a host function, or a converter giving a token back to a script).
 * Raises for a token of another Vm, and for one that's no longer pending or posted (awaited, or dropped by its
 * script and collected).
 */
push_token :: fn(L : ptr[mut lua.lua_State], token : Token) -> Result[void, lua.Thrown] {
    host := host_of(L)
    if token.vm != host {
        _ = lua.luaL_error(L, "a token of another Vm")?
        return .Ok
    }
    lua.luaL_checkstack(L, 2, "no room")?
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](host.scripts.tokens))
    kind := lua.lua_rawgeti(L, -1, cast[lua.lua_Integer](token.id))
    lua.lua_remove(L, -2)?
    if kind != lua.LUA_TUSERDATA {
        lua.lua_pop(L, 1)?
        _ = lua.luaL_error(L, "the token was awaited already, or dropped")?
    }
    return .Ok
}

/** The token at index of L's stack, or null when the value there isn't one. */
token_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[Token?, lua.Thrown] {
    p := lua.luaL_testudata(L, index, TOKEN_TYPE_NAME)?
    if p == null {
        return .Ok(null)
    }
    data := cast[ptr[TokenData]](p)
    return .Ok(Token.{vm = host_of(L), id = data.id, script = data.script})
}

/** The tokens' __tostring: "token <id>". */
token_tostring :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    found := token_at(L, 1)?
    token := found or_else Token.{}
    _ = lua.lua_pushfstring(L, "token %I", cast[lua.lua_Integer](token.id))?
    return .Ok(1)
}

/**
 * A host function giving the running script a fresh token (new_token_here): `local t = token()`, which the script can
 * pass to the host (an action, or a yield) and later await. Raises "no script is running" outside a run, and a memory
 * error.
 */
token_function :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    _ = new_token_here(L)?
    return .Ok(1)
}

/** What post did with its value. */
Posted :: enum {
    /** The script was waiting on the token: it has the value, and is runnable (at the end of the ready queue). */
    Delivered,
    /** The script wasn't waiting on it yet: the value waits in the token, and await will return it at once. */
    Held,
}

/** post's lookup, through the protected step. */
TokenLookup :: struct #scoped {
    tokens : i32,
    id : u64,
    /** The token's data, while its userdata is on the stack; null when the token isn't in the table. */
    data : ptr[mut TokenData]?,
}

/** Pushes the token's userdata from the tokens table (nil when it isn't there), and finds its data. */
find_token_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[mut TokenLookup]](data)
    lua.luaL_checkstack(L, 3, "no room")?
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](request.tokens))
    kind := lua.lua_rawgeti(L, -1, cast[lua.lua_Integer](request.id))
    lua.lua_remove(L, -2)?
    if kind == lua.LUA_TUSERDATA {
        request.data = cast[ptr[mut TokenData]](lua.lua_touserdata(L, -1))
    }
    return .Ok
}

/** post's hold request, through the protected step: the value, set as the user value of the token on top. */
HoldRequest :: struct #scoped {
    value : ptr[Value],
}

/** Sets the request's value as user value 1 of the userdata on top. */
hold_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[HoldRequest]](data)
    lua.luaL_checkstack(L, 1, "no room")?
    push_value(L, request.value)?
    _ = lua.lua_setiuservalue(L, -2, 1)
    return .Ok
}

/** Takes token id out of the tokens table of L's state (nothing allocated). L needs 2 free slots. */
forget_token :: fn(L : ptr[mut lua.lua_State], tokens : i32, id : u64) {
    _ = lua.lua_rawgeti(L, lua.LUA_REGISTRYINDEX, cast[lua.lua_Integer](tokens))
    lua.lua_pushnil(L)
    match lua.lua_rawseti(L, -2, cast[lua.lua_Integer](id)) {
        case Ok => {}
        case Error(thrown) => lua.Thrown_release(thrown) // Unreachable: clearing a key allocates nothing
    }
    restore_top(L, -2)
}

/**
 * Gives token its value: the script awaiting it gets it, or, before it awaits, the token keeps it till the await. A
 * token takes one value.
 *
 * @param value Copied into Lua; the caller keeps it.
 * @param allocator Where an error's copies come from.
 * @return What was done with it; a Runtime error, with nothing changed, for a token of another Vm, a token whose
 *     script is closed or has ended (Finished or Failed), one already awaited or dropped by its script, or one with a
 *     value already; a Memory error when the value doesn't fit (nothing changes then).
 */
post :: fn(
    vm : ptr[mut Vm],
    token : Token,
    value : ptr[Value],
    allocator := context.allocator
) -> Result[Posted, HostError] {
    host := vm.host
    state := &host.scripts
    if token.vm != host {
        return .Error(make_host_error(.Runtime, "a token of another Vm", "", allocator))
    }
    record := find_record(state, token.script) or_else {
        return .Error(make_host_error(.Runtime, "the token's script is closed", "", allocator))
    }
    if record.status == .Finished || record.status == .Failed {
        return .Error(make_host_error(.Runtime, "the token's script has ended", "", allocator))
    }
    L := vm.L
    base := lua.lua_gettop(L)
    lookup := TokenLookup.{tokens = state.tokens, id = token.id, data = null}
    protected(L, find_token_step, cast[rawptr](&lookup), allocator, base)?
    defer restore_top(L, base)
    data := lookup.data or_else {
        return .Error(make_host_error(.Runtime, "the token was awaited already, or dropped", "", allocator))
    }
    if data.state != .Pending {
        return .Error(make_host_error(.Runtime, "the token has a value already", "", allocator))
    }
    if record.status == .AwaitingToken && record.awaited == token.id {
        push_values(vm, thread_of(record), view_of(value, 1), allocator)?
        data.state = .Taken
        forget_token(L, state.tokens, token.id)
        record.awaited = 0
        make_ready(state, token.script.index, 1)
        return .Ok(.Delivered)
    }
    request := HoldRequest.{value = value}
    protected(L, hold_step, cast[rawptr](&request), allocator, base + 1)?
    data.state = .Posted
    return .Ok(.Held)
}

/**
 * Gives every script awaiting the tag named name the value, each its own copy in Lua, and makes them runnable (at
 * the end of the ready queue, in the order they began waiting). A tag reaches only the scripts waiting on it at the
 * moment it's posted: unlike a token's post, which waits in the token for the await, a tag isn't kept for a script
 * that awaits it later.
 *
 * @param value Copied into Lua for each script; the caller keeps it.
 * @param woken Where the ids of the scripts woken are added, in order; null for none. Grown (from its own allocator,
 *     or the context's when it has none) before any script is woken.
 * @param allocator Where an error's copies come from.
 * @return How many scripts got it; a Memory error when woken can't grow (none got it), or when a copy doesn't fit,
 *     after those already reached got theirs (they're in woken; the rest still wait).
 */
post_tag :: fn(
    vm : ptr[mut Vm],
    name : string,
    value : ptr[Value],
    woken : ptr[mut ScriptId[..]]? = null,
    allocator := context.allocator
) -> Result[usize, HostError] {
    host := vm.host
    state := &host.scripts
    waiters := maps.map_get(&state.tags, name) or_else {
        return .Ok(0)
    }
    if woken is_some {
        list := bit_cast[ptr[mut ScriptId[..]]](woken)
        waiting : usize = 0
        at := waiters.first
        loop {
            if at == 0 {
                break
            }
            waiting += 1
            at = record_at(state, at - 1).tag_next
        }
        if runtime.array_try_reserve(list, list.count + waiting) != null {
            return .Error(make_host_error(.Memory, "not enough memory", "", allocator))
        }
    }
    count : usize = 0
    link := waiters.first
    loop {
        if link == 0 {
            break
        }
        index := link - 1
        record := record_at(state, index)
        next := record.tag_next
        push_values(vm, thread_of(record), view_of(value, 1), allocator)?
        unlink_tag(host, index)
        make_ready(state, index, 1)
        if woken is_some {
            list := bit_cast[ptr[mut ScriptId[..]]](woken)
            runtime.array_add(list, ScriptId.{index = index, generation = record.generation}) // reserved: no allocation
        }
        count += 1
        link = next
    }
    return .Ok(count)
}

/**
 * Takes slot index off its tag's waiting list, freeing the tag's name when no one waits on it any more; its tag is
 * then "".
 */
unlink_tag :: fn(host : ptr[mut HostState], index : u32) {
    state := &host.scripts
    record := record_at(state, index)
    waiters := maps.map_get_pointer(&state.tags, record.tag) or_else {
        record.tag = ""
        return void
    }
    if record.tag_previous == 0 {
        waiters.first = record.tag_next
    }
    else {
        record_at(state, record.tag_previous - 1).tag_next = record.tag_next
    }
    if record.tag_next == 0 {
        waiters.last = record.tag_previous
    }
    else {
        record_at(state, record.tag_next - 1).tag_previous = record.tag_previous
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
 * Puts slot index at the end of the waiting list of the tag named name, copying the name for the tags map when it's
 * the first waiter. Raises a memory error.
 */
link_tag :: fn(
    L : ptr[mut lua.lua_State],
    host : ptr[mut HostState],
    index : u32,
    name : string
) -> Result[void, lua.Thrown] {
    state := &host.scripts
    record := record_at(state, index)
    match maps.map_get_pointer(&state.tags, name) {
        case Some(waiters) => {
            if waiters.last != 0 {
                record_at(state, waiters.last - 1).tag_next = index + 1
            }
            record.tag_previous = waiters.last
            record.tag_next = 0
            waiters.last = index + 1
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
        grown = maps.map_try_put(&state.tags, key, TagWaiters.{first = index + 1, last = index + 1, name = key})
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

/**
 * The host function scripts wait with: `local v = await(token)` or `local v = await("tag.name")`. On the script's own
 * thread it yields the script to the host till the token (post) or the tag (post_tag) has a value, and returns it. A
 * token posted before the await returns its value at once, without yielding; a tag gets only a post_tag made while
 * the script waits on it, never one made before. A token can be awaited once, by the script it was made for.
 *
 * Anywhere else (in a coroutine the script made) it yields that coroutine to its resumer with its arguments, as
 * coroutine.yield does: the host never sees it. Outside any script it raises "attempt to yield from outside a
 * coroutine", and where the script can't yield (a Lua function a library function calls, such as a table.sort
 * comparator, or a __close that close_script runs) "attempt to yield across a C-call boundary".
 *
 * Raises "bad argument #1 to 'await' (token or tag name expected, got ...)" for anything else, "bad argument #1 to
 * 'await' (tag name longer than 256 bytes)" past MAX_TAG_BYTES, and an error for a token of another script ("await:
 * the token belongs to another script") or one already awaited ("await: the token was awaited already").
 */
await :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    host := host_of(L)
    state := &host.scripts
    if state.running == 0 {
        return lua.lua_yield(L, lua.lua_gettop(L))
    }
    index := state.running - 1
    running := record_at(state, index)
    if running.thread != L {
        return lua.lua_yield(L, lua.lua_gettop(L))
    }
    raw := lua.luaL_testudata(L, 1, TOKEN_TYPE_NAME)?
    if raw != null {
        data := cast[ptr[mut TokenData]](raw)
        if data.script != ScriptId.{index = index, generation = running.generation} {
            return lua.luaL_error(L, "await: the token belongs to another script")
        }
        if data.state == .Taken {
            return lua.luaL_error(L, "await: the token was awaited already")
        }
        if data.state == .Posted {
            lua.luaL_checkstack(L, 3, "no room")?
            forget_token(L, state.tokens, data.id)
            _ = lua.lua_getiuservalue(L, 1, 1)
            lua.lua_pushnil(L)
            _ = lua.lua_setiuservalue(L, 1, 1)
            data.state = .Taken
            return .Ok(1)
        }
        if lua.lua_isyieldable(L) == 0 {
            return lua.lua_yield(L, 0) // raises why it can't
        }
        running.status = .AwaitingToken
        running.awaited = data.id
        state.yield_kind = .Await
        return lua.lua_yield(L, 0)
    }
    if lua.lua_type(L, 1) != lua.LUA_TSTRING {
        return lua.luaL_typeerror(L, 1, "token or tag name")
    }
    name := lua_string_at(L, 1)
    if name.count > MAX_TAG_BYTES {
        return lua.luaL_argerror(L, 1, "tag name longer than 256 bytes")
    }
    if lua.lua_isyieldable(L) == 0 {
        return lua.lua_yield(L, 0) // raises why it can't
    }
    link_tag(L, host, index, name)?
    running.status = .AwaitingTag
    state.yield_kind = .Await
    return lua.lua_yield(L, 0)
}

/** Whether status is a failure's: neither LUA_OK nor LUA_YIELD. */
is_error_status :: fn(status : i32) -> bool {
    return status != lua.LUA_OK && status != lua.LUA_YIELD
}

/**
 * Closes the script id names: its thread's pending to-be-closed variables are closed (lua_closethread, as
 * coroutine.close; a Failed script's with its error), under budget and with a ScriptContext pushed, and its thread is
 * unpinned; the tokens it held are refused from then on, and their values are dropped as the collector frees them. id
 * is stale afterwards.
 *
 * Not while a script runs (from a host function): close it once run has returned.
 *
 * @param budget The steps the __close handlers may take together (budget.hsc's close_thread_budgeted: nothing can
 *     yield there, so past the budget and its reserve they fail with "budget exceeded"); null for no limit.
 * @param allocator Where an error's copies come from.
 * @return An error raised anew by a __close (the rest are still closed, as lua_closethread does), not a Failed
 *     script's own failure, which run reported; the script is closed either way. A Runtime error, with nothing
 *     changed, for a stale id, or while a script runs.
 */
close_script :: fn(
    vm : ptr[mut Vm],
    id : ScriptId,
    budget : i64? = CLOSE_BUDGET,
    allocator := context.allocator
) -> Result[void, HostError] {
    host := vm.host
    state := &host.scripts
    record := find_record(state, id) or_else {
        return .Error(no_script_error(allocator))
    }
    if state.running != 0 {
        return .Error(make_host_error(.Runtime, "cannot close a script while a script runs", "", allocator))
    }
    result := close_thread(vm, id.index, record, budget, allocator)
    if record.status == .AwaitingTag {
        unlink_tag(host, id.index)
    }
    ready_remove(state, id.index)
    match lua.luaL_unref(vm.L, lua.LUA_REGISTRYINDEX, record.pin) {
        case Ok => {}
        case Error(thrown) => lua.Thrown_release(thrown) // Unreachable: unref allocates nothing
    }
    state.open -= 1
    free_slot(state, id.index)
    return result
}

/** close_script's work on the thread: its __close handlers run under budget, and what came of it. */
close_thread :: fn(
    vm : ptr[mut Vm],
    index : u32,
    record : ptr[mut ScriptRecord],
    budget : i64?,
    allocator : runtime.Allocator
) -> Result[void, HostError] {
    host := vm.host
    state := &host.scripts
    thread := thread_of(record_at(state, index))
    L := vm.L
    base := lua.lua_gettop(L)
    defer restore_top(L, base)
    /*
     * A Failed script's error object, which failure_of left on its thread: a copy on the main thread, to tell a
     * __close's new error from it.
     */
    saved := false
    if record.status == .Failed && is_error_status(lua.lua_status(thread)) && lua.lua_gettop(thread) > 0 {
        if has_room(L, 2) && has_room(thread, 1) {
            lua.lua_pushvalue(thread, -1)
            lua.lua_xmove(thread, L, 1)
            saved = true
        }
    }
    state.running = index + 1 // its own thread can't yield in a close: await raises there
    state.yield_kind = .Plain
    state.context = ScriptContext.{
        vm = &host.vm,
        thread = thread,
        script = cast[rawptr](record_at(state, index)),
        app = host.app,
    }
    status := LUA_RAISED
    node := runtime.extension_node(&state.context)
    push_context closing (extensions = &node) {
        match close_thread_budgeted(vm, thread, budget) {
            case Ok(result) => status = result
            case Error(thrown) => lua.Thrown_release(thrown)
        }
    }
    state.running = 0
    state.context.thread = null
    state.context.script = null
    if status == lua.LUA_OK {
        return .Ok
    }
    if status == LUA_RAISED {
        return .Error(make_host_error(.Runtime, "a raise passed through to the thread's base level", "", allocator))
    }
    if saved {
        lua.lua_xmove(thread, L, 1) // the room was checked above
        if lua.lua_rawequal(L, -1, -2) != 0 {
            return .Ok // the script's own failure, which run reported
        }
        error := error_at(L, -1, status, allocator)
        return .Error(compiler.take(&error)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
    }
    error := error_at(thread, -1, status, allocator)
    return .Error(compiler.take(&error)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/**
 * Closes the script id names, as close_script with CLOSE_BUDGET does, an error a __close raises logged to
 * context.logger as a warning (a stale id is ignored): for a host done with a script that doesn't care how it ends.
 */
drop_script :: fn(vm : ptr[mut Vm], id : ScriptId) {
    if find_record(&vm.host.scripts, id) is_none {
        return void
    }
    match close_script(vm, id) {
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
