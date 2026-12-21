package lua_os

import testing from "std:testing"

/*
 * loslib.c's os library through Lua snippets (lbaselib_tests.hsc's expect_base_snippet, with io and os opened) over
 * files in a temporary folder. The expectation is upstream's behavior: C lua.exe's output for the same lines where it's
 * portable, and glibc's where Windows' C library differs (each test says where). Files are always binary here.
 */

/**
 * os.date in UTC: every conversion of the C99 list, with E and O modifiers, as glibc's strftime gives them in the C
 * locale (python's time.strftime on Linux); ISO weeks across years; '*t'; empty and '\0' formats; the invalid
 * specifiers; times too large.
 */
os_date_formats_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local t = 1234567890
        \\P(os.date("!%Y-%m-%d %H:%M:%S", t), os.date("!%a %A %b %B %h %p %I %j %w %y %C %e|%D|%F|%R|%T|%r|%%|%n|%t|", t))
        \\P(os.date("!%c|%x|%X|%U %W %V %G %g %u", t))
        \\P(os.date("!%Ec|%EC|%Ex|%EX|%Ey|%EY|%Od|%Oe|%OH|%OI|%Om|%OM|%OS|%Ou|%OU|%OV|%Ow|%OW|%Oy", t))
        \\P(os.date("!%Y %V %G %g %U %W", 1104537600), os.date("!%Y %V %G %g %U %W %j", 1230681600), os.date("!%Y %V %G", 1262217600))
        \\P(os.date("!%z %Z", t))
        \\local d = os.date("!*t", t)
        \\P(d.year, d.month, d.day, d.hour, d.min, d.sec, d.wday, d.yday, d.isdst)
        \\P(os.date("!", t), os.date("", t), os.date("!\0x", t) == "\0x", #os.date(string.rep("%%", 300), t))
        \\P(pcall(os.date, "%"), pcall(os.date, "%9"), pcall(os.date, "%Ea"), pcall(os.date, "%O"))
        \\P(pcall(os.date, "%Y", "x"), pcall(os.date, "%Y", 1.5))
        \\P(os.date("!%Y", 2^40), pcall(os.date, "%Y", 2^60))
    expected :: "2\t2009-02-13 23:31:30\tFri Friday Feb February Feb PM 11 044 5 09 20 13|02/13/09|2009-02-13|23:31|23:31:30|11:31:30 PM|%|\n"
        + "|\t|\n"
        + "1\tFri Feb 13 23:31:30 2009|02/13/09|23:31:30|06 06 07 2009 09 5\n"
        + "1\tFri Feb 13 23:31:30 2009|20|02/13/09|23:31:30|09|2009|13|13|23|11|02|31|30|5|06|07|5|06|09\n"
        + "3\t2005 53 2004 04 00 00\t2008 01 2009 09 52 52 366\t2009 53 2009\n"
        + "1\t+0000 GMT\n"
        + "9\t2009\t2\t13\t23\t31\t30\t6\t44\tfalse\n"
        + "4\t\t\ttrue\t300\n"
        + "5\tfalse\tfalse\tfalse\tfalse\tbad argument #1 to 'os.date' (invalid conversion specifier '%O')\n"
        + "3\tfalse\tfalse\tbad argument #2 to 'os.date' (number has no integer representation)\n"
        + "3\t36812\tfalse\tdate result cannot be represented in this installation\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * os.time with a table: missing and non-integer fields, out-of-bound ints, normalization of every field written
 * back, difftime, and round trips through os.date's '*t' with isdst given and not (files.lua's date block; C lua.exe
 * gives the same).
 */
os_time_normalizes_as_mktime #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(pcall(os.time, {year=1000, month=1, day=1, hour='x'}), pcall(os.time, {hour = 12}))
        \\P(pcall(os.time, {year=1000, month=1, day=1, hour=1.5}))
        \\P(pcall(os.time, {year = -(1 << 31) + 1899, month = 1, day = 1}), pcall(os.time, {year = 0, month = 1, day = 2^32}))
        \\local t1 = {year = 2005, month = 1, day = 1, hour = 1, min = 0, sec = -3602}
        \\os.time(t1)
        \\P(t1.year, t1.month, t1.day, t1.hour, t1.min, t1.sec, t1.yday, t1.wday)
        \\local t2 = {year = 2004, month = 14, day = -1}
        \\os.time(t2) P(t2.year, t2.month, t2.day, t2.hour)
        \\P(os.difftime(os.time{year=2000, month=10, day=1, hour=23, min=12}, os.time{year=2000, month=10, day=1, hour=23, min=10, sec=19}))
        \\P(os.difftime(5, 7), pcall(os.difftime, 5), math.type(os.time()), math.type(os.clock()), os.clock() >= 0)
        \\for _, t in ipairs{os.time(), 0, 1, 1000, 0x7fffffff, 0x80000000} do
        \\  local D = os.date("*t", t) local a = os.time(D)
        \\  D.isdst = nil P(a == t, os.time(D) == t)
        \\end
    expected :: "3\tfalse\tfalse\tfield 'year' missing in date table\n"
        + "2\tfalse\tfield 'hour' is not an integer\n"
        + "3\tfalse\tfalse\tfield 'day' is out-of-bound\n"
        + "8\t2004\t12\t31\t23\t59\t58\t366\t6\n"
        + "4\t2005\t1\t30\t12\n"
        + "1\t101.0\n"
        + "5\t-2.0\tfalse\tinteger\tfloat\ttrue\n"
        + "2\ttrue\ttrue\n"
        + "2\ttrue\ttrue\n"
        + "2\ttrue\ttrue\n"
        + "2\ttrue\ttrue\n"
        + "2\ttrue\ttrue\n"
        + "2\ttrue\ttrue\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * setlocale (only 'C'), getenv, tmpname, remove and rename with their errors, and execute and popen through the
 * system's shell ('exit 3' and 'echo 42' mean the same to cmd and sh); C lua.exe gives the same lines.
 */
os_runs_files_and_commands #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\P(os.setlocale(), os.setlocale("C"), os.setlocale(nil, "numeric"), os.setlocale("xx_YY"), os.setlocale(""), pcall(os.setlocale, "C", "bad"))
        \\P(os.getenv("PATH") ~= nil, os.getenv("HEMERA_NOT_SET_ANYWHERE"), pcall(os.getenv))
        \\local name = os.tmpname() P(io.open(name):read("a"), os.remove(name))
        \\P(os.rename(f("none.txt"), f("x.txt")))
        \\io.open(f("r.txt"), "w"):close()
        \\P(os.rename(f("r.txt"), f("s.txt")), os.remove(f("s.txt")), os.remove(f("s.txt")))
        \\P(os.execute("exit 3")) P(os.execute("exit 0")) P(os.execute())
        \\local p = io.popen("echo 42") P(p:read("n"), p:close())
        \\P(pcall(io.popen, "echo", "rw"))
    expected :: "7\tC\tC\tC\tnil\tC\tfalse\tbad argument #2 to 'os.setlocale' (invalid option 'bad')\n"
        + "4\ttrue\tnil\tfalse\tbad argument #1 to 'os.getenv' (string expected, got no value)\n"
        + "2\t\ttrue\n"
        + "3\tnil\tNo such file or directory\t2\n"
        + "5\ttrue\ttrue\tnil\ts.txt: No such file or directory\t2\n"
        + "3\tnil\texit\t3\n"
        + "3\ttrue\texit\t0\n"
        + "1\ttrue\n"
        + "4\t42\ttrue\texit\t0\n"
        + "2\tfalse\tbad argument #2 to 'io.popen' (invalid mode)\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * os.remove, os.rename and os.getenv take their names up to the first '\0', as C's functions see a Lua string with one
 * in it: "x.txt\0y" removes x.txt and names it in the error, and "PATH\0zz" is PATH.
 */
os_names_end_at_a_nul #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\io.open(f("x.txt"), "w"):close()
        \\P(os.remove(f("x.txt") .. "\0y"))
        \\P(os.remove(f("x.txt") .. "\0y"))
        \\io.open(f("r.txt"), "w"):close()
        \\P(os.rename(f("r.txt") .. "\0a", f("s.txt") .. "\0b"), io.open(f("r.txt")), io.open(f("s.txt")) ~= nil)
        \\P(os.getenv("PATH\0zz") ~= nil, os.getenv("PATH\0zz") == os.getenv("PATH"))
    expected :: "1\ttrue\n"
        + "3\tnil\tx.txt: No such file or directory\t2\n"
        + "3\ttrue\tnil\ttrue\n"
        + "2\ttrue\ttrue\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}

/**
 * The time zone cache's __gc called with what isn't the state's cache does nothing (a binary chunk can reach it through
 * a register a C function left, lverify's header); with the cache, twice, it frees what it holds once, and os.time
 * reads the zone again after.
 */
time_zone_cache_gc_checks_its_argument #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    folder := make_base_folder(t)?
    defer remove_base_folder(folder)
    code : string :
        \\local before = os.time{year = 2020, month = 6, day = 1, hour = 12}
        \\local cache = debug.getregistry()._LOSLIB_timezone
        \\local gc = getmetatable(cache).__gc
        \\P(type(cache), pcall(gc), pcall(gc, {}), pcall(gc, io.stdout))
        \\gc(cache) gc(cache)
        \\P(os.time{year = 2020, month = 6, day = 1, hour = 12} == before)
    expected :: "4\tuserdata\ttrue\ttrue\ttrue\n" + "1\ttrue\n"
    return expect_base_snippet(t, folder.path, code, expected, oslibs = true)
}
