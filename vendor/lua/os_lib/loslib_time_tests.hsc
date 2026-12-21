package lua_os

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import lua from "vendor:lua"

/*
 * loslib.c's time functions against glibc: os.time (mktime), os.date (localtime), os.difftime and the year limits.
 * The tests that set TZ run on Linux only, where the port reads TZ as glibc does; their expectations are glibc 2.41's
 * (Debian 13, the Linux test VM: mktime, localtime_r and strftime through Python's ctypes, a new process for each
 * test, as each snippet is a new state). Windows takes its zone from the system, so there they're skipped.
 */

/**
 * What the time snippets have beside SNIPPET_PRELUDE's P: T(year, month, day, hour, min, sec[, isdst]) prints os.time's
 * result, the table's normalized year, the result's local date and time ("%m-%d %H:%M:%S %Z %z") and the table's
 * isdst, or the error; D(t) prints t's local year, date and time, and isdst, or the error. The year is printed from the
 * table, since glibc's %Y wraps around past the year 2147483647. setenv(name[, value]) sets or unsets a variable.
 */
TIME_PRELUDE :: "local F = \"%m-%d %H:%M:%S %Z %z\"\n"
    + "function T (y, m, d, h, mi, s, dst)\n"
    + "  local t = {year = y, month = m, day = d, hour = h, min = mi, sec = s, isdst = dst}\n"
    + "  local ok, r = pcall(os.time, t)\n"
    + "  if not ok then P(r) return end\n"
    + "  P(r, t.year, os.date(F, r), t.isdst)\n"
    + "end\n"
    + "function D (t)\n"
    + "  local ok, s = pcall(os.date, F, t)\n"
    + "  if not ok then P(s) return end\n"
    + "  local d = os.date(\"*t\", t)\n"
    + "  P(d.year, s, d.isdst)\n"
    + "end\n"

/** setenv(name[, value]): sets the environment variable name to value, or unsets it without one; true once done. */
// Upstream: none; a lua_CFunction for the tests
time_setenv :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    name := lua.luaL_checkstring(L, 1)?
    value := lua.luaL_optstring(L, 2, null)?
    error := if value is_some { os.set_environment(name, value or_else "") } else { os.unset_environment(name) }
    lua.lua_pushboolean(L, if error is_none { 1 } else { 0 })
    return .Ok(1)
}

/**
 * Runs SNIPPET_PRELUDE, TIME_PRELUDE and code in a new state with every library and setenv, and checks what it printed
 * is expected (a raise out of it adds "ERROR: <message>"). TZ is put back as it was afterwards.
 */
expect_time_snippet :: fn(
    t : ptr[mut testing.T],
    code : string,
    expected : string,
    location := #caller_location
) -> testing.Outcome {
    saved := ""
    was_set := false
    match os.get_environment("TZ") {
        case Ok(value) => {
            saved = value
            was_set = true
        }
        case Error(_) => {}
    }
    defer {
        if was_set {
            _ = os.set_environment("TZ", saved)
            strings.free_string(saved)
        }
        else {
            _ = os.unset_environment("TZ")
        }
    }
    out := runtime.new(SnippetOutput)
    defer runtime.free(out)
    L := testing.require_some(t, lua.luaL_newstate(), "a state is made", location)?
    defer lua.lua_close(L)
    lua.lua_setwritef(L, snippet_output, cast[rawptr](out))
    text := strings.format("%\n%\n%", SNIPPET_PRELUDE, TIME_PRELUDE, code) or_else ""
    defer strings.free_string(text)
    match run_time_snippet(L, text) {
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
    testing.expect(t, out.count < out.bytes.count, "the output fits", location)
    testing.expect_eq(t, string_of(&out.bytes[0], out.count), expected, "what the snippet printed", location)
    return .Ok
}

/** Registers setenv in L, then runs text as run_base_snippet does, with io and os: the status. */
run_time_snippet :: fn(L : ptr[mut lua.lua_State], text #escaping : string) -> Result[i32, lua.Thrown] {
    lua.lua_register(L, "setenv", time_setenv)?
    return run_base_snippet(L, "/no-folder", text, true)
}

/**
 * os.difftime subtracts before converting, as glibc's: the exact difference rounded once ((1 << 53) + 1 and 1 << 53
 * are 1.0 apart, maxinteger and mininteger 2^64), where converting each first gave 0.0. The UCRT's difftime differs
 * (0 for a negative time), so glibc's is the expectation everywhere.
 */
os_difftime_is_exact #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function g (x) return string.format("%.17g", x) end
        \\P(g(os.difftime((1 << 53) + 1, 1 << 53)), g(os.difftime(1 << 53, (1 << 53) + 1)), g(os.difftime(3, 5)))
        \\P(g(os.difftime(math.maxinteger, math.mininteger)), g(os.difftime(math.mininteger, math.maxinteger)))
        \\P(g(os.difftime(-1, math.maxinteger)), g(os.difftime(math.maxinteger, -1)), g(os.difftime(0, 0)))
        \\P(g(os.difftime(math.maxinteger, 1)), math.type(os.difftime(1, 1)))
    expected :: "3\t1\t-1\t-2\n"
        + "2\t1.8446744073709552e+19\t-1.8446744073709552e+19\n"
        + "3\t-9.2233720368547758e+18\t9.2233720368547758e+18\t0\n"
        + "2\t9.2233720368547758e+18\tfloat\n"
    return expect_time_snippet(t, code, expected)
}

/**
 * The year limits, files.lua's "large dates" block (which upstream runs on Unix only): a time whose year (in UTC, or
 * locally) doesn't fit an int can't be a date, and the first and last seconds of the years that fit can; os.time at
 * the last second of year 2147485547 works and a second later doesn't, in any zone; seconds out of range are elapsed
 * time. Years are printed from the tables, as glibc's %Y wraps around past 2147483647. glibc's results, the same in
 * every zone as printed here (C lua.exe on Windows refuses times past year 3000).
 */
os_time_and_date_reach_the_year_limits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    code : string :
        \\local function U (t)
        \\  local ok, s = pcall(os.date, "!%m-%d %H:%M:%S", t)
        \\  if not ok then return s end
        \\  return os.date("!*t", t).year .. "-" .. s
        \\end
        \\P(U(67768036191676799), U(67768036191676800), U(-67768040609740800), U(-67768040609740801))
        \\P(U(math.maxinteger), U(math.mininteger), pcall(os.date, "%Y", 2^60))
        \\local maxy = (1 << 31) + 1899
        \\P(math.type(os.time{year = maxy, month = 12, day = 31, hour = 23, min = 59, sec = 59}))
        \\P(pcall(os.time, {year = maxy, month = 12, day = 31, hour = 23, min = 59, sec = 60}))
        \\P(math.type(os.time{year = -(1 << 31) + 1900, month = 1, day = 1, hour = 0}))
        \\P(pcall(os.time, {year = -(1 << 31) + 1900, month = 1, day = 1, hour = 0, sec = -1}))
        \\P(pcall(os.time, {year = -math.maxinteger, month = 1, day = 1}))
        \\P(pcall(os.time, {year = 0, month = -((1 << 31) + 1), day = 1}))
        \\P(pcall(os.time, {year = (1 << 31) + 1900, month = 1, day = 1}))
        \\local t0 = os.time{year = 1970, month = 1, day = 0}
        \\local t1 = os.time{year = 1970, month = 1, day = 0, sec = (1 << 31) - 1}
        \\P(t1 - t0 == (1 << 31) - 1)
        \\t0 = os.time{year = 1970, month = 1, day = 1}
        \\t1 = os.time{year = 1970, month = 1, day = 1, sec = -(1 << 31)}
        \\P(t1 - t0 == -(1 << 31), type(os.date("%Ex")), type(os.date("%Oy")))
        \\for _, t in ipairs{0, 1, 1000, 0x7fffffff, 0x80000000} do
        \\  local D = os.date("*t", t)
        \\  P(os.time(D) == t)
        \\end
    expected :: "4\t2147485547-12-31 23:59:59\tdate result cannot be represented in this installation"
        + "\t-2147481748-01-01 00:00:00\tdate result cannot be represented in this installation\n"
        + "4\tdate result cannot be represented in this installation\tdate result cannot be represented in this "
        + "installation\tfalse\tdate result cannot be represented in this installation\n"
        + "1\tinteger\n"
        + "2\tfalse\ttime result cannot be represented in this installation\n"
        + "1\tinteger\n"
        + "2\tfalse\ttime result cannot be represented in this installation\n"
        + "2\tfalse\tfield 'year' is out-of-bound\n"
        + "2\tfalse\tfield 'month' is out-of-bound\n"
        + "2\tfalse\tfield 'year' is out-of-bound\n"
        + "1\ttrue\n"
        + "3\ttrue\tstring\tstring\n"
        + "1\ttrue\n"
        + "1\ttrue\n"
        + "1\ttrue\n"
        + "1\ttrue\n"
        + "1\ttrue\n"
    return expect_time_snippet(t, code, expected)
}

/**
 * America/New_York: the spring-forward gap (2:30 is 3:30 EDT with isdst unset or false, 1:30 EST with
 * it true; an hour of 26 the day before is the same wall time), the fall-back fold (isdst decides; unset,
 * the side the last os.time's offset reaches first: EST after both an EDT and an EST result here), an isdst
 * that isn't the zone's (read with the other offset), and seconds out of range as elapsed time across both
 * changes (1:59:60 is 3:00 EDT; 0:00 plus 7200 seconds on November 1st is 1:00 EST, not wall-clock 2:00).
 */
os_time_in_new_york_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if OS != .Linux {
        return testing.skip(t, "TZ and glibc's expectations are Linux's")
    }
    code : string :
        \\setenv("TZ", "America/New_York")
        \\T(2026, 3, 8, 2, 30, 0)
        \\T(2026, 3, 8, 2, 30, 0, true)
        \\T(2026, 3, 8, 2, 30, 0, false)
        \\T(2026, 3, 7, 26, 30, 0)
        \\T(2026, 11, 1, 1, 30, 0)
        \\T(2026, 11, 1, 1, 30, 0, true)
        \\T(2026, 11, 1, 1, 30, 0, false)
        \\T(2026, 1, 15, 12, 0, 0)
        \\T(2026, 11, 1, 1, 30, 0)
        \\T(2026, 7, 1, 12, 0, 0, false)
        \\T(2026, 1, 15, 12, 0, 0, true)
        \\T(2026, 3, 8, 1, 59, 60)
        \\T(2026, 3, 8, 0, 0, 10800)
        \\T(2026, 3, 8, 3, 0, -1)
        \\T(2026, 11, 1, 0, 0, 7200)
        \\T(2026, 11, 1, 0, 0, -3600)
        \\D(1773000000)
        \\D(1793512800)
    expected :: "4\t1772955000\t2026\t03-08 03:30:00 EDT -0400\ttrue\n"
        + "4\t1772951400\t2026\t03-08 01:30:00 EST -0500\tfalse\n"
        + "4\t1772955000\t2026\t03-08 03:30:00 EDT -0400\ttrue\n"
        + "4\t1772955000\t2026\t03-08 03:30:00 EDT -0400\ttrue\n"
        + "4\t1793514600\t2026\t11-01 01:30:00 EST -0500\tfalse\n"
        + "4\t1793511000\t2026\t11-01 01:30:00 EDT -0400\ttrue\n"
        + "4\t1793514600\t2026\t11-01 01:30:00 EST -0500\tfalse\n"
        + "4\t1768496400\t2026\t01-15 12:00:00 EST -0500\tfalse\n"
        + "4\t1793514600\t2026\t11-01 01:30:00 EST -0500\tfalse\n"
        + "4\t1782925200\t2026\t07-01 13:00:00 EDT -0400\ttrue\n"
        + "4\t1768492800\t2026\t01-15 11:00:00 EST -0500\tfalse\n"
        + "4\t1772953200\t2026\t03-08 03:00:00 EDT -0400\ttrue\n"
        + "4\t1772956800\t2026\t03-08 04:00:00 EDT -0400\ttrue\n"
        + "4\t1772953199\t2026\t03-08 01:59:59 EST -0500\tfalse\n"
        + "4\t1793512800\t2026\t11-01 01:00:00 EST -0500\tfalse\n"
        + "4\t1793502000\t2026\t10-31 23:00:00 EDT -0400\ttrue\n"
        + "3\t2026\t03-08 16:00:00 EDT -0400\ttrue\n"
        + "3\t2026\t11-01 01:00:00 EST -0500\tfalse\n"
    return expect_time_snippet(t, code, expected)
}

/**
 * Australia/Lord_Howe, whose daylight saving time is 30 minutes ahead: an isdst that isn't the zone's moves
 * the time by 30 minutes, not an hour; its gap (2:00 to 2:30) and fold (1:30 to 2:00); seconds across them.
 */
os_time_in_lord_howe_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if OS != .Linux {
        return testing.skip(t, "TZ and glibc's expectations are Linux's")
    }
    code : string :
        \\setenv("TZ", "Australia/Lord_Howe")
        \\T(2026, 1, 15, 12, 0, 0)
        \\T(2026, 7, 15, 12, 0, 0)
        \\T(2026, 1, 15, 12, 0, 0, false)
        \\T(2026, 7, 15, 12, 0, 0, true)
        \\T(2026, 10, 4, 2, 15, 0)
        \\T(2026, 10, 4, 2, 15, 0, false)
        \\T(2026, 4, 5, 1, 45, 0, true)
        \\T(2026, 4, 5, 1, 45, 0, false)
        \\T(2026, 10, 4, 1, 59, 60)
        \\T(2026, 4, 5, 1, 0, 3600)
    expected :: "4\t1768438800\t2026\t01-15 12:00:00 +11 +1100\ttrue\n"
        + "4\t1784079000\t2026\t07-15 12:00:00 +1030 +1030\tfalse\n"
        + "4\t1768440600\t2026\t01-15 12:30:00 +11 +1100\ttrue\n"
        + "4\t1784077200\t2026\t07-15 11:30:00 +1030 +1030\tfalse\n"
        + "4\t1791042300\t2026\t10-04 02:45:00 +11 +1100\ttrue\n"
        + "4\t1791042300\t2026\t10-04 02:45:00 +11 +1100\ttrue\n"
        + "4\t1775313900\t2026\t04-05 01:45:00 +11 +1100\ttrue\n"
        + "4\t1775315700\t2026\t04-05 01:45:00 +1030 +1030\tfalse\n"
        + "4\t1791041400\t2026\t10-04 02:30:00 +11 +1100\ttrue\n"
        + "4\t1775314800\t2026\t04-05 01:30:00 +1030 +1030\tfalse\n"
    return expect_time_snippet(t, code, expected)
}

/**
 * Europe/Dublin, whose daylight saving time is negative: GMT in winter has isdst true, IST in summer false, so
 * isdst=false in January reads the time with IST's offset; the gap (1:00 to 2:00, unset isdst gives the GMT
 * side, the one in daylight saving time) and the fold.
 */
os_time_in_dublin_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if OS != .Linux {
        return testing.skip(t, "TZ and glibc's expectations are Linux's")
    }
    code : string :
        \\setenv("TZ", "Europe/Dublin")
        \\T(2026, 1, 15, 12, 0, 0)
        \\T(2026, 7, 15, 12, 0, 0)
        \\T(2026, 1, 15, 12, 0, 0, false)
        \\T(2026, 7, 15, 12, 0, 0, true)
        \\T(2026, 3, 29, 1, 30, 0)
        \\T(2026, 3, 29, 1, 30, 0, true)
        \\T(2026, 3, 29, 1, 30, 0, false)
        \\T(2026, 10, 25, 1, 30, 0, true)
        \\T(2026, 10, 25, 1, 30, 0, false)
        \\T(2026, 3, 29, 0, 59, 60)
    expected :: "4\t1768478400\t2026\t01-15 12:00:00 GMT +0000\ttrue\n"
        + "4\t1784113200\t2026\t07-15 12:00:00 IST +0100\tfalse\n"
        + "4\t1768474800\t2026\t01-15 11:00:00 GMT +0000\ttrue\n"
        + "4\t1784116800\t2026\t07-15 13:00:00 IST +0100\tfalse\n"
        + "4\t1774744200\t2026\t03-29 00:30:00 GMT +0000\ttrue\n"
        + "4\t1774747800\t2026\t03-29 02:30:00 IST +0100\tfalse\n"
        + "4\t1774744200\t2026\t03-29 00:30:00 GMT +0000\ttrue\n"
        + "4\t1792891800\t2026\t10-25 01:30:00 GMT +0000\ttrue\n"
        + "4\t1792888200\t2026\t10-25 01:30:00 IST +0100\tfalse\n"
        + "4\t1774746000\t2026\t03-29 02:00:00 IST +0100\tfalse\n"
    return expect_time_snippet(t, code, expected)
}

/**
 * UTC with isdst true (an hour earlier: no daylight saving time to find); Pacific/Apia's skipped day, both
 * sides in daylight saving time (unset isdst: the side the search from the last offset comes back to first,
 * so it depends on the call before; isdst true has no result); Asia/Pyongyang's 2018 gap between two
 * standard times; Antarctica/Troll with isdst true, whose first daylight saving time (2005) is past glibc's
 * probing bound from 1997 (an hour off) and within it from 1998 (its two hours).
 */
os_time_in_odd_zones_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if OS != .Linux {
        return testing.skip(t, "TZ and glibc's expectations are Linux's")
    }
    code : string :
        \\setenv("TZ", "UTC")
        \\T(2026, 1, 1, 0, 0, 0, true)
        \\T(2026, 1, 1, 0, 0, 0, false)
        \\setenv("TZ", "Pacific/Apia")
        \\T(2011, 12, 30, 4, 45, 0)
        \\T(2011, 12, 28, 4, 45, 0)
        \\T(2011, 12, 30, 4, 45, 0)
        \\T(2012, 1, 28, 4, 45, 0)
        \\T(2011, 12, 30, 4, 45, 0)
        \\T(2011, 12, 30, 4, 45, 0, true)
        \\T(2011, 12, 30, 4, 45, 0, false)
        \\setenv("TZ", "Asia/Pyongyang")
        \\T(2018, 5, 4, 23, 45, 0)
        \\T(2018, 5, 4, 23, 45, 0, false)
        \\setenv("TZ", "Antarctica/Troll")
        \\T(1997, 8, 18, 23, 3, 59, true)
        \\T(1998, 8, 18, 23, 3, 59, true)
    expected :: "4\t1767222000\t2025\t12-31 23:00:00 UTC +0000\tfalse\n"
        + "4\t1767225600\t2026\t01-01 00:00:00 UTC +0000\tfalse\n"
        + "4\t1325256300\t2011\t12-31 04:45:00 +14 +1400\ttrue\n"
        + "4\t1325083500\t2011\t12-28 04:45:00 -10 -1000\ttrue\n"
        + "4\t1325256300\t2011\t12-31 04:45:00 +14 +1400\ttrue\n"
        + "4\t1327675500\t2012\t01-28 04:45:00 +14 +1400\ttrue\n"
        + "4\t1325169900\t2011\t12-29 04:45:00 -10 -1000\ttrue\n"
        + "1\ttime result cannot be represented in this installation\n"
        + "4\t1325169900\t2011\t12-29 04:45:00 -10 -1000\ttrue\n"
        + "4\t1525446900\t2018\t05-05 00:15:00 KST +0900\tfalse\n"
        + "1\ttime result cannot be represented in this installation\n"
        + "4\t871941839\t1997\t08-18 22:03:59 -00 +0000\tfalse\n"
        + "4\t903474239\t1998\t08-18 21:03:59 -00 +0000\tfalse\n"
    return expect_time_snippet(t, code, expected)
}

/**
 * TZ read as glibc's tzset reads it, and read again whenever it changes in the same state: POSIX
 * rules (never in daylight saving time before 1970 when it's northern, always when southern, as glibc's
 * compute_change places those years' changes in 1970), the names glibc gives a TZ it can't read
 * ("garbage", "Foo" from Foo/Bar, "" from ab, Universal for an empty TZ, UTC for ":"), ':' before a
 * name, a path, and the year limits: a rule zone fails when the UTC year doesn't fit an int, a zone file
 * only when the local year doesn't; os.time at the first and last second of the years that fit.
 */
os_date_reads_tz_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if OS != .Linux {
        return testing.skip(t, "TZ and glibc's expectations are Linux's")
    }
    code : string :
        \\setenv("TZ", "XST5XDT,M3.2.0,M11.1.0")
        \\D(-15552000)
        \\D(15552000)
        \\D(47088000)
        \\setenv("TZ", "AEST-10AEDT,M10.1.0,M4.1.0/3")
        \\D(-31536000)
        \\D(-15552000)
        \\D(15552000)
        \\D(47088000)
        \\setenv("TZ", "garbage")
        \\D(0)
        \\setenv("TZ", "Foo/Bar")
        \\D(0)
        \\setenv("TZ", "ab")
        \\D(0)
        \\setenv("TZ", "XYZ5")
        \\D(0)
        \\setenv("TZ", ":")
        \\D(0)
        \\setenv("TZ", "")
        \\D(0)
        \\setenv("TZ", ":America/New_York")
        \\D(0)
        \\setenv("TZ", "/usr/share/zoneinfo/Asia/Tokyo")
        \\D(0)
        \\setenv("TZ", "<+0530>-5:30")
        \\D(0)
        \\setenv("TZ", "XST5")
        \\D(67768036191676799)
        \\D(67768036191676800)
        \\D(-67768040609722800)
        \\D(-67768040609722801)
        \\setenv("TZ", "Asia/Tokyo")
        \\D(67768036191644399)
        \\D(67768036191644400)
        \\D(-67768040609740800)
        \\D(-67768040609740801)
        \\T(2147485547, 12, 31, 23, 59, 59)
        \\T(2147485547, 12, 31, 23, 59, 60)
        \\T(-2147481748, 1, 1, 0, 0, 0)
        \\T(-2147481748, 1, 1, 0, 0, -1)
    expected :: "3\t1969\t07-04 19:00:00 XST -0500\tfalse\n"
        + "3\t1970\t06-29 20:00:00 XDT -0400\ttrue\n"
        + "3\t1971\t06-29 20:00:00 XDT -0400\ttrue\n"
        + "3\t1969\t01-01 11:00:00 AEDT +1100\ttrue\n"
        + "3\t1969\t07-05 11:00:00 AEDT +1100\ttrue\n"
        + "3\t1970\t06-30 10:00:00 AEST +1000\tfalse\n"
        + "3\t1971\t06-30 10:00:00 AEST +1000\tfalse\n"
        + "3\t1970\t01-01 00:00:00 garbage +0000\tfalse\n"
        + "3\t1970\t01-01 00:00:00 Foo +0000\tfalse\n"
        + "3\t1970\t01-01 00:00:00  +0000\tfalse\n"
        + "3\t1969\t12-31 19:00:00 XYZ -0500\tfalse\n"
        + "3\t1970\t01-01 00:00:00 UTC +0000\tfalse\n"
        + "3\t1970\t01-01 00:00:00 Universal +0000\tfalse\n"
        + "3\t1969\t12-31 19:00:00 EST -0500\tfalse\n"
        + "3\t1970\t01-01 09:00:00 JST +0900\tfalse\n"
        + "3\t1970\t01-01 05:30:00 +0530 +0530\tfalse\n"
        + "3\t2147485547\t12-31 18:59:59 XST -0500\tfalse\n"
        + "1\tdate result cannot be represented in this installation\n"
        + "3\t-2147481748\t01-01 00:00:00 XST -0500\tfalse\n"
        + "1\tdate result cannot be represented in this installation\n"
        + "3\t2147485547\t12-31 23:59:59 JST +0900\tfalse\n"
        + "1\tdate result cannot be represented in this installation\n"
        + "3\t-2147481748\t01-01 09:18:59 LMT +0918\tfalse\n"
        + "3\t-2147481748\t01-01 09:18:58 LMT +0918\tfalse\n"
        + "4\t67768036191644399\t2147485547\t12-31 23:59:59 JST +0900\tfalse\n"
        + "1\ttime result cannot be represented in this installation\n"
        + "4\t-67768040609774339\t-2147481748\t01-01 00:00:00 LMT +0918\tfalse\n"
        + "1\ttime result cannot be represented in this installation\n"
    return expect_time_snippet(t, code, expected)
}
