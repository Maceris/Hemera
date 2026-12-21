package lua

/*
 * lbaselib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Basic library
 */

/** Whether all of lbaselib.c is ported. */
LBASELIB_PORTED :: true

/**
 * print(...): writes each argument as luaL_tolstring converts it (so __tostring and __name apply), tab-separated,
 * then a newline, all through the state's write function (README, Writing the Code).
 *
 * @return 0 results. Raises what a __tostring metamethod raises, "'__tostring' must return a string", or a memory
 *     error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_print :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L) // number of arguments
    for i in 1..=n {
        // for each argument
        s := luaL_tolstring(L, i, null)? // convert it to string
        if i > 1 {
            // not the first element?
            lua_writestring(L, "\t") // add a tab before it
        }
        lua_writestring(L, s) // print it
        lua_pop(L, 1)? // pop result
    }
    lua_writeline(L)
    return .Ok(0)
}

/*
 ** Creates a warning with all given arguments.
 ** Check first for errors; otherwise an error may interrupt
 ** the composition of a warning, leaving it unfinished.
 */

/**
 * warn(msg1, ...): one warning made of every argument, through lua_warning.
 *
 * @return 0 results. Raises a "string expected" argument error when an argument isn't a string or a number, before
 *     any piece reaches the warning function. Each piece ends at its first '\0', as upstream's C strings do.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_warn :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L) // number of arguments
    luaL_checkstring(L, 1)? // at least one argument
    for i in 2..=n {
        luaL_checkstring(L, i)? // make sure all arguments are strings
    }
    // Upstream: lua_tostring's char * reaches lua_warning as a C string: each piece ends at its first '\0'
    for i in 1..<n {
        // compose warning
        lua_warning(L, cstr_string(string_bytes(lua_tostring(L, i)? or_else "")), 1)
    }
    lua_warning(L, cstr_string(string_bytes(lua_tostring(L, n)? or_else "")), 0) // close warning
    return .Ok(0)
}

/** Upstream's SPACECHARS: what b_str2int skips around a numeral (C's isspace in the "C" locale). */
SPACECHARS :: " \u{0C}\n\r\t\u{0B}"

/** Whether c is one of SPACECHARS (upstream's strspn over them). */
b_isspace :: fn(c : char) -> bool {
    for sc in SPACECHARS {
        if sc == c {
            return true
        }
    }
    return false
}

/** C's isdigit in the "C" locale: '0' to '9'. */
b_isdigit :: fn(c : char) -> bool {
    return c >= '0' && c <= '9'
}

/** C's isalnum in the "C" locale: a digit or an ASCII letter. Unlike lctype's lislalnum, '_' isn't one. */
b_isalnum :: fn(c : char) -> bool {
    return b_isdigit(c) || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

/** s[i], or 0 past s's end: where upstream's C string has its '\0', which none of b_str2int's tests accepts. */
b_at :: fn(s : string, i : usize) -> char {
    return if i < s.count { s[i] } else { cast[char](0) }
}

/**
 * Reads an integer numeral in base base (2 to 36) from s: spaces, an optional sign, at least one digit or letter
 * (letters are 10 to 35, either case), spaces. The value wraps around as an unsigned one, as upstream's.
 *
 * Upstream: returns a pointer past what it read, or NULL; here the index past it, or -1.
 *
 * @param pn Set to the value when the numeral is read; untouched otherwise.
 * @return The index in s just past the trailing spaces, or -1 when there's no digit or a digit isn't below base. A
 *     '\0' byte stops the reading as upstream's string end would.
 */
b_str2int :: fn(s : string, base : u32, pn : ptr[mut lua_Integer]) -> i64 {
    n : lua_Unsigned = 0
    neg := 0
    i : usize = 0
    loop {
        // skip initial spaces
        if !b_isspace(b_at(s, i)) {
            break
        }
        i += 1
    }
    if b_at(s, i) == '-' {
        // handle sign
        i += 1
        neg = 1
    }
    else if b_at(s, i) == '+' {
        i += 1
    }
    if !b_isalnum(b_at(s, i)) {
        // no digit?
        return -1
    }
    loop {
        c := b_at(s, i)
        digit : u32 = if b_isdigit(c) {
            cast[u32](c) - cast[u32]('0')
        }
        else {
            (cast[u32](c) & 0xDF) - cast[u32]('A') + 10 // toupper of an ASCII letter
        }
        if digit >= base {
            return -1 // invalid numeral
        }
        n = n * cast[lua_Unsigned](base) + cast[lua_Unsigned](digit)
        i += 1
    }
    while b_isalnum(b_at(s, i))
    loop {
        // skip trailing spaces
        if !b_isspace(b_at(s, i)) {
            break
        }
        i += 1
    }
    pn^ = l_castU2S(if neg != 0 { 0 - n } else { n })
    return cast[i64](i)
}

/**
 * tonumber(v [, base]): with no base, v if it's a number, the number a string converts to, or fail; with a base (2
 * to 36), the integer the string v reads as in it (b_str2int), or fail.
 *
 * @return 1 result. Raises "value expected" with no argument; with a base, argument errors for a non-integer base, a
 *     v that isn't a string ("string expected"), or "base out of range".
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_tonumber :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isnoneornil(L, 2) {
        // standard conversion?
        if lua_type(L, 1) == LUA_TNUMBER {
            // already a number?
            lua_settop(L, 1)? // yes; return it
            return .Ok(1)
        }
        else {
            l : usize = 0
            s := lua_tolstring(L, 1, &l)?
            luai_strtoncharge(L, 1)? // Upstream: plan 9.5, an addition
            if s is_some && lua_stringtonumber(L, s or_else "") == l + 1 {
                return .Ok(1) // successful conversion to number
            }
            // else not a number
            luaL_checkany(L, 1)? // (but there must be some parameter)
        }
    }
    else {
        l : usize = 0
        n : lua_Integer = 0 // to avoid warnings
        base := luaL_checkinteger(L, 2)?
        luaL_checktype(L, 1, LUA_TSTRING)? // no numbers as strings
        s := lua_tolstring(L, 1, &l)? or_else ""
        luaL_argcheck(L, 2 <= base && base <= 36, 2, "base out of range")?
        luai_strtoncharge(L, 1)? // Upstream: plan 9.5, an addition
        if b_str2int(s, cast[u32](base), &n) == cast[i64](l) {
            lua_pushinteger(L, n)
            return .Ok(1)
        } // else not a number
    } // else not a number
    luaL_pushfail(L) // not a number
    return .Ok(1)
}

/**
 * error(msg [, level]): raises msg; a string msg with level > 0 (1 by default) gets luaL_where's position of that
 * level before it.
 *
 * @return Always raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_error :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    level := cast[i32](luaL_optinteger(L, 2, 1)?)
    lua_settop(L, 1)?
    if lua_type(L, 1) == LUA_TSTRING && level > 0 {
        luaL_where(L, level)? // add extra information
        lua_pushvalue(L, 1)
        lua_concat(L, 2)?
    }
    return lua_error(L)
}

/**
 * getmetatable(v): v's metatable's __metatable field when it has one, else the metatable, else nil.
 *
 * @return 1 result. Raises "value expected" with no argument, or a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_getmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    if lua_getmetatable(L, 1) == 0 {
        lua_pushnil(L)
        return .Ok(1) // no metatable
    }
    luaL_getmetafield(L, 1, "__metatable")?
    return .Ok(1) // returns either __metatable field (if present) or metatable
}

/**
 * setmetatable(t, mt): sets table t's metatable to mt (a table, or nil to remove it).
 *
 * @return 1 result, t. Raises argument errors for a t that isn't a table or an mt that's neither nil nor a table,
 *     and "cannot change a protected metatable" when t's metatable has a __metatable field.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_setmetatable :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := lua_type(L, 2)
    luaL_checktype(L, 1, LUA_TTABLE)?
    luaL_argexpected(L, t == LUA_TNIL || t == LUA_TTABLE, 2, "nil or table")?
    if luaL_getmetafield(L, 1, "__metatable")? != LUA_TNIL {
        return luaL_error(L, "cannot change a protected metatable")
    }
    lua_settop(L, 2)?
    lua_setmetatable(L, 1)?
    return .Ok(1)
}

/**
 * rawequal(a, b): whether a and b are primitively equal, with no __eq.
 *
 * @return 1 result. Raises "value expected" for a missing argument.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_rawequal :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    luaL_checkany(L, 2)?
    luai_lngkeycharge(L, 1, 2)? // Upstream: plan 9.5, an addition
    lua_pushboolean(L, lua_rawequal(L, 1, 2))
    return .Ok(1)
}

/**
 * rawlen(v): the length of table or string v, with no __len.
 *
 * @return 1 result, an integer. Raises "table or string expected" for any other v.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_rawlen :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := lua_type(L, 1)
    luaL_argexpected(L, t == LUA_TTABLE || t == LUA_TSTRING, 1, "table or string")?
    lua_pushinteger(L, l_castU2S(lua_rawlen(L, 1)))
    return .Ok(1)
}

/**
 * rawget(t, k): t[k] with no __index.
 *
 * @return 1 result. Raises argument errors for a t that isn't a table or a missing k.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_rawget :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checktype(L, 1, LUA_TTABLE)?
    luaL_checkany(L, 2)?
    lua_settop(L, 2)?
    luai_lngkeycharge(L, 2, 0)? // Upstream: plan 9.5, an addition
    lua_rawget(L, 1)
    return .Ok(1)
}

/**
 * rawset(t, k, v): t[k] = v with no __newindex.
 *
 * @return 1 result, t. Raises argument errors for a t that isn't a table or a missing k or v, "index is nil", "index
 *     is NaN", or a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_rawset :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checktype(L, 1, LUA_TTABLE)?
    luaL_checkany(L, 2)?
    luaL_checkany(L, 3)?
    lua_settop(L, 3)?
    lua_rawset(L, 1)?
    return .Ok(1)
}

/**
 * Pushes the collector's previous mode, as collectgarbage gives it: "incremental" or "generational", or fail when
 * oldmode is -1 (lua_gc called inside a finalizer).
 *
 * @return 1, the results pushed. Raises a memory error.
 */
pushmode :: fn(L : ptr[mut lua_State], oldmode : i32) -> Result[i32, Thrown] {
    if oldmode == -1 {
        luaL_pushfail(L) // invalid call to 'lua_gc'
    }
    else {
        lua_pushstring(L, if oldmode == LUA_GCINC { "incremental" } else { "generational" })?
    }
    return .Ok(1)
}

/*
 ** check whether call to 'lua_gc' was valid (not inside a finalizer)
 */
// Upstream: checkvalres(res) is a macro leaving the switch for luaL_pushfail; here a `break` out of the block

/** collectgarbage's options, in upstream's order (upstream's opts, without its NULL). */
luaB_collectgarbage_opts :: string.[
    "stop", "restart", "collect",
    "count", "step", "isrunning", "generational", "incremental",
    "param"
]

/** The lua_gc option of each of luaB_collectgarbage_opts (upstream's optsnum). */
luaB_collectgarbage_optsnum :: i32.[
    LUA_GCSTOP, LUA_GCRESTART, LUA_GCCOLLECT,
    LUA_GCCOUNT, LUA_GCSTEP, LUA_GCISRUNNING, LUA_GCGEN, LUA_GCINC,
    LUA_GCPARAM
]

/** collectgarbage("param", ...)'s parameter names (upstream's params, without its NULL). */
luaB_collectgarbage_params :: string.[
    "minormul", "majorminor", "minormajor",
    "pause", "stepmul", "stepsize"
]

/** The LUA_GCP* of each of luaB_collectgarbage_params (upstream's pnum). */
luaB_collectgarbage_pnum :: i32.[
    LUA_GCPMINORMUL, LUA_GCPMAJORMINOR, LUA_GCPMINORMAJOR,
    LUA_GCPPAUSE, LUA_GCPSTEPMUL, LUA_GCPSTEPSIZE
]

/**
 * collectgarbage([opt [, ...]]): the collector's controls through lua_gc. "collect" by default; "count" gives the
 * KBytes in use as a float; "step" and "isrunning" a boolean; "generational" and "incremental" the previous mode;
 * "param" a parameter's previous value (setting it when a value is given); the others lua_gc's integer.
 *
 * @return 1 result, fail when lua_gc refuses (inside a finalizer). Raises "invalid option" argument errors, or what
 *     lua_gc raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_collectgarbage :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    opt := luaL_checkoption(L, 1, "collect", luaB_collectgarbage_opts)?
    if opt < 0 || cast[usize](opt) >= luaB_collectgarbage_optsnum.count {
        abort_state("an option past optsnum") // Bounds: luaL_checkoption gives an index into opts, as long as optsnum
    }
    o := luaB_collectgarbage_optsnum[cast[usize](opt)]
    loop {
        /*
         * Upstream: a switch on o, an if-chain since its cases are named constants; a loop that never repeats, so
         * checkvalres can leave it with break
         */
        if o == LUA_GCCOUNT {
            k := lua_gc(L, o)?
            b := lua_gc(L, LUA_GCCOUNTB)?
            if k == -1 {
                break // Upstream: checkvalres(k)
            }
            lua_pushnumber(L, cast[lua_Number](k) + (cast[lua_Number](b) / 1024))
            return .Ok(1)
        }
        else if o == LUA_GCSTEP {
            n := luaL_optinteger(L, 2, 0)?
            res := lua_gc(L, o, cast[usize](n))?
            if res == -1 {
                break // Upstream: checkvalres(res)
            }
            lua_pushboolean(L, res)
            return .Ok(1)
        }
        else if o == LUA_GCISRUNNING {
            res := lua_gc(L, o)?
            if res == -1 {
                break // Upstream: checkvalres(res)
            }
            lua_pushboolean(L, res)
            return .Ok(1)
        }
        else if o == LUA_GCGEN {
            return pushmode(L, lua_gc(L, o)?)
        }
        else if o == LUA_GCINC {
            return pushmode(L, lua_gc(L, o)?)
        }
        else if o == LUA_GCPARAM {
            param := luaL_checkoption(L, 2, null, luaB_collectgarbage_params)?
            if param < 0 || cast[usize](param) >= luaB_collectgarbage_pnum.count {
                abort_state("a parameter past pnum") // Bounds: luaL_checkoption gives an index into params, as pnum
            }
            p := luaB_collectgarbage_pnum[cast[usize](param)]
            value := luaL_optinteger(L, 3, -1)?
            lua_pushinteger(L, cast[lua_Integer](lua_gc(L, o, p, cast[i32](value))?))
            return .Ok(1)
        }
        else {
            res := lua_gc(L, o)?
            if res == -1 {
                break // Upstream: checkvalres(res)
            }
            lua_pushinteger(L, cast[lua_Integer](res))
            return .Ok(1)
        }
    }
    luaL_pushfail(L) // invalid call (inside a finalizer)
    return .Ok(1)
}

/**
 * type(v): the name of v's type.
 *
 * @return 1 result. Raises "bad argument #1 to 'type' (value expected)" with no argument.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_type :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := lua_type(L, 1)
    luaL_argcheck(L, t != LUA_TNONE, 1, "value expected")?
    lua_pushstring(L, lua_typename(L, t))?
    return .Ok(1)
}

/**
 * next(t [, k]): the key after k in t and its value, the first with k nil or absent, or nil after the last.
 *
 * @return 2 results, or 1 (nil) at the end. Raises an argument error for a t that isn't a table, or "invalid key to
 *     'next'".
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_next :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checktype(L, 1, LUA_TTABLE)?
    lua_settop(L, 2)? // create a 2nd argument if there isn't one
    if lua_next(L, 1)? != 0 {
        return .Ok(2)
    }
    else {
        lua_pushnil(L)
        return .Ok(1)
    }
}

/** pairs' continuation after a __pairs that yielded: the 4 values __pairs gave are the results. */
// Upstream: a lua_KFunction; its type is that function type's
pairscont :: fn(L : ptr[mut lua_State], status : i32, k : lua_KContext) -> Result[i32, Thrown] {
    return .Ok(4) // __pairs did all the work, just return its results
}

/**
 * pairs(v): __pairs(v)'s first 4 results when v's metatable has one, else next, v, nil and nil (the last the
 * to-be-closed value of the generic for).
 *
 * @return 4 results. Raises "value expected" with no argument, or what __pairs raises; may yield in __pairs.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_pairs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    if luaL_getmetafield(L, 1, "__pairs")? == LUA_TNIL {
        // no metamethod?
        lua_pushcfunction(L, luaB_next) // will return generator and
        lua_pushvalue(L, 1) // state
        lua_pushnil(L) // initial value
        lua_pushnil(L) // to-be-closed object
    }
    else {
        lua_pushvalue(L, 1) // argument 'self' to metamethod
        lua_callk(L, 1, 4, 0, pairscont)? // get 4 values from metamethod
    }
    return .Ok(4)
}

/*
 ** Traversal function for 'ipairs'
 */

/**
 * ipairs' iterator: (t, i) gives i + 1 and t[i + 1] (with __index), or only i + 1 when that's nil, which ends the
 * loop. i + 1 wraps around, as upstream's luaL_intop.
 *
 * @return 2 results, or 1. Raises an argument error for a non-integer i, or what indexing t raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
ipairsaux :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    i := luaL_checkinteger(L, 2)?
    i = l_castU2S(l_castS2U(i) + 1) // Upstream: luaL_intop(+, i, 1)
    lua_pushinteger(L, i)
    return .Ok(if lua_geti(L, 1, i)? == LUA_TNIL { 1 } else { 2 })
}

/*
 ** 'ipairs' function. Returns 'ipairsaux', given "table", 0.
 ** (The given "table" may not be a table.)
 */

/**
 * ipairs(v): ipairsaux, v and 0. v may be any value; indexing it is ipairsaux's.
 *
 * @return 3 results. Raises "value expected" with no argument, or a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_ipairs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    lua_pushcfunction(L, ipairsaux) // iteration function
    lua_pushvalue(L, 1) // state
    lua_pushinteger(L, 0) // initial value
    return .Ok(3)
}

/**
 * load's and loadfile's results after a load with status status: the chunk's function, its first upvalue set to the
 * value at envidx when envidx isn't 0; or fail and the error message (on top of the stack) when loading failed.
 *
 * @return 1 or 2, the results.
 */
load_aux :: fn(L : ptr[mut lua_State], status : i32, envidx : i32) -> Result[i32, Thrown] {
    if status == LUA_OK {
        if envidx != 0 {
            // 'env' parameter?
            lua_pushvalue(L, envidx) // environment for loaded function
            if lua_setupvalue(L, -2, 1) is_none {
                // set it as 1st upvalue
                lua_pop(L, 1)? // remove 'env' if not used by previous call
            }
        }
        return .Ok(1)
    }
    else {
        // error (message is on top of the stack)
        luaL_pushfail(L)
        lua_insert(L, -2) // put before error message
        return .Ok(2) // return fail plus error message
    }
}

/**
 * The mode argument of load or loadfile at idx.
 *
 * @return The mode, or null when it's absent or nil. Raises an argument error for a mode that isn't a string, or
 *     "invalid mode" for one holding 'B' (fixed buffers, which Lua code can't use).
 */
getMode :: fn(L : ptr[mut lua_State], idx : i32) -> Result[string?, Thrown] {
    mode := luaL_optstring(L, idx, null)?
    if mode is_some {
        for c in mode or_else "" {
            if c == cast[char](0) {
                break // Upstream: strchr stops at the C string's '\0'
            }
            if c == 'B' {
                // Lua code cannot use fixed buffers
                luaL_argerror(L, idx, "invalid mode")?
            }
        }
    }
    return .Ok(mode)
}

/**
 * loadfile([filename [, mode [, env]]]): the file's chunk as a function (standard input with no name), as load_aux
 * gives it.
 *
 * @return 1 or 2 results. Raises argument errors, or what luaL_loadfilex raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_loadfile :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    fname := luaL_optstring(L, 1, null)?
    mode := getMode(L, 2)?
    env : i32 = if !lua_isnone(L, 3) { 3 } else { 0 } // 'env' index or 0 if no 'env'
    status := luaL_loadfilex(L, fname, mode)?
    return load_aux(L, status, env)
}

/*
 ** {======================================================
 ** Generic Read function
 ** =======================================================
 */

/*
 ** Reader for generic 'load' function.
 */

/**
 * load's reader over the function at index 1: each call calls it, keeping its last result on the stack (popping the
 * one before) so the string stays alive while the parser reads it.
 *
 * @param ud A ptr[mut i32]: nonzero before the first call, which sets it to 0.
 * @param size Set to the block's size; 0 at the end, when the function gave nil (or nothing).
 * @return The block, empty at the end. Raises "too many nested functions" when the stack can't grow, "reader
 *     function must return a string", or what the function raises.
 */
// Upstream: a lua_Reader; its type is that function type's
generic_reader :: fn(
    L : ptr[mut lua_State],
    ud : rawptr,
    size : ptr[mut usize]
) -> Result[string, Thrown] #unrestricted {
    firstcall := cast[ptr[mut i32]](ud)
    luaL_checkstack(L, 2, "too many nested functions")?
    if firstcall^ != 0 {
        firstcall^ = 0
    }
    else {
        lua_pop(L, 1)? // remove previous result
    }
    lua_pushvalue(L, 1) // get function
    lua_call(L, 0, 1)? // call it
    if lua_isnil(L, -1) {
        size^ = 0
        return .Ok("") // Upstream: NULL
    }
    else if lua_isstring(L, -1) == 0 {
        luaL_error(L, "reader function must return a string")?
    }
    return .Ok(lua_tolstring(L, -1, size)? or_else "")
}

/**
 * load(chunk [, chunkname [, mode [, env]]]): the chunk (a string, or a function giving its pieces) as a function,
 * as load_aux gives it. A string's chunk name is the string itself by default, a function's "=(load)".
 *
 * @return 1 or 2 results. Raises argument errors, or what the reader function raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_load :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    status : i32 = 0
    l : usize = 0
    s := lua_tolstring(L, 1, &l)?
    mode := getMode(L, 3)?
    env : i32 = if !lua_isnone(L, 4) { 4 } else { 0 } // 'env' index or 0 if no 'env'
    if s is_some {
        // loading a string?
        chunkname := luaL_optstring(L, 2, s)? or_else ""
        status = luaL_loadbufferx(L, s or_else "", l, chunkname, mode)?
    }
    else {
        /*
         * loading from a reader function
         * Upstream: firstcall is a local; it's on the heap since lua_load's data is #escaping
         */
        firstcall := luaM_new(L, i32)? // userdata for generic_reader
        defer luaM_free(L, firstcall)
        firstcall^ = 1
        chunkname := luaL_optstring(L, 2, "=(load)")? or_else ""
        luaL_checktype(L, 1, LUA_TFUNCTION)?
        status = lua_load(L, generic_reader, firstcall, chunkname, mode)?
    }
    return load_aux(L, status, env)
}

/* }====================================================== */

/** dofile's continuation, and its end: every result of the chunk, all that's above the file name at 1. */
// Upstream: a lua_KFunction; its type is that function type's
dofilecont :: fn(L : ptr[mut lua_State], d1 : i32, d2 : lua_KContext) -> Result[i32, Thrown] {
    return .Ok(lua_gettop(L) - 1)
}

/**
 * dofile([filename]): runs the file's chunk (standard input with no name) unprotected.
 *
 * @return The chunk's results. Raises the load's error message, or what the chunk raises; may yield.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_dofile :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    fname := luaL_optstring(L, 1, null)?
    lua_settop(L, 1)?
    if luaL_loadfilex(L, fname, "bt")? != LUA_OK {
        return lua_error(L)
    }
    lua_callk(L, 0, LUA_MULTRET, 0, dofilecont)?
    return dofilecont(L, 0, 0)
}

/**
 * assert(v [, message, ...]): all its arguments when v is true; else raises message ("assertion failed!" by default)
 * as error does, at level 1.
 *
 * @return Every argument. Raises "value expected" with no argument, or the message.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_assert :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_toboolean(L, 1) != 0 {
        // condition is true?
        return .Ok(lua_gettop(L)) // return all arguments
    }
    else {
        // error
        luaL_checkany(L, 1)? // there must be a condition
        lua_remove(L, 1)? // remove it
        lua_pushliteral(L, "assertion failed!")? // default message
        lua_settop(L, 1)? // leave only message (default if no other one)
        return luaB_error(L) // call 'error'
    }
}

/**
 * select(n, ...): the arguments after the n'th (counting from the end for a negative n), or their count for "#" (any
 * string starting with '#').
 *
 * @return The arguments, or 1. Raises an argument error for a non-integer n, or "index out of range" when n is 0 or
 *     a negative n reaches past the first.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_select :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L)
    if lua_type(L, 1) == LUA_TSTRING && b_at(lua_tostring(L, 1)? or_else "", 0) == '#' {
        lua_pushinteger(L, cast[lua_Integer](n - 1))
        return .Ok(1)
    }
    else {
        i := luaL_checkinteger(L, 1)?
        if i < 0 {
            i = cast[lua_Integer](n) + i
        }
        else if i > cast[lua_Integer](n) {
            i = cast[lua_Integer](n)
        }
        luaL_argcheck(L, 1 <= i, 1, "index out of range")?
        return .Ok(n - cast[i32](i))
    }
}

/*
 ** Continuation function for 'pcall' and 'xpcall'. Both functions
 ** already pushed a 'true' before doing the call, so in case of success
 ** 'finishpcall' only has to return everything in the stack minus
 ** 'extra' values (where 'extra' is exactly the number of items to be
 ** ignored).
 */

/**
 * pcall's and xpcall's end, and their continuation: false and the error object when status is an error; else every
 * value on the stack but the extra ones below the 'true' already pushed.
 *
 * @return The number of results.
 */
// Upstream: a lua_KFunction; its type is that function type's
finishpcall :: fn(L : ptr[mut lua_State], status : i32, extra : lua_KContext) -> Result[i32, Thrown] {
    if status != LUA_OK && status != LUA_YIELD {
        // error?
        lua_pushboolean(L, 0) // first result (false)
        lua_pushvalue(L, -2) // error message
        return .Ok(2) // return false, msg
    }
    else {
        return .Ok(lua_gettop(L) - cast[i32](extra)) // return all results
    }
}

/**
 * pcall(f, ...): calls f with the arguments in protected mode.
 *
 * @return true and f's results, or false and the error object. Raises "value expected" with no argument; a yield
 *     inside f passes through.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_pcall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    lua_pushboolean(L, 1) // first result if no errors
    lua_insert(L, 1) // put it in place
    status := lua_pcallk(L, lua_gettop(L) - 2, LUA_MULTRET, 0, 0, finishpcall)?
    return finishpcall(L, status, 0)
}

/*
 ** Do a protected call with error handling. After 'lua_rotate', the
 ** stack will have <f, err, true, f, [args...]>; so, the function passes
 ** 2 to 'finishpcall' to skip the 2 first values when returning results.
 */

/**
 * xpcall(f, msgh, ...): calls f with the arguments in protected mode, msgh handling an error.
 *
 * @return true and f's results, or false and msgh's result. Raises an argument error for a msgh that isn't a
 *     function; a yield inside f passes through.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_xpcall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L)
    luaL_checktype(L, 2, LUA_TFUNCTION)? // check error function
    lua_pushboolean(L, 1) // first result
    lua_pushvalue(L, 1) // function
    lua_rotate(L, 3, 2) // move them below function's arguments
    status := lua_pcallk(L, n - 2, LUA_MULTRET, 2, 2, finishpcall)?
    return finishpcall(L, status, 2)
}

/**
 * tostring(v): v as luaL_tolstring converts it (__tostring, __name, or the default form).
 *
 * @return 1 result. Raises "value expected" with no argument, or what __tostring raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaB_tostring :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    luaL_tolstring(L, 1, null)?
    return .Ok(1)
}

/** The base library's functions, then placeholders for _G and _VERSION, which luaopen_base sets. */
base_funcs :: luaL_Reg.[
    .{name = "assert", func = luaB_assert},
    .{name = "collectgarbage", func = luaB_collectgarbage},
    .{name = "dofile", func = luaB_dofile},
    .{name = "error", func = luaB_error},
    .{name = "getmetatable", func = luaB_getmetatable},
    .{name = "ipairs", func = luaB_ipairs},
    .{name = "loadfile", func = luaB_loadfile},
    .{name = "load", func = luaB_load},
    .{name = "next", func = luaB_next},
    .{name = "pairs", func = luaB_pairs},
    .{name = "pcall", func = luaB_pcall},
    .{name = "print", func = luaB_print},
    .{name = "warn", func = luaB_warn},
    .{name = "rawequal", func = luaB_rawequal},
    .{name = "rawlen", func = luaB_rawlen},
    .{name = "rawget", func = luaB_rawget},
    .{name = "rawset", func = luaB_rawset},
    .{name = "select", func = luaB_select},
    .{name = "setmetatable", func = luaB_setmetatable},
    .{name = "tonumber", func = luaB_tonumber},
    .{name = "tostring", func = luaB_tostring},
    .{name = "type", func = luaB_type},
    .{name = "xpcall", func = luaB_xpcall},
    // placeholders
    .{name = LUA_GNAME, func = null},
    .{name = "_VERSION", func = null}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/**
 * Opens the base library into the global table: base_funcs, _G (the table itself) and _VERSION.
 *
 * @return 1 result, the global table. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_base :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    // open lib into global table
    lua_pushglobaltable(L)
    luaL_setfuncs(L, base_funcs, 0)?
    // set global _G
    lua_pushvalue(L, -1)
    lua_setfield(L, -2, LUA_GNAME)?
    // set global _VERSION
    lua_pushliteral(L, LUA_VERSION)?
    lua_setfield(L, -2, "_VERSION")?
    return .Ok(1)
}
