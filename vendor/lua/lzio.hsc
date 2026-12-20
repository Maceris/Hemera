package lua

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"

/*
 * lzio.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Buffered streams
 *
 * Upstream walks the reader's block with a char pointer, ZIO.p; the port keeps the block itself, ZIO.buff, and p is
 * an index into it (README, Types: a const char * walked by pointer).
 */

/** Whether all of lzio.c is ported. */
LZIO_PORTED :: true

/** A buffer the lexer and the undumper build text in: buffsize bytes allocated, n of them in use. */
Mbuffer :: struct {
    // Upstream: char *buffer; a view of the buffsize bytes allocated here, empty when there are none
    buffer : mut u8[],
    n : usize,
    buffsize : usize,
}

/** An input stream over a lua_Reader: the block it last gave, and where reading is in it. */
ZIO :: struct {
    n : usize, // bytes still unread
    // Upstream: const char *p, the current position; an index into buff here
    p : usize,
    // Upstream: an addition, the reader's last block, which p walks
    buff   : string,
    reader : lua_Reader, // reader function
    data   : rawptr, // additional data
    L      : ptr[mut lua_State]?, // Lua state (for reader)
}

/** The end of the stream, as zgetc and luaZ_fill give it. */
EOZ :: -1

/**
 * The stream's next byte, 0 to 255, or EOZ at its end, reading another block from the reader when this one is done
 * (zgetc).
 *
 * Upstream: decrements n before testing it, so after EOZ n has wrapped around; here n stays 0 at the end of a block,
 * which upstream never reads past EOZ to see.
 *
 * @return The byte or EOZ; raises what the reader raises.
 */
// Upstream: n-- before the test, wrapping around after EOZ; n stays 0 here
zgetc :: fn(z : ptr[mut ZIO]) -> Result[i32, Thrown] {
    if z.n > 0 {
        z.n -= 1
        // Bounds: n counts the bytes after p in the block, so p is in it
        if z.p >= z.buff.count {
            abort_state("zgetc: past the reader's block")
        }
        c := z.buff[z.p]
        z.p += 1
        return .Ok(cast[i32](c))
    }
    return luaZ_fill(z)
}

/** Makes buff empty, with no memory (luaZ_initbuffer). */
luaZ_initbuffer :: fn(L : ptr[mut lua_State], buff : ptr[mut Mbuffer]) {
    buff.buffer = lua_view[u8](null, 0)
    buff.buffsize = 0
}

/** buff's memory, all buffsize bytes of it (luaZ_buffer). */
luaZ_buffer :: fn(buff : ptr[Mbuffer]) -> mut u8[] {
    return buff.buffer
}

/** How many bytes buff has room for (luaZ_sizebuffer). */
luaZ_sizebuffer :: fn(buff : ptr[Mbuffer]) -> usize {
    return buff.buffsize
}

/** How many of buff's bytes are in use (luaZ_bufflen). */
luaZ_bufflen :: fn(buff : ptr[Mbuffer]) -> usize {
    return buff.n
}

/** Drops buff's last i bytes in use (luaZ_buffremove); i must be at most luaZ_bufflen. */
luaZ_buffremove :: fn(buff : ptr[mut Mbuffer], i : usize) {
    buff.n -= i
}

/** Marks all of buff's bytes unused (luaZ_resetbuffer). */
luaZ_resetbuffer :: fn(buff : ptr[mut Mbuffer]) {
    buff.n = 0
}

/**
 * Resizes buff's memory to size bytes, keeping what fits (luaZ_resizebuffer); 0 frees it.
 *
 * @return Raises a memory error, leaving buff as it was.
 */
luaZ_resizebuffer :: fn(L : ptr[mut lua_State], buff : ptr[mut Mbuffer], size : usize) -> Result[void, Thrown] {
    buff.buffer = luaM_reallocvchar(L, buff.buffer, size)?
    buff.buffsize = size
    return .Ok
}

/** Frees buff's memory (luaZ_freebuffer). */
luaZ_freebuffer :: fn(L : ptr[mut lua_State], buff : ptr[mut Mbuffer]) -> Result[void, Thrown] {
    return luaZ_resizebuffer(L, buff, 0)
}

/**
 * Reads the stream's next block from its reader, and gives that block's first byte, consumed.
 *
 * @return The byte, 0 to 255, or EOZ when the reader gives an empty block; raises what the reader raises.
 */
luaZ_fill :: fn(z : ptr[mut ZIO]) -> Result[i32, Thrown] {
    size : usize = 0
    L := bit_cast[ptr[mut lua_State]](z.L)
    reader := z.reader
    // Hemera: a raise from a call through a function value is taken as borrowed unless taken out (E4035)
    result := reader(L, z.data, &size)
    buff := compiler.take(&result)?
    if buff.count == 0 || size == 0 {
        return .Ok(EOZ) // Upstream: buff == NULL; an empty string here
    }
    // Bounds: the reader gives size bytes, which its block holds
    if size > buff.count {
        abort_state("luaZ_fill: the reader's size is past its block")
    }
    z.n = size - 1 // discount char being returned
    z.buff = buff
    z.p = 1
    return .Ok(cast[i32](buff[0]))
}

/**
 * Starts stream z over reader, which is called with L and data for each block.
 *
 * @param L The thread reading; the stream keeps it, so it must be a thread of a state.
 * @param data What reader is given each call; the stream keeps it.
 */
luaZ_init :: fn(L : ptr[mut lua_State], z : ptr[mut ZIO], reader : lua_Reader, data #escaping : rawptr) {
    z.L = cast[ptr[mut lua_State]](onheap(L))
    z.reader = reader
    z.data = data
    z.n = 0
    z.p = 0 // Upstream: NULL
    z.buff = ""
}

/* --------------------------------------------------------------- read --- */

/**
 * Makes sure z's block has a byte unread, reading the next block when it's done.
 *
 * @return 1 when there's a byte, 0 at the stream's end; raises what the reader raises.
 */
checkbuffer :: fn(z : ptr[mut ZIO]) -> Result[i32, Thrown] {
    if z.n == 0 {
        // no bytes in buffer?
        if luaZ_fill(z)? == EOZ {
            // try to read more
            return .Ok(0) // no more input
        }
        else {
            z.n += 1 // luaZ_fill consumed first byte; put it back
            z.p -= 1
        }
    }
    return .Ok(1) // now buffer has something
}

/**
 * Reads the stream's next n bytes into b, across as many blocks as it takes.
 *
 * @param b Where the bytes go; n must be at most its count.
 * @return How many of the n bytes the stream ended before giving (0 when all were read); raises what the reader
 *     raises.
 */
luaZ_read :: fn(z : ptr[mut ZIO], b : mut u8[], n : usize) -> Result[usize, Thrown] {
    // Bounds: n bytes fit in b, as every caller passes
    if n > b.count {
        abort_state("luaZ_read: n past the buffer")
    }
    at : usize = 0 // Upstream: b itself advances; an index into it here
    left := n
    loop {
        if left == 0 {
            break
        }
        if checkbuffer(z)? == 0 {
            return .Ok(left) // no more input; return number of missing bytes
        }
        m := if left <= z.n { left } else { z.n } // min. between n and z->n
        // Bounds: n counts the bytes after p in the block, and at + left is n
        if z.p + m > z.buff.count || at + m > b.count {
            abort_state("luaZ_read: past the block or the buffer")
        }
        intrinsics.mem_copy_non_overlapping(cast[mut rawptr](b.data + at), cast[rawptr](z.buff.data + z.p), m)
        z.n -= m
        z.p += m
        at += m
        left -= m
    }
    return .Ok(0)
}

/**
 * The stream's next n bytes, consumed, as a view of the reader's block, when they're all in the block it gave last
 * (or the next one, if that's done). The view lasts as long as the reader keeps that block.
 *
 * @return The bytes, or null at the stream's end or when fewer than n are left in the block; raises what the reader
 *     raises.
 */
luaZ_getaddr :: fn(z : ptr[mut ZIO], n : usize) -> Result[Optional[u8[]], Thrown] {
    if checkbuffer(z)? == 0 {
        return .Ok(null) // no more input
    }
    if z.n < n {
        // not enough bytes?
        return .Ok(null) // block not whole; cannot give an address
    }
    // Bounds: n counts the bytes after p in the block
    bytes := string_bytes(z.buff)
    first := z.p
    end := first + n
    if end < first || end > bytes.count {
        abort_state("luaZ_getaddr: past the reader's block")
    }
    res := bytes[first..<end] // get block address
    z.n -= n // consume these bytes
    z.p += n
    return .Ok(res)
}
