package lua_os

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * liolib.c's io library through Lua snippets (lbaselib_tests.hsc's expect_base_snippet, with io and os opened) over
 * files in a temporary folder. The expectation is upstream's behavior: C lua.exe's output for the same lines where it's
 * portable, and glibc's where Windows' C library differs (each test says where). Files are always binary here.
 */

/**
 * io.open: upstream's mode check ('[rwa]%+?b*'), a missing file's fail, message and errno, and the standard files,
 * which don't close (files.lua's first block; C lua.exe gives the same lines).
 */
io_open_checks_modes_and_reports_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(pcall(io.open, f("x"), "rw"))
        \\P(pcall(io.open, f("x"), "rb+"))
        \\P(pcall(io.open, f("x"), ""))
        \\P(pcall(io.open, f("x"), "+"))
        \\P(io.open(f("none.txt")))
        \\P(io.type(io.stdout), io.type(42), io.type(io.stdin), getmetatable(io.stdin).__name)
        \\P(io.stdout:close())
        \\P(io.close(io.stdin))
        \\P(pcall(io.stdin.close))
        \\local h = assert(io.open(f("t.txt"), "w"))
        \\P(h:close())
        \\P(tostring(h), io.type(h), pcall(h.read, h))
        \\P(pcall(io.close, h))
        \\P(string.sub(tostring(io.stdout), 1, 6))
        \\os.remove(f("t.txt"))
    expected :: "2\tfalse\tbad argument #2 to 'io.open' (invalid mode)\n"
        + "2\tfalse\tbad argument #2 to 'io.open' (invalid mode)\n"
        + "2\tfalse\tbad argument #2 to 'io.open' (invalid mode)\n"
        + "2\tfalse\tbad argument #2 to 'io.open' (invalid mode)\n"
        + "3\tnil\tnone.txt: No such file or directory\t2\n"
        + "4\tfile\tnil\tfile\tFILE*\n"
        + "2\tnil\tcannot close standard file\n"
        + "2\tnil\tcannot close standard file\n"
        + "2\tfalse\tbad argument #1 to '?' (FILE* expected, got no value)\n"
        + "1\ttrue\n"
        + "4\tfile (closed)\tclosed file\tfalse\tattempt to use a closed file\n"
        + "2\tfalse\tattempt to use a closed file\n"
        + "1\tfile (\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * read: 'l', 'L', 'n' (with upstream's numeral prefixes and their failures), counts, 0 at the end, 'a' twice, and an
 * invalid format (files.lua's multiple-arguments and number-termination blocks; C lua.exe gives the same, but for
 * seek's positions, which count \r\n there in text mode).
 */
io_read_takes_every_format #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("t1.txt"), "w"))
        \\P(h:write("a line\n", 12, " ", 3.5, "\n0x1Fp1 -.5e1 0xX .e1 1e\n") == h)
        \\P(h:seek("cur"), h:seek("set", 2), h:seek("end"))
        \\h:close()
        \\h = assert(io.open(f("t1.txt")))
        \\P(h:read("l", "n", "n", "L"))
        \\P(h:read("n", "n", 1, "n"))
        \\P(h:read("n", 2, "n"))
        \\P(h:read(0), h:read("a"), h:read("a"), h:read(0), h:read("l"), h:read(1))
        \\P(pcall(h.read, h, "x"))
        \\P(pcall(h.seek, h, "bad"))
        \\h:close()
        \\h = assert(io.open(f("t2.txt"), "w"))
        \\h:write("1234", string.rep("0", 300), "\n-12.3-\t+0xff|", string.rep("9", 250))
        \\h:close()
        \\h = assert(io.open(f("t2.txt")))
        \\P(h:read("n"), #h:read("L"))
        \\P(h:read("n", 1, "n", 1, "n"))
        \\h:close()
        \\os.remove(f("t1.txt")) os.remove(f("t2.txt"))
    expected :: "1\ttrue\n"
        + "3\t38\t2\t38\n"
        + "4\ta line\t12\t3.5\t\n"
        + "\n"
        + "4\t62.0\t-5.0\t \tnil\n"
        + "1\tnil\n"
        + "6\t\tX .e1 1e\n"
        + "\t\tnil\tnil\tnil\n"
        + "2\tfalse\tbad argument #2 to '?' (invalid format)\n"
        + "2\tfalse\tbad argument #2 to '?' (invalid option 'bad')\n"
        + "2\tnil\t105\n"
        + "5\t-12.3\t-\t255\t|\tnil\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * lines: formats per call, a file io.lines opened closing at its end, 'attempt to use a closed file' once it has, the
 * default input's lines, and MAXARGLINE (files.lua's line generators; C lua.exe gives the same, but for 5.5.1's 'file
 * is already closed', which upstream's bug 12 fix changed).
 */
io_lines_iterates_and_closes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("t1.txt"), "w"))
        \\h:write("ab\ncd\n\nlast")
        \\h:close()
        \\for a, b in io.lines(f("t1.txt"), 1, "l") do P(a, b) end
        \\local it = io.lines(f("t1.txt"))
        \\while it() do end
        \\P(pcall(it))
        \\local s = ""
        \\for l in io.lines(f("t1.txt"), "L") do s = s .. "[" .. l .. "]" end
        \\P(s)
        \\h = assert(io.open(f("t1.txt")))
        \\for l in h:lines() do P(l) end
        \\P(io.type(h))
        \\h:close()
        \\io.input(f("t1.txt"))
        \\for l in io.lines() do P(l) end
        \\P(io.type(io.input()))
        \\io.close(io.input())
        \\io.input(io.stdin)
        \\local t = {} for i = 1, 251 do t[i] = 1 end
        \\P(pcall(io.lines, f("t1.txt"), table.unpack(t)))
        \\P(pcall(io.lines, f("none.txt")))
        \\os.remove(f("t1.txt"))
    expected :: "2\ta\tb\n"
        + "2\tc\td\n"
        + "2\t\n"
        + "\tlast\n"
        + "2\tfalse\tattempt to use a closed file\n" // Upstream: 5.5.1 bug 12 (commit 564aab7622)
        + "1\t[ab\n"
        + "][cd\n"
        + "][\n"
        + "][last]\n"
        + "1\tab\n"
        + "1\tcd\n"
        + "1\t\n"
        + "1\tlast\n"
        + "1\tfile\n"
        + "1\tab\n"
        + "1\tcd\n"
        + "1\t\n"
        + "1\tlast\n"
        + "1\tfile\n"
        + "2\tfalse\tbad argument #252 to 'io.lines' (too many arguments)\n"
        + "2\tfalse\tcannot open file 'none.txt' (No such file or directory)\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * A read from a file open only for writing and a write to one open only for reading fail with EBADF ('Bad file
 * descriptor', 9), as glibc's stdio does (the UCRT's read gives '(no extra info)' and 0).
 */
io_files_fail_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("t1.txt"), "w"))
        \\P(h:read())
        \\h:close()
        \\h = assert(io.open(f("t1.txt"), "r"))
        \\P(h:write("x", "y"))
        \\h:close()
        \\os.remove(f("t1.txt"))
    expected :: "3\tnil\tBad file descriptor\t9\n" + "4\tnil\tBad file descriptor\t9\t0\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * setvbuf: 'full' holds writes until flush, 'line' until a '\n' and 'no' none, seen through a second handle
 * (files.lua's buffers block, as glibc's; the UCRT's 'line' is 'full'); 'a+' writes at the end and 'r+' writes where
 * the read stopped, with the seek C asks for between a read and a write; 'w+' empties; seek moves in every way and
 * refuses a negative position.
 */
io_buffers_as_setvbuf_says #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("t1.txt"), "w"))
        \\local r = assert(io.open(f("t1.txt"), "r"))
        \\P(h:setvbuf("full", 100), h:write("abc") == h, r:read("a"))
        \\P(h:flush(), r:read("a"))
        \\P(h:setvbuf("line"), h:write("d") == h, r:read("a"), h:write("e\n") == h, r:read("a"))
        \\P(h:setvbuf("no"), h:write("f") == h, r:read("a"))
        \\P(pcall(h.setvbuf, h, "bad"))
        \\h:close() r:close()
        \\h = assert(io.open(f("t1.txt"), "a+"))
        \\h:write("g") h:seek("set") P(h:read("a")) h:seek("cur") h:write("h") h:seek("set", 0) P(h:read("a"))
        \\h:close()
        \\h = assert(io.open(f("t1.txt"), "r+"))
        \\P(h:read(2)) h:seek("cur") h:write("ZZ") h:seek("set") P(h:read("a"))
        \\h:close()
        \\h = assert(io.open(f("t1.txt"), "w+"))
        \\h:write("new") h:seek("set") P(h:read("a")) h:close()
        \\h = assert(io.open(f("t1.txt"), "rb"))
        \\P(h:read(2), h:seek("cur", -1), h:read(1), h:seek("end", -2), h:read("a"), h:seek("set", -1))
        \\h:close()
        \\os.remove(f("t1.txt"))
    expected :: "3\ttrue\ttrue\t\n"
        + "2\ttrue\tabc\n"
        + "5\ttrue\ttrue\t\ttrue\tde\n"
        + "\n"
        + "3\ttrue\ttrue\tf\n"
        + "2\tfalse\tbad argument #2 to '?' (invalid option 'bad')\n"
        + "1\tabcde\n"
        + "fg\n"
        + "1\tabcde\n"
        + "fgh\n"
        + "1\tab\n"
        + "1\tabZZe\n"
        + "fgh\n"
        + "1\tnew\n"
        + "8\tne\t1\te\t1\tew\tnil\tInvalid argument\t22\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * io.input and io.output by name and by handle, io.write, io.read and io.close on the defaults, the closed defaults'
 * errors, and tmpfile (files.lua's blocks; C lua.exe gives the same).
 */
io_defaults_and_tmpfile #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(io.input(io.stdin) == io.stdin, pcall(io.input, f("none.txt")))
        \\io.output(f("t2.txt")) P(io.write("x", 1, "\n") == io.output()) P(io.close())
        \\P(pcall(io.write, "y"))
        \\io.output(io.stdout)
        \\io.input(f("t2.txt")) P(io.read("L")) P(io.read("a")) io.close(io.input())
        \\P(pcall(io.read))
        \\io.input(io.stdin)
        \\local tf = io.tmpfile() tf:write("tmp") tf:seek("set") P(io.type(tf), tf:read("a")) P(tf:close())
        \\io.write("to the state's write function\n")
        \\io.stdout:write("and through io.stdout\n")
        \\os.remove(f("t2.txt"))
    expected :: "3\ttrue\tfalse\tcannot open file 'none.txt' (No such file or directory)\n"
        + "1\ttrue\n"
        + "1\ttrue\n"
        + "2\tfalse\tdefault output file is closed\n"
        + "1\tx1\n"
        + "\n"
        + "1\t\n"
        + "2\tfalse\tdefault input file is closed\n"
        + "2\tfile\ttmp\n"
        + "1\ttrue\n"
        + "to the state's write function\n"
        + "and through io.stdout\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * io.stdout and print are one stream, as C's stdout is to both: their writes come out in the order made, in every
 * buffering mode, and io.stderr's likewise with the error output (C lua.exe gives the same).
 */
io_stdout_keeps_order_with_print #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\io.write("a") print("b") io.write("c")
        \\io.stdout:setvbuf("full") io.write("d") print("e") io.stdout:write("f\n")
        \\io.stdout:setvbuf("no") io.write("g") print("h") io.write("i\n")
        \\io.stdout:setvbuf("line") io.stderr:write("j") io.stdout:write("k\n")
        \\local name = os.tmpname() print(name:match("[/\\]lua_%w%w%w%w%w%w$") ~= nil, os.remove(name))
    expected :: "ab\ncde\nf\ngh\ni\njk\ntrue\ttrue\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * A standard file's handle collected (io.stderr dropped), and a handle freed without its __gc (the metatable's __gc
 * taken away when it was made), leave no freed stream among the open files: new handles reuse their memory, and
 * io.popen's flush of every open file still ends (C lua.exe ends too; the port once looped for ever here).
 */
io_handles_freed_leave_no_dead_file #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local w = setmetatable({io.stderr}, {__mode = "v"})
        \\io.stderr = nil
        \\collectgarbage() collectgarbage() collectgarbage()
        \\P(w[1] == nil)
        \\local keep = {} for i = 1, 50 do keep[i] = io.tmpfile() end
        \\P(io.popen("exit 0"):close())
        \\for i = 1, 50 do keep[i]:close() end
        \\local mt = getmetatable(io.stdout) local gc = mt.__gc mt.__gc = nil
        \\do local h = io.tmpfile() h:write("x") end
        \\collectgarbage() collectgarbage() collectgarbage()
        \\mt.__gc = gc
        \\for i = 1, 50 do keep[i] = io.tmpfile() keep[i]:write("y") end
        \\P(io.popen("exit 0"):close())
        \\for i = 1, 50 do keep[i]:close() end
    expected :: "1\ttrue\n" + "3\ttrue\texit\t0\n" + "3\ttrue\texit\t0\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * Flushing keeps read-ahead a file can't seek back over, as glibc's fflush does: a pipe's survives io.popen's flush of
 * every open file and its own flush; a disk file's survives the flush of every file (which writes output only) and is
 * sought back over by its own flush.
 */
io_flush_keeps_input_of_pipes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local p = io.popen("echo abcdef")
        \\P(p:read(1))
        \\P(io.popen("exit 0"):close())
        \\P(p:flush())
        \\P(p:read(5))
        \\p:close()
        \\local h = assert(io.open(f("t1.txt"), "w")) h:write("0123456789") h:close()
        \\h = assert(io.open(f("t1.txt")))
        \\P(h:read(2)) P(io.popen("exit 0"):close()) P(h:read(3), h:seek())
        \\P(h:flush(), h:read(2), h:seek())
        \\h:close() os.remove(f("t1.txt"))
    expected :: "1\ta\n"
        + "3\ttrue\texit\t0\n"
        + "1\ttrue\n"
        + "1\tbcdef\n"
        + "1\t01\n"
        + "3\ttrue\texit\t0\n"
        + "2\t234\t5\n"
        + "3\ttrue\t56\t7\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * As glibc's: line buffering writes up to the last '\n' and keeps the rest; a file opened "a" starts at its end, "a+"
 * at its start (the UCRT gives 0 for both).
 */
io_line_buffering_and_append_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("t1.txt"), "w"))
        \\local r = assert(io.open(f("t1.txt")))
        \\h:setvbuf("line")
        \\h:write("ab\ncd") P(r:read("a"))
        \\h:write("e\nf") P(r:read("a"))
        \\h:close() P(r:read("a")) r:close()
        \\h = assert(io.open(f("t1.txt"), "a")) P(h:seek()) h:write("g") P(h:seek()) h:close()
        \\h = assert(io.open(f("t1.txt"), "a+")) P(h:seek()) P(h:read("a")) h:close()
        \\os.remove(f("t1.txt"))
    expected :: "1\tab\n\n" + "1\tcde\n\n" + "1\tf\n" + "1\t8\n" + "1\t9\n" + "1\t0\n" + "1\tab\ncde\nfg\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * A file's name, an fopen or popen mode and popen's command end at their first '\0', as C's strings do (C lua.exe
 * gives the same).
 */
io_names_and_modes_end_at_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("t1.txt") .. "\0junk", "w\0+x")) h:write("abc") h:close()
        \\P(io.open(f("t1.txt"), "r\0junk"):read("a"))
        \\for l in io.lines(f("t1.txt") .. "\0zz") do P(l) end
        \\P(pcall(io.open, f("t1.txt"), "\0r"))
        \\local p = io.popen("echo hi\0 there", "r\0w") P(p:read(2)) p:close()
        \\os.remove(f("t1.txt"))
    expected :: "1\tabc\n" + "1\tabc\n" + "2\tfalse\tbad argument #2 to 'io.open' (invalid mode)\n" + "1\thi\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * io.tmpfile's file is the system's to delete: gone once closed with nothing else done, as at the end of a program
 * that didn't close it (on Linux and macOS it's gone from its folder at once, as glibc's).
 */
tmpfile_is_deleted_by_the_system #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := testing.require_ok(t, os.make_temporary_directory("lua_os_tmp"), "a temporary folder is made")?
    defer {
        _ = os.remove_directory(folder)
        strings.free_string(folder)
    }
    file, en :: sys_tmpfile(folder)
    testing.require_eq(t, en, 0, "a tmpfile is made")?
    testing.expect(t, os.write(file, "abc") == null, "it's written")
    os.close(file)
    entries := testing.require_ok(t, os.list_directory(folder), "the folder lists")?
    testing.expect_eq(t, entries.count, 0, "nothing is left in the folder")
    os.free_directory_listing(entries)
    return .Ok
}

/** A write's failure keeps the system's reason, as C's errno: on Linux, /dev/full's is ENOSPC. */
write_failures_keep_their_reason #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    #if OS == .Linux {
        file := testing.require_ok(t, os.open("/dev/full", .WRITE), "/dev/full opens")?
        en :: sys_write(file, "x")
        os.close(file)
        testing.expect_eq(t, en, ENOSPC, "a full device's errno")
        testing.expect_eq(t, errno_text(en), "No space left on device", "its text")
    }
    testing.expect_eq(t, errno_text(EPIPE), "Broken pipe", "a broken pipe's text")
    return .Ok
}

/** A Windows console's "\r\n" is read as "\n" (cf_crlf), as C's text mode reads it; a lone '\r' stays. */
console_line_ends_read_as_newlines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    bytes : u8[8]
    text :: "a\r\nb\r\r\n\r"
    for i in 0..<bytes.count {
        bytes[i] = cast[u8](text[i])
    }
    kept :: cf_crlf(bytes[..])
    testing.expect_eq(t, string_of(&bytes[0], kept), "a\nb\r\n\r", "what's left")
    return .Ok
}

/**
 * Runs code as expect_base_snippet does, with standard input read through a ProcessInput over a file holding input,
 * as lua_setprocessread sets it up over the process's (C's stdin, which every reader shares).
 */
expect_input_snippet :: fn(
    t : ptr[mut testing.T],
    input : string,
    code : string,
    expected : string,
    location := #caller_location
) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    write_base_file(t, folder.path, "stdin.txt", input)?
    path := strings.format("%/stdin.txt", folder.path) or_else ""
    defer strings.free_string(path)
    file := testing.require_ok(t, os.open(path, .READ), "the input opens", location)?
    defer os.close(file)
    stdin := runtime.new(ProcessInput)
    defer runtime.free(stdin)
    process_input_init(stdin, file)
    defer process_input_release(stdin)
    out := runtime.new(SnippetOutput)
    defer runtime.free(out)
    L := testing.require_some(t, lua.luaL_newstate(), "a state is made", location)?
    defer lua.lua_close(L)
    lua.lua_setwritef(L, snippet_output, cast[rawptr](out))
    lua.lua_setreadf(L, process_read, cast[rawptr](stdin)) // lua_setprocessread, over the file
    text := strings.format("%\n%", SNIPPET_PRELUDE, code) or_else ""
    defer strings.free_string(text)
    match run_base_snippet(L, folder.path, text, true) {
        case Ok(s) => {
            if s != lua.LUA_OK {
                snippet_output(cast[rawptr](out), "ERROR: ", false)
                match lua.lua_tostring(L, -1) {
                    case Ok(message) => snippet_output(cast[rawptr](out), message or_else "(not a string)", false)
                    case Error(thrown) => lua.Thrown_release(thrown)
                }
                snippet_output(cast[rawptr](out), "\n", false)
            }
        }
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "the snippet raised outside its protected call", location)
        }
    }
    testing.expect_eq(t, string_of(&out.bytes[0], out.count), expected, "what the snippet printed", location)
    return .Ok
}

/**
 * io.read, dofile() (luaL_loadfilex of standard input) and debug.debug read standard input through one stream, as C's
 * readers share stdin: each starts where the last stopped (C lua.exe gives the same with the input piped in).
 */
stdin_has_one_reader #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_input_snippet(
        t,
        "Xprint('hi from stdin')\n",
        "P(io.read(1)) dofile() P(io.read('a'))",
        "1\tX\nhi from stdin\n1\t\n"
    )?
    expect_input_snippet(
        t,
        "line1\nprint('dbg')\ncont\nafter\n",
        "P(io.read('l')) debug.debug() P(io.read('l'), io.read('l'))",
        "1\tline1\nlua_debug> dbg\nlua_debug> 2\tafter\tnil\n"
    )?
    // Standard input redirected from a file seeks, as C's does
    expect_input_snippet(
        t,
        "0123456789",
        "P(io.read(2), io.stdin:seek(), io.stdin:seek('set', 1), io.read(3), io.stdin:seek('end'))",
        "5\t01\t2\t1\t123\t10\n"
    )?
    return .Ok
}

/**
 * Upstream: 5.5.1 bug 12 (commit 564aab7622), "Finalizer can close file while it is being read": the strings a read
 * makes can run a finalizer that closes the file, and each read checks the file again after them, raising "attempt to
 * use a closed file" (upstream's files.lua test, over a 1 MB file of zeros rather than /dev/zero, with each format
 * that makes strings, and a buffer setvbuf made, which the close frees). C Lua 5.5.1 goes on reading the closed FILE,
 * which can crash; this port went on reading through the closed system file (its handle maybe another file's by then)
 * and the freed buffer.
 */
bug12_finalizer_closing_a_file_being_read #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local h = assert(io.open(f("zeros"), "wb"))
        \\local chunk = string.rep("\0", 1 << 16)
        \\for i = 1, 16 do h:write(chunk) end
        \\h:close()
        \\chunk = nil
        \\local function run(how, ...)
        \\  collectgarbage()
        \\  assert(collectgarbage("isrunning"))
        \\  local h = assert(io.open(f("zeros"), "rb"))
        \\  if how == "setvbuf" then h:setvbuf("full", 64) end
        \\  -- when collected, will close the file
        \\  setmetatable({}, {__gc = function () h:close() end})
        \\  local st, msg
        \\  local rounds = 0
        \\  repeat
        \\    rounds = rounds + 1
        \\    if how == "lines" then
        \\      st, msg = pcall(h:lines(...))
        \\      if st then h:seek("set") end
        \\    else
        \\      st, msg = pcall(h.read, h, ...)
        \\      if st then h:seek("set") end
        \\    end
        \\  until not st or rounds > 100000
        \\  P(how, msg, io.type(h))
        \\end
        \\run("counts", 2000, 2000, 2000, 2000, 2000)
        \\run("setvbuf", 2000, 2000, 2000, 2000, 2000)
        \\run("all", "a")
        \\run("line", "l")
        \\run("lines", 1000, 1000)
        \\os.remove(f("zeros"))
    expected :: "3\tcounts\tattempt to use a closed file\tclosed file\n"
        + "3\tsetvbuf\tattempt to use a closed file\tclosed file\n"
        + "3\tall\tattempt to use a closed file\tclosed file\n"
        + "3\tline\tattempt to use a closed file\tclosed file\n"
        + "3\tlines\tattempt to use a closed file\tclosed file\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * The close function closefails gives a handle: closes the file as io_fclose does (so no handle is left open, which
 * T.closeerror's fake close would, and Windows couldn't delete the file), then fails as ltests' aux_closeerror does.
 */
closefails_close :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    _ = io_fclose(L)?
    return lua.luaL_fileresult(L, 0, "fake file", lua.CLOSEERROR_ERRNO, lua.CLOSEERROR_MESSAGE)
}

/** closefails(file): makes file's close fail after closing it (T.closeerror's part with a file); file back. */
closefails :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    p := tolstream(L)?
    p.closef = closefails_close
    lua.lua_settop(L, 1)?
    return .Ok(1)
}

/*
 * Upstream bd1578bdc5 (after 5.5.1, files.lua): a lines iterator closing the file it opened gave no error when the
 * close failed; it raises the close's message now, as file:close's result does. Upstream's test, with closefails for
 * T.closeerror. Fails without the fix: the loop ends quietly.
 */
lines_iterator_raises_its_close_error #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    L := testing.require_some(t, lua.luaL_newstate(), "a state is made")?
    defer lua.lua_close(L)
    code : string :
        \\local msg = "fake file: Numerical argument out of domain"
        \\local tempname = dir .. "/closefails.txt"
        \\local function wf (s)
        \\  return io.open(tempname, "w"):write(s)
        \\end
        \\local f = closefails(wf("1\n2\n3\n"))
        \\local ok, e = pcall(function () assert(f:close()) end)
        \\assert(not ok and string.find(e, msg, 1, true), e)
        \\assert(wf("1\n2\n3\n"):close())
        \\local lines = 0
        \\ok, e = pcall(function ()
        \\  local first = true
        \\  local count = 0
        \\  for l in io.lines(tempname, "L") do
        \\    if first then
        \\      local _, func = debug.getlocal(1, 3)   -- iteration function
        \\      local _, file = debug.getupvalue(func, 1)  -- file being iterated
        \\      closefails(file)   -- make it fail when closed
        \\      first = false
        \\    end
        \\    count = count + 1
        \\    assert(tonumber(l) == count)
        \\    lines = count
        \\  end
        \\end)
        \\assert(not ok and string.find(e, msg, 1, true) and lines == 3, e)
        \\assert(os.remove(tempname))
    match run_closefails_snippet(L, folder.path, code) {
        case Ok(message) => testing.expect_eq(t, message, "", "the snippet's error")
        case Error(thrown) => {
            lua.Thrown_release(thrown)
            testing.fail(t, "the snippet raised outside its protected call")
        }
    }
    return .Ok
}

/** Sets the global closefails in L, then runs code as run_base_snippet does: "" when it runs, else its error. */
run_closefails_snippet :: fn(
    L : ptr[mut lua.lua_State],
    folder #escaping : string,
    code #escaping : string
) -> Result[string, lua.Thrown] {
    lua.lua_pushcfunction(L, closefails)
    lua.lua_setglobal(L, "closefails")?
    if run_base_snippet(L, folder, code, true)? == lua.LUA_OK {
        return .Ok("")
    }
    return .Ok(lua.lua_tostring(L, -1)? or_else "(not a string)")
}
