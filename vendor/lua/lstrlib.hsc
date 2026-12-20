package lua

import runtime from "base:runtime"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * lstrlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard library for string operations and pattern-matching
 */

/*
 * Whether all of lstrlib.c is ported. Not yet: pattern matching (find with magic characters, match, gmatch, gsub) and
 * pack, packsize and unpack raise a Lua error saying so, till L5.
 */
LSTRLIB_PORTED :: false

/*
 ** maximum number of captures that a pattern can do during
 ** pattern-matching. This limit is arbitrary, but must fit in
 ** an unsigned char.
 */
LUA_MAXCAPTURES :: 32

str_Writer :: struct {
    init : i32,
    B : luaL_Buffer,
}

MatchState_capture :: struct {
    init : string,
    len : int,
}

MatchState :: struct {
    src_init   : string,
    src_end    : string,
    p_end      : string,
    L          : ptr[mut lua_State]?,
    matchdepth : i32,
    level      : i32,
    capture    : MatchState_capture,
}

GMatchState :: struct {
    src       : string,
    p         : string,
    lastmatch : string,
    ms        : MatchState,
}

Header :: struct {
    L : ptr[mut lua_State]?,
    islittle : i32,
    maxalign : u32,
}

KOption :: enum #backed_by(u8) {
    Kint,
    Kuint,
    Kfloat,
    Knumber,
    Kdouble,
    Kchar,
    Kstring,
    Kzstr,
    Kpadding,
    Kpaddalign,
    Knop,
}

/** Upstream's stringmetamethods: the string metatable's arithmetic, and __index's placeholder for the library. */
stringmetamethods :: luaL_Reg.[
    .{name = "__add", func = arith_add},
    .{name = "__sub", func = arith_sub},
    .{name = "__mul", func = arith_mul},
    .{name = "__mod", func = arith_mod},
    .{name = "__pow", func = arith_pow},
    .{name = "__div", func = arith_div},
    .{name = "__idiv", func = arith_idiv},
    .{name = "__unm", func = arith_unm},
    .{name = "__index", func = null} // placeholder
]

/*
 * Upstream's nativeendian, to port as a constant (README, Writing the Code):
 *
 * } nativeendian = {1};
 */

/** Upstream's strlib: the string library's functions. */
strlib :: luaL_Reg.[
    .{name = "byte", func = str_byte},
    .{name = "char", func = str_char},
    .{name = "dump", func = str_dump},
    .{name = "find", func = str_find},
    .{name = "format", func = str_format},
    .{name = "gmatch", func = gmatch},
    .{name = "gsub", func = str_gsub},
    .{name = "len", func = str_len},
    .{name = "lower", func = str_lower},
    .{name = "match", func = str_match},
    .{name = "rep", func = str_rep},
    .{name = "reverse", func = str_reverse},
    .{name = "sub", func = str_sub},
    .{name = "upper", func = str_upper},
    .{name = "pack", func = str_pack},
    .{name = "packsize", func = str_packsize},
    .{name = "unpack", func = str_unpack}
]

/*
 * The C library's <ctype.h> in the C locale, which lstrlib calls (lctype's are Lua's own and differ: '_' is alpha).
 * Each takes a byte, 0 to 255.
 */

/** C's isdigit: '0' to '9'. */
c_isdigit :: fn(c : i32) -> bool {
    return c >= cast[i32]('0') && c <= cast[i32]('9')
}

/** C's isalpha: 'A' to 'Z' and 'a' to 'z'. */
c_isalpha :: fn(c : i32) -> bool {
    return (c >= cast[i32]('a') && c <= cast[i32]('z')) || (c >= cast[i32]('A') && c <= cast[i32]('Z'))
}

/** C's iscntrl: 0 to 31 and 127. */
c_iscntrl :: fn(c : i32) -> bool {
    return (c >= 0 && c < 32) || c == 127
}

/** C's tolower: 'A' to 'Z' as 'a' to 'z', every other byte as it is. */
c_tolower :: fn(c : u8) -> u8 {
    return if c >= cast[u8]('A') && c <= cast[u8]('Z') { c + 32 } else { c }
}

/** C's toupper: 'a' to 'z' as 'A' to 'Z', every other byte as it is. */
c_toupper :: fn(c : u8) -> u8 {
    return if c >= cast[u8]('a') && c <= cast[u8]('z') { c - 32 } else { c }
}

/**
 * C's strspn: how many bytes from index at of s, before any '\0', are each one of set's.
 *
 * @param at An index into s; at or past its end gives 0, as C's terminator would.
 */
c_strspn :: fn(s : string, at : usize, set : string) -> usize {
    n : usize = 0
    loop {
        c :: cstr_at(s, cast[int](at + n))
        if c == 0 || cstr_chr(set, cast[u8](c)) == -1 {
            return n
        }
        n += 1
    }
}

/** string.len(s): s's length in bytes. */
// Upstream: a lua_CFunction; its type is that function type's
str_len :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    luaL_checklstring(L, 1, &l)?
    lua_pushinteger(L, cast[lua_Integer](l))
    return .Ok(1)
}

/*
 ** translate a relative initial string position
 ** (negative means back from end): clip result to [1, inf).
 ** The length of any string in Lua must fit in a lua_Integer,
 ** so there are no overflows in the casts.
 ** The inverted comparison avoids a possible overflow
 ** computing '-pos'.
 */
/**
 * A start position given to a string function, as a position from 1.
 *
 * @param pos From 1 up, or 0 for 1, or negative for back from the end (-1 is the last byte).
 * @param len The string's length in bytes.
 * @return From 1 up: may be past len (callers check); a negative pos past the start clips to 1.
 */
posrelatI :: fn(pos : lua_Integer, len : usize) -> usize {
    if pos > 0 {
        return cast[usize](pos)
    }
    else if pos == 0 {
        return 1
    }
    else if pos < -cast[lua_Integer](len) {
        // inverted comparison
        return 1 // clip to 1
    }
    else {
        return len + cast[usize](pos) + 1
    }
}

/*
 ** Gets an optional ending string position from argument 'arg',
 ** with default value 'def'.
 ** Negative means back from end: clip result to [0, len]
 */
/**
 * An optional end position, argument arg, as a position from 1.
 *
 * @param def The position when the argument is none or nil, read as the argument would be.
 * @param len The string's length in bytes.
 * @return From 0 to len: past the end clips to len, negative counts back from the end and clips to 0.
 */
getendpos :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Integer, len : usize) -> Result[usize, Thrown] {
    pos :: luaL_optinteger(L, arg, def)?
    if pos > cast[lua_Integer](len) {
        return .Ok(len)
    }
    else if pos >= 0 {
        return .Ok(cast[usize](pos))
    }
    else if pos < -cast[lua_Integer](len) {
        return .Ok(0)
    }
    else {
        return .Ok(len + cast[usize](pos) + 1)
    }
}

/** string.sub(s, i [, j]): the bytes of s from position i to j (-1 by default), clipped to s. */
// Upstream: a lua_CFunction; its type is that function type's
str_sub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    s :: luaL_checklstring(L, 1, &l)?
    start :: posrelatI(luaL_checkinteger(L, 2)?, l)
    end :: getendpos(L, 3, -1, l)?
    if start <= end {
        bytes :: string_bytes(s)
        // Bounds: getendpos gives at most l, s's length, and posrelatI at least 1
        runtime.assert(start >= 1 && end <= bytes.count, "a bound upstream's callers keep")
        lua_pushlstring(L, bytes_string(bytes[start - 1..<end]), (end - start) + 1)?
    }
    else {
        lua_pushliteral(L, "")?
    }
    return .Ok(1)
}

/** string.reverse(s): s's bytes in reverse order. */
// Upstream: a lua_CFunction; its type is that function type's
str_reverse :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    b : luaL_Buffer
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    p :: luaL_buffinitsize(L, &b, l)?
    // Bounds: the free area has at least l bytes, and l is s's length
    runtime.assert(p.count >= l && s.count == l, "a bound upstream's callers keep")
    for i in 0..<l {
        from :: l - i - 1
        if from < s.count {
            p[i] = s[from] // Bounds: always, since l is s's count
        }
    }
    luaL_pushresultsize(&b, l)?
    return .Ok(1)
}

/** string.lower(s): s with 'A' to 'Z' as 'a' to 'z' (the C locale's tolower). */
// Upstream: a lua_CFunction; its type is that function type's
str_lower :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    b : luaL_Buffer
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    p :: luaL_buffinitsize(L, &b, l)?
    // Bounds: the free area has at least l bytes, and l is s's length
    runtime.assert(p.count >= l && s.count == l, "a bound upstream's callers keep")
    for i in 0..<l {
        p[i] = c_tolower(s[i])
    }
    luaL_pushresultsize(&b, l)?
    return .Ok(1)
}

/** string.upper(s): s with 'a' to 'z' as 'A' to 'Z' (the C locale's toupper). */
// Upstream: a lua_CFunction; its type is that function type's
str_upper :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    b : luaL_Buffer
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    p :: luaL_buffinitsize(L, &b, l)?
    // Bounds: the free area has at least l bytes, and l is s's length
    runtime.assert(p.count >= l && s.count == l, "a bound upstream's callers keep")
    for i in 0..<l {
        p[i] = c_toupper(s[i])
    }
    luaL_pushresultsize(&b, l)?
    return .Ok(1)
}

/*
 ** MAX_SIZE is limited both by size_t and lua_Integer.
 ** When x <= MAX_SIZE, x can be safely cast to size_t or lua_Integer.
 */
/**
 * string.rep(s, n [, sep]): n copies of s with sep (empty by default) between them; "" for n at most 0. Raises
 * "resulting string too large" when the result's length would pass MAX_SIZE.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_rep :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len : usize = 0
    lsep : usize = 0
    s :: luaL_checklstring(L, 1, &len)?
    n := luaL_checkinteger(L, 2)?
    sep :: luaL_optlstring(L, 3, "", &lsep)? or_else "" // never null: it has a default
    if n <= 0 || (len | lsep) == 0 {
        lua_pushliteral(L, "")? // no repetitions or both strings empty
    }
    else if len > MAX_SIZE - lsep || cast[lua_Integer](len + lsep) > cast[lua_Integer](MAX_SIZE) / n {
        return luaL_error(L, "resulting string too large")
    }
    else {
        totallen :: (cast[usize](n) * (len + lsep)) - lsep
        b : luaL_Buffer
        p :: luaL_buffinitsize(L, &b, totallen)?
        // Upstream: the pointer p, moved along; an index here
        at : usize = 0
        loop {
            // first n-1 copies (followed by separator)
            n -= 1
            copybytes(p, at, string_bytes(s), len)
            at += len
            if lsep > 0 {
                // empty 'memcpy' is not that cheap
                copybytes(p, at, string_bytes(sep), lsep)
                at += lsep
            }
        }
        while n > 1
        copybytes(p, at, string_bytes(s), len) // last copy without separator
        luaL_pushresultsize(&b, totallen)?
    }
    return .Ok(1)
}

/**
 * string.byte(s [, i [, j]]): the bytes of s from position i (1 by default) to j (i by default), as integers 0 to 255;
 * none for an empty range. Raises "string slice too long" past INT_MAX bytes or the stack's room.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_byte :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    pi :: luaL_optinteger(L, 2, 1)?
    posi :: posrelatI(pi, l)
    pose :: getendpos(L, 3, pi, l)?
    if posi > pose {
        return .Ok(0) // empty interval; return no values
    }
    if pose - posi >= cast[usize](INT_MAX) {
        // arithmetic overflow?
        return luaL_error(L, "string slice too long")
    }
    n :: cast[i32](pose - posi) + 1
    luaL_checkstack(L, n, "string slice too long")?
    for i in 0..<n {
        at :: posi + cast[usize](i) - 1
        // Bounds: posi is at least 1 and pose at most l, s's length
        runtime.assert(at < s.count, "a bound upstream's callers keep")
        lua_pushinteger(L, cast[lua_Integer](s[at]))
    }
    return .Ok(n)
}

/** string.char(...): a string of its arguments as bytes, each an integer 0 to 255 ("value out of range" else). */
// Upstream: a lua_CFunction; its type is that function type's
str_char :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n :: lua_gettop(L) // number of arguments
    b : luaL_Buffer
    p :: luaL_buffinitsize(L, &b, cast[usize](n))?
    for i in 1..=n {
        c :: cast[lua_Unsigned](luaL_checkinteger(L, i)?)
        luaL_argcheck(L, c <= cast[lua_Unsigned](UCHAR_MAX), i, "value out of range")?
        // Bounds: the free area has at least n bytes
        runtime.assert(cast[usize](i - 1) < p.count, "a bound upstream's callers keep")
        p[cast[usize](i - 1)] = cast[u8](c)
    }
    luaL_pushresultsize(&b, cast[usize](n))?
    return .Ok(1)
}

/*
 ** Buffer to store the result of 'string.dump'. It must be initialized
 ** after the call to 'lua_dump', to ensure that the function is on the
 ** top of the stack when 'lua_dump' is called. ('luaL_buffinit' might
 ** push stuff.)
 */

/**
 * string.dump's lua_Writer: adds size bytes at b to the str_Writer at ud's buffer, starting it on the first call; with
 * b null, the dump is done: pushes the result and moves it to slot 1.
 */
// Upstream: a lua_Writer; its type is that function type's
writer :: fn(L : ptr[mut lua_State], b : rawptr, size : usize, ud : rawptr) -> Result[i32, Thrown] {
    state :: cast[ptr[mut str_Writer]](ud)
    if state.init == 0 {
        state.init = 1
        luaL_buffinit(L, &state.B)
    }
    if b == null {
        // finishing dump?
        luaL_pushresult(&state.B)? // push result
        lua_replace(L, 1)? // move it to reserved slot
    }
    else {
        luaL_addlstring(&state.B, string_of(cast[ptr[u8]](b), size), size)?
    }
    return .Ok(0)
}

/**
 * string.dump(f [, strip]): Lua function f as a binary chunk. Raises till ldump is ported (L5).
 */
// Upstream: a lua_CFunction; its type is that function type's
str_dump :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    state : str_Writer
    strip :: lua_toboolean(L, 2)
    luaL_argcheck(L, lua_type(L, 1) == LUA_TFUNCTION && lua_iscfunction(L, 1) == 0, 1, "Lua function expected")?
    if !LDUMP_PORTED {
        // Upstream: ldump is ported later (L5); till then string.dump raises rather than ending the program
        return luaL_error(L, "'string.dump' is not ported yet")
    }
    // ensure function is on the top of the stack and vacate slot 1
    lua_pushvalue(L, 1)
    state.init = 0
    lua_dump(L, writer, cast[rawptr](&state), strip)?
    lua_settop(L, 1)? // leave final result on top
    return .Ok(1)
}

/*
 ** {======================================================
 ** METAMETHODS
 ** =======================================================
 */

/**
 * Pushes argument arg as a number, if it is one or a string that reads whole as one.
 *
 * @return 1 when a number was pushed; 0, pushing nothing, otherwise.
 */
tonum :: fn(L : ptr[mut lua_State], arg : i32) -> Result[i32, Thrown] {
    if lua_type(L, arg) == LUA_TNUMBER {
        // already a number?
        lua_pushvalue(L, arg)
        return .Ok(1)
    }
    else {
        // check whether it is a numerical string
        len : usize = 0
        s :: lua_tolstring(L, arg, &len)?
        if s is_none {
            return .Ok(0)
        }
        return .Ok(if lua_stringtonumber(L, s or_else "") == len + 1 { 1 } else { 0 })
    }
}

/*
 ** To be here, either the first operand was a string or the first
 ** operand didn't have a corresponding metamethod. (Otherwise, that
 ** other metamethod would have been called.) So, if this metamethod
 ** doesn't work, the only other option would be for the second
 ** operand to have a different metamethod.
 */
/**
 * Calls the second operand's metamethod mtkey on the two operands, leaving its result on top; raises "attempt to
 * <opname> a '<type>' with a '<type>'" when it's a string or has none.
 */
trymt :: fn(L : ptr[mut lua_State], mtkey : string, opname : string) -> Result[void, Thrown] {
    lua_settop(L, 2)? // back to the original arguments
    if lua_type(L, 2) == LUA_TSTRING || luaL_getmetafield(L, 2, mtkey)? == LUA_TNIL {
        luaL_error(L, "attempt to %s a '%s' with a '%s'", opname, luaL_typename(L, -2), luaL_typename(L, -1))?
    }
    lua_insert(L, -3) // put metamethod before arguments
    lua_call(L, 2, 1)? // call metamethod
    return .Ok
}

/**
 * The string metatable's arithmetic metamethod for op (a LUA_OP*): the operation on the operands converted to numbers,
 * or else the second operand's metamethod mtname. Leaves the result on top.
 *
 * @return 1, the result's count.
 */
arith :: fn(L : ptr[mut lua_State], op : i32, mtname : string) -> Result[i32, Thrown] {
    if tonum(L, 1)? != 0 && tonum(L, 2)? != 0 {
        lua_arith(L, op)? // result will be on the top
    }
    else {
        trymt(L, mtname, bytes_string(bytes_from(string_bytes(mtname), 2)))?
    }
    return .Ok(1)
}

/** The string metatable's __add. */
// Upstream: a lua_CFunction; its type is that function type's
arith_add :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPADD, "__add")
}

/** The string metatable's __sub. */
// Upstream: a lua_CFunction; its type is that function type's
arith_sub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPSUB, "__sub")
}

/** The string metatable's __mul. */
// Upstream: a lua_CFunction; its type is that function type's
arith_mul :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPMUL, "__mul")
}

/** The string metatable's __mod. */
// Upstream: a lua_CFunction; its type is that function type's
arith_mod :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPMOD, "__mod")
}

/** The string metatable's __pow. */
// Upstream: a lua_CFunction; its type is that function type's
arith_pow :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPPOW, "__pow")
}

/** The string metatable's __div. */
// Upstream: a lua_CFunction; its type is that function type's
arith_div :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPDIV, "__div")
}

/** The string metatable's __idiv. */
// Upstream: a lua_CFunction; its type is that function type's
arith_idiv :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPIDIV, "__idiv")
}

/** The string metatable's __unm. */
// Upstream: a lua_CFunction; its type is that function type's
arith_unm :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPUNM, "__unm")
}

/* }====================================================== */

/*
 ** {======================================================
 ** PATTERN MATCHING
 ** =======================================================
 */

CAP_UNFINISHED :: -1
CAP_POSITION :: -2

/* maximum recursion depth for 'match' */
MAXCCALLS :: 200

/** limits.h's UCHAR_MAX: the largest byte. */
UCHAR_MAX :: 255

L_ESC :: '%'
SPECIALS :: "^$*+?.([%-"

/** The error the pattern functions raise till they're ported (L5). */
// Upstream: pattern matching is ported later (L5); till then it raises rather than ending the program
patterns_not_ported :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return luaL_error(L, "pattern matching is not ported yet")
}

check_capture :: fn(ms : ptr[mut MatchState], l : i32) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's check_capture isn't ported")
}

capture_to_close :: fn(ms : ptr[mut MatchState]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's capture_to_close isn't ported")
}

classend :: fn(ms : ptr[mut MatchState], p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's classend isn't ported")
}

match_class :: fn(c : i32, cl : i32) -> i32 {
    not_ported("lstrlib.c's match_class isn't ported")
}

matchbracketclass :: fn(c : i32, p : string, ec : string) -> i32 {
    not_ported("lstrlib.c's matchbracketclass isn't ported")
}

singlematch :: fn(ms : ptr[mut MatchState], s : string, p : string, ep : string) -> i32 {
    not_ported("lstrlib.c's singlematch isn't ported")
}

matchbalance :: fn(ms : ptr[mut MatchState], s : string, p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's matchbalance isn't ported")
}

max_expand :: fn(ms : ptr[mut MatchState], s : string, p : string, ep : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's max_expand isn't ported")
}

min_expand :: fn(ms : ptr[mut MatchState], s : string, p : string, ep : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's min_expand isn't ported")
}

start_capture :: fn(ms : ptr[mut MatchState], s : string, p : string, what : i32) -> Result[string, Thrown] {
    not_ported("lstrlib.c's start_capture isn't ported")
}

end_capture :: fn(ms : ptr[mut MatchState], s : string, p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's end_capture isn't ported")
}

match_capture :: fn(ms : ptr[mut MatchState], s : string, l : i32) -> Result[string, Thrown] {
    not_ported("lstrlib.c's match_capture isn't ported")
}

// Upstream: match, renamed: it's one of Hemera's keywords
match_ :: fn(ms : ptr[mut MatchState], s : string, p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's match isn't ported")
}

/**
 * Where s2's first l2 bytes first appear in s1's first l1 bytes.
 *
 * @param l1 At most s1's count; l2 at most s2's.
 * @return The index in s1 where they start: 0 for l2 0 (empty strings are everywhere), -1 when they don't appear.
 */
// Upstream: gives a pointer into s1, or NULL; an index or -1 here
lmemfind :: fn(s1 : string, l1 : usize, s2 : string, l2 : usize) -> int {
    if l2 == 0 {
        return 0 // empty strings are everywhere
    }
    else if l2 > l1 {
        return -1 // avoids a negative 'l1'
    }
    else {
        hay :: string_bytes(s1)
        needle :: string_bytes(s2)
        // Bounds: callers pass s1's and s2's lengths, or less
        runtime.assert(l1 <= hay.count && l2 <= needle.count, "a bound upstream's callers keep")
        // Upstream: memchr and memcmp over pointers; the same steps by index
        first :: needle[0]
        rest := l2 - 1 // 1st char will be checked by 'memchr'
        start : usize = 0 // where the search goes on in 's1'
        left := l1 - rest // 's2' cannot be found after that
        loop {
            if left == 0 {
                break
            }
            // memchr: the first byte, in s1's next 'left' bytes
            init : usize = start
            end :: start + left
            loop {
                // Bounds: end is at most l1, within hay
                if init >= end || init >= hay.count || hay[init] == first {
                    break
                }
                init += 1
            }
            if init >= end {
                break // no first byte left
            }
            // memcmp: the rest, after the first byte
            same := true
            for j in 1..<l2 {
                // Bounds: init + rest < l1 <= hay.count, as init < start + left = l1 - rest
                if init + j >= hay.count || hay[init + j] != needle[j] {
                    same = false
                    break
                }
            }
            if same {
                return cast[int](init)
            }
            // correct 'l1' and 's1' to try again
            left -= init + 1 - start
            start = init + 1
        }
        return -1 // not found
    }
}

/*
 ** get information about the i-th capture. If there are no captures
 ** and 'i==0', return information about the whole match, which
 ** is the range 's'..'e'. If the capture is a string, return
 ** its length and put its address in '*cap'. If it is an integer
 ** (a position), push it on the stack and return CAP_POSITION.
 */
get_onecapture :: fn(
    ms : ptr[mut MatchState],
    i : i32,
    s : string,
    e : string,
    cap : ptr[mut string]
) -> Result[int, Thrown] {
    not_ported("lstrlib.c's get_onecapture isn't ported")
}

/*
 ** Push the i-th capture on the stack.
 */
push_onecapture :: fn(ms : ptr[mut MatchState], i : i32, s : string, e : string) -> Result[void, Thrown] {
    not_ported("lstrlib.c's push_onecapture isn't ported")
}

push_captures :: fn(ms : ptr[mut MatchState], s : string, e : string) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's push_captures isn't ported")
}

/* check whether pattern has no special characters */
/**
 * Whether pattern p, l bytes, has none of SPECIALS, its '\0's included (strpbrk stops at each).
 *
 * @return 1 when it has none, 0 otherwise.
 */
nospecials :: fn(p : string, l : usize) -> i32 {
    upto : usize = 0
    bytes :: string_bytes(p)
    loop {
        if cstr_pbrk(bytes_string(bytes_from(bytes, upto)), SPECIALS) != -1 {
            return 0 // pattern has a special character
        }
        upto += cstr_len(bytes_string(bytes_from(bytes, upto))) + 1 // may have more after \0
    }
    while upto <= l
    return 1 // no special chars found
}

/*
 ** Prepare state for matches. These fields are not affected by each match.
 */
prepstate :: fn(ms : ptr[mut MatchState], L : ptr[mut lua_State], s : string, ls : usize, p : string, lp : usize) {
    not_ported("lstrlib.c's prepstate isn't ported")
}

/*
 ** (Re)prepare state for a match, setting fields that change during
 ** each match.
 */
reprepstate :: fn(ms : ptr[mut MatchState]) {
    not_ported("lstrlib.c's reprepstate isn't ported")
}

/**
 * string.find (find 1) and string.match (find 0) of argument 2 in argument 1 from position argument 3 (1 by default).
 * A find that's plain (argument 4 true) or has no special characters pushes the match's start and end positions, or
 * fail. Pattern matching raises "pattern matching is not ported yet" till L5.
 *
 * @return How many values were pushed.
 */
str_find_aux :: fn(L : ptr[mut lua_State], find : i32) -> Result[i32, Thrown] {
    ls : usize = 0
    lp : usize = 0
    s :: luaL_checklstring(L, 1, &ls)?
    p :: luaL_checklstring(L, 2, &lp)?
    init :: posrelatI(luaL_optinteger(L, 3, 1)?, ls) - 1
    if init > ls {
        // start after string's end?
        luaL_pushfail(L) // cannot find anything
        return .Ok(1)
    }
    // explicit request or no special characters?
    if find != 0 && (lua_toboolean(L, 4) != 0 || nospecials(p, lp) != 0) {
        // do a plain search
        s2 :: lmemfind(bytes_string(bytes_from(string_bytes(s), init)), ls - init, p, lp)
        if s2 != -1 {
            // Upstream: s2 - s, s2 being a pointer into s past init
            at :: init + cast[usize](s2)
            lua_pushinteger(L, cast[lua_Integer](at) + 1)
            lua_pushinteger(L, cast[lua_Integer](at + lp))
            return .Ok(2)
        }
    }
    else {
        // Upstream: the matcher's loop (MatchState, match, push_captures), ported in L5
        return patterns_not_ported(L)
    }
    luaL_pushfail(L) // not found
    return .Ok(1)
}

/** string.find(s, pattern [, init [, plain]]): str_find_aux's find. */
// Upstream: a lua_CFunction; its type is that function type's
str_find :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return str_find_aux(L, 1)
}

/** string.match(s, pattern [, init]): str_find_aux's match. */
// Upstream: a lua_CFunction; its type is that function type's
str_match :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return str_find_aux(L, 0)
}

// Upstream: a lua_CFunction; its type is that function type's
gmatch_aux :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's gmatch_aux isn't ported")
}

/** string.gmatch(s, pattern [, init]): raises "pattern matching is not ported yet" till L5. */
// Upstream: a lua_CFunction; its type is that function type's
gmatch :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return patterns_not_ported(L)
}

add_s :: fn(ms : ptr[mut MatchState], b : ptr[mut luaL_Buffer], s : string, e : string) -> Result[void, Thrown] {
    not_ported("lstrlib.c's add_s isn't ported")
}

/*
 ** Add the replacement value to the string buffer 'b'.
 ** Return true if the original string was changed. (Function calls and
 ** table indexing resulting in nil or false do not change the subject.)
 */
add_value :: fn(
    ms : ptr[mut MatchState],
    b : ptr[mut luaL_Buffer],
    s : string,
    e : string,
    tr : i32
) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's add_value isn't ported")
}

/** string.gsub(s, pattern, repl [, n]): raises "pattern matching is not ported yet" till L5. */
// Upstream: a lua_CFunction; its type is that function type's
str_gsub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return patterns_not_ported(L)
}

/* }====================================================== */

/*
 ** {======================================================
 ** STRING FORMAT
 ** =======================================================
 */

/*
 ** Hexadecimal floating-point formatter
 */

/* Upstream: sizeof(LUA_NUMBER_FRMLEN)/sizeof(char), LUA_NUMBER_FRMLEN being "" */
SIZELENMOD :: 1

/*
 ** Number of bits that goes into the first digit. It can be any value
 ** between 1 and 4; the following definition tries to align the number
 ** to nibble boundaries by making what is left after that first digit a
 ** multiple of 4.
 */
L_NBFD :: (53 - 1) % 4 + 1 // Upstream: l_floatatt(MANT_DIG), 53 for a double

/*
 ** Add integer part of 'x' to buffer and return new 'x'
 */
/**
 * Appends x's integer part, 0 to 15, as one lowercase hexadecimal digit.
 *
 * @param x From 0 to below 16.
 * @return What's left of x past its integer part, from 0 to below 1.
 */
// Upstream: writes buff[n]; appends to text here
adddigit :: fn(text : ptr[mut text_buffer.TextBuffer], x : lua_Number) -> lua_Number {
    dd :: l_floor(x) // get integer part from 'x'
    d :: cast[i32](dd)
    text_buffer.append_byte(text, cast[u8](if d < 10 { d + cast[i32]('0') } else { d - 10 + cast[i32]('a') })) // add to buffer
    return x - dd // return what is left
}

/**
 * Writes x as C's "%a" does, in lowercase: "0x1.8p+0", with as many hexadecimal digits as x needs; infinities and NaN
 * as "%.15g" writes them, zero as "0x0p+0" or "-0x0p+0".
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes are plenty.
 * @return How many bytes were written.
 */
num2straux :: fn(buff : mut u8[], x : lua_Number) -> i32 {
    // if 'inf' or 'NaN', format it like '%g'
    if x != x || x == math.infinity_64() || x == -math.infinity_64() {
        return lua_number2str(buff, 15, x)
    }
    else if x == 0 {
        /*
         * can be -0...
         * create "0" or "-0" followed by exponent
         */
        n :: lua_number2str(buff, 15, x)
        text := text_buffer.make(buff)
        text.count = cast[usize](n)
        text_buffer.append(&text, "x0p+0")
        lua_assert(!text.truncated)
        return cast[i32](text.count)
    }
    else {
        m, e := math.fraction_and_exponent(x) // 'x' fraction and exponent
        text := text_buffer.make(buff) // Upstream: n, the character count, is text.count
        if m < 0 {
            // is number negative?
            text_buffer.append_byte(&text, cast[u8]('-')) // add sign
            m = -m // make it positive
        }
        text_buffer.append(&text, "0x") // add "0x"
        m = adddigit(&text, m * cast[lua_Number](1 << L_NBFD)) // add first digit
        e -= L_NBFD // this digit goes before the radix point
        if m > 0 {
            // more digits?
            text_buffer.append_byte(&text, lua_getlocaledecpoint()) // add radix point
            loop {
                // add as many digits as needed
                m = adddigit(&text, m * 16)
            }
            while m > 0
        }
        // add exponent, as "p%+d"
        text_buffer.append_byte(&text, cast[u8]('p'))
        if e >= 0 {
            text_buffer.append_byte(&text, cast[u8]('+'))
        }
        text_buffer.append_signed(&text, cast[i64](e))
        lua_assert(!text.truncated)
        return cast[i32](text.count)
    }
}

/**
 * Writes x as hexadecimal for format fmt, upstream's own writer (luaconf's lua_number2strx when C99's printf isn't
 * used, as the reference build doesn't): fmt must be "%a" or "%A", with no flags, width or precision.
 *
 * @param buff Where the text goes, with no '\0' after it; sz (MAX_ITEM) bytes are plenty.
 * @param fmt The conversion, '%' then the specifier, '\0'-terminated if it's shorter than its bytes.
 * @return How many bytes were written; raises "modifiers for format '%a'/'%A' not implemented" for any other fmt.
 */
lua_number2strx :: fn(
    L : ptr[mut lua_State],
    buff : mut u8[],
    sz : u32,
    fmt : string,
    x : lua_Number
) -> Result[i32, Thrown] {
    n :: num2straux(buff, x)
    if cstr_at(fmt, SIZELENMOD) == cast[i32]('A') {
        // Bounds: num2straux wrote n bytes of buff
        runtime.assert(cast[usize](n) <= buff.count, "a bound upstream's callers keep")
        for i in 0..<cast[usize](n) {
            buff[i] = c_toupper(buff[i])
        }
    }
    else if cstr_at(fmt, SIZELENMOD) != cast[i32]('a') {
        return luaL_error(L, "modifiers for format '%%a'/'%%A' not implemented")
    }
    return .Ok(n)
}

/*
 ** Maximum size for items formatted with '%f'. This size is produced
 ** by format('%.99f', -maxfloat), and is equal to 99 + 3 ('-', '.',
 ** and '\0') + number of decimal digits to represent maxfloat (which
 ** is maximum exponent + 1). (99+3+1, adding some extra, 110)
 */
MAX_ITEMF :: 110 + 308 // Upstream: l_floatatt(MAX_10_EXP), 308 for a double

/*
 ** All formats except '%f' do not need that large limit.  The other
 ** float formats use exponents, so that they fit in the 99 limit for
 ** significant digits; 's' for large strings and 'q' add items directly
 ** to the buffer; all integer formats also fit in the 99 limit.  The
 ** worst case are floats: they may need 99 significant digits, plus
 ** '0x', '-', '.', 'e+XXXX', and '\0'. Adding some extra, 120.
 */
MAX_ITEM :: 120

/* valid flags in a format specification */

/* valid flags for a, A, e, E, f, F, g, and G conversions */
L_FMTFLAGSF :: "-+#0 "

/* valid flags for o, x, and X conversions */
L_FMTFLAGSX :: "-#0"

/* valid flags for d and i conversions */
L_FMTFLAGSI :: "-+0 "

/* valid flags for u conversions */
L_FMTFLAGSU :: "-0"

/* valid flags for c, p, and s conversions */
L_FMTFLAGSC :: "-"

/*
 ** Maximum size of each format specification (such as "%-099.99d"):
 ** Initial '%', flags (up to 5), width (2), period, precision (2),
 ** length modifier (8), conversion specifier, and final '\0', plus some
 ** extra.
 */
MAX_FORMAT :: 32

/*
 * The port's own l_sprintf for the conversions str_format makes: C's printf over one checked conversion specification
 * (checkformat has passed it), written with Hemera's formatting where it matches printf (floats' digits) and by hand
 * where it doesn't (flags, widths, integers' precision).
 */

/** A conversion specification, as C's printf reads it: "%[flags][width][.precision][length]conversion". */
CFormat :: struct {
    /** '-': pad on the right. */
    left : bool,
    /** '+': a sign on numbers either way. */
    plus : bool,
    /** ' ': a space where a non-negative number's sign would go, unless plus. */
    space : bool,
    /** '#': the alternate form (0x, 0X, a leading 0, the point, g's trailing zeros). */
    alt : bool,
    /** '0': pad numbers with zeros after their sign and prefix, unless left (and for integers, a precision). */
    zero : bool,
    /** The least number of bytes written, 0 when none is given. */
    width : usize,
    /** The precision, -1 when none is given. */
    precision : i32,
    /** The conversion specifier, its last byte. */
    conversion : u8,
}

/**
 * Reads a conversion specification.
 *
 * @param form '%' then flags, width, precision, a length modifier and the specifier, '\0'-terminated if it's shorter
 *     than its bytes; width and precision have at most 2 digits each (checkformat).
 */
parse_cformat :: fn(form : string) -> CFormat {
    cf : CFormat
    cf.precision = -1
    at : int = 1 // skip '%'
    loop {
        c :: cstr_at(form, at)
        if c == cast[i32]('-') {
            cf.left = true
        }
        else if c == cast[i32]('+') {
            cf.plus = true
        }
        else if c == cast[i32](' ') {
            cf.space = true
        }
        else if c == cast[i32]('#') {
            cf.alt = true
        }
        else if c == cast[i32]('0') {
            cf.zero = true
        }
        else {
            break
        }
        at += 1
    }
    loop {
        cf.width = cf.width * 10 + cast[usize](cstr_at(form, at) - cast[i32]('0'))
        at += 1
    }
    while c_isdigit(cstr_at(form, at))
    if cstr_at(form, at) == cast[i32]('.') {
        at += 1
        cf.precision = 0
        loop {
            cf.precision = cf.precision * 10 + (cstr_at(form, at) - cast[i32]('0'))
            at += 1
        }
        while c_isdigit(cstr_at(form, at))
    }
    // skip a length modifier ("ll" for integers)
    loop {
        at += 1
    }
    while c_isalpha(cstr_at(form, at)) && cstr_at(form, at + 1) != 0
    cf.conversion = cast[u8](cstr_at(form, at))
    return cf
}

/**
 * Appends prefix, zeros '0's, then body, padded to cf's width: with spaces after it for '-', with more zeros after the
 * prefix when zeropad, and with spaces before it otherwise.
 */
pad_item :: fn(
    text : ptr[mut text_buffer.TextBuffer],
    cf : ptr[CFormat],
    prefix : string,
    zeros : usize,
    body : string,
    zeropad : bool
) {
    length :: prefix.count + zeros + body.count
    padding :: if cf.width > length { cf.width - length } else { 0 }
    if !cf.left && !zeropad {
        for k in 0..<padding {
            text_buffer.append_byte(text, cast[u8](' '))
        }
    }
    text_buffer.append(text, prefix)
    if zeropad && !cf.left {
        for k in 0..<padding {
            text_buffer.append_byte(text, cast[u8]('0'))
        }
    }
    for k in 0..<zeros {
        text_buffer.append_byte(text, cast[u8]('0'))
    }
    text_buffer.append(text, body)
    if cf.left {
        for k in 0..<padding {
            text_buffer.append_byte(text, cast[u8](' '))
        }
    }
}

/**
 * Writes integer n as printf does for form's d, i, u, o, x or X conversion (with "ll", as a long long).
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes are enough for any width and precision.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf
l_sprintf_integer :: fn(buff : mut u8[], form : string, n : lua_Integer) -> i32 {
    cf := parse_cformat(form)
    conversion :: cf.conversion
    signed :: conversion == cast[u8]('d') || conversion == cast[u8]('i')
    negative :: signed && n < 0
    magnitude :: if negative { 0 - cast[u64](n) } else { cast[u64](n) }
    base : u64 = 10
    if conversion == cast[u8]('o') {
        base = 8
    }
    else if conversion == cast[u8]('x') || conversion == cast[u8]('X') {
        base = 16
    }
    digits_bytes : u8[24]
    digits := text_buffer.make(digits_bytes)
    if !(cf.precision == 0 && magnitude == 0) {
        // a precision of 0 writes no digits for 0
        text_buffer.append_unsigned(&digits, magnitude, base)
    }
    if conversion == cast[u8]('X') {
        for i in 0..<min(digits.count, digits_bytes.count) {
            digits_bytes[i] = c_toupper(digits_bytes[i])
        }
    }
    ndigits :: digits.count
    zeros : usize = 0
    if cf.precision > 0 && cast[usize](cf.precision) > ndigits {
        zeros = cast[usize](cf.precision) - ndigits
    }
    prefix := ""
    if negative {
        prefix = "-"
    }
    else if signed && cf.plus {
        prefix = "+"
    }
    else if signed && cf.space {
        prefix = " "
    }
    else if cf.alt && conversion == cast[u8]('o') {
        if zeros == 0 && (ndigits == 0 || digits_bytes[0] != cast[u8]('0')) {
            zeros = 1 // the alternate form starts with a 0
        }
    }
    else if cf.alt && magnitude != 0 && conversion == cast[u8]('x') {
        prefix = "0x"
    }
    else if cf.alt && magnitude != 0 && conversion == cast[u8]('X') {
        prefix = "0X"
    }
    text := text_buffer.make(buff)
    pad_item(&text, &cf, prefix, zeros, text_buffer.as_string(&digits), cf.zero && cf.precision < 0)
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/**
 * Writes float n as printf does for form's e, E, f, g or G conversion: the digits as Hemera's %{...} writes them (as
 * printf does, plan.md 2.7), the sign, flags and width by hand. Infinities are "inf", NaN "nan" ("INF", "NAN" for E
 * and G), padded with spaces even with '0'.
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEMF bytes are enough for any width and precision.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf; C libraries differ for NaN (MSVC's -nan(ind), glibc's -nan): a negative NaN is "-nan" here
l_sprintf_float :: fn(buff : mut u8[], form : string, n : lua_Number) -> i32 {
    cf := parse_cformat(form)
    negative :: math.sign_bit(n)
    magnitude :: if negative { -n } else { n }
    // Hemera's format for the digits: "%{[#].<precision>[kind]}"
    spec_bytes : u8[16]
    spec := text_buffer.make(spec_bytes)
    text_buffer.append(&spec, "%{")
    if cf.alt {
        text_buffer.append(&spec, "#")
    }
    text_buffer.append(&spec, ".")
    text_buffer.append_signed(&spec, cast[i64](if cf.precision < 0 { 6 } else { cf.precision }))
    if cf.conversion != cast[u8]('f') {
        text_buffer.append_byte(&spec, cf.conversion)
    }
    text_buffer.append(&spec, "}")
    body_bytes : u8[MAX_ITEMF]
    body := text_buffer.make(body_bytes)
    text_buffer.append_format(&body, text_buffer.as_string(&spec), magnitude)
    prefix := ""
    if negative {
        prefix = "-"
    }
    else if cf.plus {
        prefix = "+"
    }
    else if cf.space {
        prefix = " "
    }
    finite :: magnitude == magnitude && magnitude != math.infinity_64()
    text := text_buffer.make(buff)
    pad_item(&text, &cf, prefix, 0, text_buffer.as_string(&body), cf.zero && finite)
    lua_assert(!text.truncated && !body.truncated)
    return cast[i32](text.count)
}

/**
 * Writes s as printf does for form's s conversion (or c, with s its one byte): at most precision bytes of it, padded to
 * the width with spaces, on the right for '-'.
 *
 * @param s The text, all of it written: callers give one with no '\0' in it.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf
l_sprintf_string :: fn(buff : mut u8[], form : string, s : string) -> i32 {
    cf := parse_cformat(form)
    body := s
    bytes :: string_bytes(s)
    if cf.precision >= 0 {
        keep :: cast[usize](cf.precision)
        if keep < bytes.count {
            body = bytes_string(bytes[..<keep])
        }
    }
    text := text_buffer.make(buff)
    pad_item(&text, &cf, "", 0, body, false)
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/**
 * Adds s, len bytes, to b as a Lua string literal: in double quotes, with '"', '\\' and newline escaped by a '\\', and
 * other control characters as decimal escapes ("\9", or "\009" before a digit).
 */
addquoted :: fn(b : ptr[mut luaL_Buffer], s : string, len : usize) -> Result[void, Thrown] {
    luaL_addchar(b, cast[u8]('"'))?
    // Upstream: the pointer s, moved along; an index here
    for i in 0..<len {
        c :: cstr_at(s, cast[int](i))
        if c == cast[i32]('"') || c == cast[i32]('\\') || c == cast[i32]('\n') {
            luaL_addchar(b, cast[u8]('\\'))?
            luaL_addchar(b, cast[u8](c))?
        }
        else if c_iscntrl(c) {
            buff_bytes : u8[10]
            buff := text_buffer.make(buff_bytes)
            text_buffer.append_byte(&buff, cast[u8]('\\'))
            if !c_isdigit(cstr_at(s, cast[int](i) + 1)) {
                text_buffer.append_signed(&buff, cast[i64](c)) // "\\%d"
            }
            else {
                text_buffer.append_signed(&buff, cast[i64](c), 10, 3) // "\\%03d"
            }
            luaL_addstring(b, text_buffer.as_string(&buff))?
        }
        else {
            luaL_addchar(b, cast[u8](c))?
        }
    }
    luaL_addchar(b, cast[u8]('"'))?
    return .Ok
}

/*
 ** Serialize a floating-point number in such a way that it can be
 ** scanned back by Lua. Use hexadecimal format for "common" numbers
 ** (to preserve precision); inf, -inf, and NaN are handled separately.
 ** (NaN cannot be expressed as a numeral, so we write '(0/0)' for it.)
 */
/**
 * Writes float n so Lua reads it back as the same value: hexadecimal ("0x1.8p+0"), or "1e9999", "-1e9999", "(0/0)".
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes.
 * @return How many bytes were written.
 */
quotefloat :: fn(L : ptr[mut lua_State], buff : mut u8[], n : lua_Number) -> Result[i32, Thrown] {
    s := "" // for the fixed representations
    if n == math.infinity_64() {
        // inf?
        s = "1e9999"
    }
    else if n == -math.infinity_64() {
        // -inf?
        s = "-1e9999"
    }
    else if n != n {
        // NaN?
        s = "(0/0)"
    }
    else {
        // format number as hexadecimal
        nb :: lua_number2strx(L, buff, MAX_ITEM, "%a", n)?
        /*
         * ensures that 'buff' string uses a dot as the radix character
         * Upstream: no C locale, so the point is always '.' already (lua_getlocaledecpoint)
         */
        return .Ok(nb)
    }
    // for the fixed representations
    text := text_buffer.make(buff)
    text_buffer.append(&text, s)
    return .Ok(cast[i32](text.count))
}

/**
 * Adds argument arg to b as a literal Lua reads back as the same value (string.format's %q): a quoted string, an
 * integer (math.mininteger in hexadecimal), a float as quotefloat writes it, nil, true or false. Raises "value has no
 * literal form" for any other type.
 */
addliteral :: fn(L : ptr[mut lua_State], b : ptr[mut luaL_Buffer], arg : i32) -> Result[void, Thrown] {
    t :: lua_type(L, arg)
    // Upstream: a switch on lua_type
    if t == LUA_TSTRING {
        len : usize = 0
        s :: lua_tolstring(L, arg, &len)? or_else ""
        addquoted(b, s, len)?
    }
    else if t == LUA_TNUMBER {
        buff :: luaL_prepbuffsize(b, MAX_ITEM)?
        nb : i32 = 0
        if lua_isinteger(L, arg) == 0 {
            // float?
            nb = quotefloat(L, buff, lua_tonumber(L, arg))?
        }
        else {
            // integers
            n :: lua_tointeger(L, arg)
            text := text_buffer.make(buff)
            if n == LUA_MININTEGER {
                // corner case?
                text_buffer.append(&text, "0x") // use hex
                text_buffer.append_unsigned(&text, cast[u64](n), 16)
            }
            else {
                text_buffer.append_signed(&text, n) // else use default format
            }
            nb = cast[i32](text.count)
        }
        luaL_addsize(b, cast[usize](nb))
    }
    else if t == LUA_TNIL || t == LUA_TBOOLEAN {
        len : usize = 0
        luaL_tolstring(L, arg, &len)?
        luaL_addvalue(b)?
    }
    else {
        luaL_argerror(L, arg, "value has no literal form")?
    }
    return .Ok
}

/**
 * The index past at most 2 digits starting at index at of s.
 */
// Upstream: takes and gives pointers; indexes here
get2digits :: fn(s : string, at : int) -> int {
    i := at
    if c_isdigit(cstr_at(s, i)) {
        i += 1
        if c_isdigit(cstr_at(s, i)) {
            i += 1 // (2 digits at most)
        }
    }
    return i
}

/*
 ** Check whether a conversion specification is valid. When called,
 ** first character in 'form' must be '%' and last character must
 ** be a valid conversion specifier. 'flags' are the accepted flags;
 ** 'precision' signals whether to accept a precision.
 */
/**
 * Raises "invalid conversion specification: '<form>'" unless form is '%', flags from flags, a width of at most 2 digits
 * not starting with '0', when precision is 1 a '.' and at most 2 digits, then a letter.
 *
 * @param form '\0'-terminated if it's shorter than its bytes.
 */
checkformat :: fn(L : ptr[mut lua_State], form : string, flags : string, precision : i32) -> Result[void, Thrown] {
    spec : int = 1 // skip '%'
    spec += cast[int](c_strspn(form, cast[usize](spec), flags)) // skip flags
    if cstr_at(form, spec) != cast[i32]('0') {
        // a width cannot start with '0'
        spec = get2digits(form, spec) // skip width
        if cstr_at(form, spec) == cast[i32]('.') && precision != 0 {
            spec += 1
            spec = get2digits(form, spec) // skip precision
        }
    }
    if !c_isalpha(cstr_at(form, spec)) {
        // did not go to the end?
        luaL_error(L, "invalid conversion specification: '%s'", form)?
    }
    return .Ok
}

/*
 ** Get a conversion specification and copy it to 'form'.
 ** Return the address of its last character.
 */
/**
 * Copies the conversion specification at index at of strfrmt (just past its '%') into form, as '%' and the
 * specification, '\0'-terminated. Raises "invalid format (too long)" when it doesn't fit.
 *
 * @return The index of its last byte, the specifier, in strfrmt (strfrmt's count for a '%' at its end).
 */
// Upstream: takes and gives pointers into the format; indexes here
getformat :: fn(
    L : ptr[mut lua_State],
    strfrmt : string,
    at : usize,
    form : ptr[mut u8[MAX_FORMAT]]
) -> Result[usize, Thrown] {
    // spans flags, width, and precision ('0' is included as a flag)
    len := c_strspn(strfrmt, at, "-+#0 123456789.") // L_FMTFLAGSF "123456789."
    len += 1 // adds following character (should be the specifier)
    // still needs space for '%', '\0', plus a length modifier
    if len >= MAX_FORMAT - 10 {
        luaL_error(L, "invalid format (too long)")?
        return .Ok(0)
    }
    form[0] = cast[u8]('%')
    for i in 0..<len {
        form[i + 1] = cast[u8](cstr_at(strfrmt, cast[int](at + i)))
    }
    form[len + 1] = 0
    return .Ok(at + len - 1)
}

/*
 ** add length modifier into formats
 */
/** Puts lenmod before form's last byte, the specifier, keeping form '\0'-terminated. */
addlenmod :: fn(form : ptr[mut u8[MAX_FORMAT]], lenmod : string) {
    l :: cstr_len(bytes_string(form^[..]))
    lm :: lenmod.count
    // Bounds: getformat leaves room for a length modifier
    if l < 1 || l >= MAX_FORMAT || lm >= MAX_FORMAT - l {
        abort_state("a format specification past its buffer")
    }
    spec :: form[l - 1]
    // Upstream: strcpy(form + l - 1, lenmod), then the specifier and '\0' after it
    mod :: string_bytes(lenmod)
    for i in 0..<mod.count {
        at :: l - 1 + i
        if at < MAX_FORMAT {
            form[at] = mod[i]
        }
    }
    end :: l + lm
    if end >= 1 && end < MAX_FORMAT {
        form[end - 1] = spec
        form[end] = 0
    }
}

/**
 * string.format(fmt, ...): fmt with each conversion replaced by the next argument formatted as C's printf would,
 * plus %q (a Lua literal) and %s of any value (through __tostring). Raises upstream's errors for bad conversions,
 * missing arguments, and arguments of the wrong type.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_format :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    top :: lua_gettop(L)
    arg : i32 = 1
    sfl : usize = 0
    strfrmt :: luaL_checklstring(L, arg, &sfl)?
    // Upstream: the pointer strfrmt, moved along to strfrmt_end; an index from 0 to sfl here
    at : usize = 0
    flags := ""
    b : luaL_Buffer
    luaL_buffinit(L, &b)
    loop {
        if cstr_at(strfrmt, cast[int](at)) != cast[i32](L_ESC) {
            luaL_addchar(&b, cast[u8](cstr_at(strfrmt, cast[int](at))))?
            at += 1
        }
        else if cstr_at(strfrmt, cast[int](at + 1)) == cast[i32](L_ESC) {
            at += 1
            luaL_addchar(&b, cast[u8](L_ESC))? // %%
            at += 1
        }
        else {
            // format item
            at += 1
            form : u8[MAX_FORMAT] // to store the format ('%...')
            maxitem : u32 = MAX_ITEM // maximum length for the result
            buff := luaL_prepbuffsize(&b, cast[usize](maxitem))? // to put result
            nb : i32 = 0 // number of bytes in result
            arg += 1
            if arg > top {
                return luaL_argerror(L, arg, "no value")
            }
            at = getformat(L, strfrmt, at, &form)?
            conversion :: cast[char](cstr_at(strfrmt, cast[int](at)))
            at += 1
            switch conversion {
                case 'c':
                    checkformat(L, cstr_string(form), L_FMTFLAGSC, 0)?
                    c : u8[1]
                    c[0] = cast[u8](cast[i32](luaL_checkinteger(L, arg)?) & 0xFF)
                    nb = l_sprintf_string(buff, cstr_string(form), bytes_string(c))
                case 'd', 'i', 'u', 'o', 'x', 'X':
                    // Upstream: the flags set in each case, then goto intcase
                    if conversion == 'd' || conversion == 'i' {
                        flags = L_FMTFLAGSI
                    }
                    else if conversion == 'u' {
                        flags = L_FMTFLAGSU
                    }
                    else {
                        flags = L_FMTFLAGSX
                    }
                    n :: luaL_checkinteger(L, arg)?
                    checkformat(L, cstr_string(form), flags, 1)?
                    addlenmod(&form, "ll") // LUA_INTEGER_FRMLEN
                    nb = l_sprintf_integer(buff, cstr_string(form), n)
                case 'a', 'A':
                    checkformat(L, cstr_string(form), L_FMTFLAGSF, 1)?
                    addlenmod(&form, "") // LUA_NUMBER_FRMLEN
                    nb = lua_number2strx(L, buff, maxitem, cstr_string(form), luaL_checknumber(L, arg)?)?
                case 'f', 'e', 'E', 'g', 'G':
                    if conversion == 'f' {
                        maxitem = MAX_ITEMF // extra space for '%f'
                        buff = luaL_prepbuffsize(&b, cast[usize](maxitem))?
                    }
                    n :: luaL_checknumber(L, arg)?
                    checkformat(L, cstr_string(form), L_FMTFLAGSF, 1)?
                    addlenmod(&form, "") // LUA_NUMBER_FRMLEN
                    nb = l_sprintf_float(buff, cstr_string(form), n)
                case 'p':
                    p :: lua_topointer(L, arg)
                    checkformat(L, cstr_string(form), L_FMTFLAGSC, 0)?
                    if p == null {
                        // avoid calling 'printf' with argument NULL
                        nb = l_sprintf_string(buff, cstr_string(form), "(null)") // format it as a string
                    }
                    else {
                        // Upstream: C's "%p", which each C library writes its own way; lua_pointer2str's, as tostring
                        pbuff : u8[LUA_N2SBUFFSZ]
                        len :: lua_pointer2str(pbuff, p)
                        nb = l_sprintf_string(buff, cstr_string(form), buffstring(pbuff, len))
                    }
                case 'q':
                    if form[2] != 0 {
                        // modifiers?
                        return luaL_error(L, "specifier '%%q' cannot have modifiers")
                    }
                    addliteral(L, &b, arg)?
                case 's':
                    l : usize = 0
                    s :: luaL_tolstring(L, arg, &l)?
                    if form[2] == 0 {
                        // no modifiers?
                        luaL_addvalue(&b)? // keep entire string
                    }
                    else {
                        luaL_argcheck(L, l == cstr_len(s), arg, "string contains zeros")?
                        checkformat(L, cstr_string(form), L_FMTFLAGSC, 1)?
                        if cstr_chr(cstr_string(form), cast[u8]('.')) == -1 && l >= 100 {
                            // no precision and string is too long to be formatted
                            luaL_addvalue(&b)? // keep entire string
                        }
                        else {
                            // format the string into 'buff'
                            nb = l_sprintf_string(buff, cstr_string(form), s)
                            lua_pop(L, 1)? // remove result from 'luaL_tolstring'
                        }
                    }
                case _:
                    // also treat cases 'pnLlh'
                    return luaL_error(L, "invalid conversion '%s' to 'format'", cstr_string(form))
            }
            lua_assert(cast[u32](nb) < maxitem)
            luaL_addsize(&b, cast[usize](nb))
        }
    }
    while at < sfl
    luaL_pushresult(&b)?
    return .Ok(1)
}

/* }====================================================== */

/*
 ** {======================================================
 ** PACK/UNPACK
 ** =======================================================
 */

/** The error pack, packsize and unpack raise till they're ported (L5). */
// Upstream: string packing is ported later (L5); till then it raises rather than ending the program
packing_not_ported :: fn(L : ptr[mut lua_State], what : string) -> Result[i32, Thrown] {
    return luaL_error(L, "'string.%s' is not ported yet", what)
}

/*
 ** Read an integer numeral from string 'fmt' or return 'df' if
 ** there is no numeral
 */
digit :: fn(c : i32) -> i32 {
    not_ported("lstrlib.c's digit isn't ported")
}

getnum :: fn(fmt : ptr[mut string], df : usize) -> usize {
    not_ported("lstrlib.c's getnum isn't ported")
}

/*
 ** Read an integer numeral and raises an error if it is larger
 ** than the maximum size of integers.
 */
getnumlimit :: fn(h : ptr[mut Header], fmt : ptr[mut string], df : usize) -> Result[u32, Thrown] {
    not_ported("lstrlib.c's getnumlimit isn't ported")
}

/*
 ** Initialize Header
 */
initheader :: fn(L : ptr[mut lua_State], h : ptr[mut Header]) {
    not_ported("lstrlib.c's initheader isn't ported")
}

/*
 ** Read and classify next option. 'size' is filled with option's size.
 */
getoption :: fn(h : ptr[mut Header], fmt : ptr[mut string], size : ptr[mut usize]) -> Result[KOption, Thrown] {
    not_ported("lstrlib.c's getoption isn't ported")
}

/*
 ** Read, classify, and fill other details about the next option.
 ** 'psize' is filled with option's size, 'notoalign' with its
 ** alignment requirements.
 ** Local variable 'size' gets the size to be aligned. (Kpadal option
 ** always gets its full alignment, other options are limited by
 ** the maximum alignment ('maxalign'). Kchar option needs no alignment
 ** despite its size.
 */
getdetails :: fn(
    h : ptr[mut Header],
    totalsize : usize,
    fmt : ptr[mut string],
    psize : ptr[mut usize],
    ntoalign : ptr[mut u32]
) -> Result[KOption, Thrown] {
    not_ported("lstrlib.c's getdetails isn't ported")
}

/*
 ** Pack integer 'n' with 'size' bytes and 'islittle' endianness.
 ** The final 'if' handles the case when 'size' is larger than
 ** the size of a Lua integer, correcting the extra sign-extension
 ** bytes if necessary (by default they would be zeros).
 */
packint :: fn(
    b : ptr[mut luaL_Buffer],
    n : lua_Unsigned,
    islittle : i32,
    size : u32,
    neg : i32
) -> Result[void, Thrown] {
    not_ported("lstrlib.c's packint isn't ported")
}

/*
 ** Copy 'size' bytes from 'src' to 'dest', correcting endianness if
 ** given 'islittle' is different from native endianness.
 */
copywithendian :: fn(dest : mut u8[], src : string, size : u32, islittle : i32) {
    not_ported("lstrlib.c's copywithendian isn't ported")
}

/** string.pack(fmt, ...): raises "'string.pack' is not ported yet" till L5. */
// Upstream: a lua_CFunction; its type is that function type's
str_pack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return packing_not_ported(L, "pack")
}

/** string.packsize(fmt): raises "'string.packsize' is not ported yet" till L5. */
// Upstream: a lua_CFunction; its type is that function type's
str_packsize :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return packing_not_ported(L, "packsize")
}

/*
 ** Unpack an integer with 'size' bytes and 'islittle' endianness.
 ** If size is smaller than the size of a Lua integer and integer
 ** is signed, must do sign extension (propagating the sign to the
 ** higher bits); if size is larger than the size of a Lua integer,
 ** it must check the unread bytes to see whether they do not cause an
 ** overflow.
 */
unpackint :: fn(
    L : ptr[mut lua_State],
    str : string,
    islittle : i32,
    size : i32,
    issigned : i32
) -> Result[lua_Integer, Thrown] {
    not_ported("lstrlib.c's unpackint isn't ported")
}

/** string.unpack(fmt, s [, pos]): raises "'string.unpack' is not ported yet" till L5. */
// Upstream: a lua_CFunction; its type is that function type's
str_unpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return packing_not_ported(L, "unpack")
}

/* }====================================================== */

/**
 * Makes the metatable every string shares: stringmetamethods, with __index the string library, which is on top and
 * stays there.
 */
createmetatable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    // table to be metatable for strings
    luaL_newlibtable(L, stringmetamethods)?
    luaL_setfuncs(L, stringmetamethods, 0)?
    lua_pushliteral(L, "")? // dummy string
    lua_pushvalue(L, -2) // copy table
    lua_setmetatable(L, -2)? // set table as metatable for strings
    lua_pop(L, 1)? // pop dummy string
    lua_pushvalue(L, -2) // get string library
    lua_setfield(L, -2, "__index")? // metatable.__index = string
    lua_pop(L, 1)? // pop metatable
    return .Ok
}

/*
 ** Open string library
 */
/** Opens the string library: pushes its table, and makes it strings' metatable's __index. */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_string :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, strlib)?
    createmetatable(L)?
    return .Ok(1)
}
