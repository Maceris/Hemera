package lua

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/*
 * What the lexer, parser, code generator and listing tests compile chunks with: luaD_protectedparser over a reader of
 * the chunk's text, so they all parse as lua_load does.
 */

/** A chunk's text for read_chunk, given whole on the first read. */
ChunkText :: struct {
    text : string,
    given : bool,
}

/** A lua_Reader over a ChunkText: its text, then the end. */
read_chunk :: fn(L : ptr[mut lua_State], ud : rawptr, sz : ptr[mut usize]) -> Result[string, Thrown] #unrestricted {
    chunk := cast[ptr[mut ChunkText]](ud)
    if chunk.given {
        sz^ = 0
        return .Ok("")
    }
    chunk.given = true
    sz^ = chunk.text.count
    return .Ok(chunk.text)
}

/**
 * Enters L's state's core (lua_lock) unless a test is in it already, as the API enters it; leave_core leaves it again.
 * Only the test build counts the lock (ltests.hsc): a test calling the core's own functions holds it as the API
 * would, so a C function or reader the core calls can leave it and come back, as the test build checks.
 *
 * @return Whether it entered, to give leave_core; always false outside the test build.
 */
enter_core :: fn(L : ptr[mut lua_State]) -> bool {
    if !LUA_TESTS || bit_cast[ptr[mut i32]](getlock(L).plock)^ != 0 {
        return false
    }
    lua_lock(L)
    return true
}

/** Leaves the core when entered, enter_core's result, is true (lua_unlock). */
leave_core :: fn(L : ptr[mut lua_State], entered : bool) {
    if entered {
        lua_unlock(L)
    }
}

/**
 * Compiles text as a chunk named name through luaD_protectedparser: on LUA_OK its closure is pushed, else the error's
 * message, and the status is returned (LUA_ERRSYNTAX, LUA_ERRMEM; LUA_ERRRUN for "C stack overflow"). It enters the
 * core around the parse as lua_load does, unless the caller is in it already (enter_core).
 *
 * @param text The chunk: Lua source, or a binary chunk (which isn't read before L6). Kept till the parse ends.
 * @param name The chunk's name, like "=stdin" or "@file.lua", as upstream's chunkname.
 * @param mode "t", "b" or both, as lua_load's; null for both.
 */
parse_chunk :: fn(
    L : ptr[mut lua_State],
    text #escaping : string,
    name #escaping : string,
    mode #escaping : string? = null
) -> TStatus {
    chunk := runtime.new(ChunkText)
    defer runtime.free(chunk)
    chunk.text = text
    z : ZIO
    luaZ_init(L, &z, read_chunk, cast[rawptr](chunk))
    entered := enter_core(L) // as lua_load: the parser leaves the core to read (luaZ_fill), which the test build checks
    result := luaD_protectedparser(L, &z, name, mode)
    leave_core(L, entered)
    match compiler.take(&result) {
        case Ok(status) => return status
        case Error(thrown) => {
            // only a raise for an outermost protected call passes luaD_pcall, and parse_chunk runs in none
            Thrown_release(thrown)
            abort_state("parse_chunk: a raise passed luaD_protectedparser")
        }
    }
}

/** The message a failed parse_chunk left on L's top, or "" when it isn't a string. */
parse_message :: fn(L : ptr[mut lua_State]) -> string {
    top := s2v(L, L.top.p - 1)
    if !ttisstring(top) {
        return ""
    }
    return getstring(tsvalue(top))
}

/** The Proto of the closure a successful parse_chunk pushed, on L's top. */
parsed_proto :: fn(L : ptr[mut lua_State]) -> ptr[mut Proto] {
    return bit_cast[ptr[mut Proto]](clLvalue(s2v(L, L.top.p - 1)).p)
}

/** Parses text with mode on a fresh counted state, expecting status, message (when it fails) and one value pushed. */
expect_mode :: fn(
    t : ptr[mut testing.T],
    text #escaping : string,
    mode #escaping : string?,
    status : TStatus,
    message : string,
    location := #caller_location
) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state", location)?
    oldtop := L.top.p
    got := parse_chunk(L, text, TEST_CHUNK, mode)
    testing.expect_eq(t, got, status, "status %1, wanted %2", location)
    if status != LUA_OK {
        testing.expect_eq(t, parse_message(L), message, "message", location)
    }
    testing.expect_eq(t, L.top.p, oldtop + 1, "one value pushed", location)
    close_counted(t, counted, location)
    return .Ok
}

/*
 * checkmode, as the reference lua.exe's load(text, name, mode): a mode without the chunk's kind refuses it, naming the
 * mode as given; the mode is a C string, so it ends at a '\0'; a chunk starting with LUA_SIGNATURE is binary.
 */
checks_the_mode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_mode(t, "x=1", "b", LUA_ERRSYNTAX, "attempt to load a text chunk (mode is 'b')")?
    expect_mode(t, "x=1", "", LUA_ERRSYNTAX, "attempt to load a text chunk (mode is '')")?
    expect_mode(t, "x=1", "bt", LUA_OK, "")?
    expect_mode(t, "x=1", "t", LUA_OK, "")?
    expect_mode(t, "x=1", "b\u{00}t", LUA_ERRSYNTAX, "attempt to load a text chunk (mode is 'b')")?
    expect_mode(t, "\u{1B}Lua", "t", LUA_ERRSYNTAX, "attempt to load a binary chunk (mode is 't')")?
    return .Ok
}

/*
 * A parse that fails deep in the parser ("C stack overflow" from luaE_checkcstack, a LUA_ERRRUN with no position, as
 * the reference lua.exe gives it) leaves L as it found it: nCcalls back, one value (the message) pushed, so the next
 * parse on the same state works.
 */
restores_the_state_after_a_failed_parse #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    ncalls := L.nCcalls
    b := strings.make_builder()
    defer strings.free_builder(&b)
    strings.builder_append(&b, "x = ")
    for i in 0..<300 {
        strings.builder_append(&b, "(")
    }
    strings.builder_append(&b, "1")
    for i in 0..<300 {
        strings.builder_append(&b, ")")
    }
    top := L.top.p
    testing.expect_eq(t, parse_chunk(L, strings.builder_string(&b), TEST_CHUNK), cast[TStatus](LUA_ERRRUN), "overflows")
    testing.expect_eq(t, parse_message(L), "C stack overflow", "message")
    testing.expect_eq(t, L.nCcalls, ncalls, "nCcalls restored")
    testing.expect_eq(t, L.top.p, top + 1, "the message pushed")
    L.top.p = top
    testing.expect_eq(
        t,
        parse_chunk(L, "local function f() return function() end end", TEST_CHUNK),
        cast[TStatus](LUA_OK),
        "the next parse works"
    )
    close_counted(t, counted)
    return .Ok
}
