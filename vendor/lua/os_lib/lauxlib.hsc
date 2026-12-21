package lua_os

import runtime from "base:runtime"
import os from "std:os"
import lua from "vendor:lua"

/*
 * lauxlib.c's file loaders from Lua 5.5.1, translated to Hemera (vendor:lua's README.md). Under LICENSE.txt, as
 * upstream is. vendor:lua reaches no files, so they are here, over std:os's files, where upstream's are over C's FILE.
 */

/** Upstream's BUFSIZ, the size of LoadF's reading area (C's default; the UCRT's is 512). */
BUFSIZ :: 512

/** A file being loaded: what getF reads it into. */
LoadF :: struct {
    n : u32, // number of pre-read characters
    f : os.File, // file being read
    // Upstream: none; whether f is the process's standard input, which isn't closed
    isstdin : bool,
    // Upstream: none; C's feof: a read gave 0 bytes
    eof : bool,
    // Upstream: none; C's ferror and errno: why a read failed, null if none did
    err : os.OsError?,
    /*
     * Upstream: none; standard input's shared stream (output.hsc's ProcessInput), read through in f's place when the
     * state has one, as C's readers share stdin; its indicators are eof's and err's
     */
    stream : ptr[mut CFile]?,
    buff : u8[BUFSIZ], // area for reading file
}

/**
 * C's getc over a LoadF's file: its next byte, or EOF (-1) at its end or on a read error (which sets lf.eof or lf.err,
 * as C's stream flags; the stream's own, when lf reads one).
 */
loadf_getc :: fn(lf : ptr[mut LoadF]) -> i32 {
    if lf.stream is_some {
        return cf_getc(bit_cast[ptr[mut CFile]](lf.stream))
    }
    if lf.eof || lf.err is_some {
        return EOF
    }
    byte : u8[1]
    match os.read(lf.f, byte[..]) {
        case Ok(count) => {
            if count == 0 {
                lf.eof = true
                return EOF
            }
            return cast[i32](byte[0])
        }
        case Error(error) => {
            lf.err = error
            return EOF
        }
    }
}

/** C's EOF, what getc gives at a file's end. */
EOF :: -1

/**
 * A lua_Reader over a LoadF: first the pre-read characters in buff, if any, then a block read from the file at a time,
 * then the end (size 0) once a read gave nothing or failed.
 *
 * @param ud The LoadF, on the heap.
 * @param size Set to the block's size.
 * @return The block, in lf.buff: valid until the next call.
 */
// Upstream: a lua_Reader; its type is that function type's
getF :: fn(L : ptr[mut lua.lua_State], ud : rawptr, size : ptr[mut usize]) -> Result[string, lua.Thrown] #unrestricted {
    lf := cast[LoadFHandle](ud)
    if lf.n > 0 {
        // are there pre-read characters to be read?
        size^ = cast[usize](lf.n) // return them (chars already in buffer)
        lf.n = 0 // no more pre-read characters
    }
    else {
        // read a block from file
        /*
         * 'fread' can return > 0 *and* set the EOF flag. If next call to
         * 'getF' called 'fread', it might still wait for user input.
         * The next check avoids this problem.
         */
        if lf.stream is_some {
            // Upstream: feof(lf->f), then fread
            stream := bit_cast[ptr[mut CFile]](lf.stream)
            if stream.eof {
                size^ = 0
                return .Ok("") // Upstream: NULL
            }
            size^ = cf_read(stream, lf.buff[..])
            return .Ok(string_of(&lf.buff[0], size^))
        }
        if lf.eof || lf.err is_some {
            size^ = 0
            return .Ok("") // Upstream: NULL
        }
        match os.read(lf.f, lf.buff[..]) {
            case Ok(count) => {
                size^ = count // read block
                if count == 0 {
                    lf.eof = true
                }
            }
            case Error(error) => {
                lf.err = error
                size^ = 0
            }
        }
    }
    return .Ok(string_of(&lf.buff[0], size^))
}

/**
 * C's strerror for the errors std:os reports, as glibc words them, so messages read as upstream's on Linux, on every
 * platform.
 *
 * Upstream: the C library's own words, which differ (the UCRT's ENOMEM is "Not enough space"). The errors themselves
 * are std:os's, which may not be the C library's for the same failure: opening a directory is IsADirectory ("Is a
 * directory") here, where the UCRT's fopen fails with EACCES ("Permission denied") and glibc's succeeds, so that
 * upstream's loadfile(".") says "cannot open .: Permission denied" on Windows and "cannot read ." on Linux.
 *
 * @return The text, a constant.
 */
// Upstream: none; strerror(errno)
oserror_text :: fn(err : os.OsError) -> string {
    match err {
        case .NotFound => return "No such file or directory"
        case .AccessDenied => return "Permission denied"
        case .AlreadyExists => return "File exists"
        case .NotADirectory => return "Not a directory"
        case .IsADirectory => return "Is a directory"
        case .DirectoryNotEmpty => return "Directory not empty"
        case .InvalidPath => return "Invalid argument"
        case .InvalidName => return "Invalid argument"
        case .OutOfMemory => return "Cannot allocate memory"
        case .WrongType => return "Wrong medium type"
        case .Unsupported => return "Function not implemented"
        case .Other => return "Input/output error"
    }
}

/**
 * Replaces the file's name at fnameindex (as "@name" or "=stdin") with the message "cannot <what> <name>", followed by
 * ": " and the system's reason when there is one.
 *
 * @param what "open", "reopen" or "read".
 * @param err The reason, upstream's errno; null for none.
 * @return LUA_ERRFILE, the message on the top. Raises a memory error.
 */
errfile :: fn(
    L : ptr[mut lua.lua_State],
    what : string,
    fnameindex : i32,
    err : os.OsError?
) -> Result[i32, lua.Thrown] {
    name := lua.lua_tostring(L, fnameindex)? or_else ""
    // Upstream: lua_tostring(L, fnameindex) + 1; the name starts with '@' or '='
    filename := if name.count > 0 { name[1..] } else { name }
    if err is_some {
        reason := err or_else .Other
        _ = lua.lua_pushfstring(L, "cannot %s %s: %s", what, filename, oserror_text(reason))?
    }
    else {
        _ = lua.lua_pushfstring(L, "cannot %s %s", what, filename)?
    }
    lua.lua_remove(L, fnameindex)?
    return .Ok(lua.LUA_ERRFILE)
}

/*
 ** Skip an optional BOM at the start of a stream. If there is an
 ** incomplete BOM (the first character is correct but the rest is
 ** not), returns the first character anyway to force an error
 ** (as no chunk can start with 0xEF).
 */
/** The first character of lf's file past a UTF-8 BOM, or the first character if the BOM is missing or incomplete. */
skipBOM :: fn(lf : ptr[mut LoadF]) -> i32 {
    c := loadf_getc(lf) // read first character
    if c == 0xEF && loadf_getc(lf) == 0xBB && loadf_getc(lf) == 0xBF {
        // correct BOM?
        return loadf_getc(lf) // ignore BOM and return next char
    }
    else {
        // no (valid) BOM
        return c // return first character
    }
}

/*
 ** reads the first character of file 'f' and skips an optional BOM mark
 ** in its beginning plus its first line if it starts with '#'. Returns
 ** true if it skipped the first line.  In any case, '*cp' has the
 ** first "valid" character of the file (after the optional BOM and
 ** a first-line comment).
 */
/**
 * Reads past lf's BOM, and its first line if that starts with '#', setting cp^ to the next character (EOF at the end).
 *
 * @return 1 if the first line was skipped, else 0.
 */
skipcomment :: fn(lf : ptr[mut LoadF], cp : ptr[mut i32]) -> i32 {
    c := skipBOM(lf)
    cp^ = c
    if c == cast[i32]('#') {
        // first line is a comment (Unix exec. file)?
        loop {
            // skip first line
            c = loadf_getc(lf)
        }
        while c != EOF && c != cast[i32]('\n')
        cp^ = loadf_getc(lf) // next character after comment, if present
        return 1 // there was a comment
    }
    else {
        return 0 // no comment
    }
}

/**
 * Loads the file filename as a Lua chunk named "@filename", or standard input as "=stdin" when filename is null,
 * without running it. A BOM and a first line starting with '#' are skipped (the line's newline kept, so line numbers
 * hold).
 *
 * Upstream: reads in text mode until it sees a binary chunk, then reopens the file in binary; here a file is always
 * read as bytes, so on Windows a "\r\n" reaches the lexer, which reads it as one line break, and a Ctrl-Z ('\x1A')
 * is a byte like any other, where Windows' text mode ends the file at it (lua.exe loads "return 1\x1A junk" as
 * "return 1"; here the lexer sees the '\x1A').
 *
 * @param filename The file's path, or null for standard input: read through the stream io.stdin and debug.debug share
 *     when the state has one (lua_setprocessread), so it starts where they stopped and leaves them what it didn't read;
 *     without one, from the process's standard input directly.
 * @param mode "b", "t", "bt" or null (both), as lua_load's.
 * @return LUA_OK with the chunk's function pushed; else LUA_ERRSYNTAX or LUA_ERRMEM from lua_load, or LUA_ERRFILE when
 *     the file can't be opened or read, with the message pushed. Raises a memory error pushing the name.
 */
luaL_loadfilex :: fn(
    L : ptr[mut lua.lua_State],
    filename : string?,
    mode #escaping : string?
) -> Result[i32, lua.Thrown] {
    lf := runtime.new(LoadF) // Upstream: on the C stack; lua_load keeps it as the reader's data
    defer runtime.free(lf)
    c : i32 = 0
    fnameindex := lua.lua_gettop(L) + 1 // index of filename on the stack
    if filename is_none {
        _ = lua.lua_pushliteral(L, "=stdin")?
        lf.stream = process_stdin(L) // Upstream: stdin, which every reader shares
        if lf.stream is_none {
            // Upstream: none; a state without lua_setprocessread reads standard input itself
            match os.standard_input() {
                case Ok(input) => lf.f = input
                // Upstream: stdin is always there; with none, it reads as an empty file
                case Error(error) => lf.eof = true
            }
        }
        lf.isstdin = true
    }
    else {
        name := filename or_else ""
        _ = lua.lua_pushfstring(L, "@%s", name)?
        match os.open(name, .READ) {
            case Ok(file) => lf.f = file
            case Error(error) => return errfile(L, "open", fnameindex, error)
        }
    }
    lf.n = 0
    if skipcomment(lf, &c) != 0 {
        // read initial portion
        lf.buff[0] = '\n' // add newline to correct line numbers (Upstream: at lf->n, 0 here)
        lf.n += 1
    }
    if c == cast[i32](lua.LUA_SIGNATURE[0]) {
        // binary file?
        lf.n = 0 // remove possible newline
        if !lf.isstdin {
            /*
             * "real" file?
             * Upstream: freopen(filename, "rb"); every read here is binary, so the file is opened again at its start
             */
            os.close(lf.f)
            lf.eof = false
            lf.err = null
            match os.open(filename or_else "", .READ) {
                case Ok(file) => lf.f = file
                case Error(error) => {
                    lf.isstdin = true // Upstream: freopen closed it; nothing to close
                    return errfile(L, "reopen", fnameindex, error)
                }
            }
            _ = skipcomment(lf, &c) // re-read initial portion
        }
    }
    if c != EOF {
        first := cast[usize](lf.n)
        // Bounds: lf.n is 0 or 1 here, which the prover can't see past the calls
        if first < BUFSIZ {
            lf.buff[first] = cast[u8](c) // 'c' is the first character
        }
        lf.n += 1
    }
    chunkname := lua.lua_tostring(L, -1)?
    status := lua.lua_load(L, getF, cast[rawptr](lf), chunkname, mode)
    readstatus := lf.err
    if lf.stream is_some && bit_cast[ptr[mut CFile]](lf.stream).err != 0 {
        readstatus = .Other // Upstream: ferror(lf->f); errfile's message has no reason here
    }
    if !lf.isstdin {
        os.close(lf.f) // close file (even in case of errors)
    }
    s := status?
    if readstatus is_some {
        lua.lua_settop(L, fnameindex)? // ignore results from 'lua_load'
        // Upstream: errno = 0 before this ("no useful error number until here"), so the message has no reason
        return errfile(L, "read", fnameindex, null)
    }
    lua.lua_remove(L, fnameindex)?
    return .Ok(s)
}

/** luaL_loadfilex with either mode (lauxlib.h's luaL_loadfile). */
luaL_loadfile :: fn(L : ptr[mut lua.lua_State], filename : string?) -> Result[i32, lua.Thrown] {
    return luaL_loadfilex(L, filename, null)
}

/** A LoadF on the heap, as getF gets it: its buffer is the reader's own memory, which the stream keeps. */
LoadFHandle :: distinct alias ptr[mut LoadF] #unrestricted
