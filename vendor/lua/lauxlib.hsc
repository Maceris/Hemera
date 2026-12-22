package lua

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * lauxlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Auxiliary functions for building Lua libraries
 *
 * The file loaders read no files here: the package reaches none, so luaL_loadfilex only reports that it can't open
 * one, and vendor:lua/os_lib has the real one (README, Layout).
 */

/*
 ** This file uses only the official API of Lua.
 ** Any function declared here could be written as an application function.
 */

/** Whether all of lauxlib.c is ported. */
LAUXLIB_PORTED :: true

/**
 * A library function for luaL_setfuncs: its name in the table, and the function. A null func is a placeholder, set
 * to false (as upstream's NULL). A list of them is a view, ended by its count rather than upstream's {NULL, NULL}.
 */
luaL_Reg :: struct {
    name : string,
    func : lua_CFunction?,
}

/** The init space of a luaL_Buffer; upstream's other members are there to align it. */
luaL_Buffer_init :: struct #union {
    u : f64,
    s : rawptr,
    l : i64,
    b : u8[LUAL_BUFFERSIZE],
}

/**
 * A string being built (README, Buffers). Upstream's b points at init.b until the buffer grows into a box; Hemera
 * won't let a struct point into itself on the stack, so here b is the box's bytes (count == size) once there's a
 * box, and empty while init is used. Read the current bytes with luaL_buffaddr, never b.
 *
 * A local one is declared uninitialized (`= ---`), as C's is: luaL_buffinit sets every field before it's used, and only
 * init's first n bytes are ever read, so zeroing init's LUAL_BUFFERSIZE bytes on each use (about 200 instructions, a
 * tenth of a string-heavy loop's time) buys nothing. Hemera: the compiler zeroes a `---` local all the same for now
 * (a compiler issue, reported in L7), so the saving comes with its fix.
 */
luaL_Buffer :: struct {
    b    : mut u8[], // the box's bytes; empty while init's are used
    size : usize, // buffer size
    n    : usize, // number of characters in buffer
    L    : ptr[mut lua_State]?, // the thread, as a handle (onheap)
    init : luaL_Buffer_init,
}

/**
 * A file handle's userdata (os_lib's io library): f the file, closef what closes it, null once it's closed. FILE is
 * a placeholder (README, Porting).
 */
luaL_Stream :: struct {
    f : ptr[mut u8]?, // stream (NULL for incompletely created streams)
    closef : lua_CFunction?, // to close stream (NULL for closed streams)
}

/* userdata to box arbitrary data */
/** A buffer box's userdata: its block, from the state's lua_Alloc, and the block's size in bytes. */
UBox :: struct {
    box : rawptr,
    bsize : usize,
}

/** luaL_loadbufferx's reader state: the chunk, given whole in one block, and its size, 0 once read. */
LoadS :: struct {
    s : string,
    size : usize,
}

// lauxlib.h's constants

/** global table */
LUA_GNAME :: "_G"

/** extra error code for 'luaL_loadfilex' */
LUA_ERRFILE :: LUA_ERRERR + 1

/** key, in the registry, for table of loaded modules */
LUA_LOADED_TABLE :: "_LOADED"

/** key, in the registry, for table of preloaded loaders */
LUA_PRELOAD_TABLE :: "_PRELOAD"

/** The sizes luaL_checkversion_ checks the core's numbers against: size_of(lua_Integer) * 16 + size_of(lua_Number). */
LUAL_NUMSIZES :: size_of(lua_Integer) * 16 + size_of(lua_Number)

/* predefined references */
LUA_NOREF :: -2
LUA_REFNIL :: -1

/** The metatable name of the io library's file handles. */
LUA_FILEHANDLE :: "FILE*"

/*
 * lauxlib.h's macros not ported as functions: luaL_opt is written out where it's used, and luaL_intop(op, v1, v2),
 * cast[lua_Integer](cast[lua_Unsigned](v1) op cast[lua_Unsigned](v2)), too. LUA_COMPAT_APIINTCASTS is
 * off (README, luaconf.h), so luaL_checkunsigned and its kin aren't here.
 */

/** Checks the core's version and number sizes against the library's (luaL_checkversion); raises on a mismatch. */
luaL_checkversion :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    return luaL_checkversion_(L, cast[lua_Number](LUA_VERSION_NUM), LUAL_NUMSIZES)
}

/** Pushes a new table sized for l's functions (luaL_newlibtable): no array part, a field for each entry. */
luaL_newlibtable :: fn(L : ptr[mut lua_State], l : luaL_Reg[]) -> Result[void, Thrown] {
    // Upstream: sizeof(l)/sizeof((l)[0]) - 1, the entries before the sentinel; a view's count here
    return lua_createtable(L, 0, cast[i32](l.count))
}

/** Pushes a new table holding l's functions (luaL_newlib), after checking the version. */
luaL_newlib :: fn(L : ptr[mut lua_State], l : luaL_Reg[]) -> Result[void, Thrown] {
    luaL_checkversion(L)?
    luaL_newlibtable(L, l)?
    return luaL_setfuncs(L, l, 0)
}

/** Raises luaL_argerror(L, arg, extramsg) when cond is false (luaL_argcheck); nothing otherwise. */
luaL_argcheck :: fn(L : ptr[mut lua_State], cond : bool, arg : i32, extramsg : string) -> Result[void, Thrown] {
    if !cond {
        luaL_argerror(L, arg, extramsg)?
    }
    return .Ok
}

/** Raises luaL_typeerror(L, arg, tname) when cond is false (luaL_argexpected); nothing otherwise. */
luaL_argexpected :: fn(L : ptr[mut lua_State], cond : bool, arg : i32, tname : string) -> Result[void, Thrown] {
    if !cond {
        luaL_typeerror(L, arg, tname)?
    }
    return .Ok
}

/** Argument arg as a string (luaL_checkstring), converting a number in place; raises if it's neither. */
luaL_checkstring :: fn(L : ptr[mut lua_State], n : i32) -> Result[string, Thrown] {
    return luaL_checklstring(L, n, null)
}

/** Argument arg as a string, or d when it's none or nil (luaL_optstring); raises if it's another type. */
luaL_optstring :: fn(L : ptr[mut lua_State], n : i32, d : string?) -> Result[string?, Thrown] {
    return luaL_optlstring(L, n, d, null)
}

/** The name of the type of the value at index i (luaL_typename), "no value" for an index past the top. */
luaL_typename :: fn(L : ptr[mut lua_State], i : i32) -> string {
    return lua_typename(L, lua_type(L, i))
}

/**
 * Loads and runs string s (luaL_dostring).
 *
 * @return 0 when it loaded and ran; 1 when either failed, the error object pushed (upstream's ||).
 */
luaL_dostring :: fn(L : ptr[mut lua_State], s #escaping : string) -> Result[i32, Thrown] {
    if luaL_loadstring(L, s)? != LUA_OK || lua_pcall(L, 0, LUA_MULTRET, 0)? != LUA_OK {
        return .Ok(1)
    }
    return .Ok(0)
}

/** Pushes registry[n], the metatable luaL_newmetatable made under n (luaL_getmetatable); gives its type. */
luaL_getmetatable :: fn(L : ptr[mut lua_State], n : string) -> Result[i32, Thrown] {
    return lua_getfield(L, LUA_REGISTRYINDEX, n)
}

/**
 * Loads buffer s's sz bytes as chunk n, text or binary (luaL_loadbuffer): luaL_loadbufferx with mode null, so a binary
 * chunk is copied ("b", never the fixed "B") and s need only last for the call.
 */
luaL_loadbuffer :: fn(
    L : ptr[mut lua_State],
    s #escaping : string,
    sz : usize,
    n #escaping : string?
) -> Result[i32, Thrown] {
    return luaL_loadbufferx(L, s, sz, n, null)
}

/* push the value used to represent failure/error */
/**
 * Pushes the value library functions give for a failure (luaL_pushfail): nil, as upstream without LUA_FAILISFALSE
 * (luaconf.h leaves it undefined).
 */
luaL_pushfail :: fn(L : ptr[mut lua_State]) {
    lua_pushnil(L)
}

/*
 ** {======================================================
 ** Generic Buffer manipulation
 ** =======================================================
 */

/** How many bytes B holds (luaL_bufflen). */
luaL_bufflen :: fn(bf : ptr[luaL_Buffer]) -> usize {
    return bf.n
}

/**
 * B's current bytes (luaL_buffaddr): the box's once it has one, init's before; count B.size, the contents its first
 * B.n. Upstream keeps them in B->b; worked out here, never stored, since B can't point into itself (README, Buffers).
 * Valid until the next call that may grow B.
 */
luaL_buffaddr :: fn(bf : ptr[mut luaL_Buffer]) -> mut u8[] {
    if buffonstack(bf) {
        return bf.b
    }
    return bf.init.b[..]
}

/** The port's own: B's contents, its first B.n bytes (luaL_buffaddr's, up to luaL_bufflen's). */
buffcontents :: fn(bf : ptr[mut luaL_Buffer]) -> mut u8[] {
    buff := luaL_buffaddr(bf)
    // Bounds: B.n is at most B.size, buff's count
    if bf.n > buff.count {
        abort_state("a buffer's length past its size")
    }
    return buff[..<bf.n]
}

/** The port's own: buff from index n on, the free area of a buffer holding n bytes (upstream's B->b + B->n). */
freearea :: fn(buff : mut u8[], n : usize) -> mut u8[] {
    // Bounds: B.n is at most B.size, buff's count
    if n > buff.count {
        abort_state("a buffer's length past its size")
    }
    return buff[n..]
}

/** Adds byte c to B (luaL_addchar), growing it if it's full; raises a memory error, or if B would be too large. */
luaL_addchar :: fn(B : ptr[mut luaL_Buffer], c : u8) -> Result[void, Thrown] {
    if !(B.n < B.size) {
        luaL_prepbuffsize(B, 1)?
    }
    buff := luaL_buffaddr(B)
    // Bounds: B.n < B.size, buff's count, as luaL_prepbuffsize made it
    if B.n >= buff.count {
        abort_state("luaL_addchar: a buffer past its size")
    }
    buff[B.n] = c
    B.n += 1
    return .Ok
}

/** Counts s more bytes as B's (luaL_addsize), ones written into what luaL_prepbuffsize gave; at most that many. */
luaL_addsize :: fn(B : ptr[mut luaL_Buffer], s : usize) {
    B.n += s
}

/** Removes B's last s bytes (luaL_buffsub); s at most luaL_bufflen(B). */
luaL_buffsub :: fn(B : ptr[mut luaL_Buffer], s : usize) {
    B.n -= s
}

/** The free area of at least LUAL_BUFFERSIZE bytes in B (luaL_prepbuffer); see luaL_prepbuffsize. */
luaL_prepbuffer :: fn(B : ptr[mut luaL_Buffer]) -> Result[(mut u8[]), Thrown] {
    return luaL_prepbuffsize(B, LUAL_BUFFERSIZE)
}

/* }====================================================== */

/*
 * The port's C-string helpers for lauxlib, beside port.hsc's: upstream's strings here are C strings, which end at
 * their first '\0'.
 */

/** Whether a and b are equal up to their first '\0's (C's strcmp(a, b) == 0). */
cstr_eq :: fn(a : string, b : string) -> bool {
    la := cstr_len(a)
    if la != cstr_len(b) {
        return false
    }
    for i in 0..<la {
        if cstr_at(a, cast[int](i)) != cstr_at(b, cast[int](i)) {
            return false
        }
    }
    return true
}

/**
 * The index of p's first occurrence in s, both ending at their first '\0' (C's strstr), or -1 for none; 0 for an
 * empty p.
 */
cstr_str :: fn(s : string, p : string) -> int {
    ls := cstr_len(s)
    lp := cstr_len(p)
    if lp > ls {
        return -1
    }
    for i in 0..<ls - lp + 1 {
        found := true
        for j in 0..<lp {
            if cstr_at(s, cast[int](i + j)) != cstr_at(p, cast[int](j)) {
                found = false
                break
            }
        }
        if found {
            return cast[int](i)
        }
    }
    return -1
}

/*
 ** {======================================================
 ** Traceback
 ** =======================================================
 */

LEVELS1 :: 10 // size of the first part of the stack
LEVELS2 :: 11 // size of the second part of the stack

/*
 ** Search for 'objidx' in table at index -1. ('objidx' must be an
 ** absolute index.) Return 1 + string at top if it found a good name.
 */
/**
 * Searches the table at L's top, and its tables down to level deep, for a string key whose value is objidx's.
 *
 * @param objidx An absolute index.
 * @return 1, the name pushed ("a.b" for one found inside a table); 0, the stack as it was, for none or level 0.
 */
findfield :: fn(L : ptr[mut lua_State], objidx : i32, level : i32) -> Result[i32, Thrown] {
    if level == 0 || !lua_istable(L, -1) {
        return .Ok(0) // not found
    }
    lua_pushnil(L) // start 'next' loop
    loop {
        if lua_next(L, -2)? == 0 {
            break
        }
        // for each pair in table
        if lua_type(L, -2) == LUA_TSTRING {
            // ignore non-string keys
            if lua_rawequal(L, objidx, -1) != 0 {
                // found object?
                lua_pop(L, 1)? // remove value (but keep name)
                return .Ok(1)
            }
            else if findfield(L, objidx, level - 1)? != 0 {
                /*
                 * try recursively
                 * stack: lib_name, lib_table, field_name (top)
                 */
                lua_pushliteral(L, ".")? // place '.' between the two names
                lua_replace(L, -3)? // (in the slot occupied by table)
                lua_concat(L, 3)? // lib_name.field_name
                return .Ok(1)
            }
        }
        lua_pop(L, 1)? // remove value
    }
    return .Ok(0) // not found
}

/*
 ** Search for a name for a function in all loaded modules
 */
/**
 * Pushes a name for ar's function from the loaded modules, the registry's _LOADED table (package.loaded): "mod.f",
 * or "f" for one of _G's (its "_G." cut).
 *
 * @param ar A function's activation record, from lua_getstack.
 * @return 1, the name pushed; 0, the stack as it was, for none.
 */
pushglobalfuncname :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[i32, Thrown] {
    top := lua_gettop(L)
    lua_getinfo(L, "f", ar)? // push function
    lua_getfield(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE)?
    luaL_checkstack(L, 6, "not enough stack")? // slots for 'findfield'
    if findfield(L, top + 1, 2)? != 0 {
        name := lua_tostring(L, -1)? or_else ""
        if cstr_at(name, 0) == cast[i32]('_')
            && cstr_at(name, 1) == cast[i32]('G')
            && cstr_at(name, 2) == cast[i32]('.') {
            // name start with '_G.'?
            lua_pushstring(L, cstr_string(bytes_from(string_bytes(name), 3)))? // push name without prefix
            lua_remove(L, -2)? // remove original name
        }
        lua_copy(L, -1, top + 1) // copy name to proper place
        lua_settop(L, top + 1)? // remove table "loaded" and name copy
        return .Ok(1)
    }
    else {
        lua_settop(L, top)? // remove function and global table
        return .Ok(0)
    }
}

/**
 * Pushes how a traceback names ar's function: "global 'f'" from the calling code, "main chunk", "function 'mod.f'"
 * from the loaded modules, "function <src:line>" for a Lua function, or "?".
 */
pushfuncname :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    if cstr_at(ar.namewhat, 0) != 0 {
        // is there a name from code?
        lua_pushfstring(L, "%s '%s'", ar.namewhat, ar.name)? // use it
    }
    else if cstr_at(ar.what, 0) == cast[i32]('m') {
        // main?
        lua_pushliteral(L, "main chunk")?
    }
    else if pushglobalfuncname(L, ar)? != 0 {
        // try a global name
        lua_pushfstring(L, "function '%s'", lua_tostring(L, -1)?)?
        lua_remove(L, -2)? // remove name
    }
    else if cstr_at(ar.what, 0) != cast[i32]('C') {
        // for Lua functions, use <file:line>
        lua_pushfstring(L, "function <%s:%d>", cstr_string(ar.short_src[..]), ar.linedefined)?
    }
    else {
        // nothing left...
        lua_pushliteral(L, "?")?
    }
    return .Ok
}

/** The level of L's outermost function: one less than the first level lua_getstack doesn't find, by binary search. */
lastlevel :: fn(L : ptr[mut lua_State]) -> i32 {
    ar : lua_Debug
    li : i32 = 1
    le : i32 = 1
    // find an upper bound
    loop {
        if lua_getstack(L, le, &ar) == 0 {
            break
        }
        li = le
        le *= 2
    }
    // do a binary search
    loop {
        if !(li < le) {
            break
        }
        m := (li + le) / 2
        if lua_getstack(L, m, &ar) != 0 {
            li = m + 1
        }
        else {
            le = m
        }
    }
    return le - 1
}

/**
 * Pushes onto L a traceback of L1's stack (luaL_traceback): msg and a newline if given, "stack traceback:", then a
 * line for each level from level on; with more than LEVELS1 + LEVELS2 levels, the first LEVELS1, a line saying how
 * many are skipped, and the last LEVELS2.
 *
 * @param msg The message to start with; null for none.
 * @param level The first level shown: 0 the running function, 1 the one that called it.
 */
luaL_traceback :: fn(
    L : ptr[mut lua_State],
    L1 : ptr[mut lua_State],
    msg : string?,
    level : i32
) -> Result[void, Thrown] {
    b : luaL_Buffer = ---
    ar : lua_Debug
    lv := level
    last := lastlevel(L1)
    limit2show := if last - lv > LEVELS1 + LEVELS2 { LEVELS1 } else { -1 }
    luaL_buffinit(L, &b)
    if msg is_some {
        luaL_addstring(&b, msg or_else "")?
        luaL_addchar(&b, cast[u8]('\n'))?
    }
    luaL_addstring(&b, "stack traceback:")?
    loop {
        found := lua_getstack(L1, lv, &ar)
        lv += 1
        if found == 0 {
            break
        }
        shown := limit2show
        limit2show -= 1
        if shown == 0 {
            // too many levels?
            n := last - lv - LEVELS2 + 1 // number of levels to skip
            lua_pushfstring(L, "\n\t...\t(skipping %d levels)", n)?
            luaL_addvalue(&b)? // add warning about skip
            lv += n // and skip to last levels
        }
        else {
            lua_getinfo(L1, "Slnt", &ar)?
            if ar.currentline <= 0 {
                lua_pushfstring(L, "\n\t%s: in ", cstr_string(ar.short_src[..]))?
            }
            else {
                lua_pushfstring(L, "\n\t%s:%d: in ", cstr_string(ar.short_src[..]), ar.currentline)?
            }
            luaL_addvalue(&b)?
            pushfuncname(L, &ar)?
            luaL_addvalue(&b)?
            if ar.istailcall != 0 {
                luaL_addstring(&b, "\n\t(...tail calls...)")?
            }
        }
    }
    return luaL_pushresult(&b)
}

/* }====================================================== */

/*
 ** {======================================================
 ** Error-report functions
 ** =======================================================
 */

/**
 * Raises "bad argument #arg to 'f' (extramsg)" for the running function's argument arg (luaL_argerror): an
 * "extra argument" for one of a call's extra ones, "calling 'f' on bad self" for a method's self, and argument
 * numbers counting from after self. Never returns Ok.
 */
luaL_argerror :: fn(L : ptr[mut lua_State], arg : i32, extramsg : string) -> Result[i32, Thrown] {
    ar : lua_Debug
    argword : string
    a := arg
    if lua_getstack(L, 0, &ar) == 0 {
        // no stack frame?
        return luaL_error(L, "bad argument #%d (%s)", a, extramsg)
    }
    lua_getinfo(L, "nt", &ar)?
    if a <= cast[i32](ar.extraargs) {
        // error in an extra argument?
        argword = "extra argument"
    }
    else {
        a -= cast[i32](ar.extraargs) // do not count extra arguments
        if cstr_eq(ar.namewhat, "method") {
            // colon syntax?
            a -= 1 // do not count (extra) self argument
            if a == 0 {
                // error in self argument?
                return luaL_error(L, "calling '%s' on bad self (%s)", ar.name, extramsg)
            }
            // else go through; error in a regular argument
        }
        argword = "argument"
    }
    if ar.name is_none {
        if pushglobalfuncname(L, &ar)? != 0 {
            ar.name = lua_tostring(L, -1)?
        }
        else {
            ar.name = "?"
        }
    }
    return luaL_error(L, "bad %s #%d to '%s' (%s)", argword, a, ar.name, extramsg)
}

/**
 * Raises "tname expected, got T" for argument arg (luaL_typeerror), T its metatable's __name if a string, "light
 * userdata", or its type's name. Never returns Ok.
 */
luaL_typeerror :: fn(L : ptr[mut lua_State], arg : i32, tname : string) -> Result[i32, Thrown] {
    typearg : string // name for the type of the actual argument
    if luaL_getmetafield(L, arg, "__name")? == LUA_TSTRING {
        typearg = lua_tostring(L, -1)? or_else "" // use the given type name
    }
    else if lua_type(L, arg) == LUA_TLIGHTUSERDATA {
        typearg = "light userdata" // special name for messages
    }
    else {
        typearg = luaL_typename(L, arg) // standard name
    }
    msg := lua_pushfstring(L, "%s expected, got %s", tname, typearg)?
    return luaL_argerror(L, arg, msg)
}

/** Raises luaL_typeerror for argument arg, expecting type tag's name. Never returns Ok. */
tag_error :: fn(L : ptr[mut lua_State], arg : i32, tag : i32) -> Result[void, Thrown] {
    luaL_typeerror(L, arg, lua_typename(L, tag))?
    return .Ok
}

/*
 ** The use of 'lua_pushfstring' ensures this function does not
 ** need reserved stack space when called.
 */
/**
 * Pushes where the function at level is (luaL_where): "src:line: ", or "" when there's no such level or no line
 * (a C function). Level 0 is the running function, 1 its caller.
 */
luaL_where :: fn(L : ptr[mut lua_State], level : i32) -> Result[void, Thrown] {
    ar : lua_Debug
    if lua_getstack(L, level, &ar) != 0 {
        // check function at level
        lua_getinfo(L, "Sl", &ar)? // get info about it
        if ar.currentline > 0 {
            // is there info?
            lua_pushfstring(L, "%s:%d: ", cstr_string(ar.short_src[..]), ar.currentline)?
            return .Ok
        }
    }
    lua_pushfstring(L, "")? // else, no information available...
    return .Ok
}

/*
 ** Again, the use of 'lua_pushvfstring' ensures this function does
 ** not need reserved stack space when called. (At worst, it generates
 ** a memory error instead of the given message.)
 */
/**
 * Raises an error whose message is luaL_where(L, 1) followed by fmt formatted as lua_pushfstring does with args
 * (luaL_error). Never returns Ok: `return luaL_error(L, ...)`, as upstream writes it.
 */
luaL_error :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Result[i32, Thrown] {
    luaL_where(L, 1)?
    lua_pushvfstring(L, fmt, args)?
    lua_concat(L, 2)?
    return lua_error(L)
}

/**
 * Pushes a file operation's results (luaL_fileresult): true when stat isn't 0; otherwise fail, "fname: message" (or
 * the message alone without fname), and the error number.
 *
 * @param en The error number of the failed operation, 0 for none (Upstream: read from errno; the package has no
 *     operating system, so the caller, os_lib, passes it).
 * @param enmsg What strerror(en) says, used when en isn't 0.
 * @return The number of results pushed, 1 or 3.
 */
luaL_fileresult :: fn(
    L : ptr[mut lua_State],
    stat : i32,
    fname : string?,
    en : i32,
    enmsg : string
) -> Result[i32, Thrown] {
    if stat != 0 {
        lua_pushboolean(L, 1)
        return .Ok(1)
    }
    else {
        luaL_pushfail(L)
        msg := if en != 0 { enmsg } else { "(no extra info)" }
        if fname is_some {
            lua_pushfstring(L, "%s: %s", fname, msg)?
        }
        else {
            lua_pushstring(L, msg)?
        }
        lua_pushinteger(L, cast[lua_Integer](en))
        return .Ok(3)
    }
}

/**
 * Pushes a command's results (luaL_execresult): true or fail, what, and stat; luaL_fileresult's for a failure with
 * an error number.
 *
 * @param stat The command's status, already decoded (Upstream: l_inspectstat decodes it on POSIX; the caller, os_lib,
 *     does here): the exit code, or the signal's number.
 * @param what "exit", or "signal" when a signal ended it.
 * @param en The error number, 0 for none (Upstream: errno), and enmsg strerror's message for it.
 */
luaL_execresult :: fn(
    L : ptr[mut lua_State],
    stat : i32,
    what : string,
    en : i32,
    enmsg : string
) -> Result[i32, Thrown] {
    if stat != 0 && en != 0 {
        // error with an 'errno'?
        return luaL_fileresult(L, 0, null, en, enmsg)
    }
    else {
        // type of termination: 'what', l_inspectstat's
        if cstr_at(what, 0) == cast[i32]('e') && stat == 0 {
            // successful termination?
            lua_pushboolean(L, 1)
        }
        else {
            luaL_pushfail(L)
        }
        lua_pushstring(L, what)?
        lua_pushinteger(L, cast[lua_Integer](stat))
        return .Ok(3) // return true/fail,what,code
    }
}

/* }====================================================== */

/*
 ** {======================================================
 ** Userdata's metatable manipulation
 ** =======================================================
 */

/**
 * Pushes registry[tname], making it a new table with __name = tname if it isn't set (luaL_newmetatable).
 *
 * @return 1 when it made the table; 0 when tname was in use, its value pushed.
 */
luaL_newmetatable :: fn(L : ptr[mut lua_State], tname : string) -> Result[i32, Thrown] {
    if luaL_getmetatable(L, tname)? != LUA_TNIL {
        // name already in use?
        return .Ok(0) // leave previous value on top, but return 0
    }
    lua_pop(L, 1)?
    lua_createtable(L, 0, 2)? // create metatable
    lua_pushstring(L, tname)?
    lua_setfield(L, -2, "__name")? // metatable.__name = tname
    lua_pushvalue(L, -1)
    lua_setfield(L, LUA_REGISTRYINDEX, tname)? // registry.name = metatable
    return .Ok(1)
}

/** Sets the metatable of the value at L's top to registry[tname] (luaL_setmetatable). */
luaL_setmetatable :: fn(L : ptr[mut lua_State], tname : string) -> Result[void, Thrown] {
    luaL_getmetatable(L, tname)?
    lua_setmetatable(L, -2)?
    return .Ok
}

/** The block of the userdata at ud if its metatable is registry[tname] (luaL_testudata); null otherwise. */
luaL_testudata :: fn(L : ptr[mut lua_State], ud : i32, tname : string) -> Result[rawptr, Thrown] {
    p := lua_touserdata(L, ud)
    if p != null {
        // value is a userdata?
        if lua_getmetatable(L, ud) != 0 {
            // does it have a metatable?
            luaL_getmetatable(L, tname)? // get correct metatable
            if lua_rawequal(L, -1, -2) == 0 {
                // not the same?
                p = null // value is a userdata with wrong metatable
            }
            lua_pop(L, 2)? // remove both metatables
            return .Ok(p)
        }
    }
    return .Ok(null) // value is not a userdata with a metatable
}

/** The block of the userdata at ud, whose metatable must be registry[tname] (luaL_checkudata); raises otherwise. */
luaL_checkudata :: fn(L : ptr[mut lua_State], ud : i32, tname : string) -> Result[rawptr, Thrown] {
    p := luaL_testudata(L, ud, tname)?
    luaL_argexpected(L, p != null, ud, tname)?
    return .Ok(p)
}

/* }====================================================== */

/*
 ** {======================================================
 ** Argument check functions
 ** =======================================================
 */

/**
 * The index in lst of argument arg's string, or of def when arg is none or nil (luaL_checkoption); raises "invalid
 * option" for a string not in lst. Strings compare up to their first '\0', as upstream's strcmp.
 *
 * @param def The default; null makes the argument required.
 * @param lst The options (Upstream: ended by NULL; a view's count here).
 */
luaL_checkoption :: fn(L : ptr[mut lua_State], arg : i32, def : string?, lst : string[]) -> Result[i32, Thrown] {
    name : string
    if def is_some {
        name = luaL_optstring(L, arg, def)? or_else ""
    }
    else {
        name = luaL_checkstring(L, arg)?
    }
    for i in 0..<lst.count {
        if cstr_eq(lst[i], name) {
            return .Ok(cast[i32](i))
        }
    }
    return luaL_argerror(L, arg, lua_pushfstring(L, "invalid option '%s'", name)?)
}

/*
 ** Ensures the stack has at least 'space' extra slots, raising an error
 ** if it cannot fulfill the request. (The error handling needs a few
 ** extra slots to format the error message. In case of an error without
 ** this extra space, Lua will generate the same 'stack overflow' error,
 ** but without 'msg'.)
 */
/** Grows the stack for space more slots (luaL_checkstack); raises "stack overflow (msg)" when it can't. */
luaL_checkstack :: fn(L : ptr[mut lua_State], space : i32, msg : string?) -> Result[void, Thrown] {
    if lua_checkstack(L, space)? == 0 {
        if msg is_some {
            luaL_error(L, "stack overflow (%s)", msg)?
        }
        else {
            luaL_error(L, "stack overflow")?
        }
    }
    return .Ok
}

/** Raises a type error unless argument arg is of type t (luaL_checktype). */
luaL_checktype :: fn(L : ptr[mut lua_State], arg : i32, t : i32) -> Result[void, Thrown] {
    if lua_type(L, arg) != t {
        tag_error(L, arg, t)?
    }
    return .Ok
}

/** Raises "value expected" unless there's an argument arg, nil included (luaL_checkany). */
luaL_checkany :: fn(L : ptr[mut lua_State], arg : i32) -> Result[void, Thrown] {
    if lua_type(L, arg) == LUA_TNONE {
        luaL_argerror(L, arg, "value expected")?
    }
    return .Ok
}

/**
 * Argument arg as a string (luaL_checklstring), a number converted in place; raises a type error otherwise.
 *
 * @param len Set to the string's length; null when not wanted.
 */
luaL_checklstring :: fn(L : ptr[mut lua_State], arg : i32, len : ptr[mut usize]?) -> Result[string, Thrown] {
    s := lua_tolstring(L, arg, len)?
    if s is_none {
        tag_error(L, arg, LUA_TSTRING)?
    }
    return .Ok(s or_else "")
}

/**
 * Argument arg as luaL_checklstring gives it, or def when arg is none or nil (luaL_optlstring).
 *
 * @param def The default, which may be null; *len is then its length up to its first '\0', 0 for null.
 * @param len Set to the string's length; null when not wanted.
 */
luaL_optlstring :: fn(
    L : ptr[mut lua_State],
    arg : i32,
    def : string?,
    len : ptr[mut usize]?
) -> Result[string?, Thrown] {
    if lua_isnoneornil(L, arg) {
        if len is_some {
            bit_cast[ptr[mut usize]](len)^ = if def is_some { cstr_len(def or_else "") } else { 0 }
        }
        return .Ok(def)
    }
    else {
        return .Ok(luaL_checklstring(L, arg, len)?)
    }
}

/**
 * Argument arg as a number, a string converted (luaL_checknumber); raises a type error otherwise, or for a string
 * "budget exceeded" before converting it (luai_strtoncharge).
 */
luaL_checknumber :: fn(L : ptr[mut lua_State], arg : i32) -> Result[lua_Number, Thrown] {
    luai_strtoncharge(L, arg)? // Upstream: plan 9.5, an addition
    isnum : i32 = 0
    d := lua_tonumberx(L, arg, &isnum)
    if isnum == 0 {
        tag_error(L, arg, LUA_TNUMBER)?
    }
    return .Ok(d)
}

/** Argument arg as luaL_checknumber gives it, or def when it's none or nil (luaL_optnumber). */
luaL_optnumber :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Number) -> Result[lua_Number, Thrown] {
    // Upstream: luaL_opt(L, luaL_checknumber, arg, def)
    if lua_isnoneornil(L, arg) {
        return .Ok(def)
    }
    return luaL_checknumber(L, arg)
}

/** Raises "number has no integer representation" for a number argument arg, a type error for another. */
interror :: fn(L : ptr[mut lua_State], arg : i32) -> Result[void, Thrown] {
    if lua_isnumber(L, arg) != 0 {
        luaL_argerror(L, arg, "number has no integer representation")?
    }
    else {
        tag_error(L, arg, LUA_TNUMBER)?
    }
    return .Ok
}

/**
 * Argument arg as an integer, a float or string converted exactly (luaL_checkinteger); raises otherwise, or for a
 * string "budget exceeded" before converting it (luai_strtoncharge).
 */
luaL_checkinteger :: fn(L : ptr[mut lua_State], arg : i32) -> Result[lua_Integer, Thrown] {
    luai_strtoncharge(L, arg)? // Upstream: plan 9.5, an addition
    isnum : i32 = 0
    d := lua_tointegerx(L, arg, &isnum)
    if isnum == 0 {
        interror(L, arg)?
    }
    return .Ok(d)
}

/** Argument arg as luaL_checkinteger gives it, or def when it's none or nil (luaL_optinteger). */
luaL_optinteger :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Integer) -> Result[lua_Integer, Thrown] {
    // Upstream: luaL_opt(L, luaL_checkinteger, arg, def)
    if lua_isnoneornil(L, arg) {
        return .Ok(def)
    }
    return luaL_checkinteger(L, arg)
}

/* }====================================================== */

/*
 ** {======================================================
 ** Generic Buffer manipulation
 ** =======================================================
 */

/*
 * Resize the buffer used by a box. Optimize for the common case of
 ** resizing to the old size. (For instance, __gc will resize the box
 ** to 0 even after it was closed. 'pushresult' may also resize it to a
 ** final size that is equal to the one set when the buffer was created.)
 */
/**
 * Resizes the block of the box at idx to newsize bytes through the state's lua_Alloc, keeping its contents up to the
 * smaller size; 0 frees it.
 *
 * @return The block, null for size 0; raises "not enough memory" (a run-time error, as upstream) when it can't.
 */
resizebox :: fn(L : ptr[mut lua_State], idx : i32, newsize : usize) -> Result[rawptr, Thrown] {
    box := cast[ptr[mut UBox]](lua_touserdata(L, idx))
    if box.bsize == newsize {
        // not changing size?
        return .Ok(box.box) // keep the buffer
    }
    else {
        ud : rawptr = null
        allocf := lua_getallocf(L, &ud)
        temp := allocf(ud, box.box, box.bsize, newsize)
        if temp == null && newsize > 0 && cantryagain(G(L)) {
            /*
             * Upstream: an addition. The cap (memlimit) counts the box, so a failure may be the cap's, with dead
             * buffer strings (external, which the collector's pacing doesn't count) holding it: an emergency
             * collection frees them, as lmem's tryagain does for the collector's own blocks.
             */
            luaC_fullgc(L, 1)?
            temp = allocf(ud, box.box, box.bsize, newsize)
        }
        if temp == null && newsize > 0 {
            // allocation error?
            lua_pushliteral(L, "not enough memory")?
            lua_error(L)? // raise a memory error
        }
        box.box = temp
        box.bsize = newsize
        return .Ok(temp)
    }
}

/**
 * A box's __gc and __close (boxgc): frees the block of the box at index 1. Raises a type error ("_UBOX*
 * expected") when index 1 isn't a box.
 */
// Upstream: a lua_CFunction; its type is that function type's
boxgc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    /*
     * Upstream: an addition, the check that index 1 is a box. Upstream reads any value there as one, trusting that
     * only the box's own metamethod calls reach it; a binary chunk can read a register a C function left (lverify's
     * header: what a register read before it's written holds isn't checked), a box's metatable among them, and call
     * its __gc with anything (the fuzzer's chunk read a nil's block, a fault).
     */
    luaL_checkudata(L, 1, "_UBOX*")?
    resizebox(L, 1, 0)?
    return .Ok(0)
}

/** box metamethods */
boxmt :: luaL_Reg.[luaL_Reg.{name = "__gc", func = boxgc}, luaL_Reg.{name = "__close", func = boxgc}]

/*
 ** Get/create metatable (MT) for boxes
 */
/** Pushes the boxes' metatable, registry["_UBOX*"], making it the first time. */
getBoxMT :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    BOXMT :: "_UBOX*" // key for the metatable
    if luaL_getmetatable(L, BOXMT)? == LUA_TNIL {
        // MT not created yet?
        luaL_newlibtable(L, boxmt)? // create it
        luaL_setfuncs(L, boxmt, 0)? // initialize it
        lua_copy(L, -1, -2) // change stack from nil,MT to MT,MT
        lua_setfield(L, LUA_REGISTRYINDEX, BOXMT)? // store MT in the registry
    }
    return .Ok
}

/** Pushes a new box with no block, its metatable the boxes'. */
newbox :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    box := cast[ptr[mut UBox]]((lua_newuserdatauv(L, size_of(UBox), 0)?).data)
    box.box = null
    box.bsize = 0
    getBoxMT(L)?
    lua_setmetatable(L, -2)?
    return .Ok
}

/*
 ** check whether buffer is using a userdata on the stack as a temporary
 ** buffer
 */
/** Whether B has grown into a box on the stack (buffonstack): its b is the box's bytes, empty before. */
buffonstack :: fn(B : ptr[luaL_Buffer]) -> bool {
    // Upstream: (B)->b != (B)->init.b
    return B.b.count > 0
}

/*
 ** Whenever buffer is accessed, slot 'idx' must either be a box (which
 ** cannot be NULL) or it is a placeholder for the buffer.
 */
/** Checks (under LUAI_ASSERT) that slot idx holds B's box, or its placeholder, a null light userdata, before it. */
checkbufferlevel :: fn(B : ptr[luaL_Buffer], idx : i32, location := #caller_location) {
    if LUAI_ASSERT {
        L := bit_cast[ptr[mut lua_State]](B.L)
        if buffonstack(B) {
            lua_assert(lua_touserdata(L, idx) != null, location)
        }
        else {
            // Upstream: lua_touserdata(B->L, idx) == (void*)B; the placeholder is a null light userdata here
            lua_assert(lua_type(L, idx) == LUA_TLIGHTUSERDATA && lua_touserdata(L, idx) == null, location)
        }
    }
}

/*
 ** Compute new size for buffer 'B', enough to accommodate extra 'sz'
 ** bytes plus one for a terminating zero.
 */
/**
 * B's size grown by half, or to B.n + sz + 1 if that's more; raises "resulting string too large" past MAX_SIZE.
 */
newbuffsize :: fn(B : ptr[mut luaL_Buffer], sz : usize) -> Result[usize, Thrown] {
    newsize := B.size
    if sz >= MAX_SIZE - B.n {
        luaL_error(bit_cast[ptr[mut lua_State]](B.L), "resulting string too large")?
    }
    // else  B->n + sz + 1 <= MAX_SIZE
    if newsize <= MAX_SIZE / 3 * 2 {
        // no overflow?
        newsize += newsize >> 1 // new size *= 1.5
    }
    if newsize < B.n + sz + 1 {
        // not big enough?
        newsize = B.n + sz + 1
    }
    return .Ok(newsize)
}

/*
 ** Returns a pointer to a free area with at least 'sz' bytes in buffer
 ** 'B'. 'boxidx' is the relative position in the stack where is the
 ** buffer's box or its placeholder.
 */
/**
 * B's free area, at least sz bytes (count B.size - B.n), growing B into a box at boxidx, or the box, when it's too
 * small. The view is valid until B next grows.
 *
 * @param boxidx Where B's box or placeholder is on the stack: -1, or -2 for luaL_addvalue.
 */
prepbuffsize :: fn(B : ptr[mut luaL_Buffer], sz : usize, boxidx : i32) -> Result[(mut u8[]), Thrown] {
    checkbufferlevel(B, boxidx)
    if B.size - B.n >= sz {
        // enough space?
        return .Ok(freearea(luaL_buffaddr(B), B.n))
    }
    else {
        L := bit_cast[ptr[mut lua_State]](B.L)
        newbuff : mut u8[]
        newsize := newbuffsize(B, sz)?
        // create larger buffer
        if buffonstack(B) {
            // buffer already has a box?
            newbuff = view_of(cast[ptr[mut u8]](resizebox(L, boxidx, newsize)?), newsize) // resize it
        }
        else {
            // no box yet
            lua_remove(L, boxidx)? // remove placeholder
            newbox(L)? // create a new box
            lua_insert(L, boxidx) // move box to its intended position
            lua_toclose(L, boxidx)?
            newbuff = view_of(cast[ptr[mut u8]](resizebox(L, boxidx, newsize)?), newsize)
            if B.n > 0 {
                // copy original content
                intrinsics.mem_copy_non_overlapping(
                    cast[mut rawptr](newbuff.data),
                    cast[rawptr](&B.init.b[0]),
                    B.n * size_of(u8)
                )
            }
        }
        B.b = newbuff
        B.size = newsize
        return .Ok(freearea(newbuff, B.n))
    }
}

/*
 ** returns a pointer to a free area with at least 'sz' bytes
 */
/**
 * B's free area, at least sz bytes, growing B when it's too small (luaL_prepbuffsize): write into it from index 0,
 * then luaL_addsize(B, the count written). Valid until B next grows; B's box or placeholder must be at the top.
 */
luaL_prepbuffsize :: fn(B : ptr[mut luaL_Buffer], sz : usize) -> Result[(mut u8[]), Thrown] {
    return prepbuffsize(B, sz, -1)
}

/** Adds s's first l bytes to B (luaL_addlstring); l at most s's count. */
luaL_addlstring :: fn(B : ptr[mut luaL_Buffer], s : string, l : usize) -> Result[void, Thrown] {
    if l > 0 {
        /*
         * avoid 'memcpy' when 's' can be NULL
         * Bounds: upstream trusts l; a view's count here
         */
        runtime.assert(l <= s.count, "luaL_addlstring: l past the string's bytes")
        b := prepbuffsize(B, l, -1)?
        intrinsics.mem_copy(cast[mut rawptr](b.data), cast[rawptr](s.data), l * size_of(u8))
        luaL_addsize(B, l)
    }
    return .Ok
}

/** Adds s to B, up to its first '\0' (luaL_addstring, upstream's strlen). */
luaL_addstring :: fn(B : ptr[mut luaL_Buffer], s : string) -> Result[void, Thrown] {
    return luaL_addlstring(B, s, cstr_len(s))
}

/**
 * Ends B (luaL_pushresult): replaces its placeholder or box at the top with the string built. A box's block becomes
 * the string's own memory (an external string), and the box is closed.
 */
luaL_pushresult :: fn(B : ptr[mut luaL_Buffer]) -> Result[void, Thrown] {
    L := bit_cast[ptr[mut lua_State]](B.L)
    checkbufferlevel(B, -1)
    if !buffonstack(B) {
        // using static buffer?
        lua_pushlstring(L, bytes_string(buffcontents(B)), B.n)? // save result as regular string
    }
    else {
        // reuse buffer already allocated
        box := cast[ptr[mut UBox]](lua_touserdata(L, -1))
        ud : rawptr = null
        allocf := lua_getallocf(L, &ud) // function to free buffer
        len := B.n // final string length
        resizebox(L, -1, len + 1)? // adjust box size to content size
        s := view_of(cast[ptr[mut u8]](box.box), len + 1) // final buffer address
        s[len] = 0 // add ending zero
        // clear box, as Lua will take control of the buffer
        box.bsize = 0
        box.box = null
        lua_pushexternalstring(L, bytes_string(s), len, allocf, ud)?
        lua_closeslot(L, -2)? // close the box
        lua_gc(L, LUA_GCSTEP, len)?
    }
    lua_remove(L, -2)? // remove box or placeholder from the stack
    return .Ok
}

/** Counts sz more bytes as B's, then ends it (luaL_pushresultsize); see luaL_pushresult. */
luaL_pushresultsize :: fn(B : ptr[mut luaL_Buffer], sz : usize) -> Result[void, Thrown] {
    luaL_addsize(B, sz)
    return luaL_pushresult(B)
}

/*
 ** 'luaL_addvalue' is the only function in the Buffer system where the
 ** box (if existent) is not on the top of the stack. So, instead of
 ** calling 'luaL_addlstring', it replicates the code using -2 as the
 ** last argument to 'prepbuffsize', signaling that the box is (or will
 ** be) below the string being added to the buffer. (Box creation can
 ** trigger an emergency GC, so we should not remove the string from the
 ** stack before we have the space guaranteed.)
 */
/** Adds the string (or number) at the top to B and pops it (luaL_addvalue); B's box or placeholder is just below. */
luaL_addvalue :: fn(B : ptr[mut luaL_Buffer]) -> Result[void, Thrown] {
    L := bit_cast[ptr[mut lua_State]](B.L)
    len : usize = 0
    s := lua_tolstring(L, -1, &len)? or_else ""
    b := prepbuffsize(B, len, -2)?
    if len > 0 {
        intrinsics.mem_copy_non_overlapping(cast[mut rawptr](b.data), cast[rawptr](s.data), len * size_of(u8))
    }
    luaL_addsize(B, len)
    lua_pop(L, 1)? // pop string
    return .Ok
}

/**
 * Starts B, empty, using its init space (luaL_buffinit), and pushes its placeholder: a null light userdata (Upstream:
 * B's address, which can't go into the Lua stack). Until luaL_pushresult the placeholder, or the box replacing it,
 * stays where it is: what's pushed above it in between is popped before each call on B.
 */
luaL_buffinit :: fn(L : ptr[mut lua_State], B : ptr[mut luaL_Buffer]) {
    empty : mut u8[]
    B.L = cast[ptr[mut lua_State]](onheap(L))
    B.b = empty // Upstream: B->init.b
    B.n = 0
    B.size = LUAL_BUFFERSIZE
    lua_pushlightuserdata(L, null) // push placeholder
}

/** luaL_buffinit, then luaL_prepbuffsize(B, sz) (luaL_buffinitsize). */
luaL_buffinitsize :: fn(L : ptr[mut lua_State], B : ptr[mut luaL_Buffer], sz : usize) -> Result[(mut u8[]), Thrown] {
    luaL_buffinit(L, B)
    return prepbuffsize(B, sz, -1)
}

/* }====================================================== */

/*
 ** {======================================================
 ** Reference system
 ** =======================================================
 */

/*
 ** The previously freed references form a linked list: t[1] is the index
 ** of a first free index, t[t[1]] is the index of the second element,
 ** etc. A zero signals the end of the list.
 */
/**
 * Pops the value at the top into table t, at a free integer key, its reference (luaL_ref).
 *
 * @return The reference, at least 2; LUA_REFNIL for nil, which isn't stored.
 */
luaL_ref :: fn(L : ptr[mut lua_State], t : i32) -> Result[i32, Thrown] {
    ref : i32
    if lua_isnil(L, -1) {
        lua_pop(L, 1)? // remove from stack
        return .Ok(LUA_REFNIL) // 'nil' has a unique fixed reference
    }
    tt := lua_absindex(L, t)
    if lua_rawgeti(L, tt, 1) == LUA_TNUMBER {
        // already initialized?
        ref = cast[i32](lua_tointeger(L, -1)) // ref = t[1]
    }
    else {
        // first access
        lua_assert(lua_toboolean(L, -1) == 0) // must be nil or false
        ref = 0 // list is empty
        lua_pushinteger(L, 0) // initialize as an empty list
        lua_rawseti(L, tt, 1)? // ref = t[1] = 0
    }
    lua_pop(L, 1)? // remove element from stack
    if ref != 0 {
        // any free element?
        lua_rawgeti(L, tt, cast[lua_Integer](ref)) // remove it from list
        lua_rawseti(L, tt, 1)? // (t[1] = t[ref])
    }
    else {
        // no free elements
        ref = cast[i32](lua_rawlen(L, tt)) + 1 // get a new reference
    }
    lua_rawseti(L, tt, cast[lua_Integer](ref))?
    return .Ok(ref)
}

/** Frees reference ref of table t, for luaL_ref to give again (luaL_unref); a negative ref does nothing. */
luaL_unref :: fn(L : ptr[mut lua_State], t : i32, ref : i32) -> Result[void, Thrown] {
    if ref >= 0 {
        tt := lua_absindex(L, t)
        lua_rawgeti(L, tt, 1)
        lua_assert(lua_isinteger(L, -1) != 0)
        lua_rawseti(L, tt, cast[lua_Integer](ref))? // t[ref] = t[1]
        lua_pushinteger(L, cast[lua_Integer](ref))
        lua_rawseti(L, tt, 1)? // t[1] = ref
    }
    return .Ok
}

/* }====================================================== */

/*
 ** {======================================================
 ** Load functions
 ** =======================================================
 */

/*
 * Upstream: LoadF, getF, skipBOM and skipcomment read a FILE; the package reaches no files (Allocating tier), so they
 * aren't here, and luaL_loadfilex only reports that it can't open the file. vendor:lua/os_lib has the real one.
 */

/**
 * Upstream's errfile: replaces the chunk name at fnameindex ("@name", or "=stdin") with "cannot <what> <name>".
 * Upstream: adds strerror(errno); there's none here.
 *
 * @return LUA_ERRFILE.
 */
errfile :: fn(L : ptr[mut lua_State], what : string, fnameindex : i32) -> Result[i32, Thrown] {
    pushed := lua_tostring(L, fnameindex)? or_else ""
    filename := bytes_string(bytes_from(string_bytes(pushed), min(1, string_bytes(pushed).count))) // skip '@' or '='
    lua_pushfstring(L, "cannot %s %s", what, filename)?
    lua_remove(L, fnameindex)?
    return .Ok(LUA_ERRFILE)
}

/**
 * Loads file filename as a chunk (luaL_loadfilex), here without files: always pushes "cannot open <filename>"
 * ("cannot open stdin" for null) and gives LUA_ERRFILE. vendor:lua/os_lib's luaL_loadfilex reads files, and is what
 * a program importing it loads files with (its loadfile and dofile).
 *
 * @param mode "b", "t" or both; null for both. Not used here.
 */
luaL_loadfilex :: fn(L : ptr[mut lua_State], filename : string?, mode : string?) -> Result[i32, Thrown] {
    fnameindex := lua_gettop(L) + 1 // index of filename on the stack
    if filename is_none {
        lua_pushliteral(L, "=stdin")?
    }
    else {
        lua_pushfstring(L, "@%s", filename)?
    }
    // Upstream: opens the file, and returns errfile(L, "open", fnameindex) when it can't
    return errfile(L, "open", fnameindex)
}

/** luaL_loadfilex(L, f, null) (luaL_loadfile). */
luaL_loadfile :: fn(L : ptr[mut lua_State], f : string?) -> Result[i32, Thrown] {
    return luaL_loadfilex(L, f, null)
}

/**
 * Loads and runs file fn (luaL_dofile).
 *
 * @return 0 when it loaded and ran; 1 when either failed, the error object pushed (upstream's ||).
 */
luaL_dofile :: fn(L : ptr[mut lua_State], fn_ : string?) -> Result[i32, Thrown] {
    if luaL_loadfile(L, fn_)? != LUA_OK || lua_pcall(L, 0, LUA_MULTRET, 0)? != LUA_OK {
        return .Ok(1)
    }
    return .Ok(0)
}

/** luaL_loadbufferx's lua_Reader: the whole chunk, then an empty block (Upstream: NULL) for its end. */
// Upstream: a lua_Reader; its type is that function type's
getS :: fn(L : ptr[mut lua_State], ud : rawptr, size : ptr[mut usize]) -> Result[string, Thrown] #unrestricted {
    ls := cast[ptr[mut LoadS]](ud)
    if ls.size == 0 {
        size^ = 0
        return .Ok("")
    }
    size^ = ls.size
    ls.size = 0
    return .Ok(ls.s)
}

/**
 * Loads buff's size bytes as a chunk (luaL_loadbufferx), as lua_load: pushes the function, or the error message.
 *
 * @param buff The chunk; it's kept while it's read. With mode "B" it's a fixed buffer (lua_load's contract): its bytes
 *     must stay as they are until everything the chunk creates has been collected, and must be aligned to 4 bytes,
 *     as a Lua string's are. This reader gives the whole buffer in its first block, as a fixed buffer needs.
 * @param name The chunk's name; null for lua_load's default.
 * @param mode "b", "t", or both ("bt"); "B" (or "Bt") in place of "b" for a binary chunk in a fixed buffer; null for
 *     "bt".
 * @return LUA_OK, or lua_load's error status; LUA_ERRMEM, "not enough memory" pushed, when the reader's state can't
 *     be allocated.
 */
luaL_loadbufferx :: fn(
    L : ptr[mut lua_State],
    buff #escaping : string,
    size : usize,
    name #escaping : string?,
    mode #escaping : string?
) -> Result[i32, Thrown] {
    /*
     * Upstream: LoadS is on the C stack; lua_load's stream keeps its data, so it's on the heap here, from the state's
     * memory, and a failure to get it is lua_load's memory error.
     */
    block := luaM_realloc_(L, null, 0, size_of(LoadS))?
    if block == null {
        lua_pushliteral(L, "not enough memory")?
        return .Ok(LUA_ERRMEM)
    }
    ls := cast[ptr[mut LoadS]](block)
    defer luaM_free(L, ls)
    ls.s = buff
    ls.size = size
    return lua_load(L, getS, cast[rawptr](ls), name, mode)
}

/** Loads s, up to its first '\0', as a text chunk named s itself (luaL_loadstring); see luaL_loadbufferx. */
luaL_loadstring :: fn(L : ptr[mut lua_State], s #escaping : string) -> Result[i32, Thrown] {
    return luaL_loadbufferx(L, s, cstr_len(s), s, "t")
}

/* }====================================================== */

/**
 * Pushes field event of the metatable of the value at obj, raw (luaL_getmetafield).
 *
 * @return The field's type; LUA_TNIL, nothing pushed, with no metatable or no such field.
 */
luaL_getmetafield :: fn(L : ptr[mut lua_State], obj : i32, event : string) -> Result[i32, Thrown] {
    if lua_getmetatable(L, obj) == 0 {
        // no metatable?
        return .Ok(LUA_TNIL)
    }
    else {
        lua_pushstring(L, event)?
        tt := lua_rawget(L, -2)
        if tt == LUA_TNIL {
            // is metafield nil?
            lua_pop(L, 2)? // remove metatable and metafield
        }
        else {
            lua_remove(L, -2)? // remove only metatable
        }
        return .Ok(tt) // return metafield type
    }
}

/**
 * Calls metamethod event of the value at obj with it, pushing its one result (luaL_callmeta).
 *
 * @return 1 when it called one; 0, nothing pushed, when there's none.
 */
luaL_callmeta :: fn(L : ptr[mut lua_State], obj : i32, event : string) -> Result[i32, Thrown] {
    o := lua_absindex(L, obj)
    if luaL_getmetafield(L, o, event)? == LUA_TNIL {
        // no metafield?
        return .Ok(0)
    }
    lua_pushvalue(L, o)
    lua_call(L, 1, 1)?
    return .Ok(1)
}

/** The length of the value at idx, as '#' gives it, metamethods included (luaL_len); raises if it's no integer. */
luaL_len :: fn(L : ptr[mut lua_State], idx : i32) -> Result[lua_Integer, Thrown] {
    isnum : i32 = 0
    lua_len(L, idx)?
    luai_strtoncharge(L, -1)? // Upstream: plan 9.5, an addition
    l := lua_tointegerx(L, -1, &isnum)
    if isnum == 0 {
        luaL_error(L, "object length is not an integer")?
    }
    lua_pop(L, 1)? // remove object
    return .Ok(l)
}

/**
 * Pushes the value at idx as text, as tostring does (luaL_tolstring): __tostring's result, which must be a string; a
 * number, string, boolean or nil as Lua writes it; else "name: address", name __name's if a string, or the type's.
 *
 * @param len Set to the text's length; null when not wanted.
 * @return The text, a view of the pushed string's bytes. Raises what __tostring raises, a memory error, or for a float
 *     "budget exceeded" (luai_budgetcharge of luaO_floatsteps for 17 digits) before writing it.
 */
luaL_tolstring :: fn(L : ptr[mut lua_State], idx : i32, len : ptr[mut usize]?) -> Result[string, Thrown] {
    i := lua_absindex(L, idx)
    if luaL_callmeta(L, i, "__tostring")? != 0 {
        // metafield?
        if lua_isstring(L, -1) == 0 {
            luaL_error(L, "'__tostring' must return a string")?
        }
    }
    else {
        // Upstream: a switch on the LUA_T* constants
        t := lua_type(L, i)
        if t == LUA_TNUMBER {
            if lua_isinteger(L, i) == 0 && G(L).budget >= 0 {
                // Upstream: plan 9.5, an addition: writing a float charged first, as luaO_tostring charges it
                luai_budgetcharge(L, luaO_floatsteps(lua_tonumberx(L, i, null), 17, false))?
            }
            buff : u8[LUA_N2SBUFFSZ]
            lua_numbertocstring(L, i, buff)
            lua_pushstring(L, cstr_string(buff))?
        }
        else if t == LUA_TSTRING {
            lua_pushvalue(L, i)
        }
        else if t == LUA_TBOOLEAN {
            lua_pushstring(L, if lua_toboolean(L, i) != 0 { "true" } else { "false" })?
        }
        else if t == LUA_TNIL {
            lua_pushliteral(L, "nil")?
        }
        else {
            tt := luaL_getmetafield(L, i, "__name")? // try name
            kind : string
            if tt == LUA_TSTRING {
                kind = lua_tostring(L, -1)? or_else ""
            }
            else {
                kind = luaL_typename(L, i)
            }
            lua_pushfstring(L, "%s: %p", kind, lua_topointer(L, i))?
            if tt != LUA_TNIL {
                lua_remove(L, -2)? // remove '__name'
            }
        }
    }
    return .Ok(lua_tolstring(L, -1, len)? or_else "")
}

/*
 ** set functions from list 'l' into table at top - 'nup'; each
 ** function gets the 'nup' elements at the top as upvalues.
 ** Returns with only the table at the stack.
 */
/**
 * Sets each of l's functions into the table below the nup values at the top, each a closure with those values as
 * upvalues, false for a null func (luaL_setfuncs); pops the nup values.
 */
luaL_setfuncs :: fn(L : ptr[mut lua_State], l : luaL_Reg[], nup : i32) -> Result[void, Thrown] {
    luaL_checkstack(L, nup, "too many upvalues")?
    for k in 0..<l.count {
        // fill the table with given functions
        match l[k].func {
            // placeholder?
            case None => lua_pushboolean(L, 0)
            case Some(func) => {
                for i in 0..<nup {
                    // copy upvalues to the top
                    lua_pushvalue(L, -nup)
                }
                lua_pushcclosure(L, func, nup)? // closure with those upvalues
            }
        }
        lua_setfield(L, -(nup + 2), l[k].name)?
    }
    lua_pop(L, nup)? // remove upvalues
    return .Ok
}

/*
 ** ensure that stack[idx][fname] has a table and push that table
 ** into the stack
 */
/**
 * Pushes stack[idx][fname], first setting it to a new table unless it's a table (luaL_getsubtable).
 *
 * @return 1 when the table was there; 0 when it's new.
 */
luaL_getsubtable :: fn(L : ptr[mut lua_State], idx : i32, fname : string) -> Result[i32, Thrown] {
    if lua_getfield(L, idx, fname)? == LUA_TTABLE {
        return .Ok(1) // table already there
    }
    else {
        lua_pop(L, 1)? // remove previous result
        i := lua_absindex(L, idx)
        lua_newtable(L)?
        lua_pushvalue(L, -1) // copy to be left at top
        lua_setfield(L, i, fname)? // assign new table to field
        return .Ok(0) // false, because did not find table there
    }
}

/*
 ** Stripped-down 'require': After checking "loaded" table, calls 'openf'
 ** to open a module, registers the result in 'package.loaded' table and,
 ** if 'glb' is true, also registers the result in the global table.
 ** Leaves resulting module on the top.
 */
/**
 * Pushes module modname: the one in the registry's _LOADED table (package.loaded), or openf(modname)'s result, which
 * is stored there (luaL_requiref).
 *
 * @param glb Not 0: the module is set as global modname too.
 */
luaL_requiref :: fn(
    L : ptr[mut lua_State],
    modname : string,
    openf : lua_CFunction,
    glb : i32
) -> Result[void, Thrown] {
    luaL_getsubtable(L, LUA_REGISTRYINDEX, LUA_LOADED_TABLE)?
    lua_getfield(L, -1, modname)? // LOADED[modname]
    if lua_toboolean(L, -1) == 0 {
        // package not already loaded?
        lua_pop(L, 1)? // remove field
        lua_pushcfunction(L, openf)
        lua_pushstring(L, modname)? // argument to open function
        lua_call(L, 1, 1)? // call 'openf' to open module
        lua_pushvalue(L, -1) // make copy of module (call result)
        lua_setfield(L, -3, modname)? // LOADED[modname] = module
    }
    lua_remove(L, -2)? // remove LOADED table
    if glb != 0 {
        lua_pushvalue(L, -1) // copy of module
        lua_setglobal(L, modname)? // _G[modname] = module
    }
    return .Ok
}

/**
 * Adds s to b with each p in it replaced by r (luaL_addgsub); all three end at their first '\0', as upstream's C
 * strings. p must not be empty (upstream loops forever).
 */
luaL_addgsub :: fn(b : ptr[mut luaL_Buffer], s : string, p : string, r : string) -> Result[void, Thrown] {
    l := cstr_len(p)
    rest := cstr_string(string_bytes(s)) // Upstream: s, moved along
    loop {
        wild := cstr_str(rest, p)
        if wild == -1 {
            break
        }
        luaL_addlstring(b, rest, cast[usize](wild))? // push prefix
        luaL_addstring(b, r)? // push replacement in place of pattern
        rest = bytes_string(bytes_from(string_bytes(rest), cast[usize](wild) + l)) // continue after 'p'
    }
    luaL_addstring(b, rest)? // push last suffix
    return .Ok
}

/** Pushes s with each p in it replaced by r (luaL_gsub), as luaL_addgsub; gives the pushed string's text. */
luaL_gsub :: fn(L : ptr[mut lua_State], s : string, p : string, r : string) -> Result[string, Thrown] {
    b : luaL_Buffer = ---
    luaL_buffinit(L, &b)
    luaL_addgsub(&b, s, p, r)?
    luaL_pushresult(&b)?
    return .Ok(lua_tostring(L, -1)? or_else "")
}

/**
 * The standard lua_Alloc (luaL_alloc), over the context's allocator (Upstream: C's realloc and free): frees ptr_ when
 * nsize is 0, else resizes it to nsize bytes, or makes a new block for ptr_ null.
 *
 * @param osize ptr_'s size; with ptr_ null, upstream's tag, ignored.
 * @return The block; null when freeing, and when there's no memory.
 */
luaL_alloc :: fn(ud : rawptr, ptr_ : rawptr, osize : usize, nsize : usize) -> rawptr {
    old_size := if ptr_ == null { 0 } else { osize }
    allocator := context.allocator
    memory, error :: allocator.function(allocator.data, nsize, LUAI_ALIGN, ptr_, old_size)
    if nsize == 0 || error is_some {
        return null
    }
    return cast[rawptr](memory.data)
}

/*
 ** Standard panic function just prints an error message. The test
 ** with 'lua_type' avoids possible memory errors in 'lua_tostring'.
 */
/** luaL_newstate's panic function: writes the error at the top to the error output. */
// Upstream: a lua_CFunction; its type is that function type's
panic :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    msg : string
    if lua_type(L, -1) == LUA_TSTRING {
        msg = lua_tostring(L, -1)? or_else ""
    }
    else {
        msg = "error object is not a string"
    }
    // Upstream: one lua_writestringerror with a format; its pieces in turn here (README, Output)
    lua_writestringerror(L, "PANIC: unprotected error in call to Lua API (")
    lua_writestringerror(L, cstr_string(string_bytes(msg))) // Upstream: "%s", so up to msg's first '\0'
    lua_writestringerror(L, ")\n")
    return .Ok(0) // return to Lua to abort
}

/*
 ** Warning functions:
 ** warnfoff: warning system is off
 ** warnfon: ready to start a new message
 ** warnfcont: previous message is to be continued
 */

/*
 ** Check whether message is a control message. If so, execute the
 ** control or ignore it if unknown.
 */
/**
 * Whether message is a control message, "@..." not continuing one; "@off" and "@on" turn warnings off and on, and
 * other controls are ignored.
 */
checkcontrol :: fn(L : ptr[mut lua_State], message : string, tocont : i32) -> i32 {
    if tocont != 0 || cstr_at(message, 0) != cast[i32]('@') {
        // not a control message?
        return 0
    }
    else {
        control := bytes_string(bytes_from(string_bytes(message), 1)) // Upstream: message++
        if cstr_eq(control, "off") {
            lua_setwarnf(L, warnfoff, cast[rawptr](onheap(L))) // turn warnings off
        }
        else if cstr_eq(control, "on") {
            lua_setwarnf(L, warnfon, cast[rawptr](onheap(L))) // turn warnings on
        }
        return 1 // it was a control message
    }
}

/** The warning function while warnings are off: only "@on" (or another control) does anything. ud is the state. */
warnfoff :: fn(ud : rawptr, message : string, tocont : i32) {
    checkcontrol(cast[ptr[mut lua_State]](ud), message, tocont)
}

/*
 ** Writes the message and handle 'tocont', finishing the message
 ** if needed and setting the next warn function.
 */
/**
 * The warning function inside a message: writes message up to its first '\0' (a C string upstream), and ends the line
 * unless tocont. ud is the state.
 */
warnfcont :: fn(ud : rawptr, message : string, tocont : i32) {
    L := cast[ptr[mut lua_State]](ud)
    // Upstream: lua_writestringerror("%s", message), which stops at the first '\0'
    lua_writestringerror(L, cstr_string(string_bytes(message))) // write message
    if tocont != 0 {
        // not the last part?
        lua_setwarnf(L, warnfcont, cast[rawptr](onheap(L))) // to be continued
    }
    else {
        // last part
        lua_writestringerror(L, "\n") // finish message with end-of-line
        lua_setwarnf(L, warnfon, cast[rawptr](onheap(L))) // next call is a new message
    }
}

/** The warning function between messages: a control, or "Lua warning: " and the message. ud is the state. */
warnfon :: fn(ud : rawptr, message : string, tocont : i32) {
    if checkcontrol(cast[ptr[mut lua_State]](ud), message, tocont) != 0 {
        // control message?
        return void // nothing else to be done
    }
    lua_writestringerror(cast[ptr[mut lua_State]](ud), "Lua warning: ") // start a new warning
    warnfcont(ud, message, tocont) // finish processing
}

/*
 ** A function to compute an unsigned int with some level of
 ** randomness. Rely on Address Space Layout Randomization (if present)
 ** and the current time.
 */

/* Size for the buffer, in bytes */
BUFSEEDB :: size_of(rawptr) + 8 // Upstream: sizeof(time_t), 8 bytes

/* Size for the buffer in int's, rounded up */
BUFSEED :: (BUFSEEDB + size_of(u32) - 1) / size_of(u32)

/**
 * A seed with some randomness (luai_makeseed): a local's address, which address space layout randomization varies.
 * Upstream: mixes in time(NULL) too; the package has no clock (Allocating tier), so the time's bytes are 0.
 */
luai_makeseed :: fn() -> u32 {
    buff : u32[BUFSEED]
    // Upstream: addbuff(b, b), the local's address, then addbuff(b, t), the time, then zeros
    address := cast[u64](cast[uintptr](&buff))
    buff[0] = cast[u32](address & 0xFFFF_FFFF)
    buff[1] = cast[u32](address >> 32)
    res := buff[0]
    for i in 1..<buff.count {
        res ~= (res >> 3) + (res << 7) + buff[i]
    }
    return res
}

/** A seed for a new state's string hashes (luaL_makeseed); L isn't used and may be null. */
luaL_makeseed :: fn(L : ptr[mut lua_State]?) -> u32 {
    return luai_makeseed()
}

/*
 ** Use the name with parentheses so that headers can redefine it
 ** as a macro.
 */
/**
 * A new state over the context's allocator (luaL_newstate; Upstream: luaL_alloc's realloc and free), with a seed from
 * luaL_makeseed, panic as its panic function and warnings on, written to the error output.
 *
 * @return The state, or null when there's no memory for it.
 */
luaL_newstate :: fn() -> ptr[mut lua_State]? {
    if LUA_TESTS {
        // ltests.h's luaL_newstate: the debug allocator, over the context's allocator
        return debug_newstate(context.allocator, luaL_makeseed(null))
    }
    L := lua_newstate(context.allocator, luaL_makeseed(null)) or_return null
    lua_atpanic(L, panic)
    lua_setwarnf(L, warnfon, cast[rawptr](onheap(L)))
    return L
}

/**
 * Raises when the core's number sizes aren't sz or its version isn't ver (luaL_checkversion_): a library built for
 * another core.
 */
luaL_checkversion_ :: fn(L : ptr[mut lua_State], ver : lua_Number, sz : usize) -> Result[void, Thrown] {
    v := lua_version(L)
    if sz != LUAL_NUMSIZES {
        // check numeric types
        luaL_error(L, "core and library have incompatible numeric types")?
    }
    else if v != ver {
        luaL_error(L, "version mismatch: app. needs %f, Lua core provides %f", ver, v)?
    }
    return .Ok
}
