package lua_standalone

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import lua from "vendor:lua"
import lua_os from "vendor:lua/os_lib"

/*
 * lua.c from Lua 5.5.1, translated to Hemera (vendor:lua's README.md). Under vendor/lua/LICENSE.txt, as upstream is.
 * Lua stand-alone interpreter
 *
 * Upstream's differences, each marked where it is:
 * - No C signals: Ctrl+C ends the program rather than stopping the running chunk (lstop and laction).
 * - Its statics (progname, l_getenv, the line reader) are an Interpreter, which pmain gets where upstream's gets argv.
 * - No readline library, and no LUA_MAXINPUT: a line is read from standard input whole, however long, where upstream's
 *   fgets reads at most 511 bytes at a time and takes a longer line as several (lua_readline).
 * - No dynamic readline: on Linux a library LUA_READLINELIB names gives upstream's warning that it can't be loaded
 *   (lua_initreadline).
 * - vendor:lua's base library reads no files: lua_os's loadfile and dofile replace its own.
 */

LUA_PROGNAME :: "lua"

LUA_INIT_VAR :: "LUA_INIT"

LUA_INITVARVERSION :: "LUA_INIT_5_5" // LUA_INIT_VAR LUA_VERSUFFIX

/** lua.c's statics, and pmain's argc and argv. */
Interpreter :: struct {
    /** The command line, the program's name first (argv). */
    argv : string[],
    /** The program's name for error messages; null in interactive mode, where there's none (progname). */
    progname : string?,
    /** Whether -E was given: environment variables are ignored (l_getenv is no_getenv). */
    noenv : bool,
    /** Standard output's buffer, which lua_writestring writes through. */
    output : lua_os.ProcessOutput,
    /**
     * Standard input as C's stdin: the one stream the REPL, io.stdin, debug.debug and dofile() read it through
     * (lua_os.lua_setprocessread).
     */
    input : lua_os.ProcessInput,
    /** The REPL's line, its bytes from the context's allocator (empty until the first line); lua_readline's buffer. */
    line : mut u8[],
}

/*
 ** Hook set by signal function to stop the interpreter.
 */
// Upstream: lstop and laction, the SIGINT handler setting it as a hook, aren't ported: Hemera has no C signals.

/** Writes that option badoption is wrong, and the usage, to standard error. */
print_usage :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], badoption : string) {
    progname := interp.progname or_else LUA_PROGNAME
    lua.lua_writestringerror(L, progname)
    lua.lua_writestringerror(L, ": ")
    if badoption.count > 1 && (badoption[1] == 'e' || badoption[1] == 'l') {
        lua.lua_writestringerror(L, "'")
        lua.lua_writestringerror(L, badoption)
        lua.lua_writestringerror(L, "' needs argument\n")
    }
    else {
        lua.lua_writestringerror(L, "unrecognized option '")
        lua.lua_writestringerror(L, badoption)
        lua.lua_writestringerror(L, "'\n")
    }
    lua.lua_writestringerror(L, "usage: ")
    lua.lua_writestringerror(L, progname)
    lua.lua_writestringerror(
        L,
        " [options] [script [args]]\n"
            + "Available options are:\n"
            + "  -e stat   execute string 'stat'\n"
            + "  -i        enter interactive mode after executing 'script'\n"
            + "  -l mod    require library 'mod' into global 'mod'\n"
            + "  -l g=mod  require library 'mod' into global 'g'\n"
            + "  -v        show version information\n"
            + "  -E        ignore environment variables\n"
            + "  -W        turn warnings on\n"
            + "  --        stop handling options\n"
            + "  -         stop handling options and execute stdin\n"
    )
}

/*
 ** Prints an error message, adding the program name in front of it
 ** (if present)
 */
l_message :: fn(L : ptr[mut lua.lua_State], pname : string?, msg : string) {
    if pname is_some {
        lua.lua_writestringerror(L, (pname or_else ""))
        lua.lua_writestringerror(L, ": ")
    }
    lua.lua_writestringerror(L, msg)
    lua.lua_writestringerror(L, "\n")
}

/*
 ** Check whether 'status' is not OK and, if so, prints the error
 ** message on the top of the stack.
 */
report :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], status : i32) -> Result[i32, lua.Thrown] {
    if status != lua.LUA_OK {
        msg := lua.lua_tostring(L, -1)? or_else "(error message not a string)"
        l_message(L, interp.progname, msg)
        lua.lua_pop(L, 1)? // remove message
    }
    return .Ok(status)
}

/*
 ** Message handler used to run all chunks
 */
// Upstream: a lua_CFunction; its type is that function type's
msghandler :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    msg := lua.lua_tostring(L, 1)?
    if msg is_none {
        // is error object not a string?
        if lua.luaL_callmeta(L, 1, "__tostring")? != 0 && lua.lua_type(L, -1) == lua.LUA_TSTRING {
            // that produces a string?
            return .Ok(1) // that is the message
        }
        else {
            msg = lua.lua_pushfstring(L, "(error object is a %s value)", lua.luaL_typename(L, 1))?
        }
    }
    lua.luaL_traceback(L, L, (msg or_else ""), 1)? // append a standard traceback
    return .Ok(1) // return the traceback
}

/*
 ** Interface to 'lua_pcall', which sets appropriate message function
 ** and C-signal handler. Used to run all chunks.
 */
docall :: fn(L : ptr[mut lua.lua_State], narg : i32, nres : i32) -> Result[i32, lua.Thrown] {
    base := lua.lua_gettop(L) - narg // function index
    lua.lua_pushcfunction(L, msghandler) // push message handler
    lua.lua_insert(L, base) // put it under function and args
    // Upstream: sets globalL and the SIGINT handler here, and resets the handler after
    status := lua.lua_pcall(L, narg, nres, base)?
    lua.lua_remove(L, base)? // remove message handler from the stack
    return .Ok(status)
}

print_version :: fn(L : ptr[mut lua.lua_State]) {
    lua.lua_writestring(L, lua.LUA_COPYRIGHT)
    lua.lua_writeline(L)
}

/*
 ** Create the 'arg' table, which stores all arguments from the
 ** command line ('argv'). It should be aligned so that, at index 0,
 ** it has 'arg_at(argv, script)', which is the script name. The arguments
 ** to the script (everything after 'script') go to positive indices;
 ** other arguments (before the script name) go to negative indices.
 ** If there is no script name, assume interpreter's name as base.
 ** (If there is no interpreter's name either, 'script' is -1, so
 ** table sizes are zero.)
 */
createargtable :: fn(L : ptr[mut lua.lua_State], argv : string[], script : i32) -> Result[void, lua.Thrown] {
    argc := cast[i32](argv.count)
    narg := argc - (script + 1) // number of positive indices
    lua.lua_createtable(L, narg, script + 1)?
    for i in 0..<argc {
        _ = lua.lua_pushstring(L, arg_at(argv, i))?
        lua.lua_rawseti(L, -2, cast[lua.lua_Integer](i - script))?
    }
    lua.lua_setglobal(L, "arg")?
    return .Ok
}

dochunk :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], status : i32) -> Result[i32, lua.Thrown] {
    s := status
    if s == lua.LUA_OK {
        s = docall(L, 0, 0)?
    }
    return report(L, interp, s)
}

/** Runs the file name, or standard input when it's null, reporting an error. */
dofile :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], name : string?) -> Result[i32, lua.Thrown] {
    return dochunk(L, interp, lua_os.luaL_loadfilex(L, name, "bt")?)
}

dostring :: fn(
    L : ptr[mut lua.lua_State],
    interp : ptr[mut Interpreter],
    s #escaping : string,
    name #escaping : string
) -> Result[i32, lua.Thrown] {
    return dochunk(L, interp, lua.luaL_loadbufferx(L, s, s.count, name, "t")?)
}

/*
 ** Receives 'globname[=modname]' and runs 'globname = require(modname)'.
 ** If there is no explicit modname and globname contains a '-', cut
 ** the suffix after '-' (the "version") to make the global name.
 */
dolibrary :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], name : string) -> Result[i32, lua.Thrown] {
    globname := name
    modname := name
    // Upstream: strchr, and '\0' written into argv to cut the names; here slices of the argument
    equals := index_of(name, '=')
    if equals < 0 {
        /*
         * no explicit name?
         * module name is equal to global name
         */
        suffix := index_of(modname, lua.LUA_IGMARK[0]) // look for a suffix mark
        if suffix >= 0 {
            globname = head(name, cast[usize](suffix)) // remove suffix from global name (once require succeeds)
        }
    }
    else {
        globname = head(name, cast[usize](equals)) // global name ends here
        modname = tail(name, cast[usize](equals) + 1) // module name starts after the '='
    }
    _ = lua.lua_getglobal(L, "require")?
    _ = lua.lua_pushstring(L, modname)?
    status := docall(L, 1, 1)? // call 'require(modname)'
    if status == lua.LUA_OK {
        lua.lua_setglobal(L, globname)? // globname = require(modname)
    }
    return report(L, interp, status)
}

/** Where c first is in s, or -1 (C's strchr). */
index_of :: fn(s : string, c : char) -> i64 {
    for ch, i in s {
        if ch == c {
            return cast[i64](i)
        }
    }
    return -1
}

/*
 ** Push on the stack the contents of table 'arg' from 1 to #arg
 */
pushargs :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    if lua.lua_getglobal(L, "arg")? != lua.LUA_TTABLE {
        _ = lua.luaL_error(L, "'arg' is not a table")?
    }
    n := cast[i32](lua.luaL_len(L, -1)?)
    lua.luaL_checkstack(L, n + 3, "too many arguments to script")?
    i : i32 = 1
    loop {
        if i > n {
            break
        }
        _ = lua.lua_rawgeti(L, -i, cast[lua.lua_Integer](i))
        i += 1
    }
    lua.lua_remove(L, -i)? // remove table from the stack
    return .Ok(n)
}

/** Runs the script arg_at(argv, script) with the arguments after it; "-" not after "--" is standard input. */
handle_script :: fn(
    L : ptr[mut lua.lua_State],
    interp : ptr[mut Interpreter],
    script : i32
) -> Result[i32, lua.Thrown] {
    argv := interp.argv
    fname : string? = arg_at(argv, script)
    if arg_at(argv, script) == "-" && arg_at(argv, script - 1) != "--" {
        fname = null // stdin
    }
    status := lua_os.luaL_loadfilex(L, fname, "bt")?
    if status == lua.LUA_OK {
        n := pushargs(L)? // push arguments to script
        status = docall(L, n, lua.LUA_MULTRET)?
    }
    return report(L, interp, status)
}

// bits of various argument indicators in 'args'
has_error :: 1 // bad option
has_i     :: 2 // -i
has_v     :: 4 // -v
has_e     :: 8 // -e
has_E     :: 16 // -E

/** arg's character at j, or NUL past its end, as upstream reads argv[i][j]. */
argchar :: fn(arg : string, j : usize) -> char {
    if j < arg.count {
        return arg[j]
    }
    return NUL
}

/*
 ** Traverses all arguments from 'argv', returning a mask with those
 ** needed before running any Lua code or an error code if it finds any
 ** invalid argument. In case of error, 'first' is the index of the bad
 ** argument.  Otherwise, 'first' is -1 if there is no program name,
 ** 0 if there is no script name, or the index of the script name.
 */
collectargs :: fn(interp : ptr[mut Interpreter], first : ptr[mut i32]) -> i32 {
    argv := interp.argv
    args : i32 = 0
    if argv.count > 0 {
        // is there a program name?
        if argv[0].count > 0 {
            // not empty?
            interp.progname = argv[0] // save it
        }
    }
    else {
        // no program name
        first^ = -1
        return 0
    }
    i : i32 = 1
    loop {
        if cast[usize](i) >= argv.count {
            break
        }
        // handle arguments
        first^ = i
        arg := arg_at(argv, i)
        if argchar(arg, 0) != '-' {
            // not an option?
            return args // stop handling options
        }
        // Upstream: a switch on argv[i][1] with fallthroughs
        option := argchar(arg, 1)
        if option == '-' {
            // '--'
            if argchar(arg, 2) != NUL {
                // extra characters after '--'?
                return has_error // invalid option
            }
            // if there is a script name, it comes after '--'
            first^ = if cast[usize](i + 1) < argv.count { i + 1 } else { 0 }
            return args
        }
        else if option == NUL {
            // '-'
            return args // script "name" is '-'
        }
        else if option == 'E' {
            if argchar(arg, 2) != NUL {
                // extra characters?
                return has_error // invalid option
            }
            args |= has_E
        }
        else if option == 'W' {
            if argchar(arg, 2) != NUL {
                // extra characters?
                return has_error // invalid option
            }
        }
        else if option == 'i' || option == 'v' {
            if option == 'i' {
                args |= has_i // (-i implies -v)
            }
            if argchar(arg, 2) != NUL {
                // extra characters?
                return has_error // invalid option
            }
            args |= has_v
        }
        else if option == 'e' || option == 'l' {
            if option == 'e' {
                args |= has_e
            }
            // both options need an argument
            if argchar(arg, 2) == NUL {
                // no concatenated argument?
                i += 1 // try next 'argv'
                if cast[usize](i) >= argv.count || argchar(arg_at(argv, i), 0) == '-' {
                    return has_error // no next argument or it is another option
                }
            }
        }
        else {
            // invalid option
            return has_error
        }
        i += 1
    }
    first^ = 0 // no script name
    return args
}

/*
 ** Processes options 'e' and 'l', which involve running Lua code, and
 ** 'W', which also affects the state.
 ** Returns 0 if some code raises an error.
 */
runargs :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], n : i32) -> Result[i32, lua.Thrown] {
    argv := interp.argv
    lua.lua_warning(L, "@off", 0) // by default, Lua stand-alone has warnings off
    i : i32 = 1
    loop {
        if i >= n {
            break
        }
        option := argchar(arg_at(argv, i), 1)
        lua.lua_assert(argchar(arg_at(argv, i), 0) == '-') // already checked
        if option == 'e' || option == 'l' {
            extra := tail(arg_at(argv, i), 2) // both options need an argument
            if extra.count == 0 {
                i += 1
                extra = arg_at(argv, i)
            }
            status := if option == 'e' {
                dostring(L, interp, extra, "=(command line)")?
            }
            else {
                dolibrary(L, interp, extra)?
            }
            if status != lua.LUA_OK {
                return .Ok(0)
            }
        }
        else if option == 'W' {
            lua.lua_warning(L, "@on", 0) // warnings on
        }
        i += 1
    }
    return .Ok(1)
}

/** The environment variable name, or null if it isn't set or -E was given (l_getenv, getenv or no_getenv). */
l_getenv :: fn(interp : ptr[mut Interpreter], name : string) -> string? {
    if interp.noenv {
        return null // Function to ignore environment variables, used by option -E
    }
    match os.get_environment(name) {
        case Ok(value) => return value // Upstream: getenv's is the environment's; this copy lasts the run
        case Error(error) => return null
    }
}

handle_luainit :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter]) -> Result[i32, lua.Thrown] {
    name := "=" + LUA_INITVARVERSION
    init := l_getenv(interp, LUA_INITVARVERSION)
    if init is_none {
        name = "=" + LUA_INIT_VAR
        init = l_getenv(interp, LUA_INIT_VAR) // try alternative name
    }
    if init is_none {
        return .Ok(lua.LUA_OK)
    }
    text := (init or_else "")
    if text.count > 0 && text[0] == '@' {
        return dofile(L, interp, text[1..])
    }
    else {
        return dostring(L, interp, text, name)
    }
}

/*
 ** {==================================================================
 ** Read-Eval-Print Loop (REPL)
 ** ===================================================================
 */

LUA_PROMPT :: "> "
LUA_PROMPT2 :: ">> "

/*
 ** lua_stdin_is_tty detects whether the standard input is a 'tty' (that
 ** is, whether we're running lua interactively).
 */
/**
 * Whether standard input is a terminal: upstream's isatty(0) (LUA_USE_POSIX) or _isatty(_fileno(stdin))
 * (LUA_USE_WINDOWS), here through the system's own calls, since std:os can't tell (stdin_is_terminal). A system with
 * neither takes it to be one, as upstream's ISO C definition.
 */
lua_stdin_is_tty :: fn() -> bool {
    return stdin_is_terminal()
}

/*
 * The system calls lua_stdin_is_tty needs, std:os having none (std:os should offer is_terminal(File)). Upstream: C's
 * isatty, and on Windows the UCRT's _isatty, which is true for a character device (a console, or NUL), as
 * GetFileType's FILE_TYPE_CHAR.
 */
#if OS == .Windows {
    KERNEL32 :: #library("kernel32")
    /** GetStdHandle(STD_INPUT_HANDLE): the process's standard input, null or INVALID_HANDLE_VALUE when it has none. */
    GetStdHandle #foreign(KERNEL32) : fn(which : u32) -> rawptr : ---
    /** The kind of file handle is: FILE_TYPE_CHAR (2) for a console or another character device. */
    GetFileType #foreign(KERNEL32) : fn(handle : rawptr) -> u32 : ---
    STD_INPUT_HANDLE : u32 : 0xFFFFFFF6
    FILE_TYPE_CHAR : u32 : 2

    /** Whether standard input is a character device, as _isatty says. */
    stdin_is_terminal :: fn() -> bool {
        handle := GetStdHandle(STD_INPUT_HANDLE)
        if handle == null {
            return false
        }
        return GetFileType(handle) == FILE_TYPE_CHAR
    }
}
#else_if OS == .Linux {
    #if TARGET_ARCH == .x86_64 {
        /** ioctl's system call number on x86-64. */
        SYS_IOCTL : u64 : 16
    }
    #else {
        /** ioctl's system call number on AArch64 and RISC-V. */
        SYS_IOCTL : u64 : 29
    }
    /** ioctl's request for a terminal's settings, which fails on anything else (what isatty asks). */
    TCGETS : u64 : 0x5401

    /** Whether standard input is a terminal: TCGETS on descriptor 0 succeeds, as glibc's isatty asks. */
    stdin_is_terminal :: fn() -> bool {
        termios : u8[64] // struct termios is 60 bytes
        result := runtime.linux_syscall(SYS_IOCTL, 0, TCGETS, cast[u64](&termios[0]))
        return result < 0xFFFFFFFFFFFFF001 // -4095 to -1 are failures
    }
}
#else_if OS == .Mac {
    LIBSYSTEM :: #library("System")
    isatty #foreign(LIBSYSTEM) : fn(descriptor : i32) -> i32 : ---

    /** Whether standard input is a terminal (isatty(0)). */
    stdin_is_terminal :: fn() -> bool {
        return isatty(0) != 0
    }
}
#else {
    /** Upstream's ISO C definition: assume stdin is a tty. */
    stdin_is_terminal :: fn() -> bool {
        return true
    }
}

/**
 * Shows prompt and reads a line from standard input (lua_readline with no readline library).
 *
 * Upstream: fgets into a LUA_MAXINPUT (512) buffer, so a line longer than 511 bytes comes as several; here the line
 * comes whole. Both read stdin's one stream (interp.input), which io.read and the others read too.
 *
 * @return The line without its newline (pushline's work upstream), in interp.line, valid until the next read; null at
 *     the end of input with nothing read, or when the line's buffer can't grow.
 */
lua_readline :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter], prompt : string) -> string? {
    lua.lua_writestring(L, prompt)
    lua_os.process_flush(&interp.output) // show prompt
    f := &interp.input.stream
    n : usize = 0
    loop {
        c := lua_os.cf_getc(f)
        if c == lua_os.CF_EOF {
            if n == 0 {
                return null // Upstream: fgets gives NULL at the end when it read nothing
            }
            break
        }
        if c == cast[i32]('\n') {
            break
        }
        if n >= interp.line.count {
            grown, error :: runtime.new_array(u8, if interp.line.count < 256 { 256 } else { 2 * interp.line.count })
            if error != null {
                return null
            }
            for i in 0..<n {
                if i < grown.count && i < interp.line.count {
                    grown[i] = interp.line[i]
                }
            }
            if interp.line.count > 0 {
                runtime.free_array(interp.line)
            }
            interp.line = grown
        }
        // Bounds: the buffer was grown past n above
        if n < interp.line.count {
            interp.line[n] = cast[u8](c)
        }
        n += 1
    }
    if n == 0 || interp.line.count == 0 {
        return ""
    }
    return string_of(&interp.line[0], min(n, interp.line.count))
}

/** The environment variable naming the readline library to load (LUA_RLLIB_VAR). */
LUA_RLLIB_VAR :: "LUA_READLINELIB"

/**
 * Initializes the readline system (lua_initreadline): there's none to load, so on Linux, where upstream's
 * LUA_USE_DLOPEN build tries to load the library LUA_READLINELIB names, a library named in the variable gives
 * upstream's warning that it can't be loaded, and the REPL reads lines itself (lua_readline). Elsewhere nothing, as
 * upstream's builds without dlopen (Windows) or with readline linked in (macOS).
 *
 * Upstream: tries the variable's library, or the default "libreadline.so" when it isn't set (or -E was given), and
 * warns when that fails; with no dynamic libraries the port can load neither, but warns only for a library the
 * environment names, since a warning for the default would come in every interactive session with warnings on.
 */
lua_initreadline :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter]) {
    if OS != .Linux {
        return void
    }
    rllib := l_getenv(interp, LUA_RLLIB_VAR) // name of readline library
    if rllib is_none {
        return void
    }
    lua.lua_warning(L, "unable to load readline library '", 1)
    lua.lua_warning(L, rllib or_else "", 1)
    lua.lua_warning(L, "'", 0)
}

/*
 ** Return the string to be used as a prompt by the interpreter. Leave
 ** the string (or nil, if using the default value) on the stack, to keep
 ** it anchored.
 */
get_prompt :: fn(L : ptr[mut lua.lua_State], firstline : bool) -> Result[string, lua.Thrown] {
    if lua.lua_getglobal(L, if firstline { "_PROMPT" } else { "_PROMPT2" })? == lua.LUA_TNIL {
        return .Ok(if firstline { LUA_PROMPT } else { LUA_PROMPT2 }) // use the default
    }
    else {
        // apply 'tostring' over the value
        unused : usize = 0
        p := lua.luaL_tolstring(L, -1, &unused)?
        lua.lua_remove(L, -2)? // remove original value
        return .Ok(p)
    }
}

// mark in error messages for incomplete statements
EOFMARK :: "<eof>"

/*
 ** Check whether 'status' signals a syntax error and the error
 ** message at the top of the stack ends with the above mark for
 ** incomplete statements.
 */
incomplete :: fn(L : ptr[mut lua.lua_State], status : i32) -> Result[bool, lua.Thrown] {
    if status == lua.LUA_ERRSYNTAX {
        msg := lua.lua_tostring(L, -1)? or_else ""
        if strings.ends_with(msg, EOFMARK) {
            return .Ok(true)
        }
    }
    return .Ok(false) // else...
}

/*
 ** Prompt the user, read a line, and push it into the Lua stack.
 */
pushline :: fn(
    L : ptr[mut lua.lua_State],
    interp : ptr[mut Interpreter],
    firstline : bool
) -> Result[bool, lua.Thrown] {
    prmt := get_prompt(L, firstline)?
    b := lua_readline(L, interp, prmt)
    lua.lua_pop(L, 1)? // remove prompt
    if b is_none {
        return .Ok(false) // no input
    }
    // Upstream: removes the line's newline here; read_line gives it without
    line := (b or_else "")
    _ = lua.lua_pushlstring(L, line, line.count)?
    return .Ok(true)
}

/*
 ** Try to compile line on the stack as 'return <line>;'; on return, stack
 ** has either compiled chunk or original line (if compilation failed).
 */
addreturn :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    line := lua.lua_tostring(L, -1)? or_else "" // original line
    retline := lua.lua_pushfstring(L, "return %s;", line)?
    status := lua.luaL_loadbufferx(L, retline, retline.count, "=stdin", "t")?
    if status == lua.LUA_OK {
        lua.lua_remove(L, -2)? // remove modified line
    }
    else {
        lua.lua_pop(L, 2)? // pop result from 'luaL_loadbufferx' and modified line
    }
    return .Ok(status)
}

checklocal :: fn(L : ptr[mut lua.lua_State], text : string) {
    line := text
    loop {
        // skip spaces
        if line.count == 0 || (line[0] != ' ' && line[0] != '\t') {
            break
        }
        line = line[1..]
    }
    // Upstream: strchr(space, *(line + szloc)), which also matches the '\0' ending a bare "local"
    if line.count >= 5
        && line[0..<5] == "local"
        && (line.count == 5 || line[5] == ' ' || line[5] == '\t' || line[5] == NUL) {
        // "local" followed by a space?
        lua.lua_writestringerror(L, "warning: locals do not survive across lines in interactive mode")
        lua.lua_writestringerror(L, "\n")
    }
}

/*
 ** Read multiple lines until a complete Lua statement or an error not
 ** for an incomplete statement. Start with first line already read in
 ** the stack.
 */
multiline :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter]) -> Result[i32, lua.Thrown] {
    line := lua.lua_tostring(L, 1)? or_else "" // get first line
    checklocal(L, line)
    loop {
        // repeat until gets a complete statement
        status := lua.luaL_loadbufferx(L, line, line.count, "=stdin", "t")? // try it
        if !incomplete(L, status)? || !pushline(L, interp, false)? {
            return .Ok(status) // should not or cannot try to add continuation line
        }
        lua.lua_remove(L, -2)? // remove error message (from incomplete line)
        _ = lua.lua_pushliteral(L, "\n")? // add newline...
        lua.lua_insert(L, -2) // ...between the two lines
        lua.lua_concat(L, 3)? // join them
        line = lua.lua_tostring(L, 1)? or_else "" // get what is has
    }
}

/*
 ** Read a line and try to load (compile) it first as an expression (by
 ** adding "return " in front of it) and second as a statement. Return
 ** the final status of load/call with the resulting function (if any)
 ** in the top of the stack.
 */
loadline :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter]) -> Result[i32, lua.Thrown] {
    lua.lua_settop(L, 0)?
    if !pushline(L, interp, true)? {
        return .Ok(-1) // no input
    }
    status := addreturn(L)?
    if status != lua.LUA_OK {
        // 'return ...' did not work?
        status = multiline(L, interp)? // try as command, maybe with continuation lines
    }
    // Upstream: lua_saveline keeps the line in readline's history; there's none
    lua.lua_remove(L, 1)? // remove line from the stack
    lua.lua_assert(lua.lua_gettop(L) == 1)
    return .Ok(status)
}

/*
 ** Prints (calling the Lua 'print' function) any values on the stack
 */
l_print :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter]) -> Result[void, lua.Thrown] {
    n := lua.lua_gettop(L)
    if n > 0 {
        // any result to be printed?
        lua.luaL_checkstack(L, lua.LUA_MINSTACK, "too many results to print")?
        _ = lua.lua_getglobal(L, "print")?
        lua.lua_insert(L, 1)
        if lua.lua_pcall(L, n, 0, 0)? != lua.LUA_OK {
            message := lua.lua_tostring(L, -1)? or_else "(null)"
            l_message(L, interp.progname, lua.lua_pushfstring(L, "error calling 'print' (%s)", message)?)
        }
    }
    return .Ok
}

/*
 ** Do the REPL: repeatedly read (load) a line, evaluate (call) it, and
 ** print any results.
 */
doREPL :: fn(L : ptr[mut lua.lua_State], interp : ptr[mut Interpreter]) -> Result[void, lua.Thrown] {
    oldprogname := interp.progname
    interp.progname = null // no 'progname' on errors in interactive mode
    lua_initreadline(L, interp)
    loop {
        status := loadline(L, interp)?
        if status == -1 {
            break
        }
        if status == lua.LUA_OK {
            status = docall(L, 0, lua.LUA_MULTRET)?
        }
        if status == lua.LUA_OK {
            l_print(L, interp)?
        }
        else {
            _ = report(L, interp, status)?
        }
    }
    lua.lua_settop(L, 0)? // clear stack
    lua.lua_writeline(L)
    interp.progname = oldprogname
    return .Ok
}

// }==================================================================

/**
 * Opens the standard libraries (luai_openlibs), io and os among them through the openers main gave linit
 * (luaL_setoslibs), then lua_os's file loaders over the base library's; in a test build (`--setting=lua_tests=on`,
 * lua.LUA_TESTS), then the T library as global T, as ltests.h's luai_openlibs does.
 */
luai_openlibs :: fn(L : ptr[mut lua.lua_State]) -> Result[void, lua.Thrown] {
    lua.luaL_openselectedlibs(L, ~0, 0)? // The default is to open all standard libraries
    // Upstream: none; vendor:lua's loadfile and dofile read no files
    lua_os.luaopen_fileloaders(L)?
    if lua.LUA_TESTS {
        // ltests.h's luai_openlibs
        lua.luaL_requiref(L, "T", lua.luaB_opentests, 1)?
        lua.lua_pop(L, 1)?
    }
    return .Ok
}

/*
 ** Main body of stand-alone interpreter (to be called in protected mode).
 ** Reads the options and handles them all.
 */
// Upstream: a lua_CFunction; its type is that function type's
pmain :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    argc := cast[i32](lua.lua_tointeger(L, 1))
    // Upstream: argv; the Interpreter holds it, and lua.c's statics
    interp := cast[ptr[mut Interpreter]](lua.lua_touserdata(L, 2))
    argv := interp.argv
    script : i32 = 0
    args := collectargs(interp, &script)
    optlim := if script > 0 { script } else { argc } // first argv not an option
    lua.luaL_checkversion(L)? // check that interpreter has correct version
    if args == has_error {
        // bad arg?
        print_usage(L, interp, arg_at(argv, script)) // 'script' has index of bad arg.
        return .Ok(0)
    }
    if (args & has_v) != 0 {
        // option '-v'?
        print_version(L)
    }
    if (args & has_E) != 0 {
        // option '-E'?
        interp.noenv = true // program will ignore environment variables
        lua.lua_pushboolean(L, 1) // signal for libraries to ignore env. vars.
        lua.lua_setfield(L, lua.LUA_REGISTRYINDEX, "LUA_NOENV")?
    }
    luai_openlibs(L)? // open standard libraries
    createargtable(L, argv, script)? // create table 'arg'
    _ = lua.lua_gc(L, lua.LUA_GCRESTART)? // start GC...
    _ = lua.lua_gc(L, lua.LUA_GCGEN)? // ...in generational mode
    if handle_luainit(L, interp)? != lua.LUA_OK {
        // run LUA_INIT
        return .Ok(0) // error running LUA_INIT
    }
    if runargs(L, interp, optlim)? == 0 {
        // execute arguments -e, -l, and -W
        return .Ok(0) // something failed
    }
    if script > 0 {
        // execute main script (if there is one)
        if handle_script(L, interp, script)? != lua.LUA_OK {
            return .Ok(0) // interrupt in case of error
        }
    }
    if (args & has_i) != 0 {
        // -i option?
        doREPL(L, interp)? // do read-eval-print loop
    }
    else if script < 1 && (args & (has_e | has_v)) == 0 {
        // no active option?
        if lua_stdin_is_tty() {
            // running in interactive mode?
            print_version(L)
            doREPL(L, interp)? // do read-eval-print loop
        }
        else {
            _ = dofile(L, interp, null)? // executes stdin as a file
        }
    }
    lua.lua_pushboolean(L, 1) // signal no errors
    return .Ok(1)
}

/**
 * The state (luaL_newstate). In a test build (`--setting=lua_tests=on`), the debug allocator's limit comes from the
 * environment variable MEMLIMIT, a count of bytes, as ltests.c's debug_realloc reads it (debug_newstatelimit); unset or
 * not a number, no limit.
 *
 * @return The state, or null without memory.
 */
luai_newstate :: fn() -> ptr[mut lua.lua_State]? {
    if lua.LUA_TESTS {
        limit : u64 = 0
        match os.get_environment("MEMLIMIT") {
            case Ok(text) => {
                // Upstream: strtoul, its leading digits
                for c in text {
                    if c < '0' || c > '9' {
                        break
                    }
                    limit = limit * 10 + (cast[u64](c) - cast[u64]('0'))
                }
                strings.free_string(text)
            }
            case Error(error) => {}
        }
        return lua.debug_newstatelimit(context.allocator, lua.luaL_makeseed(null), limit)
    }
    return lua.luaL_newstate()
}

/** EXIT_SUCCESS and EXIT_FAILURE, as C's. */
EXIT_SUCCESS :: 0
EXIT_FAILURE :: 1

main :: fn() -> int {
    interp := runtime.new(Interpreter) // Upstream: lua.c's statics and argv
    interp.argv = os.arguments()
    interp.progname = LUA_PROGNAME
    made := luai_newstate() // create state
    if made is_none {
        // Upstream: l_message(argv[0], ...), through lua_writestringerror, which here needs a state
        runtime.write_error(if interp.argv.count > 0 { interp.argv[0] } else { LUA_PROGNAME })
        runtime.write_error(": cannot create state: not enough memory\n")
        return EXIT_FAILURE
    }
    L := bit_cast[ptr[mut lua.lua_State]](made)
    // Upstream: none; lua_writestring writes to stdout and stderr itself
    lua_os.lua_setprocesswrite(L, &interp.output)
    lua_os.lua_setprocesspackage(L) // Upstream: none; package reaches files and the environment through these
    lua_os.lua_setprocessread(L, &interp.input) // Upstream: none; every reader of stdin reads through this
    /*
     * Upstream: none; io and os are lua_os's, which linit opens (and package.loadlib's luaopen_ functions find) through
     * these
     */
    lua.luaL_setoslibs(L, lua_os.luaopen_io, lua_os.luaopen_os)
    status : i32 = lua.LUA_ERRRUN
    result := 0
    // Upstream: a raise outside the protected calls calls the panic function, which ends the program
    match run_pmain(L, interp) {
        case Ok(done) => {
            status = done
            result = lua.lua_toboolean(L, -1) // get result
            match report(L, interp, status) {
                case Ok(reported) => {}
                case Error(thrown) => lua.Thrown_release(thrown)
            }
        }
        case Error(thrown) => lua.Thrown_release(thrown)
    }
    /*
     * Upstream: none; C's exit flushes every stream after lua_close, but io's standard files are the state's here, gone
     * with it, so what's buffered in them is written first (fflush(NULL))
     */
    match lua_os.cf_flushall(L) {
        case Ok => {}
        case Error(thrown) => lua.Thrown_release(thrown)
    }
    lua.lua_close(L)
    lua_os.process_flush(&interp.output)
    lua_os.process_input_release(&interp.input)
    if interp.line.count > 0 {
        runtime.free_array(interp.line)
    }
    return if result != 0 && status == lua.LUA_OK { EXIT_SUCCESS } else { EXIT_FAILURE }
}

/** main's part that can raise: pmain called in protected mode, its status returned with its result on the top. */
run_pmain :: fn(L : ptr[mut lua.lua_State], interp #escaping : ptr[mut Interpreter]) -> Result[i32, lua.Thrown] {
    _ = lua.lua_gc(L, lua.LUA_GCSTOP)? // stop GC while building state
    lua.lua_pushcfunction(L, pmain) // to call 'pmain' in protected mode
    lua.lua_pushinteger(L, cast[lua.lua_Integer](interp.argv.count)) // 1st argument
    lua.lua_pushlightuserdata(L, cast[rawptr](interp)) // 2nd argument
    return lua.lua_pcall(L, 2, 1, 0) // do the call
}

/** argv[i], or "" past the arguments, where upstream's argv ends in NULL. */
arg_at :: fn(argv : string[], i : i32) -> string {
    if i >= 0 && cast[usize](i) < argv.count {
        return argv[cast[usize](i)]
    }
    return ""
}

/** s past its first n bytes, or "" when it has no more (argv[i] + n). */
tail :: fn(s : string, n : usize) -> string {
    if n <= s.count {
        return s[n..]
    }
    return ""
}

/** s's first n bytes, or all of it when it has fewer. */
head :: fn(s : string, n : usize) -> string {
    if n <= s.count {
        return s[0..<n]
    }
    return s
}

/** C's '\0', which ends a C string: what argchar gives past an argument's end. */
NUL :: cast[char](0)
