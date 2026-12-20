package lua

import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of lzio.hsc: a stream over a reader that gives its text in pieces, with upstream's behavior as the
 * expectation.
 */

/** A reader's state: the pieces it gives, one a call, then empty blocks. */
Pieces :: struct {
    pieces : string[4],
    next : usize,
    calls : i32,
}

/** A lua_Reader giving the Pieces ud points to, one a call, then an empty block for the end. */
read_pieces :: fn(L : ptr[mut lua_State], ud : rawptr, sz : ptr[mut usize]) -> Result[string, Thrown] #unrestricted {
    state := cast[ptr[mut Pieces]](ud)
    state.calls += 1
    if state.next >= state.pieces.count {
        sz^ = 0
        return .Ok("")
    }
    piece := state.pieces[state.next]
    state.next += 1
    sz^ = piece.count
    return .Ok(piece)
}

/** A new Pieces over "hel", "lo w" and "orld", then an empty block, which ends the stream. */
new_pieces :: fn() -> ptr[mut Pieces] {
    state := runtime.new(Pieces)
    state.pieces = string.["hel", "lo w", "orld", ""]
    return state
}

reads_bytes_across_pieces #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    state := new_pieces()
    defer runtime.free(state)
    z : ZIO
    luaZ_init(L, &z, read_pieces, cast[rawptr](state))
    testing.expect_eq(t, state.calls, 0, "the reader isn't called until a byte is wanted")
    got : u8[16]
    count : usize = 0
    loop {
        c := test_ok(zgetc(&z))
        if c == EOZ {
            break
        }
        testing.require(t, count < got.count, "no more bytes than were given")?
        got[count] = cast[u8](c)
        count += 1
    }
    testing.expect_eq(t, string_of(&got[0], count), "hello world", "every byte, in order")
    testing.expect_eq(t, state.calls, 4, "three pieces and the empty block that ends them")
    testing.expect_eq(t, test_ok(zgetc(&z)), EOZ, "the end stays the end")
    close_counted(t, counted)
    return .Ok
}

reads_blocks_across_pieces #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    state := new_pieces()
    defer runtime.free(state)
    z : ZIO
    luaZ_init(L, &z, read_pieces, cast[rawptr](state))
    first : u8[2]
    testing.expect_eq(t, test_ok(luaZ_read(&z, first, 2)), 0, "two bytes, all read")
    testing.expect_eq(t, string_of(&first[0], 2), "he", "the first two")
    across : u8[6]
    testing.expect_eq(t, test_ok(luaZ_read(&z, across, 6)), 0, "six bytes over two pieces")
    testing.expect_eq(t, string_of(&across[0], 6), "llo wo", "from the end of one into the next")
    // getaddr gives a view into the reader's block when the bytes are all in it
    rest := testing.require_some(t, test_ok(luaZ_getaddr(&z, 3)), "three bytes left in the block")?
    testing.expect_eq(t, string_of(cast[ptr[u8]](rest.data), rest.count), "rld", "the rest of the block")
    testing.expect(t, test_ok(luaZ_getaddr(&z, 1)) is_none, "nothing at the end")
    more : u8[4]
    testing.expect_eq(t, test_ok(luaZ_read(&z, more, 4)), 4, "all four missing at the end")
    close_counted(t, counted)
    return .Ok
}

/* Upstream: luaZ_getaddr gives NULL when the bytes asked for aren't all in the current block. */
getaddr_needs_a_whole_block #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    state := new_pieces()
    defer runtime.free(state)
    z : ZIO
    luaZ_init(L, &z, read_pieces, cast[rawptr](state))
    testing.expect(t, test_ok(luaZ_getaddr(&z, 4)) is_none, "four bytes aren't in \"hel\"")
    whole := testing.require_some(t, test_ok(luaZ_getaddr(&z, 3)), "but three are")?
    testing.expect_eq(
        t,
        string_of(cast[ptr[u8]](whole.data), whole.count),
        "hel",
        "the whole block, still unread after the miss"
    )
    close_counted(t, counted)
    return .Ok
}

resizes_a_buffer #test #tags(STATE_NEEDS_L1) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    buff : Mbuffer
    luaZ_initbuffer(L, &buff)
    testing.expect_eq(t, luaZ_sizebuffer(&buff), 0, "no memory to start")
    test_done(luaZ_resizebuffer(L, &buff, 32))
    testing.expect_eq(t, luaZ_sizebuffer(&buff), 32, "32 bytes")
    bytes := luaZ_buffer(&buff)
    testing.expect_eq(t, bytes.count, 32, "a view of them")
    if bytes.count < 32 {
        return .Error(.Failed)
    }
    bytes[31] = 'x'
    buff.n = 32
    luaZ_buffremove(&buff, 2)
    testing.expect_eq(t, luaZ_bufflen(&buff), 30, "two removed")
    luaZ_resetbuffer(&buff)
    testing.expect_eq(t, luaZ_bufflen(&buff), 0, "none in use")
    test_done(luaZ_resizebuffer(L, &buff, 64))
    grown := luaZ_buffer(&buff)
    testing.expect_eq(t, grown.count, 64, "64 bytes")
    if grown.count < 32 {
        return .Error(.Failed)
    }
    testing.expect_eq(t, grown[31], 'x', "what fits is kept")
    test_done(luaZ_freebuffer(L, &buff))
    testing.expect_eq(t, luaZ_sizebuffer(&buff), 0, "freed")
    close_counted(t, counted)
    return .Ok
}
