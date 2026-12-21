package lua_host

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import lua from "vendor:lua"

/*
 * The Vm: a Lua state and what the host keeps for it (HostState), its options, the memory cap, the warning sink,
 * HostError, protected steps, and the ScriptContext host functions find their app through.
 */

/**
 * The libraries a Vm opens unless its options say otherwise, as luaL_openselectedlibs masks: base, coroutine, math,
 * string, table and utf8. Not package, debug, io or os (io and os aren't in vendor:lua at all). The sandbox (make_env)
 * copies safe subsets out of these, so a Vm meant for sandboxed scripts needs at least them.
 */
DEFAULT_LIBRARIES : i32 : lua.LUA_GLIBK
    | lua.LUA_COLIBK
    | lua.LUA_MATHLIBK
    | lua.LUA_STRLIBK
    | lua.LUA_TABLIBK
    | lua.LUA_UTF8LIBK

/** How a Vm is opened (open_vm). Every field has a default, so `VmOptions.{}` is a Vm with the default libraries. */
VmOptions :: struct #unrestricted {
    /**
     * Where the Lua state's memory, and the host's own for it (HostState), comes from; null for the context's allocator
     * at open_vm. It must stay usable until close_vm, and must be able to resize and free every block it gave.
     */
    allocator : runtime.Allocator? = null,
    /**
     * The memory cap in bytes (set_memory_cap): the most the Lua state may hold; null for none. It applies from the
     * start, so the libraries count against it, and open_vm fails with a Memory error when they don't fit.
     */
    memory_cap : usize? = null,
    /**
     * The seed for string hashing and math.random's first state; null for luaL_makeseed's. A fixed seed makes runs
     * reproducible.
     */
    seed : u32? = null,
    /** The libraries opened and set as globals, as luaL_openselectedlibs masks (lua.LUA_GLIBK and the rest). */
    libraries : i32 = DEFAULT_LIBRARIES,
    /**
     * The libraries put in package.preload instead, for require (only meaningful with lua.LUA_LOADLIBK in libraries).
     */
    preload : i32 = 0,
    /**
     * Whether warnings (Lua's warn, and the collector's "error in __gc") start on. Either way, a script's warn("@on")
     * and warn("@off") switch them, as lua.c's warning function does. On, each whole warning goes to context.logger
     * at the warning level, as "Lua warning: " and its text.
     */
    warnings : bool = true,
    /**
     * The host's own data, given to every host function through ScriptContext.app: what actions find their app
     * through. Not touched by lua_host; it must stay valid until close_vm. Null for none.
     */
    app : rawptr = null,
}

/**
 * A Lua state and everything the host keeps for it. Owned: close_vm closes the state and frees everything. Each
 * function of lua_host takes it as `vm : ptr[mut Vm]`; a host function running in the state finds it with vm_of(L).
 *
 * Not thread-safe: one thread (or fiber) at a time, as a lua_State.
 */
Vm :: struct #owned(close_vm) #unrestricted {
    /** The state's main thread, where lua_host does its own work (loading, pinning, calling). */
    L : ptr[mut lua.lua_State],
    /** What the host keeps for the state, on the heap from the Vm's allocator. */
    host : ptr[mut HostState],
}

/**
 * What a Vm keeps for its state, one field per part of lua_host, each a struct its part defines in its own file. Its
 * address is the state's host data (attach_host_state), shared by every thread of the state, which is how host_of
 * finds it from any lua_State.
 *
 * Owned only because it holds the Vm's own copy (vm); it lives on the heap and is never a local, and close_vm frees it.
 */
HostState :: struct #owned(forget_host_state) {
    /**
     * The Vm's own copy of its handle, what vm_of gives host functions; the same L and host as the Vm open_vm gave,
     * and never closed itself (close_vm closes the caller's).
     */
    vm : Vm,
    /** The allocator the state and this struct came from (VmOptions.allocator, or the context's at open_vm). */
    allocator : runtime.Allocator,
    /** VmOptions.app. */
    app : rawptr,
    /**
     * The ScriptContext pushed around what the host runs outside a script (call, collect_garbage, close_vm): the Vm and
     * its app, with no thread or script. Here, set once by open_vm, because a context's data must outlive its push.
     */
    context : ScriptContext,
    /** How many Refs of this Vm are alive: made and not yet released. close_vm requires 0. */
    live_refs : int,
    /** The warning sink's state. */
    warnings : WarningState,
    /** The scripts' part (script.hsc). */
    scripts : ScriptsState,
    /** The converters' and handles' part (convert.hsc). */
    convert : ConvertState,
    /** The sandbox's part (env.hsc). */
    env : EnvState,
    /** The budgets' part (budget.hsc). */
    budget : BudgetState,
}

/** HostState's release function, never called: a HostState is freed by close_vm, field by field. */
forget_host_state :: fn(state : HostState) {
    compiler.forget(state)
}

/** The longest warning kept whole, in bytes; past it, the rest of the warning is dropped and "..." marks the cut. */
WARNING_BYTES :: 1024

/** The warning sink's state: whether warnings are on, and the pieces of one being continued (lua_warning's tocont). */
WarningState :: struct {
    on : bool,
    /** Bytes of the warning being put together. */
    count : usize,
    /** Whether bytes were dropped past WARNING_BYTES. */
    truncated : bool,
    /** Whether a piece has come since the last whole warning (a control message is only a whole first piece). */
    continuing : bool,
    text : u8[WARNING_BYTES],
}

/** The kinds of failure a HostError reports. */
HostErrorKind :: enum {
    /** A runtime error: Lua's error(), a failed operation, a host function's raise (LUA_ERRRUN). */
    Runtime,
    /** A chunk that doesn't compile, or a kind of chunk the load doesn't allow (LUA_ERRSYNTAX). */
    Syntax,
    /**
     * Out of memory: the cap (set_memory_cap) or the allocator refused (LUA_ERRMEM, "not enough memory"), or the
     * host's own allocator had no memory for a copy. The Vm stays usable: memory freed by a collection is used again.
     */
    Memory,
    /** The message handler itself failed (LUA_ERRERR). */
    Handler,
}

/**
 * A failure in Lua, as the host sees it: its kind, Lua's message, and the traceback where there is one. Owned: the
 * strings are copies from allocator, given back by release_host_error.
 */
HostError :: struct #owned(release_host_error) #unrestricted {
    kind : HostErrorKind,
    /**
     * Lua's message, as the error object's text: for a runtime error raised in Lua code with a position, "name:line:
     * text"; a non-string error object without __tostring is "(error object is a T value)". Empty only when the host
     * had no memory for the copy.
     */
    message : string,
    /** "stack traceback:" and the frames, as luaL_traceback writes it, where the failure had a stack; "" otherwise. */
    traceback : string,
    /** Where message and traceback came from. */
    allocator : runtime.Allocator,
}

/** Gives back error's strings. */
release_host_error :: fn(error : HostError) {
    strings.free_string(error.message, error.allocator)
    strings.free_string(error.traceback, error.allocator)
    compiler.forget(error)
}

/**
 * A HostError with copies of message and traceback.
 *
 * @param message The text, copied; when the allocator has no memory for it, the error's message is "" (traceback too).
 * @param traceback "" for none, else copied.
 * @param allocator Where the copies come from, which release_host_error gives them back to.
 */
make_host_error :: fn(
    kind : HostErrorKind,
    message : string,
    traceback : string = "",
    allocator := context.allocator
) -> HostError {
    message_copy := match strings.clone(message, allocator) {
        case Ok(text) => text
        case Error(_) => ""
    }
    traceback_copy := match strings.clone(traceback, allocator) {
        case Ok(text) => text
        case Error(_) => ""
    }
    return HostError.{kind = kind, message = message_copy, traceback = traceback_copy, allocator = allocator}
}

/**
 * error as a failed Result of any T: what `return .Error(error)` would be, for an error bound by a match.
 *
 * Hemera: a Result literal doesn't move an owner, and a match binding can't be taken from (hemera_issues).
 */
failed :: fn[T](error : HostError) -> Result[T, HostError] {
    held := error
    return .Error(compiler.take(&held))
}

/**
 * The HostErrorKind of a Lua status other than LUA_OK and LUA_YIELD: LUA_ERRSYNTAX, LUA_ERRMEM, LUA_ERRERR, or Runtime.
 */
error_kind :: fn(status : i32) -> HostErrorKind {
    if status == lua.LUA_ERRSYNTAX {
        return .Syntax
    }
    if status == lua.LUA_ERRMEM {
        return .Memory
    }
    if status == lua.LUA_ERRERR {
        return .Handler
    }
    return .Runtime
}

/** What a traceback starts with, after the message, in what traceback_handler gives. */
TRACEBACK_HEAD :: "\nstack traceback:"

/**
 * The HostError for the error object at index of L's stack, which a failed protected call left with status. A
 * string object is split at its last "\nstack traceback:" (what traceback_handler adds) into message and traceback;
 * any other object's message is "(error object is a T value)". Leaves the stack as it is.
 *
 * @param status The failure's status: LUA_ERRRUN, LUA_ERRSYNTAX, LUA_ERRMEM or LUA_ERRERR.
 * @param allocator Where the error's copies come from.
 */
error_at :: fn(L : ptr[mut lua.lua_State], index : i32, status : i32, allocator := context.allocator) -> HostError {
    kind := error_kind(status)
    if lua.lua_type(L, index) != lua.LUA_TSTRING {
        type_name := lua.luaL_typename(L, index)
        text : u8[96]
        count : usize = 0
        for piece in string.["(error object is a ", type_name, " value)"] {
            for character in piece {
                if count < text.count {
                    text[count] = cast[u8](character)
                    count += 1
                }
            }
        }
        return make_host_error(kind, string_of(&text[0], count), "", allocator)
    }
    whole := lua_string_at(L, index)
    split := last_index_of(whole, TRACEBACK_HEAD)
    if split < 0 {
        return make_host_error(kind, whole, "", allocator)
    }
    bytes := string_bytes(whole)
    start := cast[usize](split)
    // Bounds: split is an index of whole, from last_index_of
    if start >= bytes.count {
        return make_host_error(kind, whole, "", allocator)
    }
    return make_host_error(kind, bytes_string(bytes[..<start]), bytes_string(bytes[start + 1..]), allocator)
}

/**
 * The string at index of L's stack, a view valid while it's there; "" when the value isn't a string (not converted).
 */
lua_string_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> string {
    if lua.lua_type(L, index) != lua.LUA_TSTRING {
        return ""
    }
    match lua.lua_tolstring(L, index, null) {
        case Ok(text) => return text or_else ""
        case Error(thrown) => {
            // Unreachable: a string isn't converted, so nothing is allocated
            lua.Thrown_release(thrown)
            return ""
        }
    }
}

/** bytes as text, the same memory; "" for none. */
bytes_string :: fn(bytes : u8[]) -> string {
    if bytes.count == 0 {
        return ""
    }
    return string_of(&bytes[0], bytes.count)
}

/** The byte index of the last place pattern starts in text, or -1 when it's nowhere (or empty). */
last_index_of :: fn(text : string, pattern : string) -> int {
    haystack := string_bytes(text)
    needle := string_bytes(pattern)
    if needle.count == 0 || needle.count > haystack.count {
        return -1
    }
    start := haystack.count - needle.count
    loop {
        matched := true
        for j in 0..<needle.count {
            if start + j >= haystack.count || haystack[start + j] != needle[j] {
                matched = false
                break
            }
        }
        if matched {
            return cast[int](start)
        }
        if start == 0 {
            return -1
        }
        start -= 1
    }
}

/**
 * A message handler (lua_pcall's errfunc) that appends a traceback of the failing thread to the error message, as
 * lua.c's msghandler: a non-string error object becomes its __tostring, or "(error object is a T value)". error_at
 * splits the two apart again. A lua_CFunction, so it can be pushed with lua_pushcfunction (it allocates nothing to be
 * pushed).
 */
traceback_handler :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    msg := lua.lua_tostring(L, 1)?
    if msg is_none {
        if lua.luaL_callmeta(L, 1, "__tostring")? != 0 && lua.lua_type(L, -1) == lua.LUA_TSTRING {
            return .Ok(1)
        }
        msg = lua.lua_pushfstring(L, "(error object is a %s value)", lua.luaL_typename(L, 1))?
    }
    lua.luaL_traceback(L, L, (msg or_else ""), 1)?
    return .Ok(1)
}

/**
 * Sets L's stack top back to top, a height it had before (lua_settop): what lua_host pushed above it is dropped. Never
 * raises: lua_host never marks its own slots to-be-closed, so nothing is closed.
 */
restore_top :: fn(L : ptr[mut lua.lua_State], top : i32) {
    match lua.lua_settop(L, top) {
        case Ok => {}
        case Error(thrown) => {
            // Unreachable: no slot above top is to-be-closed
            lua.Thrown_release(thrown)
        }
    }
}

/**
 * Runs step(L, data) protected (lua_cpcall), and turns a failure into a HostError. On success the stack is as step
 * left it; on a failure it's back where it was, and the error is copied out and popped.
 *
 * step runs in L's current frame, not one of its own: L's top level (where a host's own call starts), or the host
 * function L is running. So it must make room for every value it pushes past what that frame was given, with
 * lua_checkstack (or has_room before protected, as lua_host's own steps do): a host function may have used all of its
 * frame, and after a call taking every result (LUA_MULTRET) the frame ends at the top. And since luaL_where would name
 * whatever called that host function, a step raising its own errors uses lua_error with a plain message, not
 * luaL_error.
 *
 * @param L The main thread, or a thread inside a host function: one whose status is LUA_OK.
 * @param step What to do: any lua_ and luaL_ calls, raising as they like, within the room the frame has.
 * @param data Passed to step; may point anywhere, the caller's stack included.
 * @param allocator Where a HostError's copies come from.
 * @param base Where L's stack top is set back to after a failure, for a caller that pushed something to give step;
 *     null for where it was at the call.
 */
protected :: fn(
    L : ptr[mut lua.lua_State],
    step : lua.Pfunc,
    data : rawptr,
    allocator := context.allocator,
    base : i32? = null
) -> Result[void, HostError] {
    status := LUA_RAISED
    match lua.lua_cpcall(L, step, data, 0) {
        case Ok(result) => status = result
        case Error(thrown) => lua.Thrown_release(thrown)
    }
    if status == lua.LUA_OK {
        return .Ok
    }
    if status == LUA_RAISED {
        return .Error(make_host_error(.Runtime, RAISED_MESSAGE, "", allocator))
    }
    error := error_at(L, -1, status, allocator)
    restore_top(L, base or_else -2)
    return .Error(compiler.take(&error)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/**
 * Not a Lua status: what protected reports when lua_cpcall itself passes a raise on (a coroutine closing itself through
 * an outer protected call), which a host's own step never causes.
 */
LUA_RAISED : i32 : -1

/**
 * The message of the Runtime HostError protected and call give for LUA_RAISED: the coroutine running the host code
 * closed itself (coroutine.close()) from inside it, which ends that coroutine rather than coming back.
 */
RAISED_MESSAGE :: "cut short: the running coroutine closed itself (coroutine.close) during a host call"

/**
 * Whether L's current frame has room for n more values, growing the stack if it must (lua_checkstack). False when the
 * stack would pass LUAI_MAXSTACK or there's no memory to grow it; nothing is raised either way.
 *
 * @param n At least 0.
 */
has_room :: fn(L : ptr[mut lua.lua_State], n : i32) -> bool {
    match lua.lua_checkstack(L, n) {
        case Ok(ok) => return ok != 0
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            return false
        }
    }
}

/** The HostError for a stack without room for n more values: a Memory error, "stack overflow (" what ")". */
no_room_error :: fn(what : string, allocator : runtime.Allocator) -> HostError {
    text : u8[96]
    count : usize = 0
    for piece in string.["stack overflow (", what, ")"] {
        for character in piece {
            if count < text.count {
                text[count] = cast[u8](character)
                count += 1
            }
        }
    }
    return make_host_error(.Memory, string_of(&text[0], count), "", allocator)
}

/** What open_libraries_step opens: VmOptions.libraries and preload. */
LibraryRequest :: struct {
    libraries : i32,
    preload : i32,
}

/** The open_vm step that opens the libraries: data is a LibraryRequest. */
open_libraries_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    request := cast[ptr[LibraryRequest]](data)
    return lua.luaL_openselectedlibs(L, request.libraries, request.preload)
}

/**
 * Opens a Vm: a Lua state over the options' allocator, with its seed, cap, libraries and warning sink, and each part's
 * state.
 *
 * @return The Vm, the caller's to close with close_vm; or a Memory error when the state, its HostState or its
 *     libraries don't fit (in the allocator or under the cap), or any error opening a part's state gives.
 */
open_vm :: fn(options : VmOptions = VmOptions.{}) -> Result[Vm, HostError] {
    allocator := options.allocator or_else context.allocator
    seed := options.seed or_else lua.luaL_makeseed(null)
    state, failure :: runtime.new_aligned(HostState, align_of(HostState), allocator)
    if failure != null {
        return .Error(make_host_error(.Memory, "not enough memory"))
    }
    maybe_L := lua.lua_newstate(allocator, seed)
    if maybe_L is_none {
        runtime.free_aligned(state, align_of(HostState), allocator)
        return .Error(make_host_error(.Memory, "not enough memory"))
    }
    L := bit_cast[ptr[mut lua.lua_State]](maybe_L)
    state^ = HostState.{
        vm = Vm.{L = L, host = state},
        allocator = allocator,
        app = options.app,
        live_refs = 0,
        warnings = WarningState.{on = options.warnings},
    }
    state.context = ScriptContext.{vm = &state.vm, thread = null, script = null, app = options.app}
    attach_host_state(L, state)
    lua.lua_setwarnf(L, warning_sink, cast[rawptr](state))
    if options.memory_cap is_some {
        lua.lua_setmemlimit(L, options.memory_cap or_else 0)
    }
    vm := Vm.{L = L, host = state}
    request := LibraryRequest.{libraries = options.libraries, preload = options.preload}
    match open_parts(&vm, &request) {
        case Ok => {}
        case Error(error) => {
            close_vm(vm)
            return failed[Vm](error)
        }
    }
    return .Ok(compiler.take(&vm)) // Hemera: a Result literal doesn't move an owner (hemera_issues)
}

/**
 * Opens the libraries, then each part's state. Each part's open leaves its state safe to close whether or not it
 * succeeded, so close_vm closes them all after a failed open.
 */
open_parts :: fn(vm : ptr[mut Vm], request : ptr[LibraryRequest]) -> Result[void, HostError] {
    protected(vm.L, open_libraries_step, cast[rawptr](request))?
    open_scripts_state(vm)?
    open_convert_state(vm)?
    open_env_state(vm)?
    return .Ok
}

/**
 * Closes vm, in this order:
 * 1. The scripts' part (close_scripts_state): every Script still open is closed, its to-be-closed variables run, with
 *    the other parts still there for the Lua they run.
 * 2. The Lua state (lua_close): every __gc finalizer runs, handles' release functions included, so every handle
 *    still alive is released here. Actions called from a finalizer still work.
 * 3. The converters' and the sandbox's parts, which hold only Hemera memory by then; then the HostState is freed.
 * Steps 1 and 2 run inside the Vm's ScriptContext (thread and script null, app VmOptions.app), so release functions
 * and actions reach the app as they do in a run.
 *
 * Every Ref of vm must have been released before: a Ref outliving its Vm is a bug, asserted here. A Script must not
 * be used after (close_vm has closed it).
 */
close_vm :: fn(vm : Vm) {
    host := vm.host
    L := vm.L
    compiler.forget(vm)
    node := runtime.extension_node(&host.context)
    push_context closing (extensions = &node) {
        close_scripts_state(&host.vm)
        assert(host.live_refs == 0, "a Ref outlived its Vm: every Ref is released before close_vm")
        lua.lua_close(L)
    }
    close_convert_state(&host.vm)
    close_env_state(&host.vm)
    allocator := host.allocator
    runtime.free_aligned(host, align_of(HostState), allocator)
}

/**
 * Makes state the host data of L's state, what host_of gives on every thread of it. Set once, by open_vm.
 *
 * Kept in the state's host-data pointer on global_State (lua_sethostdata), shared by every thread of the state and
 * free in vendor:lua's test build (lua_tests=on) too, whose lock checks use all of lua_getextraspace.
 */
attach_host_state :: fn(L : ptr[mut lua.lua_State], state #escaping : ptr[mut HostState]) {
    lua.lua_sethostdata(L, cast[rawptr](state))
}

/**
 * The HostState of the Vm L belongs to: any thread of a state open_vm made (its main thread, scripts, coroutines),
 * what attach_host_state set. L must be one: a state made otherwise has no host data, asserted.
 */
host_of :: fn(L : ptr[mut lua.lua_State]) -> ptr[mut HostState] {
    data := lua.lua_gethostdata(L)
    assert(data != null, "a lua_State that no Vm opened")
    return cast[ptr[mut HostState]](data)
}

/**
 * The Vm L belongs to, for a host function (a lua_CFunction running in it) to call lua_host with: the Vm's own copy,
 * valid until close_vm, the same state as the one open_vm gave.
 */
vm_of :: fn(L : ptr[mut lua.lua_State]) -> ptr[mut Vm] {
    return &host_of(L).vm
}

/**
 * Sets vm's memory cap: the most bytes its state may hold, every block it has from its allocator counted
 * (memory_usage). An allocation past it first runs an emergency collection, then fails: the script sees "not enough
 * memory", which pcall catches, and the host a Memory error; the Vm stays usable, and what's freed is used again: a
 * failed script's own data is garbage, which the next allocation's emergency collection frees. Live data filling the
 * cap (globals, Refs) is another matter: nothing loads or runs until it's dropped, so a host whose scripts may do that
 * raises the cap for as long as it takes to drop it. A cap below the current usage lets nothing grow until enough is
 * freed.
 *
 * @param cap The cap in bytes; null for none.
 */
set_memory_cap :: fn(vm : ptr[mut Vm], cap : usize?) {
    lua.lua_setmemlimit(vm.L, cap or_else 0)
}

/** vm's memory cap in bytes (set_memory_cap), or null for none. */
memory_cap :: fn(vm : ptr[mut Vm]) -> usize? {
    cap := lua.lua_getmemlimit(vm.L)
    if cap == 0 {
        return null
    }
    return cap
}

/**
 * The bytes vm's state holds from its allocator, what the cap is checked against: live objects, garbage not yet
 * collected, and buffers. Not the HostState, nor what the parts keep in Hemera memory.
 */
memory_usage :: fn(vm : ptr[mut Vm]) -> usize {
    return lua.lua_memusage(vm.L)
}

/**
 * Runs a full collection on vm's state (lua_gc LUA_GCCOLLECT): finalizers of unreachable objects run, and their
 * memory is freed. Run inside the Vm's ScriptContext (HostState.context), so handles' release functions reach the app.
 *
 * @return An error only from a finalizer's raise the collector passes on (finalizer errors otherwise become warnings).
 */
collect_garbage :: fn(vm : ptr[mut Vm]) -> Result[void, HostError] {
    result : Result[void, HostError]
    node := runtime.extension_node(&vm.host.context)
    push_context collecting (extensions = &node) {
        result = protected(vm.L, collect_step, null)
    }
    return result
}

/** collect_garbage's step. */
collect_step :: fn(L : ptr[mut lua.lua_State], data : rawptr) -> Result[void, lua.Thrown] {
    _ = lua.lua_gc(L, lua.LUA_GCCOLLECT)?
    return .Ok
}

/**
 * The Vm's warning function (lua_setwarnf, ud its HostState): puts the pieces of each warning together and logs it
 * whole at the warning level, as "Lua warning: " and its text, while warnings are on. A whole first piece starting
 * with '@' is a control message: "@on" and "@off" switch warnings, any other is ignored (lua.c's warning function).
 */
warning_sink :: fn(ud : rawptr, msg : string, tocont : i32) {
    host := cast[ptr[mut HostState]](ud)
    state := &host.warnings
    bytes := string_bytes(msg)
    if !state.continuing && tocont == 0 && bytes.count > 0 && bytes[0] == '@' {
        if msg == "@on" {
            state.on = true
        }
        else if msg == "@off" {
            state.on = false
        }
        return void
    }
    if state.on {
        for b in bytes {
            if state.count < WARNING_BYTES {
                state.text[state.count] = b
                state.count += 1
            }
            else {
                state.truncated = true
            }
        }
    }
    if tocont != 0 {
        state.continuing = true
        return void
    }
    if state.on {
        text := if state.count == 0 { "" } else { string_of(&state.text[0], state.count) }
        if state.truncated {
            runtime.log_warn("Lua warning: %...", text)
        }
        else {
            runtime.log_warn("Lua warning: %", text)
        }
    }
    state.count = 0
    state.truncated = false
    state.continuing = false
}

/**
 * What a host function (an action, a binding) finds its Vm, its script and its app through: a context extension
 * (runtime.get_extension(ScriptContext), or script_context()) pushed around each run of a script, so nothing needs a
 * global. The scripts part pushes it; it lives somewhere that outlives the run (contexts can't point into the stack).
 */
ScriptContext :: struct {
    /** The Vm the script runs in. */
    vm : ptr[mut Vm],
    /** The running script's thread: what lua_resume runs; null when the code running isn't a script's. */
    thread : ptr[mut lua.lua_State]?,
    /** The scripts part's own data for the script being run (its Script); null when there's none. */
    script : rawptr,
    /** The host's data, VmOptions.app. */
    app : rawptr,
}

/** The innermost ScriptContext in the context, or null outside a script's run. */
script_context :: fn() -> ptr[ScriptContext]? {
    return runtime.get_extension(ScriptContext)
}
