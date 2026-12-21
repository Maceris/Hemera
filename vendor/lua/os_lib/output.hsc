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

/** Writes what out holds to standard output, leaving it empty; a failure is dropped (process_flush_checked's). */
process_flush :: fn(out : ptr[mut ProcessOutput]) {
    _ = process_flush_checked(out)
}

/**
 * Writes what out holds to standard output, leaving it empty, even when the write fails (as glibc's stdout drops what
 * it couldn't write).
 *
 * @return 0, or the errno of the write that failed: ENOSPC for a full disk, EPIPE, EBADF without standard output.
 */
process_flush_checked :: fn(out : ptr[mut ProcessOutput]) -> i32 {
    if out.count == 0 {
        return 0
    }
    count := min(out.count, PROCESS_OUTPUT_SIZE)
    out.count = 0
    return process_stream_write(1, string_of(&out.bytes[0], count))
}

/** Writes s to the process's standard output (which 1) or error (2): 0, or the errno of the failure. */
process_stream_write :: fn(which : i32, s : string) -> i32 {
    file, ok :: sys_standard_file(which)
    if !ok {
        return EBADF
    }
    return sys_write(file, s)
}

/**
 * Writes s to standard output through out, as C's line-buffered stdout: held until a newline, until out fills, or (with
 * unbuffered) written at once.
 *
 * @return 0, or the errno of a write that failed (process_flush_checked's).
 */
process_output_write :: fn(out : ptr[mut ProcessOutput], s : string, unbuffered : bool) -> i32 {
    en : i32 = 0
    if s.count > PROCESS_OUTPUT_SIZE - out.count {
        en = process_flush_checked(out)
        if s.count >= PROCESS_OUTPUT_SIZE {
            written := process_stream_write(1, s)
            return if en != 0 { en } else { written }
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
    if newline || unbuffered {
        flushed := process_flush_checked(out)
        if en == 0 {
            en = flushed
        }
    }
    return en
}

/**
 * Writes s to standard error, unbuffered as C's stderr, after what out holds for standard output, so the two keep
 * their order.
 *
 * @return 0, or the errno of the write to standard error that failed.
 */
process_error_write :: fn(out : ptr[mut ProcessOutput], s : string) -> i32 {
    process_flush(out)
    return process_stream_write(2, s)
}

/**
 * A lua_WriteFunction writing to the process's standard output (toerror false) or error (toerror true). A failure is
 * dropped, as print's and warn's are in C; io.stdout and io.stderr see theirs (cfile.hsc's cf_rawwrite).
 *
 * @param ud The ProcessOutput buffering standard output, which lives as long as the state writing through it.
 * @param s What's written, as bytes; copied or written before returning.
 */
process_write :: fn(ud : rawptr, s : string, toerror : bool) {
    out := cast[ptr[mut ProcessOutput]](ud)
    if toerror {
        _ = process_error_write(out, s)
        return void
    }
    _ = process_output_write(out, s, false)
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
 * The process's standard input as C's stdin: one buffered stream (a CFile) that every reader of it in a state reads
 * through, so none takes input another expected: io.stdin and io.read, debug.debug (process_read), luaL_loadfilex of
 * standard input (dofile(), lua -), and a host's own reads, like the interpreter's REPL (cf_getc on stream).
 */
ProcessInput :: struct {
    /** The stream, over standard input (process_input_init). */
    stream : CFile,
    /** Its buffer. */
    bytes : u8[CFILE_BUFSIZ],
}

/**
 * Sets input up as a stream over file, empty and with no indicator set.
 *
 * @param input Where it is, on the heap; it must outlive every state reading through it.
 * @param file What it reads: the process's standard input (lua_setprocessread), or another file (a test's), which
 *     isn't closed with it.
 */
process_input_init :: fn(input #escaping : ptr[mut ProcessInput], file : os.File) {
    cf_init(&input.stream, input.bytes[..], .Stdin, file, true, false)
}

/** Frees what input's stream owns (a buffer io.stdin:setvbuf made); the file isn't closed. Call it after lua_close. */
process_input_release :: fn(input : ptr[mut ProcessInput]) {
    cf_release(&input.stream)
}

/**
 * A lua_ReadFunction over a ProcessInput, as C's fgets from stdin: a line, '\n' kept, or as much as fits.
 *
 * @param ud The ProcessInput.
 * @return The bytes read, from 1 to buffer.count; 0 at the input's end or on an error (the stream's indicators say
 *     which).
 */
process_read :: fn(ud : rawptr, buffer : mut u8[]) -> usize {
    f := &cast[ptr[mut ProcessInput]](ud).stream
    n : usize = 0
    loop {
        if n >= buffer.count {
            break
        }
        c := cf_getc(f)
        if c == CF_EOF {
            break
        }
        buffer[n] = cast[u8](c)
        n += 1
        if c == cast[i32]('\n') {
            break
        }
    }
    return n
}

/** Whether a read function is process_read, whose ud is a ProcessInput. */
is_process_read :: fn(readf : lua.lua_ReadFunction?) -> bool {
    rf := readf or_return false
    return cast[rawptr](rf) == cast[rawptr](process_read)
}

/** The stream of the ProcessInput L reads standard input through (lua_setprocessread's), or null without one. */
process_stdin :: fn(L : ptr[mut lua.lua_State]) -> ptr[mut CFile]? {
    g := lua.G(L)
    if !is_process_read(g.readf) {
        return null
    }
    return &cast[ptr[mut ProcessInput]](g.ud_read).stream
}

/**
 * Makes every reader of standard input in L read it through input, as C's readers share stdin: debug.debug
 * (process_read), io.stdin, and luaL_loadfilex of standard input. Call it before opening the libraries.
 *
 * @param input The stream's room, on the heap, set up here over the process's standard input; it must outlive L.
 *     Without standard input (on Windows, a process with no console or redirection), reads fail.
 */
lua_setprocessread :: fn(L : ptr[mut lua.lua_State], input #escaping : ptr[mut ProcessInput]) {
    file, ok :: sys_standard_file(0)
    process_input_init(input, file)
    lua.lua_setreadf(L, process_read, cast[rawptr](input))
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
