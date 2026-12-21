package lua_os

import runtime from "base:runtime"
import os from "std:os"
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

/** Whether filename can be opened for reading (a lua_ReadableFunction; Upstream: loadlib.c's readable, by fopen). */
process_readable :: fn(ud : rawptr, filename : string) -> bool {
    match os.open(filename, .READ) {
        case Ok(file) => {
            os.close(file)
            return true
        }
        case Error(_) => return false
    }
}

/** luaL_loadfilex as a lua_LoadFileFunction, for package's Lua searcher. */
process_loadfile :: fn(
    L : ptr[mut lua.lua_State],
    ud : rawptr,
    filename : string,
    mode #escaping : string?
) -> Result[i32, lua.Thrown] {
    return luaL_loadfilex(L, filename, mode)
}

/** The process's environment as a lua_GetenvFunction (C's getenv), for package.path's variables. */
process_getenv :: fn(L : ptr[mut lua.lua_State], ud : rawptr, name : string) -> Result[bool, lua.Thrown] {
    return push_environment(L, name)
}

/**
 * Makes L's package library reach the process's files and environment, as upstream's does through the C library:
 * files are readable when they open, load with luaL_loadfilex, and LUA_PATH and its kin come from the environment. Call
 * it before opening the libraries (luaL_openlibs), which read LUA_PATH_5_5 and LUA_PATH when package opens.
 */
lua_setprocesspackage :: fn(L : ptr[mut lua.lua_State]) {
    lua.lua_setpackagef(
        L,
        lua.lua_PackageFunctions.{readable = process_readable, loadfile = process_loadfile, getenv = process_getenv},
        null
    )
}

/**
 * A lua_ReadFunction over the process's standard input, as C's fgets from stdin: a line, '\n' kept, or as much as fits.
 * It reads a byte at a time, so nothing past the line is taken from the input (which io.read's buffer then gets).
 *
 * @return The bytes read, from 1 to buffer.count; 0 at the input's end, on an error, or when there's no input.
 */
process_read :: fn(ud : rawptr, buffer : mut u8[]) -> usize {
    input : os.File
    match os.standard_input() {
        case Ok(file) => input = file
        case Error(_) => return 0
    }
    n : usize = 0
    loop {
        if n >= buffer.count {
            break
        }
        match os.read(input, buffer[n..<n + 1]) {
            case Ok(count) => {
                if count == 0 {
                    break
                }
            }
            case Error(_) => break
        }
        n += 1
        if buffer[n - 1] == '\n' {
            break
        }
    }
    return n
}

/** Makes debug.debug read L's commands from the process's standard input (process_read), as upstream's from stdin. */
lua_setprocessread :: fn(L : ptr[mut lua.lua_State]) {
    lua.lua_setreadf(L, process_read, null)
}

/**
 * Opens the io and os libraries (luaL_requiref, so they're in package.loaded and the globals), and puts the
 * file-reading loadfile and dofile in the base library's place (luaopen_fileloaders). Call it after luaL_openlibs.
 *
 * Upstream: none; linit.c's loadedlibs has io and os, which here are this package's (vendor:lua's linit can't reach
 * them).
 */
luaL_openoslibs :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.luaL_requiref(L, lua.LUA_IOLIBNAME, luaopen_io, 1)?
    lua.lua_pop(L, 1)?
    lua.luaL_requiref(L, lua.LUA_OSLIBNAME, luaopen_os, 1)?
    lua.lua_pop(L, 1)?
    return luaopen_fileloaders(L)
}
