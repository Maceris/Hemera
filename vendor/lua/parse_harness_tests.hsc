package lua

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/*
 * What L2's tests compile chunks with: luaD_protectedparser's work, through luaD_rawrunprotected, since luaD_pcall
 * waits for L3. Every lexer, parser, code generator and listing test goes through parse_chunk, so they all parse as
 * lua_load will.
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
 * Compiles text as a chunk named name, as luaD_protectedparser does: on LUA_OK its closure is pushed, else the error's
 * message, and the status is returned (LUA_ERRSYNTAX, LUA_ERRMEM; LUA_ERRRUN for "C stack overflow").
 *
 * Of luaD_pcall it does only the protected run and luaD_seterrorobj at the old top on an error. It leaves out the
 * rest, which a parse doesn't need before L3: it sets no errfunc (a message gets no handler's additions), and on an
 * error it doesn't restore L.ci or L.allowhook (a parse calls no function and runs no hook, so both are as they were),
 * run luaD_closeprotected (a parse opens no to-be-closed variable), or luaD_shrinkstack (the stack stays as large as
 * the parse grew it). L.nCcalls is restored by luaD_rawrunprotected itself.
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
    oldtop := savestack(L, L.top.p)
    made := newsparser(L, &z, name, mode)
    p : ptr[mut SParser]
    match compiler.take(&made) {
        case Ok(sparser) => {
            if sparser is_none {
                // as luaD_protectedparser
                luaD_seterrorobj(L, LUA_ERRMEM, restorestack(L, oldtop))
                return LUA_ERRMEM
            }
            p = bit_cast[ptr[mut SParser]](sparser)
        }
        case Error(thrown) => {
            Thrown_release(thrown)
            luaD_seterrorobj(L, LUA_ERRMEM, restorestack(L, oldtop))
            return LUA_ERRMEM
        }
    }
    incnny(L) // cannot yield during parsing
    status := luaD_rawrunprotected(L, f_parser, cast[rawptr](p))
    if status != LUA_OK {
        // as luaD_pcall
        luaD_seterrorobj(L, status, restorestack(L, oldtop))
    }
    freesparser(L, p)
    decnny(L)
    return status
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
