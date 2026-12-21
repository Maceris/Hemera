package lua_os

import runtime from "base:runtime"
import os from "std:os"
import lua from "vendor:lua"

/*
 * The port's own: C's FILE, what liolib.c's streams are, over std:os's files (std:os has no buffered stream with C's
 * semantics). A CFile buffers reads and writes as C's stdio does: _IOFBF, _IOLBF and _IONBF for writing, a read-ahead
 * buffer with one character of push-back (ungetc), sticky end-of-file and error indicators (feof, ferror, clearerr),
 * and fseek/ftell over the buffer. What std should offer in its place: a buffered stream over a File with those modes,
 * a position (seek), and push-back for a scanner.
 *
 * Upstream's differences, each marked where it is:
 * - Files are always binary: "\n" is written and read as it is on every platform, where Windows' C library translates
 *   it to "\r\n" in text mode (a mode without 'b'). It's the port's choice for output too (output.hsc). A Windows
 *   console is the exception: the "\r\n" ending a typed line is read as "\n", as C's text mode reads it.
 * - Standard output and error write through the state's write function (lua_writestring), so io.write and print share
 *   one stream in order, as they share C's stdout.
 * - Where C's behaviour is the library's, it's glibc's: line buffering, what fflush does to input, ftell after "a".
 */

/** The size of a CFile's buffer (Upstream: BUFSIZ, or the file's st_blksize, in the C library). */
CFILE_BUFSIZ :: 4096

/** C's EOF, what cf_getc gives at the end or on an error. */
CF_EOF :: -1

/** What a CFile is over. */
CFileKind :: enum {
    /** A file std:os opened. */
    Disk,
    /** The process's standard input (std:os's standard_input), which isn't closed. */
    Stdin,
    /** The process's standard output, written through the state's write function. */
    Stdout,
    /** The process's standard error, written through the state's write function. */
    Stderr,
    /** A pipe to or from a command (io.popen), closed by sys_pclose. */
    Pipe,
}

/** C's buffering modes for writing (setvbuf): _IOFBF, _IOLBF, _IONBF. */
BufMode :: enum {
    Full,
    Line,
    None,
}

/**
 * A C FILE: a buffered stream over a file, in its file handle's userdata (liolib.hsc's newprefile), or, for standard
 * input read by every reader in the process, in the host's ProcessInput (output.hsc).
 */
CFile :: struct {
    kind : CFileKind,
    /**
     * The file, for Disk, Stdin and Pipe; for Stdout and Stderr the process's standard output or error, which only
     * seek and tell use, and only when the state writes through process_write.
     */
    file : os.File,
    /** The command's pipe, for Pipe (file is its file). */
    pipe : ShellPipe,
    /** The state whose write function Stdout and Stderr write through; its main thread. */
    L : ptr[mut lua.lua_State]?,
    /** Whether the mode allows reading and writing ('r' or '+'; 'w', 'a' or '+'). */
    readable : bool,
    writable : bool,
    /** Whether every write goes at the end ("a+", opened to read and write; "a" is appended by the system). */
    append : bool,
    /** Whether "\r\n" read is "\n": standard input that's a Windows console (sys_is_console). */
    console : bool,
    /** How writes are buffered. */
    mode : BufMode,
    /**
     * The buffer: read-ahead bytes [rpos, rend), or wcount bytes not yet written. In the file handle's userdata (or the
     * ProcessInput), or from the context's allocator once setvbuf has resized it (ownbuf).
     */
    buf    : mut u8[],
    ownbuf : bool,
    rpos   : usize,
    rend   : usize,
    wcount : usize,
    /** The end-of-file indicator (feof). */
    eof : bool,
    /** The error indicator (ferror): the errno of the last failure, 0 for none. */
    err : i32,
}

/**
 * The registry's key for the state's open files: a table whose keys are the file handles (their userdata) and whose
 * values are true, for flushing them all as C's exit does. Its keys are weak, so a handle the collector frees is gone
 * from it first, however it dies (closed, collected with or without its __gc): the table never holds a freed handle.
 */
IO_FILES :: "_IO_files"

/**
 * Sets up a CFile over kind and file, buffered fully (C's default for files; standard output line-buffered, as the
 * write function buffers it, and standard error unbuffered).
 *
 * @param f Where the CFile is: in its file handle's userdata, after the luaL_Stream (newprefile), or a ProcessInput.
 * @param buf Its buffer, CFILE_BUFSIZ bytes, beside it; it lives as long as f.
 */
cf_init :: fn(
    f : ptr[mut CFile],
    buf #escaping : mut u8[],
    kind : CFileKind,
    file : os.File,
    readable : bool,
    writable : bool
) {
    f^ = CFile.{}
    f.kind = kind
    f.file = file
    f.readable = readable
    f.writable = writable
    f.console = kind == .Stdin && sys_is_console(file)
    f.mode = if kind == .Stdout { BufMode.Line } else if kind == .Stderr { BufMode.None } else { BufMode.Full }
    f.buf = buf
}

/**
 * Pushes L's table of open files (IO_FILES), made the first time.
 *
 * @return Raises a memory error.
 */
cf_pushlist :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    if lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, IO_FILES)? == lua.LUA_TTABLE {
        return .Ok
    }
    lua.lua_pop(L, 1)?
    lua.lua_createtable(L, 0, 0)?
    lua.lua_createtable(L, 0, 1)? // its metatable
    _ = lua.lua_pushliteral(L, "k")?
    lua.lua_setfield(L, -2, "__mode")?
    _ = lua.lua_setmetatable(L, -2)?
    lua.lua_pushvalue(L, -1)
    lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, IO_FILES)?
    return .Ok
}

/**
 * Adds the file handle at index to L's open files (IO_FILES), so cf_flushall flushes its stream.
 *
 * @param index The handle's userdata, whose stream is set up.
 * @return Raises a memory error.
 */
cf_link :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[void, lua.Thrown] {
    at := lua.lua_absindex(L, index)
    cf_pushlist(L)?
    lua.lua_pushvalue(L, at)
    lua.lua_pushboolean(L, 1)
    lua.lua_rawset(L, -3)?
    lua.lua_pop(L, 1)?
    return .Ok
}

/**
 * Takes the file handle at index off L's open files, as its stream is closed; nothing when it isn't there.
 *
 * @return Raises a memory error (only where it would make the table, which it doesn't for a handle in it).
 */
cf_unlink :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[void, lua.Thrown] {
    at := lua.lua_absindex(L, index)
    if lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, IO_FILES)? == lua.LUA_TTABLE {
        lua.lua_pushvalue(L, at)
        lua.lua_pushnil(L)
        lua.lua_rawset(L, -3)? // removing a key never allocates
    }
    lua.lua_pop(L, 1)?
    return .Ok
}

/**
 * Flushes every open file of L's that has writes pending, then the process's standard output (C's fflush(NULL),
 * glibc's: input streams keep their read-ahead), errors ignored.
 *
 * @return Raises only on a broken stack.
 */
cf_flushall :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    if lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, IO_FILES)? == lua.LUA_TTABLE {
        lua.lua_pushnil(L)
        loop {
            if lua.lua_next(L, -2)? == 0 {
                break
            }
            lua.lua_pop(L, 1)? // the value; the handle stays as the key
            p := cast[ptr[lua.luaL_Stream]](lua.lua_touserdata(L, -1))
            if cast[rawptr](p) != null && p.closef is_some && p.f is_some {
                f := cast[ptr[mut CFile]](bit_cast[ptr[mut u8]](p.f))
                if f.wcount > 0 {
                    _ = cf_flush(f)
                }
            }
        }
    }
    lua.lua_pop(L, 1)?
    flush_process_output(L)
    return .Ok
}

/** Flushes the state's standard output (C's fflush(stdout)): its write function's buffer, when it's process_write. */
flush_process_output :: fn(L : ptr[mut lua.lua_State]) {
    _ = flush_process_output_checked(L)
}

/** flush_process_output, giving 0 or the errno of the write that failed. */
flush_process_output_checked :: fn(L : ptr[mut lua.lua_State]) -> i32 {
    g := lua.G(L)
    if is_process_write(g.writef) {
        return process_flush_checked(cast[ptr[mut ProcessOutput]](g.ud_write))
    }
    return 0
}

/** Whether a write function is process_write, whose ud is a ProcessOutput. */
is_process_write :: fn(writef : lua.lua_WriteFunction?) -> bool {
    wf := writef or_return false
    return cast[rawptr](wf) == cast[rawptr](process_write)
}

/**
 * Takes the '\r' out of each "\r\n" in bytes, moving what follows down, as C's text mode reads a console's lines.
 *
 * @return How many bytes are left at bytes' start.
 */
cf_crlf :: fn(bytes : mut u8[]) -> usize {
    kept : usize = 0
    for i in 0..<bytes.count {
        if bytes[i] == '\r' && i + 1 < bytes.count && bytes[i + 1] == '\n' {
            continue
        }
        // Bounds: kept is at most i
        if kept < bytes.count {
            bytes[kept] = bytes[i]
        }
        kept += 1
    }
    return kept
}

/** Reads the next block into f's buffer, which must be empty of reading and writing; whether any byte came. */
cf_fill :: fn(f : ptr[mut CFile]) -> bool {
    f.rpos = 0
    f.rend = 0
    if f.kind == .Stdout || f.kind == .Stderr {
        f.err = EBADF
        return false
    }
    match os.read(f.file, f.buf) {
        case Ok(count) => {
            if count == 0 {
                f.eof = true
                return false
            }
            f.rend = if f.console { cf_crlf(f.buf[..<min(count, f.buf.count)]) } else { count } // Upstream: text mode
            return true
        }
        case Error(error) => {
            f.err = errno_of(error)
            return false
        }
    }
}

/** Gets f ready to read: not readable is an error (EBADF); writes pending are written first. */
cf_toread :: fn(f : ptr[mut CFile]) -> bool {
    if !f.readable {
        f.err = EBADF
        return false
    }
    if f.wcount > 0 {
        return cf_flush(f) == 0
    }
    return true
}

/**
 * C's getc: f's next byte, or CF_EOF at the end (the indicator, once set, stays until cf_clearerr, as glibc's) or on an
 * error.
 */
cf_getc :: fn(f : ptr[mut CFile]) -> i32 {
    if f.rpos < f.rend && f.rpos < f.buf.count {
        c := f.buf[f.rpos]
        f.rpos += 1
        return cast[i32](c)
    }
    if f.eof || !cf_toread(f) || !cf_fill(f) {
        return CF_EOF
    }
    // Bounds: cf_fill left rend > 0 bytes, at most the buffer's count
    if f.buf.count == 0 {
        return CF_EOF
    }
    c := f.buf[0]
    f.rpos = 1
    return cast[i32](c)
}

/** C's ungetc of the byte cf_getc just gave (a no-op for CF_EOF); clears the end-of-file indicator. */
cf_ungetc :: fn(f : ptr[mut CFile], c : i32) {
    if c == CF_EOF {
        return void
    }
    if f.rpos > 0 && f.rpos <= f.buf.count {
        f.rpos -= 1
        f.buf[f.rpos] = cast[u8](c)
        f.eof = false
    }
}

/**
 * C's fread: reads up to dst.count bytes into dst, until the end or an error (which set the indicators).
 *
 * @return How many bytes were read, from 0 to dst.count.
 */
cf_read :: fn(f : ptr[mut CFile], dst : mut u8[]) -> usize {
    done : usize = 0
    if dst.count == 0 {
        return 0
    }
    if !cf_toread(f) {
        return 0
    }
    loop {
        if done >= dst.count {
            break
        }
        if f.rpos < f.rend {
            n := min(f.rend - f.rpos, dst.count - done)
            for i in 0..<n {
                if f.rpos + i < f.buf.count && done + i < dst.count {
                    dst[done + i] = f.buf[f.rpos + i]
                }
            }
            f.rpos += n
            done += n
            continue
        }
        if f.eof {
            break
        }
        if dst.count - done >= f.buf.count && !f.console {
            // A big read goes straight into dst
            match os.read(f.file, dst[done..]) {
                case Ok(count) => {
                    if count == 0 {
                        f.eof = true
                        break
                    }
                    done += count
                }
                case Error(error) => {
                    f.err = errno_of(error)
                    break
                }
            }
            continue
        }
        if !cf_fill(f) {
            break
        }
    }
    return done
}

/** The ProcessOutput of the state f writes through, when it's process_write's; null otherwise. */
cf_process_output :: fn(f : ptr[mut CFile]) -> ptr[mut ProcessOutput]? {
    L := f.L or_return null
    g := lua.G(L)
    if !is_process_write(g.writef) {
        return null
    }
    return cast[ptr[mut ProcessOutput]](g.ud_write)
}

/** Writes bytes to f's file or stream as they are, not buffered; 0, or the errno (also set as the error). */
cf_rawwrite :: fn(f : ptr[mut CFile], bytes : string) -> i32 {
    if bytes.count == 0 {
        return 0
    }
    if f.kind == .Stdout || f.kind == .Stderr {
        L := f.L or_return 0
        out := cf_process_output(f)
        if out is_some {
            // The process's own streams, whose failures are io's to report, as C's stdout's and stderr's are
            target := bit_cast[ptr[mut ProcessOutput]](out)
            en := if f.kind == .Stdout {
                process_output_write(target, bytes, f.mode == .None)
            }
            else {
                process_error_write(target, bytes)
            }
            if en != 0 {
                f.err = en
            }
            return en
        }
        if f.kind == .Stdout {
            lua.lua_writestring(L, bytes)
        }
        else {
            lua.lua_writestringerror(L, bytes)
        }
        return 0
    }
    if f.append {
        position, en :: sys_seek(f.file, 0, SEEK_END)
        if en != 0 {
            f.err = en
            return en
        }
    }
    error := os.write(f.file, bytes)
    if error != null {
        f.err = errno_of(error or_else .Other)
        return f.err
    }
    return 0
}

/**
 * C's fflush: writes what f holds to be written. Read-ahead is dropped, and the file's position moved back over it,
 * where the file can seek; a pipe or terminal keeps it, to be read next, as glibc's fflush does.
 *
 * @return 0 when it worked; otherwise CF_EOF, with the error set.
 */
cf_flush :: fn(f : ptr[mut CFile]) -> i32 {
    if f.wcount > 0 {
        n := min(f.wcount, f.buf.count)
        f.wcount = 0
        if n > 0 && f.buf.count > 0 && cf_rawwrite(f, string_of(&f.buf[0], n)) != 0 {
            return CF_EOF
        }
    }
    else if f.rpos < f.rend {
        cf_dropread(f)
    }
    if f.kind == .Stdout && f.L is_some {
        en := flush_process_output_checked(bit_cast[ptr[mut lua.lua_State]](f.L))
        if en != 0 {
            f.err = en
            return CF_EOF
        }
    }
    return 0
}

/**
 * Drops f's read-ahead, moving the file's position back over it; a file that can't seek (a pipe, a terminal) keeps it,
 * as glibc's fflush leaves an unseekable stream's input to be read.
 */
cf_dropread :: fn(f : ptr[mut CFile]) {
    ahead := f.rend - f.rpos
    if ahead == 0 {
        f.rpos = 0
        f.rend = 0
        return void
    }
    _, en :: sys_seek(f.file, -cast[i64](ahead), SEEK_CUR)
    if en != 0 {
        return void
    }
    f.rpos = 0
    f.rend = 0
}

/**
 * Buffers bytes in f as _IOFBF does: writes them straight through when they fill the buffer or more, and writes the
 * buffer once it's full.
 *
 * @return How many bytes were taken: bytes.count, or 0 when a write before taking them failed.
 */
cf_put :: fn(f : ptr[mut CFile], bytes : string) -> usize {
    if bytes.count == 0 {
        return 0
    }
    if bytes.count >= f.buf.count {
        if cf_flush(f) != 0 || cf_rawwrite(f, bytes) != 0 {
            return 0
        }
        return bytes.count
    }
    if bytes.count > f.buf.count - f.wcount {
        if cf_flush(f) != 0 {
            return 0
        }
    }
    for byte in string_bytes(bytes) {
        if f.wcount < f.buf.count {
            f.buf[f.wcount] = byte
            f.wcount += 1
        }
    }
    if f.wcount >= f.buf.count {
        // Upstream: fwrite reports the bytes it took into the buffer; the failure is ferror's
        _ = cf_flush(f)
    }
    return bytes.count
}

/**
 * C's fwrite: writes bytes to f through its buffer, as its mode says. Line buffering writes up to the last '\n' and
 * keeps what follows it buffered, as glibc's does.
 *
 * @return How many bytes were taken: bytes.count, or fewer on an error (0 for a file not open for writing, EBADF).
 */
cf_write :: fn(f : ptr[mut CFile], bytes : string) -> usize {
    if !f.writable {
        f.err = EBADF
        return 0
    }
    if f.rpos < f.rend {
        cf_dropread(f)
        // Upstream: C asks for a seek between a read and a write; read-ahead that can't be sought back over goes
        f.rpos = 0
        f.rend = 0
    }
    if f.kind == .Stdout || f.kind == .Stderr {
        /*
         * Upstream: stdout is one FILE that print's lua_writestring writes to as well. Here print writes through the
         * state's write function, so stdout's bytes go there at once, not through a buffer of their own, keeping C's
         * order: the write function's buffer (process_write's, line by line) is the stream's, and mode None flushes it
         * after each write (cf_rawwrite).
         */
        if cf_rawwrite(f, bytes) != 0 {
            return 0
        }
        return bytes.count
    }
    if f.mode == .None {
        if cf_flush(f) != 0 || cf_rawwrite(f, bytes) != 0 {
            return 0
        }
        return bytes.count
    }
    if f.mode == .Line {
        last : usize = bytes.count
        for i in 0..<bytes.count {
            if bytes[i] == '\n' {
                last = i
            }
        }
        if last < bytes.count {
            head := bytes[0..<last + 1]
            tail := bytes[last + 1..]
            taken := cf_put(f, head)
            if taken < head.count {
                return taken
            }
            if f.wcount > 0 && cf_flush(f) != 0 {
                // glibc's count when the line's write fails: the line less its '\n', or the line, without the rest
                return if tail.count == 0 { head.count - 1 } else { head.count }
            }
            return head.count + cf_put(f, tail)
        }
    }
    return cf_put(f, bytes)
}

/**
 * Whether f's file is one seek and tell can ask the system about: any but Stdout and Stderr, and those when the state
 * writes through process_write, whose standard output and error are the process's.
 */
cf_seekable :: fn(f : ptr[mut CFile]) -> bool {
    if f.kind == .Stdout || f.kind == .Stderr {
        return cf_process_output(f) is_some
    }
    return true
}

/**
 * C's fseek: writes what's pending, and moves f's position, dropping its read-ahead and clearing the end-of-file
 * indicator once it has moved; a file that can't seek (a pipe, a terminal: ESPIPE) keeps its read-ahead.
 *
 * @return 0 when it moved; otherwise the errno (C's -1 with errno set).
 */
cf_seek :: fn(f : ptr[mut CFile], offset : i64, whence : i32) -> i32 {
    if !cf_seekable(f) {
        return ESPIPE
    }
    if f.wcount > 0 && cf_flush(f) != 0 {
        return f.err
    }
    if f.kind == .Stdout && f.L is_some {
        en := flush_process_output_checked(bit_cast[ptr[mut lua.lua_State]](f.L))
        if en != 0 {
            f.err = en
            return en
        }
    }
    adjusted := offset
    if whence == SEEK_CUR {
        adjusted -= cast[i64](f.rend - f.rpos)
    }
    _, en :: sys_seek(f.file, adjusted, whence)
    if en != 0 {
        return en
    }
    f.rpos = 0
    f.rend = 0
    f.eof = false
    return 0
}

/** C's ftell: f's position, counting what's buffered; en the errno when it can't be had (ESPIPE for a pipe). */
cf_tell :: fn(f : ptr[mut CFile]) -> (position : i64, en : i32) {
    if !cf_seekable(f) {
        return -1, ESPIPE
    }
    position, en :: sys_seek(f.file, 0, SEEK_CUR)
    if en != 0 {
        return -1, en
    }
    pending := cast[i64](f.wcount)
    if f.kind == .Stdout {
        out := cf_process_output(f)
        if out is_some {
            pending = cast[i64](bit_cast[ptr[mut ProcessOutput]](out).count)
        }
    }
    return position + pending - cast[i64](f.rend - f.rpos), 0
}

/**
 * C's setvbuf as glibc's: sets how f's writes are buffered. "no" writes what's pending first; "full" and "line" leave
 * it. A size other than the buffer's (size 0 keeps it) gives a new buffer, once the buffer holds nothing (Upstream:
 * glibc ignores the size when it's given no buffer, as liolib gives it none; the UCRT uses it).
 *
 * @return 0, or an errno (ENOMEM, or the flush's).
 */
cf_setvbuf :: fn(f : ptr[mut CFile], mode : BufMode, size : usize) -> i32 {
    if mode == .None && f.wcount > 0 && cf_flush(f) != 0 {
        return f.err
    }
    f.mode = mode
    if size > 0 && size != f.buf.count && f.wcount == 0 && f.rpos >= f.rend {
        bytes, error :: runtime.new_array(u8, size)
        if error != null {
            return ENOMEM
        }
        if f.ownbuf {
            runtime.free_array(f.buf)
        }
        f.buf = bytes
        f.ownbuf = true
        f.rpos = 0
        f.rend = 0
    }
    return 0
}

/** C's clearerr: clears f's end-of-file and error indicators. */
cf_clearerr :: fn(f : ptr[mut CFile]) {
    f.eof = false
    f.err = 0
}

/**
 * C's fclose: writes what's pending, closes the file (not standard input's; a tmpfile's is deleted by the system as
 * it's closed, sys_tmpfile), and frees what f owns (cf_release).
 *
 * @return 0 when it worked; otherwise the errno of the flush that failed.
 */
cf_close :: fn(f : ptr[mut CFile]) -> i32 {
    result : i32 = 0
    if cf_flush(f) != 0 {
        result = f.err
    }
    if f.kind == .Disk {
        os.close(f.file)
    }
    cf_release(f)
    return result
}

/** Frees what f owns (a buffer setvbuf made), closing nothing; f can't be used after. */
cf_release :: fn(f : ptr[mut CFile]) {
    if f.ownbuf {
        runtime.free_array(f.buf)
        f.ownbuf = false
    }
}
