package lua_os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import os from "std:os"
import lua from "vendor:lua"

/*
 * liolib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard I/O (and system) library
 *
 * Upstream's FILE is a CFile (cfile.hsc), over std:os's files; luaL_Stream's f points at one. Its differences from C's
 * stdio are cfile.hsc's: files are binary on every platform, and standard output and error go through the state's
 * write function.
 */

/** Whether all of liolib.c is ported. */
LIOLIB_PORTED :: true

/* accepted extensions to 'mode' in 'fopen' */
L_MODEEXT :: "b"

/* Check whether 'mode' matches '[rwa]%+?[L_MODEEXT]*' */
/**
 * Whether mode is one fopen takes: 'r', 'w' or 'a', then an optional '+', then only L_MODEEXT's characters; read up to
 * its first '\0', as C reads it ("r\0junk" is "r").
 */
l_checkmode :: fn(given : string) -> bool {
    mode := c_string(given) // Upstream: a const char *, which ends at its '\0'
    if mode.count == 0 || lua.cstr_chr("rwa", cast[u8](mode[0])) < 0 {
        return false
    }
    at : usize = 1
    if at < mode.count && mode[at] == '+' {
        at += 1 // skip if char is '+'
    }
    for i in at..<mode.count {
        if lua.cstr_chr(L_MODEEXT, cast[u8](mode[i])) < 0 {
            return false // check extensions
        }
    }
    return true
}

/*
 ** {======================================================
 ** l_popen spawns a new process connected to the current
 ** one through the file streams.
 ** =======================================================
 */

/**
 * Whether mode is one popen takes (l_checkmodep): "r" or "w", and on Windows, as its _popen, either followed by 'b'
 * or 't'; read up to its first '\0', as C reads it.
 */
l_checkmodep :: fn(given : string) -> bool {
    m := c_string(given) // Upstream: a const char *, which ends at its '\0'
    if m.count == 0 || (m[0] != 'r' && m[0] != 'w') {
        return false
    }
    if m.count == 1 {
        return true
    }
    #if OS == .Windows {
        /* Windows accepts "[rw][bt]?" as valid modes */
        return m.count == 2 && (m[1] == 'b' || m[1] == 't')
    }
    #else {
        return false
    }
}

/* }====================================================== */

IO_PREFIX  :: "_IO_"
IOPREF_LEN :: 4 // (sizeof(IO_PREFIX)/sizeof(char) - 1)
IO_INPUT   :: "_IO_input" // (IO_PREFIX "input")
IO_OUTPUT  :: "_IO_output" // (IO_PREFIX "output")

LStream :: alias lua.luaL_Stream

/** The file handle at index 1 (tolstream); raises when it isn't one. */
tolstream :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut LStream], lua.Thrown] {
    return .Ok(cast[ptr[mut LStream]](lua.luaL_checkudata(L, 1, lua.LUA_FILEHANDLE)?))
}

/** Whether p is closed (isclosed): its closef is null. */
isclosed :: fn(p : ptr[LStream]) -> bool {
    return p.closef is_none
}

/**
 * Sets up the CFile in p's userdata (newprefile's room) over kind and file, and makes it p's stream.
 *
 * @return The CFile, which p.f points at.
 */
stream_room :: fn(
    p #escaping : ptr[mut LStream],
    kind : CFileKind,
    file : os.File,
    readable : bool,
    writable : bool
) -> ptr[mut CFile] {
    f := cast[ptr[mut CFile]](cast[rawptr](p) + size_of(LStream))
    buf := view_of(cast[ptr[mut u8]](cast[rawptr](p) + size_of(LStream) + size_of(CFile)), CFILE_BUFSIZ)
    cf_init(f, buf, kind, file, readable, writable)
    p.f = cast[ptr[mut u8]](f)
    return f
}

/** p's CFile; p must have one (an open stream, or one being closed). */
cfile_of :: fn(p : ptr[LStream]) -> ptr[mut CFile] {
    return cast[ptr[mut CFile]](bit_cast[ptr[mut u8]](p.f))
}

/** io.type(obj): "file", "closed file", or fail for anything not a file handle. */
// Upstream: a lua_CFunction; its type is that function type's
io_type :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.luaL_checkany(L, 1)?
    found := lua.luaL_testudata(L, 1, lua.LUA_FILEHANDLE)?
    p := cast[ptr[mut LStream]](found)
    if found == null {
        lua.luaL_pushfail(L) // not a file
    }
    else if isclosed(p) {
        _ = lua.lua_pushliteral(L, "closed file")?
    }
    else {
        _ = lua.lua_pushliteral(L, "file")?
    }
    return .Ok(1)
}

/** A file handle's __tostring: "file (closed)", or "file (0x...)" with its stream's address. */
// Upstream: a lua_CFunction; its type is that function type's
f_tostring :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    if isclosed(p) {
        _ = lua.lua_pushliteral(L, "file (closed)")?
    }
    else {
        _ = lua.lua_pushfstring(L, "file (%p)", cast[rawptr](cfile_of(p)))?
    }
    return .Ok(1)
}

/*
 ** The creation of strings while reading a file can trigger the GC,
 ** and a finalizer can close the file being read. So, the read functions
 ** that create strings must always recheck the file after those points.
 */
/**
 * p's stream, for use until the next call that can make an object (and so run a finalizer, which can close p).
 *
 * Upstream: 5.5.1 bug 12 (commit 564aab7622), split from tofile. Here a closed CFile stays in its userdata, but its
 * system file is closed (and its handle may be another file's by then) and a buffer setvbuf made is freed.
 *
 * @return p's CFile. Raises "attempt to use a closed file" when p is closed.
 */
getopenfile :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream]) -> Result[ptr[mut CFile], lua.Thrown] {
    if intrinsics.unlikely(isclosed(p)) {
        _ = lua.luaL_error(L, "attempt to use a closed file")?
    }
    lua.lua_assert(p.f is_some)
    return .Ok(cfile_of(p))
}

/**
 * The file handle at index 1, open (toopenstream); Upstream: 5.5.1 bug 12 (commit 564aab7622).
 *
 * @return Its stream. Raises for a closed file, or a value that isn't a file handle.
 */
toopenstream :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut LStream], lua.Thrown] {
    p := tolstream(L)?
    _ = getopenfile(L, p)? // ensure stream is open
    return .Ok(p)
}

/**
 * The open stream at index 1 (tofile), for use until the next call that can make an object (getopenfile).
 *
 * @return Its CFile. Raises for a closed file, or a value that isn't a file handle.
 */
tofile :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut CFile], lua.Thrown] {
    p := toopenstream(L)?
    return .Ok(cfile_of(p))
}

/*
 ** When creating file handles, always creates a 'closed' file handle
 ** before opening the actual file; so, if there is a memory error, the
 ** handle is in a consistent state.
 */
/**
 * Pushes a new file handle, closed (closef null) and without a stream, with the handles' metatable.
 *
 * Upstream: the userdata is the luaL_Stream alone, its FILE from the C library; here it has room for its CFile and the
 * CFile's buffer after it (stream_room), so a memory error comes from the state's allocator before anything is opened,
 * and the collector frees them with the handle.
 */
newprefile :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut LStream], lua.Thrown] {
    room :: lua.lua_newuserdatauv(L, size_of(LStream) + size_of(CFile) + CFILE_BUFSIZ, 0)?
    p := cast[ptr[mut LStream]](room.data)
    p.f = null
    p.closef = null // mark file handle as 'closed'
    lua.luaL_setmetatable(L, lua.LUA_FILEHANDLE)?
    return .Ok(p)
}

/*
 ** Calls the 'close' function from a file handle. The 'volatile' avoids
 ** a bug in some versions of the Clang compiler (e.g., clang 3.0 for
 ** 32 bits).
 */
/** Closes the handle at index 1 with its closef, marking it closed first; closef's results. */
aux_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    cf := p.closef or_return lua.luaL_error(L, "file is already closed") // Upstream: none; no caller closes one twice
    p.closef = null // mark stream as closed
    return cf(L) // close it
}

/** file:close(): closes the file; its close function's results. */
// Upstream: a lua_CFunction; its type is that function type's
f_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    _ = toopenstream(L)? // make sure argument is an open stream
    return aux_close(L)
}

/** io.close([file]): closes file, or the default output file. */
// Upstream: a lua_CFunction; its type is that function type's
io_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    if lua.lua_isnone(L, 1) {
        // no argument?
        _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, IO_OUTPUT)? // use default output
    }
    return f_close(L)
}

/** A file handle's __gc and __close: closes it, unless it's closed or was never opened. */
// Upstream: a lua_CFunction; its type is that function type's
f_gc :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    if !isclosed(p) && p.f is_some {
        _ = aux_close(L)? // ignore closed and incompletely open files
    }
    return .Ok(0)
}

/*
 ** Function to close regular files. Can only be called by 'aux_close',
 ** which in turn is only called after checks that the stream is open.
 */
/** Closes a file io.open or io.tmpfile made (io_fclose): luaL_fileresult's results. */
// Upstream: a lua_CFunction; its type is that function type's
io_fclose :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    f := cfile_of(p)
    cf_unlink(L, 1)?
    en := cf_close(f) // Upstream: fclose
    return lua.luaL_fileresult(L, if en == 0 { 1 } else { 0 }, null, en, errno_text(en))
}

/** Pushes a new file handle that closes with io_fclose, without a stream yet. */
newfile :: fn(L : ptr[mut lua.lua_State]) -> Result[ptr[mut LStream], lua.Thrown] {
    p := newprefile(L)?
    p.f = null
    p.closef = io_fclose
    return .Ok(p)
}

/**
 * Opens fname with mode into a new file handle pushed (opencheck); raises "cannot open file 'fname' (reason)" when it
 * can't.
 */
opencheck :: fn(L : ptr[mut lua.lua_State], fname : string, mode : string) -> Result[void, lua.Thrown] {
    p := newfile(L)?
    en :: l_fopen(p, fname, mode)
    if intrinsics.unlikely(en != 0) {
        _ = lua.luaL_error(L, "cannot open file '%s' (%s)", fname, errno_text(en))?
    }
    cf_link(L, -1)?
    return .Ok
}

/**
 * C's fopen over std:os: "r" reads a file that's there; "w" writes one made or emptied; "a" appends, making it, its
 * position at the end (as glibc's: ftell gives the size); '+' adds the other direction ("r+" doesn't make or empty the
 * file, "w+" does, "a+" makes it and writes at its end, its position at the start). 'b' changes nothing: files are
 * always binary (cfile.hsc).
 *
 * @param p The handle, from newfile, whose stream it becomes (p.f) when it opens.
 * @param name The file's name, up to its first '\0' (as C's string ends there).
 * @param given A mode l_checkmode accepts, likewise up to its first '\0'.
 * @return 0 when it opened; otherwise the errno, and p.f stays null.
 */
// Upstream: none; C's fopen
l_fopen :: fn(p #escaping : ptr[mut LStream], name : string, given : string) -> i32 {
    fname := c_string(name)
    mode := c_string(given)
    if mode.count == 0 {
        return EINVAL
    }
    plus := mode.count > 1 && mode[1] == '+'
    kind := mode[0]
    opened : os.File
    if kind == 'r' {
        match os.open(fname, if plus { os.OpenMode.READ_WRITE } else { os.OpenMode.READ }) {
            case Ok(file) => opened = file
            case Error(error) => return errno_of(error)
        }
    }
    else {
        // Make (and for 'w' empty) the file, then for '+' open it again to read too, which std:os's modes don't do
        match os.open(fname, if kind == 'w' { os.OpenMode.WRITE } else { os.OpenMode.APPEND }) {
            case Ok(file) => opened = file
            case Error(error) => return errno_of(error)
        }
        if plus {
            os.close(opened)
            match os.open(fname, .READ_WRITE) {
                case Ok(file) => opened = file
                case Error(error) => return errno_of(error)
            }
        }
    }
    f := stream_room(p, .Disk, opened, kind == 'r' || plus, kind != 'r' || plus)
    f.append = kind == 'a' && plus
    if kind == 'a' && !plus {
        // glibc's fopen moves an "a" file (appending, not reading) to its end
        _, _ = sys_seek(opened, 0, SEEK_END)
    }
    return 0
}

/** io.open(filename [, mode]): a file handle, or fail, a message and an error number. */
// Upstream: a lua_CFunction; its type is that function type's
io_open :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    filename := lua.luaL_checkstring(L, 1)?
    mode := lua.luaL_optstring(L, 2, "r")? or_else "r"
    p := newfile(L)?
    md := mode // to traverse/check mode
    lua.luaL_argcheck(L, l_checkmode(md), 2, "invalid mode")?
    en :: l_fopen(p, filename, mode)
    if en != 0 {
        return lua.luaL_fileresult(L, 0, filename, en, errno_text(en))
    }
    cf_link(L, -1)?
    return .Ok(1)
}

/*
 ** Function to close 'popen' files. See note in 'io_fclose'.
 */
/** Closes a file io.popen made and waits for its command (io_pclose): luaL_execresult's results. */
// Upstream: a lua_CFunction; its type is that function type's
io_pclose :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    f := cfile_of(p)
    cf_unlink(L, 1)?
    _ = cf_flush(f)
    status := sys_pclose(f.pipe) // Upstream: l_pclose
    cf_release(f)
    return lua.luaL_execresult(L, status.stat, status.what, status.en, errno_text(status.en))
}

/**
 * io.popen(prog [, mode]): a file handle reading the command's output ("r") or writing its input ("w"), or fail, a
 * message and an error number.
 */
// Upstream: a lua_CFunction; its type is that function type's
io_popen :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    filename := lua.luaL_checkstring(L, 1)?
    mode := lua.luaL_optstring(L, 2, "r")? or_else "r"
    p := newprefile(L)?
    lua.luaL_argcheck(L, l_checkmodep(mode), 2, "invalid mode")?
    // Upstream: l_popen is (fflush(NULL), popen(c,m)) on POSIX
    cf_flushall(L)?
    writing := mode.count > 0 && mode[0] == 'w'
    pipe, en :: sys_popen(c_string(filename), writing) // Upstream: the command ends at its '\0' as C's string does
    if en == ENOSYS {
        return lua.luaL_error(L, "'popen' not supported")
    }
    if en != 0 {
        return lua.luaL_fileresult(L, 0, filename, en, errno_text(en))
    }
    stream := stream_room(p, .Pipe, pipe.file, !writing, writing)
    stream.pipe = pipe
    p.closef = io_pclose
    cf_link(L, -1)?
    return .Ok(1)
}

/**
 * io.tmpfile(): a new file, open to read and write, deleted by the system once it's closed, or when the program ends
 * without closing it (sys_tmpfile: at once on POSIX, as C's tmpfile there; on close or exit on Windows, as the UCRT's);
 * or fail, a message and an error number.
 */
// Upstream: a lua_CFunction; its type is that function type's
io_tmpfile :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := newfile(L)?
    file, en :: sys_tmpfile()
    if en != 0 {
        return lua.luaL_fileresult(L, 0, null, en, errno_text(en))
    }
    _ = stream_room(p, .Disk, file, true, true)
    cf_link(L, -1)?
    return .Ok(1)
}

/**
 * The default input or output file's stream (getiostream; Upstream: 5.5.1 bug 12 (commit 564aab7622), which gives the
 * stream rather than its file, for getopenfile).
 *
 * @return The stream, open. Raises "default input file is closed" and its kin.
 */
getiostream :: fn(L : ptr[mut lua.lua_State], findex : string) -> Result[ptr[mut LStream], lua.Thrown] {
    _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, findex)?
    p := cast[ptr[mut LStream]](lua.lua_touserdata(L, -1))
    if intrinsics.unlikely(isclosed(p)) {
        _ = lua.luaL_error(
            L,
            "default %s file is closed",
            (if findex.count >= IOPREF_LEN { findex[IOPREF_LEN..] } else { findex })
        )?
    }
    return .Ok(p)
}

/** io.input and io.output: sets the default file f from a name (opened with mode) or a handle; returns the default. */
g_iofile :: fn(L : ptr[mut lua.lua_State], f : string, mode : string) -> Result[i32, lua.Thrown] {
    if !lua.lua_isnoneornil(L, 1) {
        filename := lua.lua_tostring(L, 1)?
        if filename is_some {
            opencheck(L, filename or_else "", mode)?
        }
        else {
            _ = toopenstream(L)? // check that it's a valid file handle
            lua.lua_pushvalue(L, 1)
        }
        lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, f)?
    }
    /* return current value */
    _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, f)?
    return .Ok(1)
}

/** io.input([file]): the default input file, set first when file is given. */
// Upstream: a lua_CFunction; its type is that function type's
io_input :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return g_iofile(L, IO_INPUT, "r")
}

/** io.output([file]): the default output file, set first when file is given. */
// Upstream: a lua_CFunction; its type is that function type's
io_output :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return g_iofile(L, IO_OUTPUT, "w")
}

/*
 ** maximum number of arguments to 'f:lines'/'io.lines' (it + 3 must fit
 ** in the limit for upvalues of a closure)
 */
MAXARGLINE :: 250

/*
 ** Auxiliary function to create the iteration function for 'lines'.
 ** The iteration function is a closure over 'io_readline', with
 ** the following upvalues:
 ** 1) The file being read (first value in the stack)
 ** 2) the number of arguments to read
 ** 3) a boolean, true iff file has to be closed when finished ('toclose')
 ** *) a variable number of format arguments (rest of the stack)
 */
/** Pushes the iteration function for lines over the file at 1 and the formats above it; raises past MAXARGLINE. */
aux_lines :: fn(L : ptr[mut lua.lua_State], toclose : bool) -> Result[void, lua.Thrown] {
    n := lua.lua_gettop(L) - 1 // number of arguments to read
    lua.luaL_argcheck(L, n <= MAXARGLINE, MAXARGLINE + 2, "too many arguments")?
    lua.lua_pushvalue(L, 1) // file
    lua.lua_pushinteger(L, cast[lua.lua_Integer](n)) // number of arguments to read
    lua.lua_pushboolean(L, if toclose { 1 } else { 0 }) // close/not close file when finished
    lua.lua_rotate(L, 2, 3) // move the three values to their positions
    lua.lua_pushcclosure(L, io_readline, 3 + n)?
    return .Ok
}

/** file:lines(...): an iterator reading the file with the formats given, which doesn't close it. */
// Upstream: a lua_CFunction; its type is that function type's
f_lines :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    _ = toopenstream(L)? // check that it's a valid file handle
    aux_lines(L, false)?
    return .Ok(1)
}

/*
 ** Return an iteration function for 'io.lines'. If file has to be
 ** closed, also returns the file itself as a second result (to be
 ** closed as the state at the exit of a generic for).
 */
/**
 * io.lines([filename, ...]): an iterator over the default input, or over filename opened here (then also nil, nil
 * and the file, to be closed by a generic for); raises when filename can't be opened.
 */
// Upstream: a lua_CFunction; its type is that function type's
io_lines :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    toclose := false
    if lua.lua_isnone(L, 1) {
        lua.lua_pushnil(L) // at least one argument
    }
    if lua.lua_isnil(L, 1) {
        // no file name?
        _ = lua.lua_getfield(L, lua.LUA_REGISTRYINDEX, IO_INPUT)? // get default input
        lua.lua_replace(L, 1)? // put it at index 1
        _ = toopenstream(L)? // check that it's a valid file handle
        toclose = false // do not close it after iteration
    }
    else {
        // open a new file
        filename := lua.luaL_checkstring(L, 1)?
        opencheck(L, filename, "r")?
        lua.lua_replace(L, 1)? // put file at index 1
        toclose = true // close it after iteration
    }
    aux_lines(L, toclose)? // push iteration function
    if toclose {
        lua.lua_pushnil(L) // state
        lua.lua_pushnil(L) // control
        lua.lua_pushvalue(L, 1) // file is the to-be-closed variable (4th result)
        return .Ok(4)
    }
    else {
        return .Ok(1)
    }
}

/*
 ** {======================================================
 ** READ
 ** =======================================================
 */

/* maximum length of a numeral */
L_MAXLENNUM :: 200

/* auxiliary structure used by 'read_number' */
RN :: struct #scoped {
    f    : ptr[mut CFile], // file being read
    c    : i32, // current character (look ahead)
    n    : i32, // number of elements in buffer 'buff'
    buff : u8[L_MAXLENNUM + 1], // +1 for ending '\0'
}

/*
 ** Add current char to buffer (if not out of space) and read next one
 */
/** Keeps rn's current character and reads the next; 0 (and the numeral invalidated) when the buffer is full. */
nextc :: fn(rn : ptr[mut RN]) -> i32 {
    if intrinsics.unlikely(rn.n >= L_MAXLENNUM) {
        // buffer overflow?
        rn.buff[0] = '\0' // invalidate result
        return 0 // fail
    }
    else {
        at := cast[usize](rn.n)
        if at < rn.buff.count {
            rn.buff[at] = cast[u8](rn.c) // save current char
        }
        rn.n += 1
        rn.c = cf_getc(rn.f) // read next one
        return 1
    }
}

/*
 ** Accept current char if it is in 'set' (of size 2)
 */
/** Keeps rn's current character if it's set[0] or set[1]: nextc's result, or 0. */
test2 :: fn(rn : ptr[mut RN], set : string) -> i32 {
    if set.count >= 2 && (rn.c == cast[i32](set[0]) || rn.c == cast[i32](set[1])) {
        return nextc(rn)
    }
    else {
        return 0
    }
}

/*
 ** Read a sequence of (hex)digits
 */
/** Keeps a run of (hex) digits: how many. */
readdigits :: fn(rn : ptr[mut RN], hex : bool) -> i32 {
    count : i32 = 0
    loop {
        isdig := if hex { lua.lisxdigit(rn.c) } else { lua.lisdigit(rn.c) }
        if !(isdig && nextc(rn) != 0) {
            break
        }
        count += 1
    }
    return count
}

/*
 ** Read a number: first reads a valid prefix of a numeral into a buffer.
 ** Then it calls 'lua_stringtonumber' to check whether the format is
 ** correct and to convert it to a Lua number. This function allocates
 ** nothing, so it cannot run a finalizer and it can use a FILE* without
 ** rechecking it.
 */
/**
 * Reads a numeral from p's file and pushes its value (1), or pushes nil (0) when it isn't one.
 *
 * @return 1 or 0. Raises "attempt to use a closed file" (Upstream: 5.5.1 bug 12, commit 564aab7622).
 */
read_number :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream]) -> Result[i32, lua.Thrown] {
    rn : RN
    count : i32 = 0
    hex := false
    decp : u8[2]
    f := getopenfile(L, p)?
    rn.f = f
    rn.n = 0
    decp[0] = lua.lua_getlocaledecpoint() // get decimal point from locale
    decp[1] = '.' // always accept a dot
    loop #at_least_once {
        rn.c = cf_getc(rn.f)
    }
    while rn.c != CF_EOF && lua.lisspace(rn.c) // skip spaces (Upstream: isspace(EOF) is false)
    _ = test2(&rn, "-+") // optional sign
    if test2(&rn, "00") != 0 {
        if test2(&rn, "xX") != 0 {
            hex = true // numeral is hexadecimal
        }
        else {
            count = 1 // count initial '0' as a valid digit
        }
    }
    count += readdigits(&rn, hex) // integral part
    if test2(&rn, string_of(&decp[0], 2)) != 0 {
        // decimal point?
        count += readdigits(&rn, hex) // fractional part
    }
    if count > 0 && test2(&rn, if hex { "pP" } else { "eE" }) != 0 {
        // exponent mark?
        _ = test2(&rn, "-+") // exponent sign
        _ = readdigits(&rn, false) // exponent digits
    }
    cf_ungetc(rn.f, rn.c) // unread look-ahead char
    numeral := lua.cstr_string(rn.buff[..<min(cast[usize](rn.n), rn.buff.count)]) // finish string
    if intrinsics.likely(numeral.count > 0 && lua.lua_stringtonumber(L, numeral) != 0) {
        return .Ok(1) // ok, it is a valid number
    }
    else {
        // invalid format
        lua.lua_pushnil(L) // "result" to be removed
        return .Ok(0) // read fails
    }
}

/**
 * Pushes "" and gives whether p's file has more to read (1), or is at its end (0).
 *
 * @return 1 or 0. Raises "attempt to use a closed file" (Upstream: 5.5.1 bug 12, commit 564aab7622).
 */
test_eof :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream]) -> Result[i32, lua.Thrown] {
    f := getopenfile(L, p)?
    c := cf_getc(f)
    cf_ungetc(f, c) // no-op when c == EOF
    _ = lua.lua_pushliteral(L, "")?
    return .Ok(if c != CF_EOF { 1 } else { 0 })
}

/**
 * Reads a line from p's file and pushes it, without its '\n' when chop is true; 1 if it read anything (a newline or
 * something else), else 0.
 *
 * @return 1 or 0. Raises a memory error, and "attempt to use a closed file" when a finalizer run by the buffer's
 *     growth closed the file (Upstream: 5.5.1 bug 12, commit 564aab7622).
 */
read_line :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream], chop : bool) -> Result[i32, lua.Thrown] {
    b : lua.luaL_Buffer = ---
    c : i32 = 0
    lua.luaL_buffinit(L, &b)
    loop #at_least_once {
        // may need to read several chunks to get whole line
        buff := lua.luaL_prepbuffer(&b)? // preallocate buffer space
        i : usize = 0
        f := getopenfile(L, p)?
        loop {
            if i >= lua.LUAL_BUFFERSIZE || i >= buff.count {
                break
            }
            c = cf_getc(f)
            if c == CF_EOF || c == cast[i32]('\n') {
                break
            }
            buff[i] = cast[u8](c) // read up to end of line or buffer limit
            i += 1
        }
        lua.luaL_addsize(&b, i)
    }
    while c != CF_EOF && c != cast[i32]('\n') // repeat until end of line
    if !chop && c == cast[i32]('\n') {
        // want a newline and have one?
        lua.luaL_addchar(&b, '\n')? // add ending newline to result
    }
    lua.luaL_pushresult(&b)? // close buffer
    /* return ok if read something (either a newline or something else) */
    return .Ok(if c == cast[i32]('\n') || lua.lua_rawlen(L, -1) > 0 { 1 } else { 0 })
}

/**
 * Reads the rest of p's file and pushes it.
 *
 * Raises a memory error, and "attempt to use a closed file" (Upstream: 5.5.1 bug 12, commit 564aab7622).
 */
read_all :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream]) -> Result[void, lua.Thrown] {
    nr : usize = 0
    b : lua.luaL_Buffer = ---
    lua.luaL_buffinit(L, &b)
    loop #at_least_once {
        // read file in chunks of LUAL_BUFFERSIZE bytes
        pbuff := lua.luaL_prepbuffer(&b)?
        f := getopenfile(L, p)?
        nr = cf_read(f, pbuff[..<min(pbuff.count, lua.LUAL_BUFFERSIZE)])
        lua.luaL_addsize(&b, nr)
    }
    while nr == lua.LUAL_BUFFERSIZE
    lua.luaL_pushresult(&b)? // close buffer
    return .Ok
}

/**
 * Reads up to n bytes from p's file and pushes them.
 *
 * @return 1 if it read any, else 0. Raises a memory error, and "attempt to use a closed file" (Upstream: 5.5.1 bug 12,
 *     commit 564aab7622).
 */
read_chars :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream], n : usize) -> Result[i32, lua.Thrown] {
    b : lua.luaL_Buffer = ---
    lua.luaL_buffinit(L, &b)
    pbuff := lua.luaL_prepbuffsize(&b, n)? // prepare buffer to read whole block
    /* try to read 'n' chars */
    nr := cf_read(getopenfile(L, p)?, pbuff[..<min(pbuff.count, n)])
    lua.luaL_addsize(&b, nr)
    lua.luaL_pushresult(&b)? // close buffer
    return .Ok(if nr > 0 { 1 } else { 0 }) // true iff read something
}

/**
 * Reads from p's file with the formats from index first on (a line without any), pushing a value for each, fail for
 * the first that fails and nothing after it; on a read error, fail, its message and errno instead.
 *
 * Upstream: 5.5.1 bug 12 (commit 564aab7622): it takes the stream, and each read rechecks that it's open
 * (getopenfile), as a finalizer run by a string's creation can close it.
 *
 * @return The number of results pushed. Raises "invalid format", a memory error, and "attempt to use a closed file".
 */
g_read :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream], first : i32) -> Result[i32, lua.Thrown] {
    nargs := lua.lua_gettop(L) - 1
    n : i32 = 0
    success : i32 = 0
    cf_clearerr(getopenfile(L, p)?)
    if nargs == 0 {
        // no arguments?
        success = read_line(L, p, true)?
        n = first + 1 // to return 1 result
    }
    else {
        /* ensure stack space for all results and for auxlib's buffer */
        lua.luaL_checkstack(L, nargs + 5, "too many arguments")? // Upstream: 5.5.1 bug 12's commit (was LUA_MINSTACK)
        success = 1
        n = first
        loop {
            if nargs == 0 || success == 0 {
                break
            }
            nargs -= 1
            if lua.lua_type(L, n) == lua.LUA_TNUMBER {
                l := cast[usize](lua.luaL_checkinteger(L, n)?)
                success = if l == 0 { test_eof(L, p)? } else { read_chars(L, p, l)? }
            }
            else {
                opt := lua.luaL_checkstring(L, n)?
                at : usize = 0
                if opt.count > 0 && opt[0] == '*' {
                    at = 1 // skip optional '*' (for compatibility)
                }
                option := if at < opt.count { opt[at] } else { '\0' }
                switch option {
                    case 'n':
                        // number
                        success = read_number(L, p)?
                    case 'l':
                        // line
                        success = read_line(L, p, true)?
                    case 'L':
                        // line with end-of-line
                        success = read_line(L, p, false)?
                    case 'a':
                        // file
                        read_all(L, p)? // read entire file
                        success = 1 // always success
                    case _: return lua.luaL_argerror(L, n, "invalid format")
                }
            }
            n += 1
        }
    }
    f := getopenfile(L, p)?
    if f.err != 0 {
        return lua.luaL_fileresult(L, 0, null, f.err, errno_text(f.err))
    }
    if success == 0 {
        lua.lua_pop(L, 1)? // remove last result
        lua.luaL_pushfail(L) // push nil instead
    }
    return .Ok(n - first)
}

/** io.read(...): g_read over the default input. */
// Upstream: a lua_CFunction; its type is that function type's
io_read :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return g_read(L, getiostream(L, IO_INPUT)?, 1)
}

/** file:read(...): g_read over the file. */
// Upstream: a lua_CFunction; its type is that function type's
f_read :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return g_read(L, toopenstream(L)?, 2)
}

/*
 ** Iteration function for 'lines'.
 */
/**
 * The lines iterator: reads with its formats, giving what was read; at the end nothing (closing the file when it
 * opened it); raises a read error's message, and "attempt to use a closed file" (Upstream: 5.5.1 bug 12, commit
 * 564aab7622; it was "file is already closed", checked only before reading).
 */
// Upstream: a lua_CFunction; its type is that function type's
io_readline :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := cast[ptr[mut LStream]](lua.lua_touserdata(L, lua.lua_upvalueindex(1)))
    n := cast[i32](lua.lua_tointeger(L, lua.lua_upvalueindex(2)))
    lua.lua_settop(L, 1)?
    lua.luaL_checkstack(L, n, "too many arguments")?
    for i in 1..=n {
        // push arguments to 'g_read'
        lua.lua_pushvalue(L, lua.lua_upvalueindex(3 + i))
    }
    n = g_read(L, p, 2)? // 'n' is number of results
    lua.lua_assert(n > 0) // should return at least a nil
    if lua.lua_toboolean(L, -n) != 0 {
        // read at least one value?
        return .Ok(n) // return them
    }
    else {
        // first result is false: EOF or error
        if n > 1 {
            // is there error information?
            /* 2nd result is error message */
            return lua.luaL_error(L, "%s", lua.lua_tostring(L, -n + 1)? or_else "")
        }
        if lua.lua_toboolean(L, lua.lua_upvalueindex(3)) != 0 {
            // generator created file?
            lua.lua_settop(L, 0)? // clear stack
            lua.lua_pushvalue(L, lua.lua_upvalueindex(1)) // push file at index 1
            n = f_close(L)? // close it (Upstream: 5.5.1 bug 12, commit 564aab7622; was aux_close)
            // Upstream: from upstream bd1578bdc5 (after 5.5.1): close's error was dropped
            if n > 1 {
                // error?
                return lua.luaL_error(L, "%s", lua.lua_tostring(L, -n + 1)? or_else "")
            }
        }
        return .Ok(0)
    }
}

/* }====================================================== */

/**
 * Writes the values from index arg on to p's file, numbers as tostring writes them; on an error, fail, its message,
 * errno and how many bytes were written.
 *
 * Upstream: 5.5.1 bug 12 (commit 564aab7622): it takes the stream and checks it's open once, as nothing here makes an
 * object.
 *
 * @return 1 (the file, already on the top) or 4. Raises when a value is neither a string nor a number, and "attempt
 *     to use a closed file".
 */
g_write :: fn(L : ptr[mut lua.lua_State], p : ptr[LStream], start : i32) -> Result[i32, lua.Thrown] {
    arg := start
    nargs := lua.lua_gettop(L) - arg
    totalbytes : usize = 0 // total number of bytes written
    f := getopenfile(L, p)?
    loop {
        if nargs == 0 {
            break
        }
        nargs -= 1
        // for each argument
        buff : u8[lua.LUA_N2SBUFFSZ]
        s : string
        len := cast[usize](lua.lua_numbertocstring(L, arg, buff[..])) // try as a number
        if len > 0 {
            // did conversion work (value was a number)?
            len -= 1
            s = string_of(&buff[0], len)
        }
        else {
            /*
             * The argument 'arg' cannot be a number, due to the previous check, so the next function cannot create a
             * string and therefore cannot activate the GC
             */
            s = lua.luaL_checklstring(L, arg, &len)?
        }
        numbytes := cf_write(f, s) // bytes written in one call to 'fwrite'
        totalbytes += numbytes
        if numbytes < len {
            // write error?
            en := if f.err != 0 { f.err } else { EIO }
            nres := lua.luaL_fileresult(L, 0, null, en, errno_text(en))?
            lua.lua_pushinteger(L, cast[lua.lua_Integer](totalbytes))
            return .Ok(nres + 1) // return fail, error msg., error code, and counter
        }
        arg += 1
    }
    return .Ok(1) // no errors; file handle already on stack top
}

/** io.write(...): g_write to the default output; returns it. */
// Upstream: a lua_CFunction; its type is that function type's
io_write :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return g_write(L, getiostream(L, IO_OUTPUT)?, 1)
}

/** file:write(...): g_write to the file; returns it. */
// Upstream: a lua_CFunction; its type is that function type's
f_write :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := toopenstream(L)?
    lua.lua_pushvalue(L, 1) // push file at the stack top (to be returned)
    return g_write(L, p, 2)
}

/** The names of f_seek's whence: "set", "cur", "end" (SEEK_SET, SEEK_CUR, SEEK_END). */
SEEK_MODENAMES :: string.["set", "cur", "end"]

/** file:seek([whence [, offset]]): the new position from the file's start, or fail, a message and errno. */
// Upstream: a lua_CFunction; its type is that function type's
f_seek :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    f := tofile(L)?
    op := lua.luaL_checkoption(L, 2, "cur", SEEK_MODENAMES[..])?
    p3 := lua.luaL_optinteger(L, 3, 0)?
    offset := cast[i64](p3) // Upstream: l_seeknum, 64 bits as here
    lua.luaL_argcheck(L, cast[lua.lua_Integer](offset) == p3, 3, "not an integer in proper range")?
    en := cf_seek(f, offset, op) // mode[op] is op: SEEK_SET, SEEK_CUR, SEEK_END are 0, 1, 2
    if intrinsics.unlikely(en != 0) {
        return lua.luaL_fileresult(L, 0, null, en, errno_text(en)) // error
    }
    else {
        position, tell_error :: cf_tell(f)
        if tell_error != 0 {
            return lua.luaL_fileresult(L, 0, null, tell_error, errno_text(tell_error))
        }
        lua.lua_pushinteger(L, cast[lua.lua_Integer](position))
        return .Ok(1)
    }
}

/** The names of f_setvbuf's modes: "no", "full", "line" (_IONBF, _IOFBF, _IOLBF). */
SETVBUF_MODENAMES :: string.["no", "full", "line"]

/** file:setvbuf(mode [, size]): sets the file's buffering; true, or fail, a message and errno. */
// Upstream: a lua_CFunction; its type is that function type's
f_setvbuf :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    f := tofile(L)?
    op := lua.luaL_checkoption(L, 2, null, SETVBUF_MODENAMES[..])?
    sz := lua.luaL_optinteger(L, 3, cast[lua.lua_Integer](lua.LUAL_BUFFERSIZE))?
    mode := if op == 0 { BufMode.None } else if op == 1 { BufMode.Full } else { BufMode.Line }
    // Upstream: setvbuf's size is a size_t; here a size of 0 or less, or one too big, keeps the buffer's size
    size : usize = if sz > 0 && sz <= 0x4000_0000 { cast[usize](sz) } else { 0 }
    en := cf_setvbuf(f, mode, size)
    return lua.luaL_fileresult(L, if en == 0 { 1 } else { 0 }, null, en, errno_text(en))
}

/** Flushes f: true, or fail, a message and errno. */
aux_flush :: fn(L : ptr[mut lua.lua_State], f : ptr[mut CFile]) -> Result[i32, lua.Thrown] {
    ok := cf_flush(f) == 0
    en := f.err
    return lua.luaL_fileresult(L, if ok { 1 } else { 0 }, null, en, errno_text(en))
}

/** file:flush(). */
// Upstream: a lua_CFunction; its type is that function type's
f_flush :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return aux_flush(L, tofile(L)?)
}

/** io.flush(): flushes the default output. */
// Upstream: a lua_CFunction; its type is that function type's
io_flush :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    return aux_flush(L, cfile_of(getiostream(L, IO_OUTPUT)?))
}

/*
 ** functions for 'io' library
 */
iolib :: lua.luaL_Reg.[
    .{name = "close", func = io_close},
    .{name = "flush", func = io_flush},
    .{name = "input", func = io_input},
    .{name = "lines", func = io_lines},
    .{name = "open", func = io_open},
    .{name = "output", func = io_output},
    .{name = "popen", func = io_popen},
    .{name = "read", func = io_read},
    .{name = "tmpfile", func = io_tmpfile},
    .{name = "type", func = io_type},
    .{name = "write", func = io_write}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/*
 ** methods for file handles
 */
meth :: lua.luaL_Reg.[
    .{name = "read", func = f_read},
    .{name = "write", func = f_write},
    .{name = "lines", func = f_lines},
    .{name = "flush", func = f_flush},
    .{name = "seek", func = f_seek},
    .{name = "close", func = f_close},
    .{name = "setvbuf", func = f_setvbuf}
]

/*
 ** metamethods for file handles
 */
metameth :: lua.luaL_Reg.[
    .{name = "__index", func = null}, // placeholder
    .{name = "__gc", func = f_gc},
    .{name = "__close", func = f_gc},
    .{name = "__tostring", func = f_tostring}
]

/** Makes the file handles' metatable (LUA_FILEHANDLE in the registry), its __index the method table. */
createmeta :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    _ = lua.luaL_newmetatable(L, lua.LUA_FILEHANDLE)? // metatable for file handles
    lua.luaL_setfuncs(L, metameth[..], 0)? // add metamethods to new metatable
    lua.luaL_newlibtable(L, meth[..])? // create method table
    lua.luaL_setfuncs(L, meth[..], 0)? // add file methods to method table
    lua.lua_setfield(L, -2, "__index")? // metatable.__index = method table
    lua.lua_pop(L, 1)? // pop metatable
    return .Ok
}

/*
 ** function to (not) close the standard files stdin, stdout, and stderr
 */
/** The standard files' close function: keeps them open, and returns fail and "cannot close standard file". */
// Upstream: a lua_CFunction; its type is that function type's
io_noclose :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    p.closef = io_noclose // keep file opened
    lua.luaL_pushfail(L)
    _ = lua.lua_pushliteral(L, "cannot close standard file")?
    return .Ok(2)
}

/**
 * Adds a standard file to the module on the top as fname, and to the registry as k when k isn't null.
 *
 * Upstream: takes C's stdin, stdout or stderr, static streams; here its kind. Standard input's stream is the
 * ProcessInput's that L's other readers of it share (lua_setprocessread), which outlives the handle as C's stdin does;
 * without one, a CFile in the handle over the process's standard input. Standard output's and error's are CFiles in
 * the handle, writing through L's write function. The handle is added to L's open files, so it's flushed with them.
 * Without standard input (on Windows, a process with no console or redirection), its reads fail.
 */
createstdfile :: fn(
    L : ptr[mut lua.lua_State],
    kind : CFileKind,
    k : string?,
    fname : string
) -> Result[void, lua.Thrown] {
    p := newprefile(L)?
    shared := if kind == .Stdin { process_stdin(L) } else { null }
    if shared is_some {
        p.f = cast[ptr[mut u8]](bit_cast[ptr[mut CFile]](shared))
    }
    else {
        file, ok :: sys_standard_file(if kind == .Stdin { 0 } else if kind == .Stdout { 1 } else { 2 })
        readable := kind == .Stdin
        f := stream_room(p, kind, file, readable, !readable)
        f.L = lua.mainthread(lua.G(L))
    }
    cf_link(L, -1)?
    p.closef = io_noclose
    if k is_some {
        lua.lua_pushvalue(L, -1)
        lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, k or_else "")? // add file to registry
    }
    lua.lua_setfield(L, -2, fname)? // add file to module
    return .Ok
}

/** Opens the io library: its table, the file handles' metatable, and the standard files. */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_io :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    lua.luaL_newlib(L, iolib[..])? // new module
    createmeta(L)?
    /* create (and set) default files */
    createstdfile(L, .Stdin, IO_INPUT, "stdin")?
    createstdfile(L, .Stdout, IO_OUTPUT, "stdout")?
    createstdfile(L, .Stderr, null, "stderr")?
    return .Ok(1)
}
