package lua

import compiler from "base:compiler"
import testing from "std:testing"

/*
 * lobject.c's functions that need a lua_State (and ldebug.c's luaG_runerror, luaG_addinfo, lvm.c's luaV_idiv and
 * luaV_mod, which raise through it), against upstream's behavior.
 */

/** A new state over the context's allocator, or null when there's no memory. */
open_lobject_state :: fn() -> ptr[mut lua_State]? {
    return lua_newstate(context.allocator, 0x2545F491)
}

/** Closes a test's state. */
close_lobject_state :: fn(L : ptr[mut lua_State]) {
    lua_close(L)
}

/** The text of the string on L's stack's top. */
lobject_top_text :: fn(L : ptr[mut lua_State]) -> string {
    return bytes_string(getstr(tsvalue(s2v(L, L.top.p - 1))))
}

/** Checks what luaO_pushfstring gave, and that it's the string pushed; pops it. */
expect_pushed :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    result #escaping : Result[string, Thrown],
    expected : string,
    why : string
) {
    held := result
    match compiler.take(&held) {
        case Ok(text) => {
            testing.expect_eq(t, text, expected, why)
            testing.expect_eq(t, lobject_top_text(L), expected, why)
            L.top.p -= 1
        }
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, why)
        }
    }
}

formats_with_upstreams_conversions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    expect_pushed(t, L, luaO_pushfstring(L, "plain"), "plain", "no conversions")
    expect_pushed(t, L, luaO_pushfstring(L, ""), "", "empty")
    expect_pushed(t, L, luaO_pushfstring(L, "%s and %d", "abc", 42), "abc and 42", "%%s and %%d")
    expect_pushed(t, L, luaO_pushfstring(L, "%d", -7), "-7", "a negative int")
    expect_pushed(t, L, luaO_pushfstring(L, "%I", LUA_MININTEGER), "-9223372036854775808", "%%I takes a lua_Integer")
    expect_pushed(t, L, luaO_pushfstring(L, "%f", 1.0), "1.0", "%%f writes floats as Lua does")
    expect_pushed(t, L, luaO_pushfstring(L, "%f", 0.1), "0.1", "with 15 digits when they read back")
    expect_pushed(t, L, luaO_pushfstring(L, "%c%c", 65, 66), "AB", "%%c takes an int as a byte")
    expect_pushed(t, L, luaO_pushfstring(L, "%U", 0x20AC), "\u{20AC}", "%%U writes UTF-8")
    expect_pushed(t, L, luaO_pushfstring(L, "100%%"), "100%", "%%%% is a %%")
    expect_pushed(t, L, luaO_pushfstring(L, "%x%y"), "%x%y", "an unknown conversion is kept, and takes no argument")
    expect_pushed(t, L, luaO_pushfstring(L, "end%"), "end%", "a %% at the end is kept")
    nothing : string? = null
    expect_pushed(t, L, luaO_pushfstring(L, "<%s>", nothing), "<(null)>", "a null string, as upstream's NULL")
    close_lobject_state(L)
    return .Ok
}

grows_past_its_space #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    storage : u8[600]
    for i in 0..<storage.count {
        storage[i] = cast[u8]('a') + cast[u8](i % 26)
    }
    long := bytes_string(storage)
    // BUFVFS is 219 bytes: a longer result moves to a block of its own, and twice
    match luaO_pushfstring(L, "[%s|%s]", long, long) {
        case Ok(text) => {
            testing.expect_eq(t, text.count, 1203, "every byte is kept")
            testing.expect(t, text.count == 1203 && text[0] == '[' && text[601] == '|' && text[1202] == ']', "in order")
            L.top.p -= 1
        }
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "a long result is made")
        }
    }
    close_lobject_state(L)
    return .Ok
}

/** The first n bytes of buff as a string; ends the program when buff is shorter. */
filled :: fn(buff : u8[], n : usize) -> string {
    if n > buff.count {
        abort_state("filled past its buffer")
    }
    return bytes_string(buff[..<n])
}

/** Writes count copies of text into into, from at, moving at past them; ends the program past into's end. */
put_repeated :: fn(into : mut u8[], at : ptr[mut usize], text : string, count : usize) {
    bytes :: string_bytes(text)
    for k in 0..<count {
        for b in bytes {
            if at^ >= into.count {
                abort_state("put_repeated past its buffer")
            }
            into[at^] = b
            at^ += 1
        }
    }
}

/** %s takes a string up to its first '\0', as C's strlen: upstream's "%s|" of "a\0b" is "a|". */
stops_strings_at_a_zero #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    expect_pushed(t, L, luaO_pushfstring(L, "%s|", "a\0b"), "a|", "up to the zero")
    expect_pushed(t, L, luaO_pushfstring(L, "<%s>", "\0"), "<>", "a zero first: nothing")
    close_lobject_state(L)
    return .Ok
}

/** %d takes a C int: its extremes, and strings.lua's 2^14 and -2^15, as upstream's C writes them. */
writes_ints_to_their_extremes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    expect_pushed(
        t,
        L,
        luaO_pushfstring(L, "%d|%d|%d|%d", cast[i32](2147483647), cast[i32](-2147483648), 1 << 14, -(1 << 15)),
        "2147483647|-2147483648|16384|-32768",
        "INT_MAX, INT_MIN, 2^14 and -2^15"
    )
    close_lobject_state(L)
    return .Ok
}

/**
 * Results around BUFVFS (219 bytes), where luaO_pushvfstring moves from its space to a block: a %s of 217 to 220 and
 * 438 and 439 bytes, alone and with a number after it, and strings.lua's placements of %d across the boundary. Upstream
 * gives each text whole (checked against 5.5.1's C).
 */
builds_across_its_space #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    testing.expect_eq(t, BUFVFS, 219, "LUA_IDSIZE + LUA_N2SBUFFSZ + 95")
    sizes :: usize.[217, 218, 219, 220, 438, 439]
    for size in sizes {
        text : u8[500]
        n : usize = 0
        put_repeated(text, &n, "a", size)
        s :: filled(text, n)
        expect_pushed(t, L, luaO_pushfstring(L, "%s", s), s, "a %%s alone, whole")
        put_repeated(text, &n, "12345", 1)
        expect_pushed(t, L, luaO_pushfstring(L, "%s%d", s, 12345), filled(text, n), "and a number after it")
    }
    // strings.lua: rep("ab", blen) .. "%d" .. rep("d", blen / 2), rep("c", BUFVFS - 2) .. "%d", "%d" .. rep("cd", blen)
    fmt : u8[1000]
    want : u8[1000]
    f : usize = 0
    w : usize = 0
    put_repeated(fmt, &f, "ab", BUFVFS)
    put_repeated(fmt, &f, "%d", 1)
    put_repeated(fmt, &f, "d", BUFVFS / 2)
    put_repeated(want, &w, "ab", BUFVFS)
    put_repeated(want, &w, "-32768", 1)
    put_repeated(want, &w, "d", BUFVFS / 2)
    expect_pushed(t, L, luaO_pushfstring(L, filled(fmt, f), -(1 << 15)), filled(want, w), "past it")
    f = 0
    w = 0
    put_repeated(fmt, &f, "c", BUFVFS - 2)
    put_repeated(fmt, &f, "%d", 1)
    put_repeated(want, &w, "c", BUFVFS - 2)
    put_repeated(want, &w, "16384", 1)
    expect_pushed(t, L, luaO_pushfstring(L, filled(fmt, f), 1 << 14), filled(want, w), "across it")
    f = 0
    w = 0
    put_repeated(fmt, &f, "%d", 1)
    put_repeated(fmt, &f, "cd", BUFVFS)
    put_repeated(want, &w, "16384", 1)
    put_repeated(want, &w, "cd", BUFVFS)
    expect_pushed(t, L, luaO_pushfstring(L, filled(fmt, f), 1 << 14), filled(want, w), "before it")
    close_lobject_state(L)
    return .Ok
}

/**
 * %p writes a pointer as lua_pointer2str does (C's "%p" upstream, whose text each C library chooses), wherever it
 * falls: strings.lua's rep("a", blen - 1) .. "%p" .. rep("cd", blen) and rep("%%", 3 * blen) .. "%p" .. rep("%%",
 * 2 * blen), with BUFVFS for blen.
 */
writes_pointers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    p :: cast[rawptr](L)
    bf : u8[LUA_N2SBUFFSZ]
    len :: lua_pointer2str(bf, p)
    ptext :: buffstring(bf, len)
    testing.expect(t, len > 0, "a pointer has some text")
    expect_pushed(t, L, luaO_pushfstring(L, "%p", p), ptext, "alone")
    fmt : u8[2400]
    want : u8[2400]
    f : usize = 0
    w : usize = 0
    put_repeated(fmt, &f, "a", BUFVFS - 1)
    put_repeated(fmt, &f, "%p", 1)
    put_repeated(fmt, &f, "cd", BUFVFS)
    put_repeated(want, &w, "a", BUFVFS - 1)
    put_repeated(want, &w, ptext, 1)
    put_repeated(want, &w, "cd", BUFVFS)
    expect_pushed(t, L, luaO_pushfstring(L, filled(fmt, f), p), filled(want, w), "across BUFVFS")
    f = 0
    w = 0
    put_repeated(fmt, &f, "%%", 3 * BUFVFS)
    put_repeated(fmt, &f, "%p", 1)
    put_repeated(fmt, &f, "%%", 2 * BUFVFS)
    put_repeated(want, &w, "%", 3 * BUFVFS)
    put_repeated(want, &w, ptext, 1)
    put_repeated(want, &w, "%", 2 * BUFVFS)
    expect_pushed(t, L, luaO_pushfstring(L, filled(fmt, f), p), filled(want, w), "among %%%%s")
    close_lobject_state(L)
    return .Ok
}

writes_numbers_as_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    o : TValue
    setfltvalue(&o, 1e15)
    match luaO_tostring(L, &o) {
        case Ok => {
            testing.expect(t, ttisstring(&o), "the number is replaced by a string")
            if ttisstring(&o) {
                testing.expect_eq(t, bytes_string(getstr(tsvalue(&o))), "1e+15", "its text")
            }
        }
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "luaO_tostring")
        }
    }
    close_lobject_state(L)
    return .Ok
}

/** A Pfunc raising "bad thing 7" through luaG_runerror. */
raise_runerror :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    return .Error(luaG_runerror(L, "bad %s %d", "thing", 7))
}

/** A Pfunc doing 1 // 0 on integers. */
raise_idiv_by_zero :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    luaV_idiv(L, 1, 0)?
    return .Ok
}

/** A Pfunc doing 1 % 0 on integers. */
raise_mod_by_zero :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    luaV_mod(L, 1, 0)?
    return .Ok
}

/** A Pfunc raising nil as its error object through luaG_errormsg, with no error handler. */
raise_nil :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    setnilvalue(s2v(L, L.top.p))
    L.top.p += 1
    return .Error(luaG_errormsg(L))
}

/*
 * luaG_errormsg with an error handler (L.errfunc) calls it through luaD_callnoyield, still a stub: that path is left
 * for when ldo's calls are ported.
 */
replaces_a_nil_error_object #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    top := L.top.p
    testing.expect_eq(t, L.errfunc, 0, "no error handler")
    testing.expect_eq(t, luaD_rawrunprotected(L, raise_nil, null), LUA_ERRRUN, "luaG_errormsg raises LUA_ERRRUN")
    testing.expect_eq(t, L.top.p, top + 1, "with one error object")
    testing.expect_eq(t, lobject_top_text(L), "<no error object>", "upstream's text for a nil one")
    L.top.p = top
    close_lobject_state(L)
    return .Ok
}

raises_runtime_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    top := L.top.p
    // No Lua function is running, so no "source:line: " is added
    testing.expect_eq(t, luaD_rawrunprotected(L, raise_runerror, null), LUA_ERRRUN, "luaG_runerror raises LUA_ERRRUN")
    testing.expect_eq(t, lobject_top_text(L), "bad thing 7", "with its message formatted")
    L.top.p = top
    testing.expect_eq(t, luaD_rawrunprotected(L, raise_idiv_by_zero, null), LUA_ERRRUN, "// by 0 raises")
    testing.expect_eq(t, lobject_top_text(L), "attempt to divide by zero", "upstream's message")
    L.top.p = top
    testing.expect_eq(t, luaD_rawrunprotected(L, raise_mod_by_zero, null), LUA_ERRRUN, "%% by 0 raises")
    testing.expect_eq(t, lobject_top_text(L), "attempt to perform 'n%0'", "upstream's message, its %%%% a %%")
    L.top.p = top
    close_lobject_state(L)
    return .Ok
}

adds_source_and_line #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := testing.require_some(t, open_lobject_state(), "a state")?
    expect_pushed(t, L, luaG_addinfo(L, "oops", null, 3), "?:?: oops", "no source: ?:?:")
    match luaS_newlstr(L, "=stdin", 6) {
        case Ok(
            source
        ) => expect_pushed(t, L, luaG_addinfo(L, "oops", source, 3), "stdin:3: oops", "the chunk's name and the line")
        case Error(thrown) => {
            Thrown_release(thrown)
            testing.fail(t, "a source string")
        }
    }
    close_lobject_state(L)
    return .Ok
}
