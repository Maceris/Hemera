package lua_os

import testing from "std:testing"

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
 * lines: formats per call, a file io.lines opened closing at its end, 'file is already closed' once it has, the
 * default input's lines, and MAXARGLINE (files.lua's line generators; C lua.exe gives the same).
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
        + "2\tfalse\tfile is already closed\n"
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
