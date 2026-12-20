package lua_os

import runtime from "base:runtime"
import lua from "vendor:lua"

/*
 * The port's own: where vendor:lua's lua_writestring and its kin write in a program, the process's standard output and
 * error, as upstream's go to C's stdout and stderr.
 *
 * Upstream: C's stdout and stderr are text streams, so on Windows each "\n" written becomes "\r\n". Here the bytes go
 * out as they are, "\n" on every platform: output is the same everywhere, and matching C's would mean text mode in
 * every writer, the io library's files included.
 */

/** Bytes ProcessOutput holds for standard output before writing them. */
PROCESS_OUTPUT_SIZE :: 4096

/**
 * Standard output's buffer, for process_write: like C's line-buffered stdout, it's written at each newline, when it
 * fills, and before anything goes to standard error, so the two keep their order. Standard error isn't buffered.
 */
ProcessOutput :: struct {
    /** The text not yet written; only the first count bytes mean anything. */
    bytes : u8[PROCESS_OUTPUT_SIZE],
    /** How many of bytes hold text, from 0 to PROCESS_OUTPUT_SIZE. */
    count : usize,
}

/** Writes what out holds to standard output, leaving it empty. */
process_flush :: fn(out : ptr[mut ProcessOutput]) {
    if out.count > 0 {
        runtime.write_output(string_of(&out.bytes[0], out.count))
        out.count = 0
    }
}

/**
 * A lua_WriteFunction writing to the process's standard output (toerror false) or error (toerror true).
 *
 * @param ud The ProcessOutput buffering standard output, which lives as long as the state writing through it.
 * @param s What's written, as bytes; copied or written before returning.
 */
process_write :: fn(ud : rawptr, s : string, toerror : bool) {
    out := cast[ptr[mut ProcessOutput]](ud)
    if toerror {
        process_flush(out)
        runtime.write_error(s)
        return void
    }
    if s.count > PROCESS_OUTPUT_SIZE - out.count {
        process_flush(out)
        if s.count >= PROCESS_OUTPUT_SIZE {
            runtime.write_output(s)
            return void
        }
    }
    newline := false
    for ch in string_bytes(s) {
        // Bounds: s fits in what's left of bytes, as checked above
        if out.count >= PROCESS_OUTPUT_SIZE {
            break
        }
        out.bytes[out.count] = ch
        out.count += 1
        if ch == '\n' {
            newline = true
        }
    }
    if newline {
        process_flush(out)
    }
}

/**
 * Makes L's lua_writestring and its kin write to the process's standard output and error, through out.
 *
 * @param out Standard output's buffer, which must outlive L; flush it with process_flush when done writing.
 */
lua_setprocesswrite :: fn(L : ptr[mut lua.lua_State], out #escaping : ptr[mut ProcessOutput]) {
    lua.lua_setwritef(L, process_write, cast[rawptr](out))
}
