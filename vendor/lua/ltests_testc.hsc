package lua

import runtime from "base:runtime"

/*
 * ltests.c from the Lua 5.5.1 test suite, translated to Hemera (README.md): the part only testC uses, which
 * ltests.hsc leaves out: the states T.newstate makes and the functions that drive them, checkpanic, and testC's
 * interpreter, runC, with the C functions, continuations and hooks that run its scripts. Under LICENSE.txt, as
 * upstream is.
 *
 * Its functions go into the T table through testc_funcs, which luaB_opentests (ltests.hsc) sets after its own list,
 * so T holds upstream's one tests_funcs list.
 */

/** Whether all of ltests.c's testC part is ported. */
LTESTS_TESTC_PORTED :: true

/**
 * T.newstate(): a new state on L's allocator (as upstream shares lua_getallocf's function and ud, so a test build's
 * debug allocator counts both), with tpanic as its panic function.
 *
 * @return 1 result: the state as a light userdata, for T.loadlib, T.doremote, T.closestate and T.testC; nil when
 *     there's no memory for it.
 */
// Upstream: a lua_CFunction; its type is that function type's
newstate :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    // Upstream: lua_getallocf(L, &ud) and lua_newstate(f, ud, 0); the allocator is the state's here
    L1 := lua_newstate(G(L).allocator, 0)
    if L1 is_some {
        state := bit_cast[ptr[mut lua_State]](L1)
        _ = lua_atpanic(state, tpanic)
        // Upstream: none; the host's io and os, which luaL_openselectedlibs in L1 opens as upstream's linit does
        luaL_setoslibs(state, G(L).openio, G(L).openos)
        lua_pushlightuserdata(L, cast[rawptr](onheap(state)))
    }
    else {
        lua_pushnil(L)
    }
    return .Ok(1)
}

/**
 * The state T.newstate made, at argument 1.
 *
 * @return The state. Raises "bad argument #1 to '...' (state expected)" when argument 1 isn't a non-null light or
 *     full userdata.
 */
getstate :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    p := lua_touserdata(L, 1)
    luaL_argcheck(L, p != null, 1, "state expected")?
    return .Ok(cast[ptr[mut lua_State]](p))
}

/**
 * Stands for the NULL opener upstream's loadlib gives luaL_requiref, which must not call it: the module is loaded.
 *
 * Upstream: luaL_requiref takes NULL and would crash calling it; luaL_requiref's openf isn't optional here.
 */
notreloaded :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    abort_state("luaL_requiref reloaded a module already loaded")
}

/**
 * T.loadlib(L1, load, preload): opens in state L1 the standard libraries of load and preloads those of preload
 * (luaL_openselectedlibs' bit masks), then requires T into it, checking a second require gives the same table without
 * reopening it.
 *
 * @return No results. Raises "state expected" or an integer argument's error; what L1 raises opening them goes to its
 *     panic function, as L1 has no protected call.
 */
// Upstream: a lua_CFunction; its type is that function type's
loadlib :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    L1 := getstate(L)?
    load := cast[i32](luaL_checkinteger(L, 2)?)
    preload := cast[i32](luaL_checkinteger(L, 3)?)
    luaL_openselectedlibs(L1, load, preload)?
    luaL_requiref(L1, "T", luaB_opentests, 0)?
    lua_assert(lua_type(L1, -1) == LUA_TTABLE)
    // 'requiref' should not reload module already loaded...
    luaL_requiref(L1, "T", notreloaded, 1)? // seg. fault if it reloads
    // ...but should return the same module
    same := lua_compare(L1, -1, -2, LUA_OPEQ)?
    lua_assert(same != 0)
    return .Ok(0)
}

/** T.closestate(L1): closes state L1 (lua_close). @return No results. Raises "state expected". */
// Upstream: a lua_CFunction; its type is that function type's
closestate :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    L1 := getstate(L)?
    lua_close(L1)
    return .Ok(0)
}

/**
 * T.doremote(L1, code): empties L1's stack, then loads code (text only, named by itself) in L1 and calls it
 * protected.
 *
 * @return The chunk's results, each converted to a string in L (lua_tostring: nil for a value that isn't a string or
 *     number); or, when loading or running failed, nil, the error message as a string, and the status. Raises
 *     "state expected" or an argument error.
 */
// Upstream: a lua_CFunction; its type is that function type's
doremote :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    L1 := getstate(L)?
    lcode : usize = 0
    code := luaL_checklstring(L, 2, &lcode)?
    lua_settop(L1, 0)?
    status := luaL_loadbufferx(L1, code, lcode, code, "t")?
    if status == LUA_OK {
        status = lua_pcall(L1, 0, LUA_MULTRET, 0)?
    }
    if status != LUA_OK {
        lua_pushnil(L)
        lua_pushstring(L, lua_tostring(L1, -1)?)?
        lua_pushinteger(L, status)
        return .Ok(3)
    }
    else {
        i : i32 = 0
        loop {
            i += 1
            if lua_isnone(L1, i) {
                break
            }
            lua_pushstring(L, lua_tostring(L1, i)?)?
        }
        lua_pop(L1, i - 1)?
        return .Ok(i - 1)
    }
}

/**
 * What checkpanic's panic function reads, from L1's registry field "_jmpbuf".
 *
 * Upstream: struct Aux holds a jmp_buf and lives on checkpanic's C stack; here it's on the heap (a light userdata
 * can't point into a frame), and its jump is a raise its panic function returns, which luaD_throw passes on to
 * checkpanic (ldo.hsc). panicked tells that raise from one of L's own.
 */
Aux :: struct {
    paniccode : string, // what the panic function runs, a view of checkpanic's argument 2 on L's stack
    L : lua_StateHandle, // the state that called checkpanic
    panicked : bool, // the panic function ran its code and is raising back to checkpanic
}

/*
 ** does a long-jump back to "main program".
 */

/**
 * checkpanic's panic function: runs the panic code (runC, with checkpanic's state as L and the panicking state as L1),
 * then raises back to checkpanic, as upstream's longjmp.
 *
 * @return Always a raise: back to checkpanic once the code ran, or what the code raised.
 */
// Upstream: a lua_CFunction; its type is that function type's
panicback :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    _ = lua_checkstack(L, 1)? // open space for 'Aux' struct
    _ = lua_getfield(L, LUA_REGISTRYINDEX, "_jmpbuf")? // get 'Aux' struct
    p := lua_touserdata(L, -1)
    lua_pop(L, 1)? // remove 'Aux' struct
    if p == null {
        abort_state("checkpanic's Aux is gone from the registry")
    }
    b := cast[ptr[mut Aux]](p)
    _ = runC(cast[ptr[mut lua_State]](b.L), L, b.paniccode)? // run optional panic code
    b.panicked = true
    // Upstream: longjmp(b->jb, 1); a raise that luaD_throw passes on to checkpanic
    return .Error(Thrown.{})
}

/**
 * T.checkpanic(code [, paniccode]): runs code (runC) unprotected on a new state whose panic function runs paniccode
 * on it and jumps back here.
 *
 * @return 1 result: "no errors" when code ran through; else the string at the new state's top after the panic code
 *     ran (the error message, unless the panic code left something else there); "not enough memory" when the new
 *     state can't be made. The new state is closed either way. Raises an argument error, or what code raises in L.
 */
// Upstream: a lua_CFunction; its type is that function type's
checkpanic :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    code := luaL_checkstring(L, 1)?
    paniccode := luaL_optstring(L, 2, "")? or_else ""
    L1opt := lua_newstate(G(L).allocator, 0) // create new state
    if L1opt is_none {
        // error?
        lua_pushstring(L, MEMERRMSG)?
        return .Ok(1)
    }
    L1 := bit_cast[ptr[mut lua_State]](L1opt)
    b, error :: runtime.new_aligned(Aux, align_of(Aux), context.allocator)
    if error != null {
        // Upstream: Aux is on the C stack, which can't fail
        lua_close(L1)
        _ = lua_pushliteral(L, MEMERRMSG)?
        return lua_error(L)
    }
    b.paniccode = paniccode
    b.L = onheap(L)
    b.panicked = false
    _ = lua_atpanic(L1, panicback) // set its panic function
    match checkpanic_run(L, L1, b, code) {
        case Ok => {
            runtime.free_aligned(b, align_of(Aux), context.allocator)
            _ = lua_pushliteral(L, "no errors")?
        }
        case Error(thrown) => {
            panicked := b.panicked
            runtime.free_aligned(b, align_of(Aux), context.allocator)
            if panicked {
                // error handling
                Thrown_release(thrown) // Upstream: setjmp's second return
            }
            else {
                // Upstream: a raise in L itself longjmps past here, leaving L1 open
                lua_close(L1)
                /*
                 * Hemera: `return .Error(thrown)` doesn't count as moving thrown (E4035); a Thrown carries nothing,
                 * so releasing it and returning a new one passes the same raise on (hemera_issues/result_move)
                 */
                Thrown_release(thrown)
                return .Error(Thrown.{})
            }
            // move error message to original state
            msg := lua_tostring(L1, -1)?
            _ = lua_pushstring(L, msg)?
        }
    }
    lua_close(L1)
    return .Ok(1)
}

/**
 * checkpanic's part under upstream's setjmp: stores b in L1's registry for panicback, then runs code on L1.
 *
 * @return Ok when code ran through; a raise from panicback (b.panicked set) or from L.
 */
checkpanic_run :: fn(
    L : ptr[mut lua_State],
    L1 : ptr[mut lua_State],
    b #escaping : ptr[mut Aux],
    code #escaping : string
) -> Result[void, Thrown] {
    lua_pushlightuserdata(L1, cast[rawptr](b))
    lua_setfield(L1, LUA_REGISTRYINDEX, "_jmpbuf")? // store 'Aux' struct
    _ = runC(L, L1, code)? // run code unprotected
    return .Ok
}

/*
 ** {====================================================================
 ** function to test the API with C. It interprets a kind of assembler
 ** language with calls to the API, so the test can be driven by Lua code
 ** =====================================================================
 */

/** The bytes that separate a C script's words. */
delimits :: " \t\n,;"

/**
 * A C script being read: upstream's const char *pc as an index into its text.
 *
 * Upstream: a pointer walked over the script; reading at or past its end gives 0, as C's '\0' (cstr_at).
 */
Script :: struct {
    text : string, // the script, a view of a Lua string the caller keeps on a stack
    pc : int, // the next byte to read
}

/** The byte at the script's pc, or 0 at its end. */
cur :: fn(pc : ptr[Script]) -> i32 {
    return cstr_at(pc.text, pc.pc)
}

/** Skips delimiters and comments ('#' to the end of the line) at pc. */
skip :: fn(pc : ptr[mut Script]) {
    loop {
        c := cur(pc)
        if c != 0 && cstr_chr(delimits, cast[u8](c)) >= 0 {
            pc.pc += 1
        }
        else if c == cast[i32]('#') {
            // comment?
            loop {
                pc.pc += 1 // until end-of-line
            }
            while cur(pc) != cast[i32]('\n') && cur(pc) != 0
        }
        else {
            break
        }
    }
}

/**
 * Reads a number from the script: '.' pops L1's top as an integer; '*' is L1's top index; "!G" and "!M" the
 * registry's LUA_RIDX_GLOBALS and LUA_RIDX_MAINTHREAD; else decimal digits after an optional '-'.
 *
 * @return The number. Raises "number expected (<rest of script>)" in L when there are no digits.
 */
getnum_aux :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], pc : ptr[mut Script]) -> Result[i32, Thrown] {
    res : i32 = 0
    sig : i32 = 1
    skip(pc)
    if cur(pc) == cast[i32]('.') {
        res = cast[i32](lua_tointeger(L1, -1))
        lua_pop(L1, 1)?
        pc.pc += 1
        return .Ok(res)
    }
    else if cur(pc) == cast[i32]('*') {
        res = lua_gettop(L1)
        pc.pc += 1
        return .Ok(res)
    }
    else if cur(pc) == cast[i32]('!') {
        pc.pc += 1
        if cur(pc) == cast[i32]('G') {
            res = LUA_RIDX_GLOBALS
        }
        else if cur(pc) == cast[i32]('M') {
            res = LUA_RIDX_MAINTHREAD
        }
        else {
            lua_assert(false)
        }
        pc.pc += 1
        return .Ok(res)
    }
    else if cur(pc) == cast[i32]('-') {
        sig = -1
        pc.pc += 1
    }
    if !lisdigit(cur(pc)) {
        return luaL_error(L, "number expected (%s)", rest(pc))
    }
    loop {
        res = res * 10 + cur(pc) - cast[i32]('0')
        pc.pc += 1
    }
    while lisdigit(cur(pc))
    return .Ok(sig * res)
}

/** The script from pc to its end: upstream's pc as a string. */
rest :: fn(pc : ptr[Script]) -> string {
    return substring(pc.text, pc.pc, cast[int](pc.text.count))
}

/** The bytes of text from start up to end (exclusive), clamped to text; "" when there are none. */
substring :: fn(text : string, start : int, end : int) -> string {
    bytes :: string_bytes(text)
    if start < 0 || end <= start || cast[usize](end) > bytes.count {
        return ""
    }
    return bytes_string(bytes[cast[usize](start)..<cast[usize](end)])
}

/**
 * Reads a word from the script: text between matching quotes (' or "), or up to the next delimiter.
 *
 * Upstream: copies it into runC's 300-byte buffer; here it's a view of the script, which outlives it.
 *
 * @return The word, "" at the script's end. Raises "unfinished string in C script" in L.
 */
getstring_aux :: fn(L : ptr[mut lua_State], pc : ptr[mut Script]) -> Result[string, Thrown] {
    skip(pc)
    if cur(pc) == cast[i32]('"') || cur(pc) == cast[i32]('\'') {
        // quoted string?
        quote := cur(pc)
        pc.pc += 1
        start := pc.pc
        loop {
            if cur(pc) == 0 {
                _ = luaL_error(L, "unfinished string in C script")?
            }
            pc.pc += 1
        }
        while cur(pc) != quote
        end := pc.pc
        pc.pc += 1
        return .Ok(substring(pc.text, start, end))
    }
    else {
        start := pc.pc
        loop {
            pc.pc += 1
        }
        while cur(pc) != 0 && cstr_chr(delimits, cast[u8](cur(pc))) < 0
        if start >= pc.pc {
            return .Ok("")
        }
        return .Ok(substring(pc.text, start, pc.pc))
    }
}

/**
 * Reads a stack index from the script: 'R' the registry, "U<n>" upvalue n, else a number (getnum_aux), made absolute
 * in L1 unless it's 0.
 *
 * @return The index. Raises as getnum_aux.
 */
getindex_aux :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], pc : ptr[mut Script]) -> Result[i32, Thrown] {
    skip(pc)
    c := cur(pc)
    pc.pc += 1
    if c == cast[i32]('R') {
        return .Ok(LUA_REGISTRYINDEX)
    }
    else if c == cast[i32]('U') {
        return .Ok(lua_upvalueindex(getnum_aux(L, L1, pc)?))
    }
    else {
        pc.pc -= 1 // to read again
        n := getnum_aux(L, L1, pc)?
        if n == 0 {
            return .Ok(0)
        }
        else {
            return .Ok(lua_absindex(L1, n))
        }
    }
}

/** The statuses' names, by status: what pushstatus, threadstatus and Cfunck push. */
statcodes :: string.["OK", "YIELD", "ERRRUN", "ERRSYNTAX", MEMERRMSG, "ERRERR"]

/*
 ** Avoid these stat codes from being collected, to avoid possible
 ** memory error when pushing them.
 */

/**
 * Sets registry[name] = true for each of statcodes, so their strings stay interned and pushing them never allocates.
 *
 * @return Raises a memory error.
 */
regcodes :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    for i in 0..<statcodes.count {
        lua_pushboolean(L, 1)
        lua_setfield(L, LUA_REGISTRYINDEX, statcodes[i])?
    }
    return .Ok
}

/** The name of status s in statcodes. */
statcode :: fn(s : i32) -> string {
    if s < 0 || cast[usize](s) >= statcodes.count {
        abort_state("a status with no name in statcodes")
    }
    return statcodes[cast[usize](s)]
}

/*
 ** arithmetic operation encoding for 'arith' instruction
 ** LUA_OPIDIV  -> \
 ** LUA_OPSHL   -> <
 ** LUA_OPSHR   -> >
 ** LUA_OPUNM   -> _
 ** LUA_OPBNOT  -> !
 */
ops :: "+-*%^/\\&|~<>_!"

/** L1's thread at index i, which the script promises is one. */
threadat :: fn(L1 : ptr[mut lua_State], i : i32) -> ptr[mut lua_State] {
    th := lua_tothread(L1, i) or_else abort_state("the C script's index isn't a thread")
    return th
}

/** lua_tostring of L1's index i, which the script promises is a string or a number. */
stringat :: fn(L1 : ptr[mut lua_State], i : i32) -> Result[string, Thrown] {
    s := lua_tostring(L1, i)? or_else abort_state("the C script's index isn't a string")
    return .Ok(s)
}

/**
 * Runs C script pc: each instruction one call of the C API on L1, its arguments read from the script (api.lua's
 * scripts are its programs; their instruction names and behaviour are upstream's). Errors in the script itself
 * ("unknown instruction", "number expected") are raised in L.
 *
 * @param L The state calling, whose stack holds the script (and pushfstring's arguments).
 * @param L1 The state the instructions work on: L, or another thread or state.
 * @param code The script; null raises "attempt to runC null script".
 * @return The number of results: "return n"'s n, or 0 at the script's end; "yield" and "yieldk" yield. Raises what
 *     the calls raise.
 */
runC :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State], code #escaping : string?) -> Result[i32, Thrown] {
    status : i32 = 0
    if code is_none {
        return luaL_error(L, "attempt to runC null script")
    }
    sc := Script.{text = code or_else "", pc = 0}
    pc := &sc
    loop {
        inst := getstring_aux(L, pc)?
        // Upstream: EQ(s) is strcmp(s, inst) == 0, getnum/getstring/getindex the _aux functions on L, L1 and pc
        if inst == "" {
            return .Ok(0)
        }
        else if inst == "absindex" {
            lua_pushinteger(L1, getindex_aux(L, L1, pc)?)
        }
        else if inst == "append" {
            t := getindex_aux(L, L1, pc)?
            i := cast[i32](lua_rawlen(L1, t))
            lua_rawseti(L1, t, i + 1)?
        }
        else if inst == "arith" {
            skip(pc)
            op := cstr_chr(ops, cast[u8](cur(pc)))
            pc.pc += 1
            lua_arith(L1, cast[i32](op))?
        }
        else if inst == "call" {
            narg := getnum_aux(L, L1, pc)?
            nres := getnum_aux(L, L1, pc)?
            lua_call(L1, narg, nres)?
        }
        else if inst == "callk" {
            narg := getnum_aux(L, L1, pc)?
            nres := getnum_aux(L, L1, pc)?
            i := getindex_aux(L, L1, pc)?
            lua_callk(L1, narg, nres, i, Cfunck)?
        }
        else if inst == "checkstack" {
            sz := getnum_aux(L, L1, pc)?
            msg := getstring_aux(L, pc)?
            // to test 'luaL_checkstack' with no message
            luaL_checkstack(L1, sz, if msg == "" { null } else { msg })?
        }
        else if inst == "rawcheckstack" {
            sz := getnum_aux(L, L1, pc)?
            lua_pushboolean(L1, lua_checkstack(L1, sz)?)
        }
        else if inst == "compare" {
            opt := getstring_aux(L, pc)? // EQ, LT, or LE
            op : i32 = if cstr_at(opt, 0) == cast[i32]('E') {
                LUA_OPEQ
            }
            else if cstr_at(opt, 1) == cast[i32]('T') {
                LUA_OPLT
            }
            else {
                LUA_OPLE
            }
            a := getindex_aux(L, L1, pc)?
            b := getindex_aux(L, L1, pc)?
            lua_pushboolean(L1, lua_compare(L1, a, b, op)?)
        }
        else if inst == "concat" {
            lua_concat(L1, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "copy" {
            f := getindex_aux(L, L1, pc)?
            lua_copy(L1, f, getindex_aux(L, L1, pc)?)
        }
        else if inst == "func2num" {
            func_ := lua_tocfunction(L1, getindex_aux(L, L1, pc)?)
            // Upstream: the function's address; here 1 for a C function (its address can't be read), 0 for none
            lua_pushinteger(L1, if func_ is_some { 1 } else { 0 })
        }
        else if inst == "getfield" {
            t := getindex_aux(L, L1, pc)?
            tp := lua_getfield(L1, t, getstring_aux(L, pc)?)?
            lua_assert(tp == lua_type(L1, -1))
        }
        else if inst == "getglobal" {
            _ = lua_getglobal(L1, getstring_aux(L, pc)?)?
        }
        else if inst == "getmetatable" {
            if lua_getmetatable(L1, getindex_aux(L, L1, pc)?) == 0 {
                lua_pushnil(L1)
            }
        }
        else if inst == "gettable" {
            tp := lua_gettable(L1, getindex_aux(L, L1, pc)?)?
            lua_assert(tp == lua_type(L1, -1))
        }
        else if inst == "gettop" {
            lua_pushinteger(L1, lua_gettop(L1))
        }
        else if inst == "gsub" {
            a := getnum_aux(L, L1, pc)?
            b := getnum_aux(L, L1, pc)?
            c := getnum_aux(L, L1, pc)?
            _ = luaL_gsub(L1, stringat(L1, a)?, stringat(L1, b)?, stringat(L1, c)?)?
        }
        else if inst == "insert" {
            lua_insert(L1, getnum_aux(L, L1, pc)?)
        }
        else if inst == "iscfunction" {
            lua_pushboolean(L1, lua_iscfunction(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "isfunction" {
            lua_pushboolean(L1, if lua_isfunction(L1, getindex_aux(L, L1, pc)?) { 1 } else { 0 })
        }
        else if inst == "isnil" {
            lua_pushboolean(L1, if lua_isnil(L1, getindex_aux(L, L1, pc)?) { 1 } else { 0 })
        }
        else if inst == "isnull" {
            lua_pushboolean(L1, if lua_isnone(L1, getindex_aux(L, L1, pc)?) { 1 } else { 0 })
        }
        else if inst == "isnumber" {
            lua_pushboolean(L1, lua_isnumber(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "isstring" {
            lua_pushboolean(L1, lua_isstring(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "istable" {
            lua_pushboolean(L1, if lua_istable(L1, getindex_aux(L, L1, pc)?) { 1 } else { 0 })
        }
        else if inst == "isudataval" {
            lua_pushboolean(L1, if lua_islightuserdata(L1, getindex_aux(L, L1, pc)?) { 1 } else { 0 })
        }
        else if inst == "isuserdata" {
            lua_pushboolean(L1, lua_isuserdata(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "len" {
            lua_len(L1, getindex_aux(L, L1, pc)?)?
        }
        else if inst == "Llen" {
            lua_pushinteger(L1, luaL_len(L1, getindex_aux(L, L1, pc)?)?)
        }
        else if inst == "loadfile" {
            _ = luaL_loadfilex(L1, luaL_checkstring(L1, getnum_aux(L, L1, pc)?)?, "t")?
        }
        else if inst == "loadstring" {
            slen : usize = 0
            s := luaL_checklstring(L1, getnum_aux(L, L1, pc)?, &slen)?
            _ = getstring_aux(L, pc)? // name
            mode := getstring_aux(L, pc)?
            /*
             * Upstream: name and mode both point at runC's one buffer, which the mode was read into last, so the chunk
             * is named by its mode ("loadstring -1 name t" loads chunk "t"); the scripts' messages expect that
             */
            _ = luaL_loadbufferx(L1, s, slen, mode, mode)?
        }
        else if inst == "newmetatable" {
            lua_pushboolean(L1, luaL_newmetatable(L1, getstring_aux(L, pc)?)?)
        }
        else if inst == "newtable" {
            lua_newtable(L1)?
        }
        else if inst == "newthread" {
            _ = lua_newthread(L1)?
        }
        else if inst == "resetthread" {
            lua_pushinteger(L1, lua_resetthread(L1)?) // deprecated
        }
        else if inst == "newuserdata" {
            _ = lua_newuserdata(L1, cast[usize](getnum_aux(L, L1, pc)?))?
        }
        else if inst == "next" {
            _ = lua_next(L1, -2)?
        }
        else if inst == "objsize" {
            lua_pushinteger(L1, cast[lua_Integer](lua_rawlen(L1, getindex_aux(L, L1, pc)?)))
        }
        else if inst == "pcall" {
            narg := getnum_aux(L, L1, pc)?
            nres := getnum_aux(L, L1, pc)?
            status = lua_pcall(L1, narg, nres, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "pcallk" {
            narg := getnum_aux(L, L1, pc)?
            nres := getnum_aux(L, L1, pc)?
            i := getindex_aux(L, L1, pc)?
            status = lua_pcallk(L1, narg, nres, 0, i, Cfunck)?
        }
        else if inst == "pop" {
            lua_pop(L1, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "printstack" {
            n := getnum_aux(L, L1, pc)?
            if n != 0 {
                lua_printvalue(L, s2v(L, cast[StkId](cast[i64](curci(L).func.p) + cast[i64](n))))
                lua_writeline(L) // Upstream: printf("\n")
            }
            else {
                lua_printstack(L1)
            }
        }
        else if inst == "print" {
            msg := getstring_aux(L, pc)?
            // Upstream: printf("%s\n", msg); output goes through the state's write function here
            lua_writestring(L, msg)
            lua_writeline(L)
        }
        else if inst == "warningC" {
            msg := getstring_aux(L, pc)?
            lua_warning(L1, msg, 1)
        }
        else if inst == "warning" {
            msg := getstring_aux(L, pc)?
            lua_warning(L1, msg, 0)
        }
        else if inst == "pushbool" {
            lua_pushboolean(L1, getnum_aux(L, L1, pc)?)
        }
        else if inst == "pushcclosure" {
            lua_pushcclosure(L1, testC, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "pushint" {
            lua_pushinteger(L1, getnum_aux(L, L1, pc)?)
        }
        else if inst == "pushnil" {
            lua_pushnil(L1)
        }
        else if inst == "pushnum" {
            lua_pushnumber(L1, cast[lua_Number](getnum_aux(L, L1, pc)?))
        }
        else if inst == "pushstatus" {
            _ = lua_pushstring(L1, statcode(status))?
        }
        else if inst == "pushstring" {
            _ = lua_pushstring(L1, getstring_aux(L, pc)?)?
        }
        else if inst == "pushupvalueindex" {
            lua_pushinteger(L1, lua_upvalueindex(getnum_aux(L, L1, pc)?))
        }
        else if inst == "pushvalue" {
            lua_pushvalue(L1, getindex_aux(L, L1, pc)?)
        }
        else if inst == "pushfstringI" {
            _ = lua_pushfstring(L1, stringat(L, -2)?, cast[i32](lua_tointeger(L, -1)))?
        }
        else if inst == "pushfstringS" {
            _ = lua_pushfstring(L1, stringat(L, -2)?, stringat(L, -1)?)?
        }
        else if inst == "pushfstringP" {
            _ = lua_pushfstring(L1, stringat(L, -2)?, lua_topointer(L, -1))?
        }
        else if inst == "rawget" {
            t := getindex_aux(L, L1, pc)?
            _ = lua_rawget(L1, t)
        }
        else if inst == "rawgeti" {
            t := getindex_aux(L, L1, pc)?
            _ = lua_rawgeti(L1, t, getnum_aux(L, L1, pc)?)
        }
        else if inst == "rawgetp" {
            t := getindex_aux(L, L1, pc)?
            _ = lua_rawgetp(L1, t, numpointer(getnum_aux(L, L1, pc)?))
        }
        else if inst == "rawset" {
            t := getindex_aux(L, L1, pc)?
            lua_rawset(L1, t)?
        }
        else if inst == "rawseti" {
            t := getindex_aux(L, L1, pc)?
            lua_rawseti(L1, t, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "rawsetp" {
            t := getindex_aux(L, L1, pc)?
            lua_rawsetp(L1, t, numpointer(getnum_aux(L, L1, pc)?))?
        }
        else if inst == "remove" {
            lua_remove(L1, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "replace" {
            lua_replace(L1, getindex_aux(L, L1, pc)?)?
        }
        else if inst == "resume" {
            i := getindex_aux(L, L1, pc)?
            nres : i32 = 0
            status = lua_resume(threadat(L1, i), L, getnum_aux(L, L1, pc)?, &nres)?
        }
        else if inst == "traceback" {
            msg := getstring_aux(L, pc)?
            level := getnum_aux(L, L1, pc)?
            luaL_traceback(L1, L1, msg, level)?
        }
        else if inst == "threadstatus" {
            _ = lua_pushstring(L1, statcode(lua_status(L1)))?
        }
        else if inst == "alloccount" {
            getmemcontrol(L1).countlimit = cast[u64](cast[u32](getnum_aux(L, L1, pc)?))
        }
        else if inst == "return" {
            n := getnum_aux(L, L1, pc)?
            if L1 != L {
                for i in 0..<n {
                    idx := -(n - i)
                    if lua_type(L1, idx) == LUA_TBOOLEAN {
                        // Upstream: a switch on lua_type
                        lua_pushboolean(L, lua_toboolean(L1, idx))
                    }
                    else {
                        _ = lua_pushstring(L, lua_tostring(L1, idx)?)?
                    }
                }
            }
            return .Ok(n)
        }
        else if inst == "rotate" {
            i := getindex_aux(L, L1, pc)?
            lua_rotate(L1, i, getnum_aux(L, L1, pc)?)
        }
        else if inst == "setfield" {
            t := getindex_aux(L, L1, pc)?
            s := getstring_aux(L, pc)?
            lua_setfield(L1, t, s)?
        }
        else if inst == "seti" {
            t := getindex_aux(L, L1, pc)?
            lua_seti(L1, t, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "setglobal" {
            s := getstring_aux(L, pc)?
            lua_setglobal(L1, s)?
        }
        else if inst == "sethook" {
            mask := getnum_aux(L, L1, pc)?
            count := getnum_aux(L, L1, pc)?
            s := getstring_aux(L, pc)?
            sethookaux(L1, mask, count, s)?
        }
        else if inst == "setmetatable" {
            idx := getindex_aux(L, L1, pc)?
            _ = lua_setmetatable(L1, idx)?
        }
        else if inst == "settable" {
            lua_settable(L1, getindex_aux(L, L1, pc)?)?
        }
        else if inst == "settop" {
            lua_settop(L1, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "testudata" {
            i := getindex_aux(L, L1, pc)?
            u := luaL_testudata(L1, i, getstring_aux(L, pc)?)?
            lua_pushboolean(L1, if u != null { 1 } else { 0 })
        }
        else if inst == "error" {
            return lua_error(L1)
        }
        else if inst == "abort" {
            abort_state("a C script's abort")
        }
        else if inst == "throw" {
            // Upstream: a C++ build throws a struct X here
            return luaL_error(L1, "C++")
        }
        else if inst == "tobool" {
            lua_pushboolean(L1, lua_toboolean(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "tocfunction" {
            f := lua_tocfunction(L1, getindex_aux(L, L1, pc)?)
            if f is_some {
                lua_pushcfunction(L1, bit_cast[lua_CFunction](f))
            }
            else {
                // Upstream: pushes a NULL C function, which a call would crash on
                abort_state("tocfunction of a value that isn't a C function")
            }
        }
        else if inst == "tointeger" {
            lua_pushinteger(L1, lua_tointeger(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "tonumber" {
            lua_pushnumber(L1, lua_tonumber(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "topointer" {
            lua_pushlightuserdata(L1, lua_topointer(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "touserdata" {
            lua_pushlightuserdata(L1, lua_touserdata(L1, getindex_aux(L, L1, pc)?))
        }
        else if inst == "tostring" {
            s := lua_tostring(L1, getindex_aux(L, L1, pc)?)?
            s1 := lua_pushstring(L1, s)?
            lua_assert((s is_none && s1 is_none) || (s or_else "") == (s1 or_else "-"))
        }
        else if inst == "Ltolstring" {
            _ = luaL_tolstring(L1, getindex_aux(L, L1, pc)?, null)?
        }
        else if inst == "type" {
            _ = lua_pushstring(L1, luaL_typename(L1, getnum_aux(L, L1, pc)?))?
        }
        else if inst == "xmove" {
            f := getindex_aux(L, L1, pc)?
            t := getindex_aux(L, L1, pc)?
            fs := if f == 0 { L1 } else { threadat(L1, f) }
            ts := if t == 0 { L1 } else { threadat(L1, t) }
            n := getnum_aux(L, L1, pc)?
            if n == 0 {
                n = lua_gettop(fs)
            }
            lua_xmove(fs, ts, n)
        }
        else if inst == "isyieldable" {
            lua_pushboolean(L1, lua_isyieldable(threadat(L1, getindex_aux(L, L1, pc)?)))
        }
        else if inst == "yield" {
            return lua_yield(L1, getnum_aux(L, L1, pc)?)
        }
        else if inst == "yieldk" {
            nres := getnum_aux(L, L1, pc)?
            i := getindex_aux(L, L1, pc)?
            return lua_yieldk(L1, nres, i, Cfunck)
        }
        else if inst == "toclose" {
            lua_toclose(L1, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "closeslot" {
            lua_closeslot(L1, getnum_aux(L, L1, pc)?)?
        }
        else if inst == "argerror" {
            arg := getnum_aux(L, L1, pc)?
            return luaL_argerror(L1, arg, getstring_aux(L, pc)?)
        }
        else {
            return luaL_error(L, "unknown instruction %s", inst)
        }
    }
}

/**
 * A light userdata's address made from a script's number, the key rawgetp and rawsetp use.
 *
 * Upstream: cast_voidp(cast_sizet(n)).
 */
numpointer :: fn(n : i32) -> rawptr {
    return cast[rawptr](cast[uintptr](cast[i64](n)))
}

/**
 * T.testC([L1 | thread,] script, ...): runs script (runC) on L, on state L1 (a light userdata from T.newstate), or on
 * the thread given.
 *
 * @return The script's results. Raises what it raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
testC :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    L1 : ptr[mut lua_State] = L
    pc : string = ""
    if lua_isuserdata(L, 1) != 0 {
        L1 = getstate(L)?
        pc = luaL_checkstring(L, 2)?
    }
    else if lua_isthread(L, 1) {
        L1 = threadat(L, 1)
        pc = luaL_checkstring(L, 2)?
    }
    else {
        L1 = L
        pc = luaL_checkstring(L, 1)?
    }
    return runC(L, L1, pc)
}

/** The C function T.makeCfunc makes: runs its upvalue 1 as a script on L. */
// Upstream: a lua_CFunction; its type is that function type's
Cfunc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return runC(L, L, lua_tostring(L, lua_upvalueindex(1))?)
}

/**
 * The continuation of callk, pcallk and yieldk: sets globals status (statcodes' name of status) and ctx, then runs
 * the script at stack index ctx.
 *
 * @return The script's results.
 */
Cfunck :: fn(L : ptr[mut lua_State], status : i32, ctx : lua_KContext) -> Result[i32, Thrown] {
    _ = lua_pushstring(L, statcode(status))?
    lua_setglobal(L, "status")?
    lua_pushinteger(L, cast[lua_Integer](ctx))
    lua_setglobal(L, "ctx")?
    return runC(L, L, lua_tostring(L, cast[i32](ctx))?)
}

/**
 * T.makeCfunc(script, ...): a C closure running script (Cfunc), its upvalues the arguments, script first.
 *
 * @return 1 result. Raises when script isn't a string.
 */
// Upstream: a lua_CFunction; its type is that function type's
makeCfunc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkstring(L, 1)?
    lua_pushcclosure(L, Cfunc, lua_gettop(L))?
    return .Ok(1)
}

/* }====================================================== */

/*
 ** {======================================================
 ** tests for C hooks
 ** =======================================================
 */

/** The hook events' names, by event: Chook pushes them. */
hookevents :: string.["call", "ret", "line", "count", "tailcall"]

/*
 ** C hook that runs the C script stored in registry.C_HOOK[L]
 */

/** The hook sethookaux sets: pushes the event's name and the current line, then runs registry.C_HOOK[L] on L. */
Chook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    _ = lua_getfield(L, LUA_REGISTRYINDEX, "C_HOOK")?
    lua_pushlightuserdata(L, cast[rawptr](onheap(L)))
    _ = lua_gettable(L, -2)? // get C_HOOK[L] (script saved by sethookaux)
    scpt := lua_tostring(L, -1)? // not very religious (string will be popped)
    lua_pop(L, 2)? // remove C_HOOK and script
    if ar.event < 0 || cast[usize](ar.event) >= hookevents.count {
        abort_state("a hook event with no name")
    }
    _ = lua_pushstring(L, hookevents[cast[usize](ar.event)])? // may be used by script
    lua_pushinteger(L, ar.currentline) // may be used by script
    _ = runC(L, L, scpt)? // run script from C_HOOK[L]
    return .Ok
}

/*
 ** sets 'registry.C_HOOK[L] = scpt' and sets 'Chook' as a hook
 */

/**
 * Sets registry.C_HOOK[L] = scpt and Chook as L's hook for mask and count; an empty scpt turns L's hooks off.
 *
 * @return Raises a memory error.
 */
sethookaux :: fn(L : ptr[mut lua_State], mask : i32, count : i32, scpt : string) -> Result[void, Thrown] {
    if cstr_at(scpt, 0) == 0 {
        // no script?
        lua_sethook(L, null, 0, 0) // turn off hooks
        return .Ok
    }
    _ = lua_getfield(L, LUA_REGISTRYINDEX, "C_HOOK")? // get C_HOOK table
    if !lua_istable(L, -1) {
        // no hook table?
        lua_pop(L, 1)? // remove previous value
        lua_newtable(L)? // create new C_HOOK table
        lua_pushvalue(L, -1)
        lua_setfield(L, LUA_REGISTRYINDEX, "C_HOOK")? // register it
    }
    lua_pushlightuserdata(L, cast[rawptr](onheap(L)))
    _ = lua_pushstring(L, scpt)?
    lua_settable(L, -3)? // C_HOOK[L] = script
    lua_sethook(L, Chook, mask, count)
    return .Ok
}

/**
 * T.sethook([script, mask [, count]]): with no script, turns L's hooks off; else sets Chook to run script on the
 * events of mask ('c' call, 'r' return, 'l' line) and every count instructions when count > 0.
 *
 * @return No results. Raises an argument error.
 */
// Upstream: a lua_CFunction; its type is that function type's
sethook :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isnoneornil(L, 1) {
        lua_sethook(L, null, 0, 0) // turn off hooks
    }
    else {
        scpt := luaL_checkstring(L, 1)?
        smask := luaL_checkstring(L, 2)?
        count := cast[i32](luaL_optinteger(L, 3, 0)?)
        mask : i32 = 0
        if cstr_chr(smask, 'c') >= 0 {
            mask |= LUA_MASKCALL
        }
        if cstr_chr(smask, 'r') >= 0 {
            mask |= LUA_MASKRET
        }
        if cstr_chr(smask, 'l') >= 0 {
            mask |= LUA_MASKLINE
        }
        if count > 0 {
            mask |= LUA_MASKCOUNT
        }
        sethookaux(L, mask, count, scpt)?
    }
    return .Ok(0)
}

/**
 * T.resume(co): resumes coroutine co with no arguments (lua_resume from L).
 *
 * @return true when it yielded or returned; false and the error object when it failed. Raises "bad argument #1 to
 *     '...' (coroutine expected)".
 */
// Upstream: a lua_CFunction; its type is that function type's
coresume :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    nres : i32 = 0
    co := lua_tothread(L, 1)
    luaL_argcheck(L, co is_some, 1, "coroutine expected")?
    status := lua_resume(bit_cast[ptr[mut lua_State]](co), L, 0, &nres)?
    if status != LUA_OK && status != LUA_YIELD {
        lua_pushboolean(L, 0)
        lua_insert(L, -2)
        return .Ok(2) // return false + error message
    }
    else {
        lua_pushboolean(L, 1)
        return .Ok(1)
    }
}

/* }====================================================== */

/**
 * The T library's functions that only testC's part uses, which luaB_opentests (ltests.hsc) sets into T after its
 * tests_funcs: upstream's one list, split between the two files.
 */
testc_funcs :: luaL_Reg.[
    .{name = "closestate", func = closestate},
    .{name = "doremote", func = doremote},
    .{name = "loadlib", func = loadlib},
    .{name = "checkpanic", func = checkpanic},
    .{name = "newstate", func = newstate},
    .{name = "resume", func = coresume},
    .{name = "sethook", func = sethook},
    .{name = "testC", func = testC},
    .{name = "makeCfunc", func = makeCfunc}
]
