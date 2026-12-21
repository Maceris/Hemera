package lua

import runtime from "base:runtime"

/*
 * lapi.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua API
 */

/** Whether all of lapi.c is ported. */
LAPI_PORTED :: true

lua_Debug :: struct {
    event           : i32,
    name            : string?, // Upstream: NULL when there's none; null here
    namewhat        : string,
    what            : string,
    source          : string,
    srclen          : usize,
    currentline     : i32,
    linedefined     : i32,
    lastlinedefined : i32,
    nups            : u8,
    nparams         : u8,
    isvararg        : u8,
    extraargs       : u8,
    istailcall      : u8,
    ftransfer       : i32,
    ntransfer       : i32,
    short_src       : u8[60],
    i_ci            : ptr[mut CallInfo]?,
    i_L             : ptr[mut lua_State]?, // Upstream: none; the thread whose stack i_ci indexes (ldebug's arthread)
}

lua_Number :: alias f64

lua_Integer :: alias i64

lua_Unsigned :: alias u64

lua_KContext :: alias int

lua_CFunction :: alias fn(L : ptr[mut lua_State]) -> Result[i32, Thrown]

lua_KFunction :: alias fn(L : ptr[mut lua_State], status : i32, ctx : lua_KContext) -> Result[i32, Thrown]

/*
 * A chunk's reader: its next block, sz set to its size, or an empty block at the end. The block is the reader's own
 * memory, never what it's given: #unrestricted, so the stream (ZIO) can keep it.
 */
lua_Reader :: alias fn(L : ptr[mut lua_State], ud : rawptr, sz : ptr[mut usize]) -> Result[string, Thrown] #unrestricted

lua_Writer :: alias fn(L : ptr[mut lua_State], p : rawptr, sz : usize, ud : rawptr) -> Result[i32, Thrown]

lua_Alloc :: alias fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr

lua_WarnFunction :: alias fn(ud : rawptr, msg : string, tocont : i32)

lua_Hook :: alias fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown]

/**
 * Where lua_writestring and its kin write (Upstream: none; stdout and stderr): s to the program's output, or to its
 * error output when toerror is true. It owns nothing it's given; s is valid only during the call.
 *
 * @param ud What lua_setwritef was given with it.
 */
lua_WriteFunction :: alias fn(ud : rawptr, s : string, toerror : bool)

/**
 * Where debug.debug reads its commands (Upstream: none; C's fgets from stdin): reads one line of the host's input into
 * buffer, as fgets does, stopping after a '\n' (which is kept) or once buffer is full.
 *
 * @param ud What lua_setreadf was given with it.
 * @param buffer Where the line goes; at least 1 byte.
 * @return How many bytes were written to buffer's start, from 1 to buffer.count; 0 at the input's end or on an error
 *     (fgets's NULL).
 */
lua_ReadFunction :: alias fn(ud : rawptr, buffer : mut u8[]) -> usize

/**
 * Whether filename can be opened for reading (Upstream: none; loadlib's readable, an fopen of filename that
 * succeeds). Used by package.searchpath and the Lua and C searchers on each candidate file.
 *
 * @param ud What lua_setpackagef was given with it.
 * @param filename The candidate's path, as package.path's template made it; valid only during the call.
 */
lua_ReadableFunction :: alias fn(ud : rawptr, filename : string) -> bool

/**
 * Loads filename as a Lua chunk without running it (Upstream: none; lauxlib's luaL_loadfilex, which reads a file):
 * what package's Lua searcher loads a module it found with. A host with modules in memory loads their text with
 * luaL_loadbufferx, named "@" and filename.
 *
 * @param ud What lua_setpackagef was given with it.
 * @param filename The file's path, which the readable function accepted; valid only during the call.
 * @param mode "b", "t", "bt" or null (both), as lua_load's.
 * @return LUA_OK with the chunk's function pushed, or an error status (LUA_ERRSYNTAX, LUA_ERRMEM, LUA_ERRFILE) with
 *     the message pushed, as luaL_loadfilex. Raises what it raises (a memory error pushing).
 */
lua_LoadFileFunction :: alias fn(
    L : ptr[mut lua_State],
    ud : rawptr,
    filename : string,
    mode #escaping : string?
) -> Result[i32, Thrown]

/**
 * Reads the environment variable name (Upstream: none; C's getenv), for package.path's and package.cpath's
 * LUA_PATH_5_5, LUA_PATH, LUA_CPATH_5_5 and LUA_CPATH.
 *
 * @param ud What lua_setpackagef was given with it.
 * @return true with the variable's value pushed as a string; false, pushing nothing, when it isn't set. Raises a
 *     memory error pushing.
 */
lua_GetenvFunction :: alias fn(L : ptr[mut lua_State], ud : rawptr, name : string) -> Result[bool, Thrown]

/**
 * What the package library asks the host for (Upstream: none; it asks the C library), since vendor:lua reaches no
 * files and no environment. Each may be null: then no file is readable, none loads, and no variable is set, so a host
 * that gives none still has require over package.preload, and its Lua searcher reports each file it would have tried.
 */
lua_PackageFunctions :: struct {
    readable : lua_ReadableFunction?,
    loadfile : lua_LoadFileFunction?,
    getenv : lua_GetenvFunction?,
}

// lua.h's constants
LUA_VERSION_MAJOR_N   :: 5
LUA_VERSION_MINOR_N   :: 5
LUA_VERSION_RELEASE_N :: 1
LUA_MULTRET           :: -1

/** mark for precompiled code ('<esc>Lua') */
LUA_SIGNATURE       :: "\u{1B}Lua"
LUA_OK              :: 0
LUA_YIELD           :: 1
LUA_ERRRUN          :: 2
LUA_ERRSYNTAX       :: 3
LUA_ERRMEM          :: 4
LUA_ERRERR          :: 5
LUA_TNONE           :: -1
LUA_TNIL            :: 0
LUA_TBOOLEAN        :: 1
LUA_TLIGHTUSERDATA  :: 2
LUA_TNUMBER         :: 3
LUA_TSTRING         :: 4
LUA_TTABLE          :: 5
LUA_TFUNCTION       :: 6
LUA_TUSERDATA       :: 7
LUA_TTHREAD         :: 8
LUA_NUMTYPES        :: 9
LUA_MINSTACK        :: 20
LUA_RIDX_GLOBALS    :: 2
LUA_RIDX_MAINTHREAD :: 3
LUA_RIDX_LAST       :: 3
LUA_OPADD           :: 0
LUA_OPSUB           :: 1
LUA_OPMUL           :: 2
LUA_OPMOD           :: 3
LUA_OPPOW           :: 4
LUA_OPDIV           :: 5
LUA_OPIDIV          :: 6
LUA_OPBAND          :: 7
LUA_OPBOR           :: 8
LUA_OPBXOR          :: 9
LUA_OPSHL           :: 10
LUA_OPSHR           :: 11
LUA_OPUNM           :: 12
LUA_OPBNOT          :: 13
LUA_OPEQ            :: 0
LUA_OPLT            :: 1
LUA_OPLE            :: 2
LUA_GCSTOP          :: 0
LUA_GCRESTART       :: 1
LUA_GCCOLLECT       :: 2
LUA_GCCOUNT         :: 3
LUA_GCCOUNTB        :: 4
LUA_GCSTEP          :: 5
LUA_GCISRUNNING     :: 6
LUA_GCGEN           :: 7
LUA_GCINC           :: 8
LUA_GCPARAM         :: 9
LUA_GCPMINORMUL     :: 0
LUA_GCPMAJORMINOR   :: 1
LUA_GCPMINORMAJOR   :: 2
LUA_GCPPAUSE        :: 3
LUA_GCPSTEPMUL      :: 4
LUA_GCPSTEPSIZE     :: 5
LUA_GCPN            :: 6
LUA_N2SBUFFSZ       :: 64
LUA_HOOKCALL        :: 0
LUA_HOOKRET         :: 1
LUA_HOOKLINE        :: 2
LUA_HOOKCOUNT       :: 3
LUA_HOOKTAILCALL    :: 4

// Event masks: which hooks lua_sethook sets, one bit per LUA_HOOK* event
LUA_MASKCALL  :: 1 << LUA_HOOKCALL
LUA_MASKRET   :: 1 << LUA_HOOKRET
LUA_MASKLINE  :: 1 << LUA_HOOKLINE
LUA_MASKCOUNT :: 1 << LUA_HOOKCOUNT

/**
 * Yields the running coroutine with its top nresults values, with no continuation (lua_yield): lua_yieldk's.
 *
 * @return Always an error: LUA_YIELD's raise, which lua_resume catches, or the error raised when L can't yield.
 */
lua_yield :: fn(L : ptr[mut lua_State], nresults : i32) -> Result[i32, Thrown] {
    return lua_yieldk(L, nresults, 0, null)
}

/*
 * -------------------------------------------------------------------------------------------------
 * lua.h's macros
 */

LUA_VERSION_MAJOR :: "5"
LUA_VERSION_MINOR :: "5"
LUA_VERSION_RELEASE :: "1"

/** The version as a number: major * 100 + minor (505). */
LUA_VERSION_NUM :: LUA_VERSION_MAJOR_N * 100 + LUA_VERSION_MINOR_N

/** The release as a number: LUA_VERSION_NUM * 100 + release (50501). */
LUA_VERSION_RELEASE_NUM :: LUA_VERSION_NUM * 100 + LUA_VERSION_RELEASE_N

LUA_VERSION :: "Lua 5.5"

/*
 * Upstream's LUA_RELEASE is "Lua 5.5.1"; package_info.hsc's LUA_RELEASE, the release the port follows, is "5.5.1", so
 * the full name is written into LUA_COPYRIGHT below.
 */
LUA_COPYRIGHT :: "Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio"
LUA_AUTHORS :: "R. Ierusalimschy, L. H. de Figueiredo, W. Celes"

/*
 * Pseudo-indices
 * (-LUAI_MAXSTACK is the minimum valid index; we keep some free empty
 * space after that to help overflow detection)
 */
/** The registry's pseudo-index: -(INT_MAX / 2 + 1000), below every stack index. */
LUA_REGISTRYINDEX : i32 : -(0x7FFF_FFFF / 2 + 1000)

/** The pseudo-index of the running C function's upvalue i, from 1 (lua_upvalueindex). */
lua_upvalueindex :: fn(i : i32) -> i32 {
    return LUA_REGISTRYINDEX - i
}

/** lua_callk with no continuation (lua_call). */
lua_call :: fn(L : ptr[mut lua_State], n : i32, r : i32) -> Result[void, Thrown] {
    return lua_callk(L, n, r, 0, null)
}

/** lua_pcallk with no continuation (lua_pcall). */
lua_pcall :: fn(L : ptr[mut lua_State], n : i32, r : i32, f : i32) -> Result[i32, Thrown] {
    return lua_pcallk(L, n, r, f, 0, null)
}

/**
 * The LUA_EXTRASPACE bytes kept before thread L, free for the host's use (lua_getextraspace). A new thread's start
 * as a copy of the main thread's.
 */
lua_getextraspace :: fn(L : ptr[mut lua_State]) -> rawptr {
    return cast[rawptr](L) - cast[usize](LUA_EXTRASPACE)
}

/** The number at idx, converted as lua_tonumberx does; 0 when it isn't one (lua_tonumber). */
lua_tonumber :: fn(L : ptr[mut lua_State], i : i32) -> lua_Number {
    return lua_tonumberx(L, i, null)
}

/** The integer at idx, converted as lua_tointegerx does; 0 when it isn't one (lua_tointeger). */
lua_tointeger :: fn(L : ptr[mut lua_State], i : i32) -> lua_Integer {
    return lua_tointegerx(L, i, null)
}

/** Pops n values (lua_pop). Raises what closing a to-be-closed value among them raises. */
lua_pop :: fn(L : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    return lua_settop(L, -n - 1)
}

/** Pushes a new empty table (lua_newtable). Raises a memory error. */
lua_newtable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    return lua_createtable(L, 0, 0)
}

/** Sets global n to C function f (lua_register). Raises what setting the global raises. */
lua_register :: fn(L : ptr[mut lua_State], n : string, f : lua_CFunction) -> Result[void, Thrown] {
    lua_pushcfunction(L, f)
    return lua_setglobal(L, n)
}

/** Pushes C function f, with no upvalues: a light C function (lua_pushcfunction). Never raises. */
lua_pushcfunction :: fn(L : ptr[mut lua_State], f : lua_CFunction) {
    setfvalue(s2v(L, L.top.p), f)
    api_incr_top(L)
    // Upstream: lua_pushcclosure(L, f, 0), which can't raise with no upvalues; written out so this doesn't either
}

/** Whether the value at n is a function (lua_isfunction). */
lua_isfunction :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TFUNCTION
}

/** Whether the value at n is a table (lua_istable). */
lua_istable :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TTABLE
}

/** Whether the value at n is a light userdata (lua_islightuserdata). */
lua_islightuserdata :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TLIGHTUSERDATA
}

/** Whether the value at n is nil (lua_isnil); false for a non-valid index. */
lua_isnil :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TNIL
}

/** Whether the value at n is a boolean (lua_isboolean). */
lua_isboolean :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TBOOLEAN
}

/** Whether the value at n is a thread (lua_isthread). */
lua_isthread :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TTHREAD
}

/** Whether n is a non-valid index: past the top (lua_isnone). */
lua_isnone :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) == LUA_TNONE
}

/** Whether n is a non-valid index or holds nil (lua_isnoneornil). */
lua_isnoneornil :: fn(L : ptr[mut lua_State], n : i32) -> bool {
    return lua_type(L, n) <= 0
}

/** Pushes string s (lua_pushliteral, upstream's for literals: lua_pushstring). Raises a memory error. */
lua_pushliteral :: fn(L : ptr[mut lua_State], s : string) -> Result[string, Thrown] {
    return .Ok(lua_pushstring(L, s)? or_else "")
}

/** Pushes the global table (lua_pushglobaltable). */
lua_pushglobaltable :: fn(L : ptr[mut lua_State]) {
    lua_rawgeti(L, LUA_REGISTRYINDEX, LUA_RIDX_GLOBALS)
}

/** The value at i as a string, as lua_tolstring with no length (lua_tostring). */
lua_tostring :: fn(L : ptr[mut lua_State], i : i32) -> Result[string?, Thrown] {
    return lua_tolstring(L, i, null)
}

/** Moves the top value to idx, shifting those above it up (lua_insert). */
lua_insert :: fn(L : ptr[mut lua_State], idx : i32) {
    lua_rotate(L, idx, 1)
}

/** Removes the value at idx, shifting those above it down (lua_remove). Raises only as lua_pop does. */
lua_remove :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_rotate(L, idx, -1)
    return lua_pop(L, 1)
}

/** Pops the top value into idx (lua_replace). Raises only as lua_pop does. */
lua_replace :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_copy(L, -1, idx)
    return lua_pop(L, 1)
}

/** A new full userdata of s bytes with one user value (lua_newuserdata); see lua_newuserdatauv. */
lua_newuserdata :: fn(L : ptr[mut lua_State], s : usize) -> Result[(mut u8[]), Thrown] {
    return lua_newuserdatauv(L, s, 1)
}

/** Pushes the full userdata at idx's first user value (lua_getuservalue); see lua_getiuservalue. */
lua_getuservalue :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    return lua_getiuservalue(L, idx, 1)
}

/** Pops a value into the full userdata at idx's first user value (lua_setuservalue); see lua_setiuservalue. */
lua_setuservalue :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    return lua_setiuservalue(L, idx, 1)
}

/** Resets thread L: closes its to-be-closed values and empties its stack (lua_resetthread); see lua_closethread. */
lua_resetthread :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return lua_closethread(L, null)
}

/*
 * lapi.h's lua_lock and lua_unlock are empty (plan 2.1: a state belongs to one thread at a time), so their calls
 * are left out.
 */

/**
 * Upstream's check of an API call's arguments: when LUAI_ASSERT is on, ends the program saying msg if e is false.
 *
 * @param location Where it's checked; the caller's location by default.
 */
api_check :: fn(L : ptr[lua_State], e : bool, msg : string, location := #caller_location) {
    if LUAI_ASSERT && !e {
        abort_state(msg, location)
    }
}

/**
 * After a call that left its results on the stack: when it wanted all of them (nres LUA_MULTRET), raises the current
 * frame's top to L's top, so the results are inside the frame (adjustresults).
 */
adjustresults :: fn(L : ptr[mut lua_State], nres : i32) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    if nres <= LUA_MULTRET && ci.top.p < L.top.p {
        ci.top.p = L.top.p
    }
}

/** Checks that the current frame holds more than n values (api_checknelems): n of them and the function. */
api_checknelems :: fn(L : ptr[mut lua_State], n : i32, location := #caller_location) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    api_check(L, cast[i64](n) < cast[i64](L.top.p) - cast[i64](ci.func.p), "not enough elements in the stack", location)
}

/**
 * Checks that n values can be popped from the current frame (api_checkpop): it holds more than n, and no
 * to-be-closed slot is among the top n.
 */
api_checkpop :: fn(L : ptr[mut lua_State], n : i32, location := #caller_location) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    api_check(
        L,
        cast[i64](n) < cast[i64](L.top.p) - cast[i64](ci.func.p)
            && cast[i64](L.tbclist.p) < cast[i64](L.top.p) - cast[i64](n),
        "not enough free elements in the stack",
        location
    )
}

/** Pushes the slot at L's top, which the caller has set, checking it's within the current call's frame. */
api_incr_top :: fn(L : ptr[mut lua_State]) {
    L.top.p += 1
    api_check(L, L.top.p <= bit_cast[ptr[mut CallInfo]](L.ci).top.p, "stack overflow")
}

/** Upstream's lua_ident: the version and authors, for what(1) to find in a binary. */
lua_ident :: "$LuaVersion: Lua 5.5.1  Copyright (C) 1994-2026 Lua.org, PUC-Rio $$LuaAuthors: R. Ierusalimschy, L. H. de Figueiredo, W. Celes $"

/*
 ** Test for a valid index (one that is not the 'nilvalue').
 */
/** Whether o, from index2value, is a value rather than the nil a non-valid index gives (isvalid). */
isvalid :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> bool {
    return cast[rawptr](o) != cast[rawptr](&G(L).nilvalue)
}

/* test for pseudo index */
/** Whether i is a pseudo-index: the registry or an upvalue (ispseudo). */
ispseudo :: fn(i : i32) -> bool {
    return i <= LUA_REGISTRYINDEX
}

/* test for upvalue */
/** Whether i is an upvalue's pseudo-index (isupvalue). */
isupvalue :: fn(i : i32) -> bool {
    return i < LUA_REGISTRYINDEX
}

/** Stack slot o moved by n slots, n negative to move down (upstream's pointer arithmetic on a StkId). */
stkadd :: fn(o : StkId, n : i64) -> StkId {
    return cast[StkId](cast[i64](o) + n)
}

/** The current call's CallInfo, which a running thread always has (L->ci). */
curci :: fn(L : ptr[lua_State]) -> ptr[mut CallInfo] {
    return bit_cast[ptr[mut CallInfo]](L.ci)
}

/*
 ** Convert an acceptable index to a pointer to its respective value.
 ** Non-valid indices return the special nil value 'G(L)->nilvalue'.
 */
/**
 * The value at acceptable index idx: a stack index (positive from the frame's function, negative from the top), the
 * registry, or an upvalue of the running C closure. An acceptable index past the top, or an upvalue the function
 * doesn't have, gives G(L).nilvalue (isvalid is then false); an unacceptable one ends the program (api_check).
 */
index2value :: fn(L : ptr[mut lua_State], idx : i32) -> ptr[mut TValue] {
    ci := curci(L)
    if idx > 0 {
        o := stkadd(ci.func.p, cast[i64](idx))
        api_check(L, cast[i64](idx) <= cast[i64](ci.top.p) - cast[i64](ci.func.p + 1), "unacceptable index")
        if o >= L.top.p {
            return &G(L).nilvalue
        }
        else {
            return s2v(L, o)
        }
    }
    else if !ispseudo(idx) {
        // negative index
        api_check(L, idx != 0 && -cast[i64](idx) <= cast[i64](L.top.p) - cast[i64](ci.func.p + 1), "invalid index")
        return s2v(L, stkadd(L.top.p, cast[i64](idx)))
    }
    else if idx == LUA_REGISTRYINDEX {
        return &G(L).l_registry
    }
    else {
        // upvalues
        uidx := LUA_REGISTRYINDEX - idx
        api_check(L, uidx <= MAXUPVAL + 1, "upvalue index too large")
        fo := s2v(L, ci.func.p)
        if ttisCclosure(fo) {
            // C closure?
            func := clCvalue(fo)
            upvalue := cclosure_upvalue(func)
            k := uidx - 1
            // Upstream: idx <= func->nupvalues; uidx >= 1 here, and the view's count is nupvalues
            if k >= 0 && cast[usize](k) < upvalue.count {
                return &upvalue[k]
            }
            return &G(L).nilvalue
        }
        else {
            // light C function or Lua function (through a hook)?)
            api_check(L, ttislcf(fo), "caller not a C function")
            return &G(L).nilvalue // no upvalues
        }
    }
}

/*
 ** Convert a valid actual index (not a pseudo-index) to its address.
 */
/** The stack slot of valid index idx: below the top, and not a pseudo-index (api_check). */
index2stack :: fn(L : ptr[mut lua_State], idx : i32) -> StkId {
    ci := curci(L)
    if idx > 0 {
        o := stkadd(ci.func.p, cast[i64](idx))
        api_check(L, o < L.top.p, "invalid index")
        return o
    }
    else {
        // non-positive index
        api_check(L, idx != 0 && -cast[i64](idx) <= cast[i64](L.top.p) - cast[i64](ci.func.p + 1), "invalid index")
        api_check(L, !ispseudo(idx), "invalid index")
        return stkadd(L.top.p, cast[i64](idx))
    }
}

/**
 * Makes sure the stack has room for n more values, growing it if needed, and lets the current frame use them.
 *
 * @param n At least 0.
 * @return 1 if there's room, 0 if the stack can't grow that far (LUAI_MAXSTACK) or there's no memory for it.
 */
lua_checkstack :: fn(L : ptr[mut lua_State], n : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    res : i32
    ci := curci(L)
    api_check(L, n >= 0, "negative 'n'")
    if cast[i64](L.stack_last.p) - cast[i64](L.top.p) > cast[i64](n) {
        // stack large enough?
        res = 1 // yes; check is OK
    }
    else {
        // need to grow stack
        res = luaD_growstack(L, n, 0)?
    }
    if res != 0 && cast[i64](ci.top.p) < cast[i64](L.top.p) + cast[i64](n) {
        ci.top.p = L.top.p + cast[u32](n) // adjust frame top
    }
    lua_unlock(L)
    return .Ok(res)
}

/**
 * Pops n values from from and pushes them, in order, on to: two threads of one state. to's frame must have room for
 * them (api_check). Nothing happens when from is to.
 */
lua_xmove :: fn(from : ptr[mut lua_State], to : ptr[mut lua_State], n : i32) {
    if cast[rawptr](from) == cast[rawptr](to) {
        return void
    }
    api_checkpop(from, n)
    api_check(from, cast[rawptr](G(from)) == cast[rawptr](G(to)), "moving among independent states")
    lua_lock(to)
    api_check(from, cast[i64](curci(to).top.p) - cast[i64](to.top.p) >= cast[i64](n), "stack overflow")
    from.top.p -= cast[u32](n)
    for i in 0..<n {
        // Upstream: setobjs2s(to, ...), reading from's slot as to's; each thread's own here (README, Types)
        setobj2s(to, to.top.p, s2v(from, from.top.p + cast[u32](i)))
        to.top.p += 1 // stack already checked by previous 'api_check'
    }
    lua_unlock(to)
}

/**
 * Sets the function called on an error outside any protected call, returning the one it replaces; null for none.
 *
 * Upstream: such errors return to the host as a Thrown (README, Errors and Yields), so the port never calls it; it is
 * kept for hosts that read it.
 */
lua_atpanic :: fn(L : ptr[mut lua_State], panicf : lua_CFunction?) -> lua_CFunction? {
    lua_lock(L)
    g := G(L)
    old := g.panic
    g.panic = panicf
    lua_unlock(L)
    return old
}

/** The version of Lua the state runs: LUA_VERSION_NUM, 505. */
lua_version :: fn(L : ptr[mut lua_State]) -> lua_Number {
    return LUA_VERSION_NUM
}

/*
 ** basic stack manipulation
 */

/*
 ** convert an acceptable stack index into an absolute index
 */
/** idx as a positive stack index, unchanged when it's positive or a pseudo-index; idx must be acceptable. */
lua_absindex :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    return if idx > 0 || ispseudo(idx) { idx } else { cast[i32](L.top.p - curci(L).func.p) + idx }
}

/** How many values the current frame holds: the index of its top value, 0 when it's empty. */
lua_gettop :: fn(L : ptr[mut lua_State]) -> i32 {
    return cast[i32](L.top.p - (curci(L).func.p + 1))
}

/**
 * Sets the top to idx: an index from the bottom (0 empties the frame; values past the old top are nil), or a negative
 * one from the top (-1 keeps it). To-be-closed values popped are closed, from the top down.
 *
 * @return Raises what a value's __close raises.
 */
lua_settop :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_lock(L)
    ci := curci(L)
    func := ci.func.p
    diff : i64 // difference for new top
    if idx >= 0 {
        api_check(L, cast[i64](idx) <= cast[i64](ci.top.p) - cast[i64](func + 1), "new top too large")
        diff = (cast[i64](func + 1) + cast[i64](idx)) - cast[i64](L.top.p)
        loop {
            if diff <= 0 {
                break
            }
            setnilvalue2s(L, L.top.p) // clear new slots
            L.top.p += 1
            diff -= 1
        }
    }
    else {
        api_check(L, -(cast[i64](idx) + 1) <= cast[i64](L.top.p) - cast[i64](func + 1), "invalid new top")
        diff = cast[i64](idx) + 1 // will "subtract" index (as it is negative)
    }
    newtop := stkadd(L.top.p, diff)
    if diff < 0 && L.tbclist.p >= newtop {
        lua_assert((ci.callstatus & CIST_TBC) != 0)
        newtop = luaF_close(L, newtop, CLOSEKTOP, 0)?
    }
    L.top.p = newtop // correct top only after closing any upvalue
    lua_unlock(L)
    return .Ok
}

/**
 * Closes the to-be-closed value at idx, the newest one, and sets its slot nil (lua_closeslot).
 *
 * @return Raises what its __close raises.
 */
lua_closeslot :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_lock(L)
    level := index2stack(L, idx)
    api_check(L, (curci(L).callstatus & CIST_TBC) != 0 && L.tbclist.p == level, "no variable to close at given level")
    level = luaF_close(L, level, CLOSEKTOP, 0)?
    setnilvalue2s(L, level)
    lua_unlock(L)
    return .Ok
}

/*
 ** Reverse the stack segment from 'from' to 'to'
 ** (auxiliary to 'lua_rotate')
 ** Note that we move(copy) only the value inside the stack.
 ** (We do not move additional fields that may exist.)
 */
/** Reverses the stack slots from from to to, both included; nothing when from >= to. */
reverse :: fn(L : ptr[mut lua_State], from : StkId, to : StkId) {
    f := cast[i64](from)
    t := cast[i64](to)
    loop {
        if f >= t {
            break
        }
        temp : TValue
        setobj(L, &temp, s2v(L, cast[StkId](f)))
        setobjs2s(L, cast[StkId](f), cast[StkId](t))
        setobj2s(L, cast[StkId](t), &temp)
        f += 1
        t -= 1
    }
}

/*
 ** Let x = AB, where A is a prefix of length 'n'. Then,
 ** rotate x n == BA. But BA == (A^r . B^r)^r.
 */
/**
 * Rotates the values from idx to the top by n places toward the top (n positive) or the bottom (n negative); |n| is at
 * most the number of values rotated, and no to-be-closed slot may be among them (api_check).
 */
lua_rotate :: fn(L : ptr[mut lua_State], idx : i32, n : i32) {
    lua_lock(L)
    t := L.top.p - 1 // end of stack segment being rotated
    p := index2stack(L, idx) // start of segment
    api_check(L, L.tbclist.p < p, "moving a to-be-closed slot")
    api_check(L, cast[i64](if n >= 0 { n } else { -n }) <= cast[i64](t) - cast[i64](p) + 1, "invalid 'n'")
    m := if n >= 0 { stkadd(t, -cast[i64](n)) } else { stkadd(p, -cast[i64](n) - 1) } // end of prefix
    reverse(L, p, m) // reverse the prefix with length 'n'
    reverse(L, m + 1, t) // reverse the suffix
    reverse(L, p, t) // reverse the entire segment
    lua_unlock(L)
}

/** Copies the value at fromidx into valid index toidx, which may be an upvalue or the registry. */
lua_copy :: fn(L : ptr[mut lua_State], fromidx : i32, toidx : i32) {
    lua_lock(L)
    fr := index2value(L, fromidx)
    to := index2value(L, toidx)
    api_check(L, isvalid(L, to), "invalid index")
    setobj(L, to, fr)
    if isupvalue(toidx) {
        // function upvalue?
        luaC_barrier(L, obj2gco(clCvalue(s2v(L, curci(L).func.p))), fr)
    }
    /*
     * LUA_REGISTRYINDEX does not need gc barrier
     * (collector revisits it before finishing collection)
     */
    lua_unlock(L)
}

/** Pushes a copy of the value at idx (nil for an acceptable index past the top). */
lua_pushvalue :: fn(L : ptr[mut lua_State], idx : i32) {
    lua_lock(L)
    setobj2s(L, L.top.p, index2value(L, idx))
    api_incr_top(L)
    lua_unlock(L)
}

/*
 ** access functions (stack -> C)
 */

/** The type of the value at idx, a LUA_T constant; LUA_TNONE for a non-valid index. */
lua_type :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    o := index2value(L, idx)
    return if isvalid(L, o) { ttype(o) } else { LUA_TNONE }
}

/** The name of type t, LUA_TNONE ("no value") to LUA_TTHREAD; another t ends the program (api_check). */
lua_typename :: fn(L : ptr[mut lua_State], t : i32) -> string {
    api_check(L, LUA_TNONE <= t && t < LUA_NUMTYPES, "invalid type")
    return ttypename(t)
}

/** 1 if the value at idx is a C function, light or a closure, else 0. */
lua_iscfunction :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    o := index2value(L, idx)
    return if ttislcf(o) || ttisCclosure(o) { 1 } else { 0 }
}

/** 1 if the value at idx is an integer (not a float, nor a string), else 0. */
lua_isinteger :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    o := index2value(L, idx)
    return if ttisinteger(o) { 1 } else { 0 }
}

/** 1 if the value at idx is a number or a string convertible to one, else 0. */
lua_isnumber :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    n : lua_Number
    o := index2value(L, idx)
    return if tonumber(o, &n) { 1 } else { 0 }
}

/** 1 if the value at idx is a string or a number (convertible to a string), else 0. */
lua_isstring :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    o := index2value(L, idx)
    return if ttisstring(o) || cvt2str(o) { 1 } else { 0 }
}

/** 1 if the value at idx is a userdata, full or light, else 0. */
lua_isuserdata :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    o := index2value(L, idx)
    return if ttisfulluserdata(o) || ttislightuserdata(o) { 1 } else { 0 }
}

/** 1 if the values at index1 and index2 are primitively equal (no __eq), else 0; 0 when either index is non-valid. */
lua_rawequal :: fn(L : ptr[mut lua_State], index1 : i32, index2 : i32) -> i32 {
    o1 := index2value(L, index1)
    o2 := index2value(L, index2)
    return if isvalid(L, o1) && isvalid(L, o2) { luaV_rawequalobj(o1, o2) } else { 0 }
}

/**
 * Does arithmetic or bitwise operation op (LUA_OPADD...) on the top two values, or the top one for LUA_OPUNM and
 * LUA_OPBNOT, popping them and pushing the result, with metamethods as Lua does.
 *
 * @return Raises what the operation raises: a type error, integer division by zero, a metamethod's error.
 */
lua_arith :: fn(L : ptr[mut lua_State], op : i32) -> Result[void, Thrown] {
    lua_lock(L)
    if op != LUA_OPUNM && op != LUA_OPBNOT {
        api_checkpop(L, 2) // all other operations expect two operands
    }
    else {
        // for unary operations, add fake 2nd operand
        api_checkpop(L, 1)
        setobjs2s(L, L.top.p, L.top.p - 1)
        api_incr_top(L)
    }
    // first operand at top - 2, second at top - 1; result go to top - 2
    luaO_arith(L, op, s2v(L, L.top.p - 2), s2v(L, L.top.p - 1), L.top.p - 2)?
    L.top.p -= 1 // pop second operand
    lua_unlock(L)
    return .Ok
}

/**
 * Compares the values at index1 and index2 with op, LUA_OPEQ, LUA_OPLT or LUA_OPLE, with metamethods as Lua does.
 *
 * @return 1 if the comparison holds, 0 if not or if either index is non-valid; raises what the comparison raises.
 */
lua_compare :: fn(L : ptr[mut lua_State], index1 : i32, index2 : i32, op : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    i : i32 = 0
    o1 := index2value(L, index1) // may call tag method
    o2 := index2value(L, index2)
    if isvalid(L, o1) && isvalid(L, o2) {
        // Upstream: a switch on op; an if-chain here, as a switch takes no named constants as cases
        if op == LUA_OPEQ {
            i = luaV_equalobj(L, o1, o2)?
        }
        else if op == LUA_OPLT {
            i = luaV_lessthan(L, o1, o2)?
        }
        else if op == LUA_OPLE {
            i = luaV_lessequal(L, o1, o2)?
        }
        else {
            api_check(L, false, "invalid option")
        }
    }
    lua_unlock(L)
    return .Ok(i)
}

/**
 * Writes the number at idx into buff as Lua writes numbers, with a '\0' after it.
 *
 * @param buff At least LUA_N2SBUFFSZ bytes.
 * @return The bytes written, the '\0' counted; 0, and nothing written, when the value isn't a number.
 */
lua_numbertocstring :: fn(L : ptr[mut lua_State], idx : i32, buff : mut u8[]) -> u32 {
    o := index2value(L, idx)
    if ttisnumber(o) {
        len := luaO_tostringbuff(o, buff)
        // Bounds: luaO_tostringbuff writes fewer than LUA_N2SBUFFSZ bytes
        if cast[usize](len) < buff.count {
            buff[len] = 0 // add final zero
        }
        len += 1
        return len
    }
    else {
        return 0
    }
}

/**
 * Charges the budget of L's state for reading the value at idx as a numeral when it's a string (luaV_strtoncharge), for
 * a library function about to convert it (luaL_checknumber, luaL_checkinteger, tonumber...): the conversions
 * themselves (lua_tonumberx, lua_tointegerx, lua_stringtonumber) can't raise. Nothing for any other value or with no
 * budget.
 *
 * Upstream: an addition (plan 9.5).
 *
 * @return Raises "budget exceeded" when the budget hasn't the steps left, before the conversion.
 */
luai_strtoncharge :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    if G(L).budget < 0 {
        return .Ok // no budget: not even the value looked at
    }
    lua_lock(L)
    luaV_strtoncharge(L, index2value(L, idx))? // a raise leaves it locked, as lua_error does
    lua_unlock(L)
    return .Ok
}

/**
 * Charges the budget of L's state for comparing the values at index1 and index2 byte by byte, when they're two long
 * strings of one length and not one string (luaV_equalobj's charge), or for finding the key at index1 in a table, when
 * index2 is 0 and the key is a long string (luaV_lngkeycharge): for a library function about to call lua_rawequal or
 * lua_rawget, which can't raise. Nothing otherwise, or with no budget.
 *
 * Upstream: an addition (plan 9.5).
 *
 * @return Raises "budget exceeded" when the budget hasn't the steps left, before the comparison.
 */
luai_lngkeycharge :: fn(L : ptr[mut lua_State], index1 : i32, index2 : i32) -> Result[void, Thrown] {
    if G(L).budget < 0 {
        return .Ok // no budget: not even the values looked at
    }
    lua_lock(L)
    o1 := index2value(L, index1)
    if index2 == 0 {
        luaV_lngkeycharge(L, o1)? // a raise leaves it locked, as lua_error does
    }
    else {
        o2 := index2value(L, index2)
        if ttislngstring(o1)
            && ttislngstring(o2)
            && tsvalue(o1) != tsvalue(o2)
            && tsslen(tsvalue(o1)) == tsslen(tsvalue(o2)) {
            luaV_lngkeycharge(L, o1)? // a raise leaves it locked, as lua_error does
        }
    }
    lua_unlock(L)
    return .Ok
}

/**
 * Pushes the number numeral s denotes, converted as Lua's lexer converts it (an integer, or a float).
 *
 * @return The numeral's size plus one (upstream's '\0' counted); 0, and nothing pushed, when s isn't a numeral.
 */
lua_stringtonumber :: fn(L : ptr[mut lua_State], s : string) -> usize {
    sz := luaO_str2num(s, s2v(L, L.top.p))
    if sz != 0 {
        api_incr_top(L)
    }
    return sz
}

/**
 * The value at idx as a float: a number, or a string convertible to one.
 *
 * @param pisnum When given, set to whether it converted.
 * @return The float; 0 when it doesn't convert.
 */
lua_tonumberx :: fn(L : ptr[mut lua_State], idx : i32, pisnum : ptr[mut i32]?) -> lua_Number {
    n : lua_Number = 0
    o := index2value(L, idx)
    isnum := tonumber(o, &n)
    if pisnum is_some {
        bit_cast[ptr[mut i32]](pisnum)^ = if isnum { 1 } else { 0 }
    }
    return n
}

/**
 * The value at idx as an integer: an integer, a float with an integral value in range, or a string convertible to
 * either.
 *
 * @param pisnum When given, set to whether it converted.
 * @return The integer; 0 when it doesn't convert.
 */
lua_tointegerx :: fn(L : ptr[mut lua_State], idx : i32, pisnum : ptr[mut i32]?) -> lua_Integer {
    res : lua_Integer = 0
    o := index2value(L, idx)
    isnum := tointeger(o, &res)
    if pisnum is_some {
        bit_cast[ptr[mut i32]](pisnum)^ = if isnum { 1 } else { 0 }
    }
    return res
}

/** 0 if the value at idx is false or nil (or idx is non-valid), else 1. */
lua_toboolean :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    o := index2value(L, idx)
    return if !l_isfalse(o) { 1 } else { 0 }
}

/**
 * The value at idx as a string. A number is converted, and replaced in its slot by the string (which confuses lua_next
 * when it's a key being traversed).
 *
 * @param len When given, set to the string's length; 0 when it isn't one.
 * @return The string's bytes, valid while the string is on the stack; null when the value is neither a string nor a
 *     number. Raises a memory error.
 */
lua_tolstring :: fn(L : ptr[mut lua_State], idx : i32, len : ptr[mut usize]?) -> Result[string?, Thrown] {
    lua_lock(L)
    o := index2value(L, idx)
    if !ttisstring(o) {
        if !cvt2str(o) {
            // not convertible?
            if len is_some {
                bit_cast[ptr[mut usize]](len)^ = 0
            }
            lua_unlock(L)
            return .Ok(null)
        }
        luaO_tostring(L, o)?
        luaC_checkGC(L)?
        o = index2value(L, idx) // previous call may reallocate the stack
    }
    lua_unlock(L)
    if len is_some {
        return .Ok(bytes_string(getlstr(tsvalue(o), bit_cast[ptr[mut usize]](len))))
    }
    else {
        return .Ok(bytes_string(getstr(tsvalue(o))))
    }
}

/**
 * The raw length of the value at idx: a string's bytes, a full userdata's bytes, a table's border without __len; 0 for
 * anything else.
 */
lua_rawlen :: fn(L : ptr[mut lua_State], idx : i32) -> lua_Unsigned {
    o := index2value(L, idx)
    tag := cast[lu_byte](ttypetag(o))
    // Upstream: a switch on the tag; an if-chain here, as a switch takes no named constants as cases
    if tag == LUA_VSHRSTR {
        return cast[lua_Unsigned](tsvalue(o).shrlen)
    }
    else if tag == LUA_VLNGSTR {
        return cast[lua_Unsigned](tsvalue(o).u.lnglen)
    }
    else if tag == LUA_VUSERDATA {
        return cast[lua_Unsigned](uvalue(o).len)
    }
    else if tag == LUA_VTABLE {
        lua_lock(L)
        res := luaH_getn(L, hvalue(o))
        lua_unlock(L)
        return res
    }
    else {
        return 0
    }
}

/** The C function at idx, light or a closure's; null when the value isn't one. */
lua_tocfunction :: fn(L : ptr[mut lua_State], idx : i32) -> lua_CFunction? {
    o := index2value(L, idx)
    if ttislcf(o) {
        return fvalue(o)
    }
    else if ttisCclosure(o) {
        return clCvalue(o).f
    }
    else {
        return null // not a C function
    }
}

/** A full userdata's memory, or a light userdata's pointer; null for anything else. */
touserdata :: fn(o : ptr[TValue]) -> rawptr {
    t := ttype(o)
    // Upstream: a switch on the type; an if-chain here, as a switch takes no named constants as cases
    if t == LUA_TUSERDATA {
        return cast[rawptr](getudatamem(uvalue(o)).data)
    }
    else if t == LUA_TLIGHTUSERDATA {
        return pvalue(o)
    }
    else {
        return null
    }
}

/** The value at idx's memory, for a full userdata, or pointer, for a light one; null for anything else. */
lua_touserdata :: fn(L : ptr[mut lua_State], idx : i32) -> rawptr {
    o := index2value(L, idx)
    return touserdata(o)
}

/** The thread at idx; null when the value isn't one. */
lua_tothread :: fn(L : ptr[mut lua_State], idx : i32) -> ptr[mut lua_State]? {
    o := index2value(L, idx)
    return if !ttisthread(o) { null } else { thvalue(o) }
}

/*
 ** Returns a pointer to the internal representation of an object.
 ** Note that ISO C does not allow the conversion of a pointer to
 ** function to a 'void*', so the conversion here goes through
 ** a 'size_t'. (As the returned pointer is only informative, this
 ** conversion should not be a problem.)
 */
/**
 * An address identifying the value at idx, only to tell values apart or print them: a light C function's code, a
 * userdata's memory, an object's address; null for a value that isn't an object.
 */
lua_topointer :: fn(L : ptr[mut lua_State], idx : i32) -> rawptr {
    o := index2value(L, idx)
    tag := cast[lu_byte](ttypetag(o))
    // Upstream: a switch on the tag; an if-chain here, as a switch takes no named constants as cases
    if tag == LUA_VLCF {
        f := fvalue(o)
        return bit_cast[rawptr](f)
    }
    else if tag == LUA_VUSERDATA || tag == LUA_VLIGHTUSERDATA {
        return touserdata(o)
    }
    else {
        if iscollectable(o) {
            return cast[rawptr](gcvalue(o))
        }
        else {
            return null
        }
    }
}

/*
 ** push functions (C -> stack)
 */

/** Pushes nil. */
lua_pushnil :: fn(L : ptr[mut lua_State]) {
    lua_lock(L)
    setnilvalue2s(L, L.top.p)
    api_incr_top(L)
    lua_unlock(L)
}

/** Pushes float n. */
lua_pushnumber :: fn(L : ptr[mut lua_State], n : lua_Number) {
    lua_lock(L)
    setfltvalue(s2v(L, L.top.p), n)
    api_incr_top(L)
    lua_unlock(L)
}

/** Pushes integer n. */
lua_pushinteger :: fn(L : ptr[mut lua_State], n : lua_Integer) {
    lua_lock(L)
    setivalue(s2v(L, L.top.p), n)
    api_incr_top(L)
    lua_unlock(L)
}

/*
 ** Pushes on the stack a string with given length. Avoid using 's' when
 ** 'len' == 0 (as 's' can be NULL in that case), due to later use of
 ** 'memcmp' and 'memcpy'.
 */
/**
 * Pushes a Lua string of s's first len bytes, which may hold '\0's; len must be at most s's count.
 *
 * @return The new string's bytes, valid while it's on the stack; raises a memory error.
 */
lua_pushlstring :: fn(L : ptr[mut lua_State], s : string, len : usize) -> Result[string, Thrown] {
    lua_lock(L)
    ts := if len == 0 { luaS_new(L, "")? } else { luaS_newlstr(L, s, len)? }
    setsvalue2s(L, L.top.p, ts)
    api_incr_top(L)
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok(bytes_string(getstr(ts)))
}

/**
 * Pushes an external string: s's first len bytes, which Lua uses in place, without copying, whatever len is (a short
 * one too), and gives back through falloc(ud, s, len + 1, 0) once, when the string is freed (at lua_close at the
 * latest). It's equal to the interned string of the same bytes; a table key interns a short one (luaS_normstr).
 *
 * @param s The bytes, with a '\0' at s[len] (api_check), so s's count is more than len. Lua reads them until falloc
 *     is called, or until the state is closed when falloc is null.
 * @param falloc What frees s; null when s must never be freed (a constant, outliving the state).
 * @param ud Passed to falloc.
 * @return The string's bytes, s's own; raises a memory error, after giving s back through falloc.
 */
lua_pushexternalstring :: fn(
    L : ptr[mut lua_State],
    s #escaping : string,
    len : usize,
    falloc : lua_Alloc?,
    ud #escaping : rawptr
) -> Result[string, Thrown] {
    lua_lock(L)
    api_check(L, len <= MAX_SIZE, "string too large")
    bytes := string_bytes(s)
    api_check(L, len < bytes.count && bytes[len] == 0, "string not ending with zero")
    ts := luaS_newextlstr(L, s, len, falloc, ud)?
    setsvalue2s(L, L.top.p, ts)
    api_incr_top(L)
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok(bytes_string(getstr(ts)))
}

/**
 * Pushes s as a Lua string, or nil when s is null.
 *
 * Upstream: s ends at its first '\0', as a C string; a Hemera string's bytes are all pushed, as lua_pushlstring.
 *
 * @return The new string's bytes; null when nil was pushed. Raises a memory error.
 */
lua_pushstring :: fn(L : ptr[mut lua_State], s : string?) -> Result[string?, Thrown] {
    lua_lock(L)
    ret : string? = null
    if s is_none {
        setnilvalue2s(L, L.top.p)
    }
    else {
        ts := luaS_new(L, s or_else "")?
        setsvalue2s(L, L.top.p, ts)
        ret = bytes_string(getstr(ts)) // internal copy's address
    }
    api_incr_top(L)
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok(ret)
}

/**
 * Pushes fmt with its conversions replaced by argp's values, as luaO_pushvfstring.
 *
 * @return The new string's bytes; null on a memory error, whose message is then pushed instead (5.5 reports rather
 *     than raises it). Raises only what a collection raises.
 */
lua_pushvfstring :: fn(L : ptr[mut lua_State], fmt : string, argp : any[]) -> Result[string?, Thrown] {
    lua_lock(L)
    ret := luaO_pushvfstring(L, fmt, argp)?
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok(ret)
}

/**
 * Pushes fmt with its conversions replaced by args, as luaO_pushvfstring: %s, %c, %d, %I, %f, %p, %U and %%.
 *
 * @return The new string's bytes; raises a memory error.
 */
lua_pushfstring :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Result[string, Thrown] {
    lua_lock(L)
    // Upstream: lobject.h's pushvfstring macro, which raises when luaO_pushvfstring fails
    ret := luaO_pushvfstring(L, fmt, args)?
    if ret is_none {
        return .Error(luaD_throw(L, LUA_ERRMEM))
    }
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok(ret or_else "")
}

/**
 * Pushes C function fn_ with the top n values as its upvalues, popping them; with n 0, a light C function.
 *
 * @param n 0 to MAXUPVAL (255).
 * @return Raises a memory error.
 */
lua_pushcclosure :: fn(L : ptr[mut lua_State], fn_ : lua_CFunction, n : i32) -> Result[void, Thrown] {
    lua_lock(L)
    if n == 0 {
        setfvalue(s2v(L, L.top.p), fn_)
        api_incr_top(L)
    }
    else {
        api_checkpop(L, n)
        api_check(L, n <= MAXUPVAL, "upvalue index too large")
        cl := luaF_newCclosure(L, n)?
        cl.f = fn_
        upvalue := cclosure_upvalue(cl)
        for i in 0..<upvalue.count {
            setobj2n(L, &upvalue[i], s2v(L, L.top.p - cast[u32](n) + cast[u32](i)))
            // does not need barrier because closure is white
            lua_assert(iswhite(obj2gco(cl)))
        }
        L.top.p -= cast[u32](n)
        setclCvalue(L, s2v(L, L.top.p), cl)
        api_incr_top(L)
        luaC_checkGC(L)?
    }
    lua_unlock(L)
    return .Ok
}

/** Pushes true when b isn't 0, else false. */
lua_pushboolean :: fn(L : ptr[mut lua_State], b : i32) {
    lua_lock(L)
    if b != 0 {
        setbtvalue(s2v(L, L.top.p))
    }
    else {
        setbfvalue(s2v(L, L.top.p))
    }
    api_incr_top(L)
    lua_unlock(L)
}

/** Pushes light userdata p, which Lua only keeps and compares. */
lua_pushlightuserdata :: fn(L : ptr[mut lua_State], p #escaping : rawptr) {
    lua_lock(L)
    setpvalue(s2v(L, L.top.p), p)
    api_incr_top(L)
    lua_unlock(L)
}

/** Pushes thread L itself; 1 if it's its state's main thread, else 0. */
lua_pushthread :: fn(L : ptr[mut lua_State]) -> i32 {
    lua_lock(L)
    setthvalue(L, s2v(L, L.top.p), cast[ptr[mut lua_State]](onheap(L)))
    api_incr_top(L)
    lua_unlock(L)
    return if cast[rawptr](mainthread(G(L))) == cast[rawptr](L) { 1 } else { 0 }
}

/*
 ** get functions (Lua -> stack)
 */

/** Pushes t[k] for string k (all its bytes, '\0's included), with metamethods; its type, a LUA_T constant. */
auxgetstr :: fn(L : ptr[mut lua_State], t : ptr[TValue], k : string) -> Result[i32, Thrown] {
    tag : lu_byte
    str := luaS_new(L, k)? // Upstream: k is a C string, the key up to its first '\0'; here all of k's bytes
    /*
     * Upstream: luaV_fastget(t, str, s2v(L->top.p), luaH_getstr, tag), written out: luaH_getstr's key is #escaping,
     * which the generic luaV_fastget can't pass on
     */
    tag = if !ttistable(t) { LUA_VNOTABLE } else { luaH_getstr(hvalue(t), str, s2v(L, L.top.p)) }
    if !tagisempty(tag) {
        api_incr_top(L)
    }
    else {
        setsvalue2s(L, L.top.p, str)
        api_incr_top(L)
        tag = luaV_finishget(L, t, s2v(L, L.top.p - 1), L.top.p - 1, tag)?
    }
    lua_unlock(L) // lock done by caller
    return .Ok(novariant(cast[i32](tag)))
}

/*
 ** The following function assumes that the registry cannot be a weak
 ** table; so, an emergency collection while using the global table
 ** cannot collect it.
 */
/** Copies the global table, the registry's LUA_RIDX_GLOBALS, into gt. */
getGlobalTable :: fn(L : ptr[mut lua_State], gt : ptr[mut TValue]) {
    registry := hvalue(&G(L).l_registry)
    tag := luaH_getint(registry, LUA_RIDX_GLOBALS, gt)
    api_check(L, novariant(cast[i32](tag)) == LUA_TTABLE, "global table must exist")
}

/** Pushes global name's value; its type. Raises what an __index of the globals raises. */
lua_getglobal :: fn(L : ptr[mut lua_State], name : string) -> Result[i32, Thrown] {
    lua_lock(L) // unlock done in 'auxgetstr'
    gt : TValue
    getGlobalTable(L, &gt)
    return auxgetstr(L, &gt, name)
}

/**
 * Replaces the key on top with t[key], t the value at idx, with metamethods; its type. Raises what indexing raises.
 */
lua_gettable :: fn(L : ptr[mut lua_State], idx : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    tag : lu_byte
    api_checkpop(L, 1)
    t := index2value(L, idx)
    luaV_lngkeycharge(L, s2v(L, L.top.p - 1))? // Upstream: plan 9.5, an addition
    tag = luaV_fastget(t, s2v(L, L.top.p - 1), s2v(L, L.top.p - 1), luaH_get)
    if tagisempty(tag) {
        tag = luaV_finishget(L, t, s2v(L, L.top.p - 1), L.top.p - 1, tag)?
    }
    lua_unlock(L)
    return .Ok(novariant(cast[i32](tag)))
}

/** Pushes t[k], t the value at idx, with metamethods; its type. Raises what indexing raises. */
lua_getfield :: fn(L : ptr[mut lua_State], idx : i32, k : string) -> Result[i32, Thrown] {
    lua_lock(L) // unlock done in 'auxgetstr'
    return auxgetstr(L, index2value(L, idx), k)
}

/** Pushes t[n], t the value at idx, with metamethods; its type. Raises what indexing raises. */
lua_geti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> Result[i32, Thrown] {
    lua_lock(L)
    tag : lu_byte
    t := index2value(L, idx)
    tag = luaV_fastgeti(t, n, s2v(L, L.top.p))
    if tagisempty(tag) {
        key : TValue
        setivalue(&key, n)
        tag = luaV_finishget(L, t, &key, L.top.p, tag)?
    }
    api_incr_top(L)
    lua_unlock(L)
    return .Ok(novariant(cast[i32](tag)))
}

/** Finishes a raw get whose value is in the top slot, or absent (tag empty): pushes it, or nil; its type. */
finishrawget :: fn(L : ptr[mut lua_State], tag : lu_byte) -> i32 {
    if tagisempty(tag) {
        // avoid copying empty items to the stack
        setnilvalue2s(L, L.top.p)
    }
    api_incr_top(L)
    lua_unlock(L)
    return novariant(cast[i32](tag))
}

/** The table at idx, which must be one (api_check). */
gettable :: fn(L : ptr[mut lua_State], idx : i32) -> ptr[mut Table] {
    t := index2value(L, idx)
    api_check(L, ttistable(t), "table expected")
    return hvalue(t)
}

/** Replaces the key on top with t[key], t the table at idx, without metamethods; its type. */
lua_rawget :: fn(L : ptr[mut lua_State], idx : i32) -> i32 {
    lua_lock(L)
    api_checkpop(L, 1)
    t := gettable(L, idx)
    tag := luaH_get(t, s2v(L, L.top.p - 1), s2v(L, L.top.p - 1))
    L.top.p -= 1 // pop key
    return finishrawget(L, tag)
}

/** Pushes t[n], t the table at idx, without metamethods; its type. */
lua_rawgeti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> i32 {
    lua_lock(L)
    t := gettable(L, idx)
    tag := luaH_fastgeti(t, n, s2v(L, L.top.p))
    return finishrawget(L, tag)
}

/** Pushes t[p], t the table at idx and p a light userdata, without metamethods; its type. */
lua_rawgetp :: fn(L : ptr[mut lua_State], idx : i32, p #escaping : rawptr) -> i32 {
    lua_lock(L)
    k : TValue
    t := gettable(L, idx)
    setpvalue(&k, p)
    return finishrawget(L, luaH_get(t, &k, s2v(L, L.top.p)))
}

/**
 * Pushes a new table with room for narray array elements and nrec others, as hints.
 *
 * @return Raises a memory error, or "table overflow" for sizes past a table's limits.
 */
lua_createtable :: fn(L : ptr[mut lua_State], narray : i32, nrec : i32) -> Result[void, Thrown] {
    lua_lock(L)
    t := luaH_new(L)?
    sethvalue2s(L, L.top.p, t)
    api_incr_top(L)
    if narray > 0 || nrec > 0 {
        luaH_resize(L, t, cast[u32](narray), cast[u32](nrec))?
    }
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok
}

/** Pushes the metatable of the value at objindex and gives 1; gives 0, pushing nothing, when it has none. */
lua_getmetatable :: fn(L : ptr[mut lua_State], objindex : i32) -> i32 {
    lua_lock(L)
    mt : ptr[mut Table]?
    res : i32 = 0
    obj := index2value(L, objindex)
    t := ttype(obj)
    // Upstream: a switch on the type; an if-chain here, as a switch takes no named constants as cases
    if t == LUA_TTABLE {
        mt = hvalue(obj).metatable
    }
    else if t == LUA_TUSERDATA {
        mt = uvalue(obj).metatable
    }
    else {
        // Bounds: a value's type is below LUA_NUMTYPES
        if t < 0 || t >= LUA_NUMTYPES {
            abort_state("lua_getmetatable: a value of no type")
        }
        mt = G(L).mt[t]
    }
    if mt is_some {
        sethvalue2s(L, L.top.p, bit_cast[ptr[mut Table]](mt))
        api_incr_top(L)
        res = 1
    }
    lua_unlock(L)
    return res
}

/**
 * Pushes user value n, from 1, of the full userdata at idx; its type, or LUA_TNONE (pushing nil) when the userdata
 * hasn't that many.
 */
lua_getiuservalue :: fn(L : ptr[mut lua_State], idx : i32, n : i32) -> i32 {
    lua_lock(L)
    t : i32
    o := index2value(L, idx)
    api_check(L, ttisfulluserdata(o), "full userdata expected")
    uv := udata_uv(uvalue(o))
    if n <= 0 || cast[usize](n) > uv.count {
        setnilvalue2s(L, L.top.p)
        t = LUA_TNONE
    }
    else {
        setobj2s(L, L.top.p, &uv[n - 1].uv)
        t = ttype(s2v(L, L.top.p))
    }
    api_incr_top(L)
    lua_unlock(L)
    return t
}

/*
 ** set functions (stack -> Lua)
 */

/*
 ** t[k] = value at the top of the stack (where 'k' is a string)
 */
/**
 * Sets t[k] for string k (all its bytes, '\0's included) to the top value, with metamethods, popping it. Raises
 * what the assignment raises.
 */
auxsetstr :: fn(L : ptr[mut lua_State], t : ptr[TValue], k : string) -> Result[void, Thrown] {
    hres : i32
    str := luaS_new(L, k)? // Upstream: k is a C string, the key up to its first '\0'; here all of k's bytes
    api_checkpop(L, 1)
    hres = luaV_fastset(t, str, s2v(L, L.top.p - 1), luaH_psetstr)
    if hres == HOK {
        luaV_finishfastset(L, t, s2v(L, L.top.p - 1))
        L.top.p -= 1 // pop value
    }
    else {
        setsvalue2s(L, L.top.p, str) // push 'str' (to make it a TValue)
        api_incr_top(L)
        luaV_finishset(L, t, s2v(L, L.top.p - 1), s2v(L, L.top.p - 2), hres)?
        L.top.p -= 2 // pop value and key
    }
    lua_unlock(L) // lock done by caller
    return .Ok
}

/** Sets global name to the top value, popping it. Raises what a __newindex of the globals raises. */
lua_setglobal :: fn(L : ptr[mut lua_State], name : string) -> Result[void, Thrown] {
    lua_lock(L) // unlock done in 'auxsetstr'
    gt : TValue
    getGlobalTable(L, &gt)
    return auxsetstr(L, &gt, name)
}

/**
 * Sets t[k] = v, t the value at idx, k and v the two top values, with metamethods, popping both. Raises what the
 * assignment raises.
 */
lua_settable :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_lock(L)
    hres : i32
    api_checkpop(L, 2)
    t := index2value(L, idx)
    luaV_lngkeycharge(L, s2v(L, L.top.p - 2))? // Upstream: plan 9.5, an addition
    hres = luaV_fastset(t, s2v(L, L.top.p - 2), s2v(L, L.top.p - 1), luaH_pset)
    if hres == HOK {
        luaV_finishfastset(L, t, s2v(L, L.top.p - 1))
    }
    else {
        luaV_finishset(L, t, s2v(L, L.top.p - 2), s2v(L, L.top.p - 1), hres)?
    }
    L.top.p -= 2 // pop index and value
    lua_unlock(L)
    return .Ok
}

/** Sets t[k] to the top value, t the value at idx, with metamethods, popping it. Raises what the assignment raises. */
lua_setfield :: fn(L : ptr[mut lua_State], idx : i32, k : string) -> Result[void, Thrown] {
    lua_lock(L) // unlock done in 'auxsetstr'
    return auxsetstr(L, index2value(L, idx), k)
}

/** Sets t[n] to the top value, t the value at idx, with metamethods, popping it. Raises what the assignment raises. */
lua_seti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> Result[void, Thrown] {
    lua_lock(L)
    hres : i32
    api_checkpop(L, 1)
    t := index2value(L, idx)
    hres = luaV_fastseti(t, n, s2v(L, L.top.p - 1))
    if hres == HOK {
        luaV_finishfastset(L, t, s2v(L, L.top.p - 1))
    }
    else {
        temp : TValue
        setivalue(&temp, n)
        luaV_finishset(L, t, &temp, s2v(L, L.top.p - 1), hres)?
    }
    L.top.p -= 1 // pop value
    lua_unlock(L)
    return .Ok
}

/**
 * Sets t[key] to the top value, t the table at idx, without metamethods, popping n values (the value, and the key when
 * it's on the stack). Raises "index is nil", "index is NaN", or a memory error.
 */
aux_rawset :: fn(L : ptr[mut lua_State], idx : i32, key : ptr[mut TValue], n : i32) -> Result[void, Thrown] {
    lua_lock(L)
    api_checkpop(L, n)
    t := gettable(L, idx)
    luaV_lngkeycharge(L, key)? // Upstream: plan 9.5, an addition
    luaH_set(L, t, key, s2v(L, L.top.p - 1))?
    invalidateTMcache(t)
    luaC_barrierback(L, obj2gco(t), s2v(L, L.top.p - 1))
    L.top.p -= cast[u32](n)
    lua_unlock(L)
    return .Ok
}

/** Sets t[k] = v raw, t the table at idx, k and v the two top values, popping both. Raises as aux_rawset. */
lua_rawset :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    return aux_rawset(L, idx, s2v(L, L.top.p - 2), 2)
}

/** Sets t[p] raw to the top value, t the table at idx and p a light userdata, popping it. Raises a memory error. */
lua_rawsetp :: fn(L : ptr[mut lua_State], idx : i32, p #escaping : rawptr) -> Result[void, Thrown] {
    k : TValue
    setpvalue(&k, p)
    return aux_rawset(L, idx, &k, 1)
}

/** Sets t[n] raw to the top value, t the table at idx, popping it. Raises a memory error. */
lua_rawseti :: fn(L : ptr[mut lua_State], idx : i32, n : lua_Integer) -> Result[void, Thrown] {
    lua_lock(L)
    api_checkpop(L, 1)
    t := gettable(L, idx)
    luaH_setint(L, t, n, s2v(L, L.top.p - 1))?
    luaC_barrierback(L, obj2gco(t), s2v(L, L.top.p - 1))
    L.top.p -= 1
    lua_unlock(L)
    return .Ok
}

/**
 * Pops a table, or nil, and makes it the metatable of the value at objindex: a table's or a full userdata's own, or
 * else the one all values of its type share.
 *
 * @return 1. Never raises: marking the object for finalization (luaC_checkfinalizer) raises nothing; the Result is
 *     the API's shape, kept should a later release raise here.
 */
lua_setmetatable :: fn(L : ptr[mut lua_State], objindex : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    mt : ptr[mut Table]?
    api_checkpop(L, 1)
    obj := index2value(L, objindex)
    if ttisnil(s2v(L, L.top.p - 1)) {
        mt = null
    }
    else {
        api_check(L, ttistable(s2v(L, L.top.p - 1)), "table expected")
        mt = hvalue(s2v(L, L.top.p - 1))
    }
    t := ttype(obj)
    // Upstream: a switch on the type; an if-chain here, as a switch takes no named constants as cases
    if t == LUA_TTABLE {
        hvalue(obj).metatable = mt
        if mt is_some {
            m := bit_cast[ptr[mut Table]](mt)
            luaC_objbarrier(L, gcvalue(obj), obj2gco(m))
            luaC_checkfinalizer(L, gcvalue(obj), m)
        }
    }
    else if t == LUA_TUSERDATA {
        uvalue(obj).metatable = mt
        if mt is_some {
            m := bit_cast[ptr[mut Table]](mt)
            luaC_objbarrier(L, obj2gco(uvalue(obj)), obj2gco(m))
            luaC_checkfinalizer(L, gcvalue(obj), m)
        }
    }
    else {
        // Bounds: a value's type is below LUA_NUMTYPES
        if t < 0 || t >= LUA_NUMTYPES {
            abort_state("lua_setmetatable: a value of no type")
        }
        G(L).mt[t] = mt
    }
    L.top.p -= 1
    lua_unlock(L)
    return .Ok(1)
}

/**
 * Pops a value into user value n, from 1, of the full userdata at idx.
 *
 * @return 1, or 0 (still popping) when the userdata hasn't that many user values.
 */
lua_setiuservalue :: fn(L : ptr[mut lua_State], idx : i32, n : i32) -> i32 {
    lua_lock(L)
    res : i32
    api_checkpop(L, 1)
    o := index2value(L, idx)
    api_check(L, ttisfulluserdata(o), "full userdata expected")
    uv := udata_uv(uvalue(o))
    k := cast[u32](n) - 1
    if !(cast[usize](k) < uv.count) {
        res = 0 // 'n' not in [1, uvalue(o)->nuvalue]
    }
    else {
        setobj(L, &uv[k].uv, s2v(L, L.top.p - 1))
        luaC_barrierback(L, gcvalue(o), s2v(L, L.top.p - 1))
        res = 1
    }
    L.top.p -= 1
    lua_unlock(L)
    return res
}

/*
 ** 'load' and 'call' functions (run Lua code)
 */

/** Checks that a call of na arguments wanting nr results fits the frame, and nr is valid (checkresults). */
checkresults :: fn(L : ptr[mut lua_State], na : i32, nr : i32, location := #caller_location) {
    api_check(
        L,
        nr == LUA_MULTRET || cast[i64](curci(L).top.p) - cast[i64](L.top.p) >= cast[i64](nr) - cast[i64](na),
        "results from function overflow current stack size",
        location
    )
    api_check(L, LUA_MULTRET <= nr && nr <= MAXRESULTS, "invalid number of results", location)
}

/**
 * Calls the function below the top nargs values with them, popping it and them and pushing nresults results
 * (LUA_MULTRET for all). With k given and L yieldable, a yield in the call resumes into k(L, LUA_YIELD, ctx) in place
 * of returning here.
 *
 * @return Raises what the call raises; a yield, when it may.
 */
lua_callk :: fn(
    L : ptr[mut lua_State],
    nargs : i32,
    nresults : i32,
    ctx : lua_KContext,
    k : lua_KFunction?
) -> Result[void, Thrown] {
    lua_lock(L)
    api_check(L, k is_none || !isLua(curci(L)), "cannot use continuations inside hooks")
    api_checkpop(L, nargs + 1)
    api_check(L, L.status == LUA_OK, "cannot do calls on non-normal thread")
    checkresults(L, nargs, nresults)
    func := L.top.p - cast[u32](nargs + 1)
    if k is_some && yieldable(L) {
        // need to prepare continuation?
        ci := curci(L)
        ci.u.c.k = k // save continuation
        ci.u.c.ctx = ctx // save context
        luaD_call(L, func, nresults)? // do the call
    }
    else {
        // no continuation or no yieldable
        luaD_callnoyield(L, func, nresults)? // just do the call
    }
    adjustresults(L, nresults)
    lua_unlock(L)
    return .Ok
}

/*
 ** Execute a protected call.
 */
/** f_call's data: the function to call and the results it wants. */
CallS :: struct {
    // data to 'f_call'
    func : StkId,
    nresults : i32,
}

/** lua_pcallk's protected function: calls c.func, c a CallS, as a non-yieldable call. */
// Upstream: a Pfunc; its type is that function type's
f_call :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c := cast[ptr[mut CallS]](ud)
    return luaD_callnoyield(L, c.func, c.nresults)
}

/**
 * lua_callk in protected mode: an error in the call is caught, its stack unwound, and the error object (passed through
 * the message handler at errfunc first, when it isn't 0) pushed in place of the results.
 *
 * @param errfunc 0, or the stack index of a message handler.
 * @return LUA_OK or the error's status (LUA_ERRRUN, LUA_ERRMEM, LUA_ERRERR); raises only a yield, with k given and L
 *     yieldable, which resumes into k.
 */
lua_pcallk :: fn(
    L : ptr[mut lua_State],
    nargs : i32,
    nresults : i32,
    errfunc : i32,
    ctx : lua_KContext,
    k : lua_KFunction?
) -> Result[i32, Thrown] {
    lua_lock(L)
    c : CallS
    status : TStatus
    func : int
    api_check(L, k is_none || !isLua(curci(L)), "cannot use continuations inside hooks")
    api_checkpop(L, nargs + 1)
    api_check(L, L.status == LUA_OK, "cannot do calls on non-normal thread")
    checkresults(L, nargs, nresults)
    if errfunc == 0 {
        func = 0
    }
    else {
        o := index2stack(L, errfunc)
        api_check(L, ttisfunction(s2v(L, o)), "error handler must be a function")
        func = cast[int](savestack(L, o))
    }
    c.func = L.top.p - cast[u32](nargs + 1) // function to be called
    if k is_none || !yieldable(L) {
        // no continuation or no yieldable?
        c.nresults = nresults // do a 'conventional' protected call
        status = luaD_pcall(L, f_call, cast[rawptr](&c), cast[int](savestack(L, c.func)), func)?
        if status != LUA_OK && G(L).budget == 0 && L.nerrorJmp > 0 {
            /*
             * Upstream: an addition for lua_host (lua_setbudget): with the budget exhausted, the error isn't caught
             * here but raised again in the caller, its object on top where luaD_pcall put it. Only where something
             * catches it (a protected call on L): a host's own lua_pcall at its base level still gets the status.
             */
            return .Error(luaD_throw(L, status))
        }
    }
    else {
        // prepare continuation (call is already protected by 'resume')
        ci := curci(L)
        ci.u.c.k = k // save continuation
        ci.u.c.ctx = ctx // save context
        // save information for error recovery
        ci.u2.funcidx = cast[i32](savestack(L, c.func))
        ci.u.c.old_errfunc = L.errfunc
        L.errfunc = func
        setoah(ci, L.allowhook != 0) // save value of 'allowhook'
        ci.callstatus |= CIST_YPCALL // function can do error recovery
        luaD_call(L, c.func, nresults)? // do the call
        ci.callstatus &= ~CIST_YPCALL
        L.errfunc = ci.u.c.old_errfunc
        status = LUA_OK // if it is here, there were no errors
    }
    adjustresults(L, nresults)
    lua_unlock(L)
    return .Ok(APIstatus(status))
}

/** chunkname up to its first '\0', as upstream reads the C string; all of it when it has none. */
cut_at_nul :: fn(s : string) -> string {
    bytes := string_bytes(s)
    for i in 0..<bytes.count {
        if bytes[i] == 0 {
            return bytes_string(bytes[..<i])
        }
    }
    return s
}

/**
 * Compiles a chunk read through reader, pushing it as a function whose first upvalue (when it has one, _ENV) is the
 * global table; or, when it fails, pushing the error message.
 *
 * @param chunkname The chunk's name for messages ("=name", "@file" or source text), up to its first '\0'; null for
 *     "?".
 * @param mode The kinds of chunk allowed: "b" binary, "t" text, "bt" both; null for both. A 'B' in place of the 'b'
 *     ("B", "Bt") allows a binary chunk in a fixed buffer: the reader's first block must hold the whole chunk (else
 *     "truncated fixed buffer"), aligned to 4 bytes, an Instruction's alignment, as a Lua string's bytes are (else
 *     "misaligned fixed buffer"; Upstream: no such check), and those bytes must stay where they are, unchanged, until
 *     everything the chunk creates has been collected (lua_close at the latest), since its code, line information and
 *     long strings point into them instead of being copied. A buffer freed or changed sooner breaks memory safety, as
 *     in C. With "B", a text chunk is refused unless mode also has 't'. A binary chunk, fixed or not, is verified
 *     as it loads (lverify.hsc), so a malformed one is refused or raises when run, never breaks memory safety, in
 *     every build; lundump.hsc's header says what stays unchecked.
 * @return LUA_OK, LUA_ERRSYNTAX (a malformed chunk, or a kind mode doesn't allow) or LUA_ERRMEM. Raises only what a
 *     collection raises.
 */
lua_load :: fn(
    L : ptr[mut lua_State],
    reader : lua_Reader,
    data #escaping : rawptr,
    chunkname #escaping : string?,
    mode #escaping : string?
) -> Result[i32, Thrown] {
    lua_lock(L)
    z : ZIO
    status : TStatus
    luaC_checkGC(L)?
    name := cut_at_nul(chunkname or_else "?")
    luaZ_init(L, &z, reader, data)
    status = luaD_protectedparser(L, &z, name, mode)?
    if status == LUA_OK {
        // no errors?
        f := clLvalue(s2v(L, L.top.p - 1)) // get new function
        if f.nupvalues >= 1 {
            /*
             * does it have an upvalue?
             * get global table from registry
             */
            gt : TValue
            getGlobalTable(L, &gt)
            // set global table as 1st upvalue of 'f' (may be LUA_ENV)
            upvals := lclosure_upvals(f)
            // Bounds: nupvalues >= 1, the view's count
            if upvals.count == 0 {
                abort_state("lua_load: a closure with no upvalues")
            }
            uv := bit_cast[ptr[mut UpVal]](upvals[0])
            setobj(L, bit_cast[ptr[mut TValue]](uv.v.p), &gt)
            luaC_barrier(L, obj2gco(uv), &gt)
        }
    }
    lua_unlock(L)
    return .Ok(APIstatus(status))
}

/*
 ** Dump a Lua function, calling 'writer' to write its parts. Ensure
 ** the stack returns with its original size.
 */
/**
 * Writes the Lua function on top as a binary chunk through writer, without debug information when strip isn't 0.
 * writer is given data with each block of the chunk, each of 1 byte or more, and then once more a null block of size
 * 0, the dump's end (Upstream: some blocks in between may have 0 bytes; ldump.hsc's dumpVector). Each block is valid
 * only during its call.
 *
 * @return 0, or the first non-zero result of writer, which stops the dump. Raises what writer raises.
 */
lua_dump :: fn(L : ptr[mut lua_State], writer : lua_Writer, data : rawptr, strip : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    otop := savestack(L, L.top.p) // original top
    f := s2v(L, L.top.p - 1) // function to be dumped
    api_checkpop(L, 1)
    api_check(L, isLfunction(f), "Lua function expected")
    status := luaU_dump(L, getproto(f), writer, data, strip)?
    L.top.p = restorestack(L, otop) // restore top
    lua_unlock(L)
    return .Ok(status)
}

/** L's status: LUA_OK, LUA_YIELD while suspended, or the error that killed it. */
lua_status :: fn(L : ptr[mut lua_State]) -> i32 {
    return APIstatus(L.status)
}

/**
 * Runs f(L, ud) in protected mode, as 5.1's lua_cpcall did, but without a Lua call: f works on L's stack as the
 * caller would, so ud may point anywhere, the caller's stack included (it isn't kept). On success the stack is as f
 * left it; after an error, it's cut back to where it was at the call, with the error object pushed (passed through
 * the message handler at errfunc first, when it isn't 0, for errors that run one: runtime errors, as lua_pcall).
 *
 * Upstream: an addition for lua_host, which does every raising step of its own (pinning a reference, loading a chunk,
 * opening libraries) this way, so that an error comes back as a status rather than reaching a thread with no protected
 * call (luaD_throw's panic).
 *
 * f runs in L's current frame, not a new one: L's top level, or the C function L is running. So f must make room
 * (lua_checkstack) for every value it pushes past what that frame has: a host function may have used all of its
 * LUA_MINSTACK, and after a call that took every result (LUA_MULTRET), the frame ends at the top. And since no frame
 * is f's own, luaL_where (and luaL_error) inside f name whatever called that C function, so f raises its own errors
 * with lua_error and a plain message.
 *
 * f runs non-yieldable, as the function of a C function's lua_pcall does (luaD_callnoyield): a yield inside it, from
 * lua_yield or a count hook, raises "attempt to yield across a C-call boundary" (or "from outside a coroutine"), and a
 * coroutine closing itself (lua_closethread(L, L), coroutine.close()) raises "cannot close self when non-yieldable",
 * each an error f's status gives. So no raise gets past the protected call.
 *
 * @param L A thread that can run calls: LUA_OK, the main thread or one inside a host function.
 * @param errfunc 0, or the stack index of a message handler.
 * @return LUA_OK or the error's status (LUA_ERRRUN, LUA_ERRMEM, LUA_ERRERR, LUA_ERRSYNTAX when f raises one). Raises
 *     nothing: the Result is luaD_pcall's, which raises nothing either.
 */
lua_cpcall :: fn(L : ptr[mut lua_State], f : Pfunc, ud : rawptr, errfunc : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    api_check(L, L.status == LUA_OK, "cannot do calls on non-normal thread")
    func : int = 0
    if errfunc != 0 {
        o := index2stack(L, errfunc)
        api_check(L, ttisfunction(s2v(L, o)), "error handler must be a function")
        func = cast[int](savestack(L, o))
    }
    c := CpCallS.{f = f, ud = ud}
    status := luaD_pcall(L, f_cpcall, cast[rawptr](&c), cast[int](savestack(L, L.top.p)), func)?
    lua_unlock(L)
    return .Ok(APIstatus(status))
}

/** lua_cpcall's function and its data, through luaD_pcall. Upstream: an addition for lua_host. */
CpCallS :: struct #scoped {
    f : Pfunc,
    ud : rawptr,
}

/**
 * lua_cpcall's protected function: runs c.f(L, c.ud), c a CpCallS, outside the core, as luaD_precall runs a C
 * function (lua_unlock before, lua_lock after; a raise comes back locked, through the API call that raised).
 * Upstream: an addition for lua_host.
 */
f_cpcall :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c := cast[ptr[CpCallS]](ud)
    /*
     * f can't yield, as a C function's lua_pcall runs its function (luaD_callnoyield): otherwise a coroutine closing
     * itself in f would raise LUA_OK to here, which luaD_pcall takes for f's success, with L's frames left as they
     * were at the close. A raise restores nCcalls (luaD_rawrunprotected).
     */
    incnny(L)
    lua_unlock(L)
    c.f(L, c.ud)?
    lua_lock(L)
    decnny(L)
    return .Ok
}

/**
 * Sets the memory cap (global_State.memlimit, README Memory): the most bytes the state may hold, counted as
 * lua_memusage counts them. Past it an allocation first runs an emergency collection, then fails with LUA_ERRMEM
 * ("not enough memory"), which pcall catches. A cap below the current usage lets nothing grow until enough is freed.
 *
 * Upstream: an addition for lua_host.
 *
 * @param limit The cap in bytes; 0 for none.
 */
lua_setmemlimit :: fn(L : ptr[mut lua_State], limit : usize) {
    lua_lock(L)
    G(L).memlimit = cast[l_mem](limit)
    lua_unlock(L)
}

/**
 * The memory cap in bytes (lua_setmemlimit); 0 for none.
 *
 * Upstream: an addition for lua_host.
 */
lua_getmemlimit :: fn(L : ptr[mut lua_State]) -> usize {
    return cast[usize](G(L).memlimit)
}

/**
 * Every byte the state holds from its allocator, the count the cap is checked against (capbytes): the collector's
 * count plus the blocks held through l_stateallocf (luaL_Buffer's boxes and the strings made of them).
 *
 * Upstream: an addition for lua_host.
 */
lua_memusage :: fn(L : ptr[mut lua_State]) -> usize {
    return cast[usize](capbytes(G(L)))
}

/*
 ** Garbage-collection function
 */
/**
 * Controls the collector: what is a LUA_GC* option. LUA_GCSTEP takes a size_t-like integer (bytes of work, 0 for a
 * basic step); LUA_GCPARAM two integers, the parameter (LUA_GCP*) and its new value (negative to leave it).
 *
 * @return The option's result: the count (LUA_GCCOUNT in KiB, LUA_GCCOUNTB the bytes left over), 1 when a step ended a
 *     cycle, whether it's running, the previous mode, the parameter's old value; -1 for an unknown option, and for
 *     every option while the collector is stopped internally. Raises what a collection raises.
 */
lua_gc :: fn(L : ptr[mut lua_State], what : i32, args : any...) -> Result[i32, Thrown] {
    next : usize = 0 // Upstream: the va_list's place
    res : i32 = 0
    g := G(L)
    if (g.gcstp & (GCSTPGC | GCSTPCLS)) != 0 {
        // internal stop?
        return .Ok(-1) // all options are invalid when stopped
    }
    lua_lock(L)
    // Upstream: a switch on what; an if-chain here, as a switch takes no named constants as cases
    if what == LUA_GCSTOP {
        g.gcstp = GCSTPUSR // stopped by the user
    }
    else if what == LUA_GCRESTART {
        luaE_setdebt(g, 0)
        g.gcstp = 0 // (other bits must be zero here)
    }
    else if what == LUA_GCCOLLECT {
        luaC_fullgc(L, 0)?
    }
    else if what == LUA_GCCOUNT {
        // GC values are expressed in Kbytes: #bytes/2^10
        res = cast[i32](gettotalbytes(g) >> 10)
    }
    else if what == LUA_GCCOUNTB {
        res = cast[i32](gettotalbytes(g) & 0x3ff)
    }
    else if what == LUA_GCSTEP {
        oldstp := g.gcstp
        n := cast[l_mem](fmtarg_integer(fmtarg(args, &next)))
        newdebt : l_mem
        work : i32 = 0 // true if GC did some work
        g.gcstp = 0 // allow GC to run (other bits must be zero here)
        if n <= 0 {
            newdebt = 0 // force to run one basic step
        }
        else if g.GCdebt >= n - MAX_LMEM {
            // no overflow?
            newdebt = g.GCdebt - n
        }
        else {
            // overflow
            newdebt = -MAX_LMEM // set debt to mininum value
        }
        luaE_setdebt(g, newdebt)
        // Upstream: luaC_condGC(L, (void)0, work = 1), written out
        if g.GCdebt <= 0 {
            luaC_step(L)?
            work = 1
        }
        if LUA_HARDMEMTESTS && gcrunning(g) {
            // condchangemem
            luaC_fullgc(L, 0)?
            work = 1
        }
        if work != 0 && g.gcstate == GCSpause {
            // end of cycle?
            res = 1 // signal it
        }
        g.gcstp = oldstp // restore previous state
    }
    else if what == LUA_GCISRUNNING {
        res = if gcrunning(g) { 1 } else { 0 }
    }
    else if what == LUA_GCGEN {
        res = if g.gckind == KGC_INC { LUA_GCINC } else { LUA_GCGEN }
        luaC_changemode(L, KGC_GENMINOR)?
    }
    else if what == LUA_GCINC {
        res = if g.gckind == KGC_INC { LUA_GCINC } else { LUA_GCGEN }
        luaC_changemode(L, KGC_INC)?
    }
    else if what == LUA_GCPARAM {
        param := cast[i32](fmtarg_integer(fmtarg(args, &next)))
        value := cast[i32](fmtarg_integer(fmtarg(args, &next)))
        api_check(L, 0 <= param && param < LUA_GCPN, "invalid parameter")
        // Bounds: param is checked above only under LUAI_ASSERT
        if param < 0 || param >= LUA_GCPN {
            abort_state("lua_gc: invalid parameter")
        }
        res = cast[i32](luaO_applyparam(g.gcparams[param], 100))
        if value >= 0 {
            g.gcparams[param] = luaO_codeparam(cast[u32](value))
        }
    }
    else {
        res = -1 // invalid option
    }
    lua_unlock(L)
    return .Ok(res)
}

/**
 * Sets the budget of L's state: the steps code running in it, on any of its threads, may still take. Charged to it:
 * - each instruction a thread with a count hook runs (luaG_traceexec), whatever the hook and its count;
 * - a long library call's steps (luai_budgetcheck and luai_budgetcharge: a pattern match's items, a plain find's
 *   bytes, table.sort's comparisons, the elements table.move, insert, remove, concat and unpack go through, and the
 *   pieces the string library's loops write one at a time: string.rep's copies, string.byte's and string.char's
 *   values, string.format's bytes and conversions and %q's bytes, string.pack's and string.unpack's options,
 *   string.gsub's positions and replacements, utf8.char's arguments; lstrlib.hsc and lutf8lib.hsc say each's steps);
 * - a step per LUAI_BUDGETBYTES bytes the state allocates (callfrealloc; freeing gives nothing back).
 *
 * Once it's spent (0), the budget is exhausted until the host sets another: "budget exceeded" is raised before each
 * instruction of a thread with a count hook and at each library check, and no protected call of Lua code catches an
 * error then: lua_pcallk raises it again in its caller, a pcall interrupted by a yield doesn't recover from it
 * (precover), and coroutine.resume, wrap and close raise their coroutine's error rather than return it. A host's own
 * calls (lua_cpcall, lua_resume, lua_closethread) still give their status.
 *
 * Upstream: an addition for lua_host.
 *
 * @param budget The steps left, 0 for spent, or LUA_NOBUDGET (any negative value reads back as it) for no limit. The
 *     bytes not yet charged (fewer than LUAI_BUDGETBYTES) are dropped.
 */
lua_setbudget :: fn(L : ptr[mut lua_State], budget : i64) {
    g := G(L)
    g.budget = if budget < 0 { LUA_NOBUDGET } else { budget }
    g.budgetbytes = 0
}

/**
 * Sets the budget's mark of L's state: while the budget (lua_setbudget) is above 0 and at or under the mark, each
 * instruction a thread with a count hook runs is a count event, whatever its count (which isn't reset by it), so its
 * hook runs at once on whichever thread the budget crossed the mark in, coroutines included. A host's hook that has
 * done what the mark was for moves it (a negative mark, or one lower), or it runs at every instruction.
 *
 * Upstream: an addition for lua_host, whose budget hook yields a script once only its reserve is left.
 *
 * @param mark The budget at or under which hooks run each instruction; negative (LUA_NOBUDGET) for none, as every
 *     state starts.
 */
lua_setbudgetmark :: fn(L : ptr[mut lua_State], mark : i64) {
    G(L).budgetmark = if mark < 0 { LUA_NOBUDGET } else { mark }
}

/**
 * The budget's mark of L's state (lua_setbudgetmark); LUA_NOBUDGET for none.
 *
 * Upstream: an addition for lua_host.
 */
lua_getbudgetmark :: fn(L : ptr[mut lua_State]) -> i64 {
    return G(L).budgetmark
}

/**
 * Whether L's state's budget is exhausted: set (not LUA_NOBUDGET) and spent (0). No protected call of Lua code catches
 * an error then (lua_setbudget).
 *
 * Upstream: an addition for lua_host.
 */
lua_budgetspent :: fn(L : ptr[mut lua_State]) -> bool {
    return G(L).budget == 0
}

/**
 * Sets the host's pointer for L's state, shared by all its threads (lua_gethostdata): what a host keeps for the state,
 * found from any lua_State. Lua never reads, frees or moves it; it's the host's to keep valid while it's set.
 *
 * Upstream: an addition for lua_host, in place of the extra space (lua_getextraspace), which stays free for others
 * (ltests uses all of it for its lock checks).
 *
 * @param data The pointer, or null for none.
 */
lua_sethostdata :: fn(L : ptr[mut lua_State], data #escaping : rawptr) {
    G(L).hostdata = data
}

/**
 * The host's pointer for L's state (lua_sethostdata), the same from every thread; null until one is set.
 *
 * Upstream: an addition for lua_host.
 */
lua_gethostdata :: fn(L : ptr[mut lua_State]) -> rawptr {
    return G(L).hostdata
}

/**
 * The budget of L's state (lua_setbudget): the steps left, 0 when spent, LUA_NOBUDGET when there's no limit.
 *
 * Upstream: an addition for lua_host.
 */
lua_getbudget :: fn(L : ptr[mut lua_State]) -> i64 {
    return G(L).budget
}

/*
 ** miscellaneous functions
 */

/**
 * Raises the value on top as an error: a memory error when it's the state's memory-error message, else a runtime
 * error (luaG_errormsg, which calls the message handler).
 *
 * @return Always the error.
 */
lua_error :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // left locked: a Thrown in flight holds the lock (ltests.hsc, lua_lock)
    errobj := s2v(L, L.top.p - 1)
    api_checkpop(L, 1)
    // error object is the memory error message?
    if ttisshrstring(errobj) && eqshrstr(tsvalue(errobj), bit_cast[ptr[mut TString]](G(L).memerrmsg)) {
        return .Error(luaM_error(L)) // raise a memory error
    }
    else {
        return .Error(luaG_errormsg(L)) // raise a regular error
    }
}

/**
 * Pops a key and pushes the next key and value of the table at idx after it (nil: the first).
 *
 * @return 1 when there's a next pair, 0 (pushing nothing) at the end; raises "invalid key to 'next'" for a key not in
 *     the table.
 */
lua_next :: fn(L : ptr[mut lua_State], idx : i32) -> Result[i32, Thrown] {
    lua_lock(L)
    api_checkpop(L, 1)
    t := gettable(L, idx)
    luaV_lngkeycharge(L, s2v(L, L.top.p - 1))? // Upstream: plan 9.5, an addition
    more := luaH_next(L, t, L.top.p - 1)?
    if more != 0 {
        api_incr_top(L)
    }
    else {
        // no more elements
        L.top.p -= 1 // pop key
    }
    lua_unlock(L)
    return .Ok(more)
}

/**
 * Marks the value at idx, above any marked before, as to be closed: its __close runs when it leaves the stack
 * (lua_settop, lua_closeslot, the function's return or an error).
 *
 * @return Raises "variable '(C temporary)' got a non-closable value" when it has no __close (false and nil are fine):
 *     the slot of a C function is named so (luaG_findlocal).
 */
lua_toclose :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_lock(L)
    o := index2stack(L, idx)
    api_check(L, L.tbclist.p < o, "given index below or equal a marked one")
    luaF_newtbcupval(L, o)? // create new to-be-closed upvalue
    curci(L).callstatus |= CIST_TBC // mark that function has TBC slots
    lua_unlock(L)
    return .Ok
}

/**
 * Replaces the top n values with their concatenation, with metamethods, as Lua's ..; n 0 pushes "", n 1 leaves the
 * value. Raises what concatenation raises.
 */
lua_concat :: fn(L : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    lua_lock(L)
    if n > 0 {
        api_checkpop(L, n)
        luaV_concat(L, n)?
        luaC_checkGC(L)?
    }
    else {
        // nothing to concatenate
        setsvalue2s(L, L.top.p, luaS_newlstr(L, "", 0)?) // push empty string
        api_incr_top(L)
    }
    lua_unlock(L)
    return .Ok
}

/** Pushes the length of the value at idx, as Lua's # (with __len). Raises what # raises. */
lua_len :: fn(L : ptr[mut lua_State], idx : i32) -> Result[void, Thrown] {
    lua_lock(L)
    t := index2value(L, idx)
    luaV_objlen(L, L.top.p, t)?
    api_incr_top(L)
    lua_unlock(L)
    return .Ok
}

/**
 * A lua_Alloc over a state's allocator, ud the global_State: upstream's frealloc for code that allocates outside the
 * collector's count (lauxlib's buffer box, and the external string luaL_pushresult makes of it, given back here when
 * it's freed). Frees when nsize is 0; fails (null) past memlimit. What it holds is counted in g.allocfbytes, which the
 * cap counts (capbytes) and the collector's pacing doesn't, as upstream's GCdebt leaves these blocks out.
 *
 * Upstream: none; the state's own lua_Alloc.
 *
 * @param osize ptr_'s size in bytes; ignored when ptr_ is null.
 * @return The block, or null: when freeing, and when there wasn't the memory (ptr_ then unchanged).
 */
l_stateallocf :: fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr {
    g := cast[ptr[mut global_State]](ud)
    old_size : l_mem = if ptr_ == null { 0 } else { cast[l_mem](osize) }
    block := callfrealloc(g, ptr_, osize, nsize)
    if block != null || nsize == 0 {
        g.allocfbytes += cast[l_mem](nsize) - old_size // Upstream: an addition, the cap's count
    }
    return block
}

/**
 * The state's memory function: l_stateallocf, over its runtime.Allocator.
 *
 * Upstream: the lua_Alloc the state was made with.
 *
 * @param ud When given, set to the function's ud, the state's global_State.
 */
lua_getallocf :: fn(L : ptr[mut lua_State], ud : ptr[mut rawptr]?) -> lua_Alloc {
    lua_lock(L)
    if ud is_some {
        bit_cast[ptr[mut rawptr]](ud)^ = cast[rawptr](G(L))
    }
    lua_unlock(L)
    return l_stateallocf
}

/**
 * Replaces the state's allocator, which must be able to resize and free every block the old one gave.
 *
 * Upstream: takes a lua_Alloc and its ud; the state's memory is a runtime.Allocator here.
 */
lua_setallocf :: fn(L : ptr[mut lua_State], a : runtime.Allocator) {
    lua_lock(L)
    G(L).allocator = a
    lua_unlock(L)
}

/**
 * Sets where print, warnings and error reports are written (Upstream: none; they go to stdout and stderr), with ud
 * passed to f on every call; null f drops them, as a new state does.
 */
lua_setwritef :: fn(L : ptr[mut lua_State], f : lua_WriteFunction?, ud #escaping : rawptr) {
    g := G(L)
    g.writef = f
    g.ud_write = ud
}

/**
 * Sets where debug.debug reads its commands (Upstream: none; it reads stdin), with ud passed to f on every call; null
 * f, as a new state has, reads as an input that has ended.
 */
lua_setreadf :: fn(L : ptr[mut lua_State], f : lua_ReadFunction?, ud #escaping : rawptr) {
    g := G(L)
    g.readf = f
    g.ud_read = ud
}

/**
 * Sets what the package library asks the host for (Upstream: none; it asks the C library), with ud passed to each
 * function on every call. package.path and package.cpath read the environment when package opens, so a host sets
 * these before luaL_openlibs. A new state has none (lua_PackageFunctions).
 */
lua_setpackagef :: fn(L : ptr[mut lua_State], f : lua_PackageFunctions, ud #escaping : rawptr) {
    g := G(L)
    g.packagef = f
    g.ud_package = ud
}

/** Sets the function warnings go to, with ud passed to it; null turns warnings off. */
lua_setwarnf :: fn(L : ptr[mut lua_State], f : lua_WarnFunction?, ud #escaping : rawptr) {
    lua_lock(L)
    g := G(L)
    g.ud_warn = ud
    g.warnf = f
    lua_unlock(L)
}

/**
 * Emits warning msg, continued by the next call when tocont isn't 0. msg reaches the warning function whole, '\0's
 * included; lauxlib's warning function writes it up to its first '\0', as upstream's C string ends there.
 */
lua_warning :: fn(L : ptr[mut lua_State], msg : string, tocont : i32) {
    lua_lock(L)
    luaE_warning(L, msg, tocont)
    lua_unlock(L)
}

/**
 * Pushes a new full userdata of size bytes with nuvalue user values (nil), its memory zeroed.
 *
 * Upstream: returns the memory's address; its bytes as a view here.
 *
 * @param nuvalue 0 up to SHRT_MAX - 1.
 * @return The userdata's memory, as long as it lives; raises a memory error.
 */
lua_newuserdatauv :: fn(L : ptr[mut lua_State], size : usize, nuvalue : i32) -> Result[(mut u8[]), Thrown] {
    lua_lock(L)
    api_check(L, 0 <= nuvalue && nuvalue < 0x7FFF, "invalid value")
    u := luaS_newudata(L, size, cast[u16](nuvalue))?
    setuvalue(L, s2v(L, L.top.p), u)
    api_incr_top(L)
    luaC_checkGC(L)?
    lua_unlock(L)
    return .Ok(getudatamem(u))
}

/**
 * Upvalue n, from 1, of closure fi: its value's slot through val and, when owner is given, the object holding it.
 *
 * @return Its name: "" for a C closure's, "(no name)" for a stripped Lua one's; null when fi isn't a closure or hasn't
 *     upvalue n.
 */
aux_upvalue :: fn(
    fi : ptr[mut TValue],
    n : i32,
    val : ptr[mut ptr[mut TValue]],
    owner : ptr[mut ptr[mut GCObject]]?
) -> string? {
    tag := cast[lu_byte](ttypetag(fi))
    // Upstream: a switch on the tag; an if-chain here, as a switch takes no named constants as cases
    if tag == LUA_VCCL {
        // C closure
        f := clCvalue(fi)
        upvalue := cclosure_upvalue(f)
        k := cast[u32](n) - 1
        if !(cast[usize](k) < upvalue.count) {
            return null // 'n' not in [1, f->nupvalues]
        }
        val^ = &upvalue[k]
        if owner is_some {
            bit_cast[ptr[mut ptr[mut GCObject]]](owner)^ = obj2gco(f)
        }
        return ""
    }
    else if tag == LUA_VLCL {
        // Lua closure
        f := clLvalue(fi)
        p := bit_cast[ptr[mut Proto]](f.p)
        k := cast[u32](n) - 1
        upvals := lclosure_upvals(f)
        // Upstream: checks k against p->sizeupvalues, which nupvalues equals; both here, for the views' bounds
        if !(cast[i64](k) < cast[i64](p.sizeupvalues)) {
            return null // 'n' not in [1, p->sizeupvalues]
        }
        // Bounds: sizeupvalues is the count of upvalues and of the closure's upvals (nupvalues)
        if cast[usize](k) >= upvals.count {
            return null
        }
        uv := bit_cast[ptr[mut UpVal]](upvals[k])
        val^ = bit_cast[ptr[mut TValue]](uv.v.p)
        if owner is_some {
            bit_cast[ptr[mut ptr[mut GCObject]]](owner)^ = obj2gco(uv)
        }
        upvalues := p.upvalues
        if cast[usize](k) >= upvalues.count {
            return null
        }
        name := upvalues[k].name
        return if name is_none { "(no name)" } else { getstring(bit_cast[ptr[mut TString]](name)) }
    }
    else {
        return null // not a closure
    }
}

/**
 * Pushes upvalue n, from 1, of the function at funcindex. A C closure's are read as upstream reads them: what a
 * library keeps there (gmatch's state, math.random's, the file io.lines reads, the coroutine coroutine.wrap resumes)
 * is either an object Lua code may use anyway or a userdata with no metatable, which no Lua function writes into, so
 * reading one corrupts nothing; writing is what lua_setupvalue refuses.
 *
 * @return Its name ("" for a C function's); null, pushing nothing, when the function hasn't upvalue n.
 */
lua_getupvalue :: fn(L : ptr[mut lua_State], funcindex : i32, n : i32) -> string? {
    lua_lock(L)
    val : ptr[mut TValue] = &G(L).nilvalue // to avoid warnings
    name := aux_upvalue(index2value(L, funcindex), n, &val, null)
    if name is_some {
        setobj2s(L, L.top.p, val)
        api_incr_top(L)
    }
    lua_unlock(L)
    return name
}

/**
 * Pops a value into upvalue n, from 1, of the Lua function at funcindex. A C closure's upvalues are never written: for
 * them this acts as for an upvalue that doesn't exist.
 *
 * @return Its name; null, popping nothing, when the function hasn't upvalue n or is a C function.
 */
lua_setupvalue :: fn(L : ptr[mut lua_State], funcindex : i32, n : i32) -> string? {
    lua_lock(L)
    val : ptr[mut TValue] = &G(L).nilvalue // to avoid warnings
    owner : ptr[mut GCObject] = obj2gco(mainthread(G(L))) // to avoid warnings
    fi := index2value(L, funcindex)
    api_checkpop(L, 1)
    name : string? = null
    /*
     * Upstream: an addition (memory safety), as lua_setlocal's. A C function trusts what it keeps in its upvalues
     * (gmatch's state and subject, coroutine.wrap's thread, io.lines' file, math.random's state) and reads it without
     * checking its type; a value of another type there (debug.setupvalue(it, 3, {})) is read as that state. Upstream
     * writes the upvalue; here a C closure has no settable upvalues.
     */
    if !ttisCclosure(fi) {
        name = aux_upvalue(fi, n, &val, &owner)
    }
    if name is_some {
        L.top.p -= 1
        setobj(L, val, s2v(L, L.top.p))
        luaC_barrier(L, owner, val)
    }
    lua_unlock(L)
    return name
}

/**
 * The slot holding upvalue n, from 1, of the Lua function at fidx (api_check), and the function through pf when given.
 *
 * Upstream: a pointer to a static NULL for an n out of range; null here.
 */
getupvalref :: fn(
    L : ptr[mut lua_State],
    fidx : i32,
    n : i32,
    pf : ptr[mut ptr[mut LClosure]]?
) -> ptr[mut Optional[ptr[mut UpVal]]]? {
    fi := index2value(L, fidx)
    api_check(L, ttisLclosure(fi), "Lua function expected")
    f := clLvalue(fi)
    if pf is_some {
        bit_cast[ptr[mut ptr[mut LClosure]]](pf)^ = f
    }
    upvals := lclosure_upvals(f)
    p := bit_cast[ptr[mut Proto]](f.p)
    if 1 <= n && n <= p.sizeupvalues && cast[usize](n - 1) < upvals.count {
        return &upvals[n - 1] // get its upvalue pointer
    }
    else {
        return null
    }
}

/**
 * An address identifying upvalue n, from 1, of the function at fidx: shared upvalues give the same one.
 *
 * @return null for a light C function, or an n out of range.
 */
lua_upvalueid :: fn(L : ptr[mut lua_State], fidx : i32, n : i32) -> rawptr {
    fi := index2value(L, fidx)
    tag := cast[lu_byte](ttypetag(fi))
    // Upstream: a switch on the tag, the C closure's case falling through; an if-chain here
    if tag == LUA_VLCL {
        // lua closure
        ref := getupvalref(L, fidx, n, null)
        if ref is_none {
            return null
        }
        up := bit_cast[ptr[mut Optional[ptr[mut UpVal]]]](ref)^
        return if up is_none { null } else { cast[rawptr](bit_cast[ptr[mut UpVal]](up)) }
    }
    else if tag == LUA_VCCL {
        // C closure
        f := clCvalue(fi)
        upvalue := cclosure_upvalue(f)
        if 1 <= n && cast[usize](n - 1) < upvalue.count {
            return cast[rawptr](&upvalue[n - 1])
        }
        return null
    }
    else if tag == LUA_VLCF {
        return null // light C functions have no upvalues
    }
    else {
        api_check(L, false, "function expected")
        return null
    }
}

/** Makes upvalue n1 of the Lua function at fidx1 refer to upvalue n2 of the one at fidx2. */
lua_upvaluejoin :: fn(L : ptr[mut lua_State], fidx1 : i32, n1 : i32, fidx2 : i32, n2 : i32) {
    f1 : ptr[mut LClosure] = clLvalue(index2value(L, fidx1))
    up1 := getupvalref(L, fidx1, n1, &f1)
    up2 := getupvalref(L, fidx2, n2, null)
    api_check(L, up1 is_some && up2 is_some, "invalid upvalue index")
    // Bounds: the check above is there only under LUAI_ASSERT
    if up1 is_none || up2 is_none {
        abort_state("lua_upvaluejoin: invalid upvalue index")
    }
    slot1 := bit_cast[ptr[mut Optional[ptr[mut UpVal]]]](up1)
    slot1^ = bit_cast[ptr[mut Optional[ptr[mut UpVal]]]](up2)^
    luaC_objbarrier(L, obj2gco(f1), obj2gco(bit_cast[ptr[mut UpVal]](slot1^)))
}
