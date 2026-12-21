package lua_os

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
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
 *   it to "\r\n" in text mode (a mode without 'b'). It's the port's choice for output too (output.hsc).
 * - Standard output and error write through the state's write function (lua_writestring), so io.write and print share
 *   one stream in order, as they share C's stdout.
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

/** A C FILE: a buffered stream over a file, in its file handle's userdata (liolib.hsc's newprefile). */
CFile :: struct {
    kind : CFileKind,
    /** The file, for Disk, Stdin and Pipe. */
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
    /** How writes are buffered. */
    mode : BufMode,
    /**
     * The buffer: read-ahead bytes [rpos, rend), or wcount bytes not yet written. In the file handle's userdata, or
     * from the context's allocator once setvbuf has resized it (ownbuf).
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
    /** A file to delete once closed (tmpfile's), empty for none; from the context's allocator. */
    tmppath : string,
    /** The state's open files (CFiles), for flushing them all as C's exit does. */
    next : ptr[mut CFile]?,
    prev : ptr[mut CFile]?,
}

/** The head of a state's list of open CFiles, in a userdata in the registry under IO_FILES. */
CFileList :: struct {
    head : ptr[mut CFile]?,
}

/** The registry's key for the state's CFileList. */
IO_FILES :: "_IO_files"

/**
 * Sets up a CFile over kind and file, buffered fully (C's default for files; standard output line-buffered, as the
 * write function buffers it, and standard error unbuffered).
 *
 * @param f Where the CFile is: in its file handle's userdata, after the luaL_Stream (newprefile).
 * @param buf Its buffer, CFILE_BUFSIZ bytes, also in the userdata; it lives as long as f.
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
    f.mode = if kind == .Stdout { BufMode.Line } else if kind == .Stderr { BufMode.None } else { BufMode.Full }
    f.buf = buf
}

/** Adds f to L's list of open files (the registry's IO_FILES), made the first time. Raises a memory error. */
cf_link :: fn(L : ptr[mut lua.lua_State], f #escaping : ptr[mut CFile]) -> Result[void, lua.Thrown] {
    list := cf_list(L)?
    f.next = list.head
    f.prev = null
    if list.head is_some {
        bit_cast[ptr[mut CFile]](list.head).prev = f
    }
    list.head = f
    return .Ok
}

/** L's list of open files, made the first time (in the registry, as IO_FILES). Raises a memory error. */
cf_list :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut CFileList], lua.Thrown] {
    if lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, IO_FILES)? == lua.LUA_TUSERDATA {
        list := cast[ptr[mut CFileList]](lua.lua_touserdata(L, -1))
        lua.lua_pop(L, 1)?
        return .Ok(list)
    }
    lua.lua_pop(L, 1)?
    list := cast[ptr[mut CFileList]]((lua.lua_newuserdatauv(L, size_of(CFileList), 0)?).data)
    list.head = null
    lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, IO_FILES)?
    return .Ok(list)
}

/** Takes f off its state's list (cf_link's), when it's on one. */
cf_unlink :: fn(L : ptr[mut lua.lua_State], f : ptr[mut CFile]) -> Result[void, lua.Thrown] {
    list := cf_list(L)?
    if f.prev is_some {
        bit_cast[ptr[mut CFile]](f.prev).next = f.next
    }
    else if list.head is_some && cast[rawptr](bit_cast[ptr[mut CFile]](list.head)) == cast[rawptr](f) {
        list.head = f.next
    }
    if f.next is_some {
        bit_cast[ptr[mut CFile]](f.next).prev = f.prev
    }
    f.next = null
    f.prev = null
    return .Ok
}

/** Flushes every open file of L's (C's fflush(NULL)), errors ignored. Raises a memory error. */
cf_flushall :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    list := cf_list(L)?
    at := list.head
    loop {
        f := at or_break
        _ = cf_flush(f)
        at = f.next
    }
    flush_process_output(L)
    return .Ok
}

/** Flushes the state's standard output (C's fflush(stdout)): its write function's buffer, when it's process_write. */
flush_process_output :: fn(L : ptr[mut lua.lua_State]) {
    g := lua.G(L)
    if is_process_write(g.writef) {
        process_flush(cast[ptr[mut ProcessOutput]](g.ud_write))
    }
}

/** Whether a write function is process_write, whose ud is a ProcessOutput. */
is_process_write :: fn(writef : lua.lua_WriteFunction?) -> bool {
    wf := writef or_return false
    return cast[rawptr](wf) == cast[rawptr](process_write)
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
            f.rend = count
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
        if dst.count - done >= f.buf.count {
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

/** Writes bytes to f's file or stream as they are, not buffered; 0, or the errno (also set as the error). */
cf_rawwrite :: fn(f : ptr[mut CFile], bytes : string) -> i32 {
    if bytes.count == 0 {
        return 0
    }
    if f.kind == .Stdout || f.kind == .Stderr {
        L := f.L or_return 0
        if f.kind == .Stdout {
            lua.lua_writestring(L, bytes)
            if f.mode == .None {
                flush_process_output(L)
            }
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
 * C's fflush: writes what f holds to be written; read-ahead is dropped, and the file's position moved back over it,
 * as glibc's fflush does for a file being read.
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
        flush_process_output(bit_cast[ptr[mut lua.lua_State]](f.L))
    }
    return 0
}

/** Drops f's read-ahead, moving the file's position back over it (where it can be moved). */
cf_dropread :: fn(f : ptr[mut CFile]) {
    ahead := f.rend - f.rpos
    f.rpos = 0
    f.rend = 0
    if ahead > 0 && f.kind == .Disk {
        _, _ = sys_seek(f.file, -cast[i64](ahead), SEEK_CUR)
    }
}

/**
 * C's fwrite: writes bytes to f through its buffer, as its mode says.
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
    if f.mode == .None || bytes.count >= f.buf.count {
        if cf_flush(f) != 0 {
            return 0
        }
        if cf_rawwrite(f, bytes) != 0 {
            return 0
        }
        return bytes.count
    }
    if bytes.count > f.buf.count - f.wcount {
        if cf_flush(f) != 0 {
            return 0
        }
    }
    newline := false
    for byte in string_bytes(bytes) {
        if f.wcount < f.buf.count {
            f.buf[f.wcount] = byte
            f.wcount += 1
        }
        if byte == '\n' {
            newline = true
        }
    }
    if (f.mode == .Line && newline) || f.wcount >= f.buf.count {
        if cf_flush(f) != 0 {
            // Upstream: fwrite reports the bytes it took into the buffer; the failure is ferror's
            return bytes.count
        }
    }
    return bytes.count
}

/**
 * C's fseek: writes what's pending, drops read-ahead, and moves f's position; clears the end-of-file indicator.
 *
 * @return 0 when it moved; otherwise the errno (C's -1 with errno set).
 */
cf_seek :: fn(f : ptr[mut CFile], offset : i64, whence : i32) -> i32 {
    if f.kind != .Disk {
        return ESPIPE
    }
    if f.wcount > 0 && cf_flush(f) != 0 {
        return f.err
    }
    adjusted := offset
    if whence == SEEK_CUR {
        adjusted -= cast[i64](f.rend - f.rpos)
    }
    f.rpos = 0
    f.rend = 0
    _, en :: sys_seek(f.file, adjusted, whence)
    if en != 0 {
        return en
    }
    f.eof = false
    return 0
}

/** C's ftell: f's position, counting what's buffered; en the errno when it can't be had. */
cf_tell :: fn(f : ptr[mut CFile]) -> (position : i64, en : i32) {
    if f.kind != .Disk {
        return -1, ESPIPE
    }
    position, en :: sys_seek(f.file, 0, SEEK_CUR)
    if en != 0 {
        return -1, en
    }
    return position + cast[i64](f.wcount) - cast[i64](f.rend - f.rpos), 0
}

/**
 * C's setvbuf: sets how f's writes are buffered, and its buffer's size (size 0 keeps the size it has); what's pending
 * is written first.
 *
 * @return 0, or an errno (ENOMEM).
 */
cf_setvbuf :: fn(f : ptr[mut CFile], mode : BufMode, size : usize) -> i32 {
    if cf_flush(f) != 0 {
        return f.err
    }
    f.mode = mode
    if size > 0 && size != f.buf.count && f.rpos >= f.rend {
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
 * C's fclose: writes what's pending, closes the file (not standard input's), deletes a tmpfile's, and frees what f
 * owns (cf_release).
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
        if f.tmppath.count > 0 {
            _ = os.delete_file(f.tmppath)
            strings.free_string(f.tmppath)
        }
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
    f.tmppath = ""
}
