package lua

import math from "std:math"
import testing from "std:testing"
import text_buffer from "std:text_buffer"

/*
 * lstrlib.c's string library. The formatting helpers that need no state are tested against the reference build's
 * string.format (D:\Documents\Programming\lua\build\jumptable\lua.exe, MSVC's printf); the library through Lua
 * snippets further down.
 */

/** form with "ll" put before its specifier, as str_format's addlenmod does for integers. */
expect_integer :: fn(
    t : ptr[mut testing.T],
    form : string,
    n : lua_Integer,
    expected : string,
    location := #caller_location
) {
    spec : u8[MAX_FORMAT]
    bytes :: string_bytes(form)
    for i in 0..<min(bytes.count, MAX_FORMAT - 4) {
        spec[i] = bytes[i]
    }
    addlenmod(&spec, "ll")
    buff : u8[MAX_ITEM]
    nb :: l_sprintf_integer(buff, cstr_string(spec), n)
    testing.expect_eq(t, bytes_string(buff[..<min(cast[usize](nb), buff.count)]), expected, form, location)
}

/** form as printf takes it for a double, e, E, f, g or G. */
expect_float :: fn(
    t : ptr[mut testing.T],
    form : string,
    n : lua_Number,
    expected : string,
    location := #caller_location
) {
    buff : u8[MAX_ITEMF]
    nb :: l_sprintf_float(buff, form, n)
    testing.expect_eq(t, bytes_string(buff[..<min(cast[usize](nb), buff.count)]), expected, form, location)
}

/** form's s conversion of s. */
expect_string :: fn(
    t : ptr[mut testing.T],
    form : string,
    s : string,
    expected : string,
    location := #caller_location
) {
    buff : u8[MAX_ITEM]
    nb :: l_sprintf_string(buff, form, s)
    testing.expect_eq(t, bytes_string(buff[..<min(cast[usize](nb), buff.count)]), expected, form, location)
}

/** form's c conversion of c, written as str_format does: its byte as a string. */
expect_char :: fn(t : ptr[mut testing.T], form : string, c : i32, expected : string, location := #caller_location) {
    one : u8[1]
    one[0] = cast[u8](c & 0xFF)
    expect_string(t, form, bytes_string(one), expected, location)
}

/** x through upstream's own hexadecimal writer, num2straux (the test build's %a), in lowercase and in uppercase. */
expect_hex :: fn(t : ptr[mut testing.T], x : lua_Number, lower : string, upper : string, location := #caller_location) {
    buff : u8[MAX_ITEM]
    nb :: cast[usize](num2straux(buff, x))
    got :: buff[..<min(nb, buff.count)]
    testing.expect_eq(t, bytes_string(got), lower, "%a", location)
    for i in 0..<got.count {
        buff[i] = c_toupper(buff[i])
    }
    testing.expect_eq(t, bytes_string(got), upper, "%A", location)
}

/*
 * C's printf as str_format calls it, case by case against the reference build: flags, widths, precisions, and their
 * interactions ('-' over '0', a precision over '0' for integers, '+' over ' ', '#' per conversion).
 */

formats_integers_as_printf #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_integer(t, "%d", 0, "0")
    expect_integer(t, "%d", 42, "42")
    expect_integer(t, "%d", -42, "-42")
    expect_integer(t, "%5d", 42, "   42")
    expect_integer(t, "%-5d", 42, "42   ")
    expect_integer(t, "%05d", -42, "-0042")
    expect_integer(t, "%+d", 7, "+7")
    expect_integer(t, "% d", 7, " 7")
    expect_integer(t, "% d", -7, "-7")
    expect_integer(t, "%+ d", 7, "+7")
    expect_integer(t, "%.3d", 7, "007")
    expect_integer(t, "%.3d", -7, "-007")
    expect_integer(t, "%8.3d", 7, "     007")
    expect_integer(t, "%-8.3d", -7, "-007    ")
    expect_integer(t, "%08.3d", 7, "     007")
    expect_integer(t, "%.0d", 0, "")
    expect_integer(t, "%5.0d", 0, "     ")
    expect_integer(t, "%i", 123, "123")
    expect_integer(t, "%d", -9223372036854775808, "-9223372036854775808")
    expect_integer(t, "%d", 9223372036854775807, "9223372036854775807")
    expect_integer(t, "%u", 42, "42")
    expect_integer(t, "%u", -1, "18446744073709551615")
    expect_integer(t, "%5u", 3, "    3")
    expect_integer(t, "%-05u", 3, "3    ")
    expect_integer(t, "%o", 8, "10")
    expect_integer(t, "%#o", 8, "010")
    expect_integer(t, "%#o", 0, "0")
    expect_integer(t, "%#.0o", 0, "0")
    expect_integer(t, "%#5o", 8, "  010")
    expect_integer(t, "%o", -1, "1777777777777777777777")
    expect_integer(t, "%x", 255, "ff")
    expect_integer(t, "%X", 255, "FF")
    expect_integer(t, "%#x", 255, "0xff")
    expect_integer(t, "%#X", 255, "0XFF")
    expect_integer(t, "%#x", 0, "0")
    expect_integer(t, "%08x", 255, "000000ff")
    expect_integer(t, "%#08x", 255, "0x0000ff")
    expect_integer(t, "%-#8x", 255, "0xff    ")
    expect_integer(t, "%.4x", 255, "00ff")
    expect_integer(t, "%#.4X", 255, "0X00FF")
    expect_integer(t, "%x", -1, "ffffffffffffffff")
    expect_integer(t, "%X", -9223372036854775808, "8000000000000000")
    expect_integer(t, "%#10.6x", 4096, "  0x001000")
    expect_integer(
        t,
        "%99d",
        1,
        "                                                                                                  1"
    )
    expect_integer(
        t,
        "%.99d",
        1,
        "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000001"
    )
    return .Ok
}

/*
 * The digits come from Hemera's %{...}, which writes as printf does from the exact binary value (2.675 is below its
 * half, 22.5 ties to even); the sign, flags and padding are the port's own, and infinities are padded with spaces
 * even with '0'.
 */
formats_floats_as_printf #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_float(t, "%f", 3.1415899999999999, "3.141590")
    expect_float(t, "%.2f", 2.6749999999999998, "2.67")
    expect_float(t, "%.0f", 22.5, "22")
    expect_float(t, "%.0f", 23.5, "24")
    expect_float(t, "%#.0f", 3.0, "3.")
    expect_float(t, "%5.1f", 3.1415899999999999, "  3.1")
    expect_float(t, "%-8.2f", -1.5, "-1.50   ")
    expect_float(t, "%08.2f", -1.5, "-0001.50")
    expect_float(t, "%+f", 1.0, "+1.000000")
    expect_float(t, "% f", 1.0, " 1.000000")
    expect_float(t, "% f", -1.0, "-1.000000")
    expect_float(t, "%f", -0.0, "-0.000000")
    expect_float(t, "%+.1f", -0.0, "-0.0")
    expect_float(t, "%.3f", 1e-10, "0.000")
    expect_float(t, "%f", 1e+20, "100000000000000000000.000000")
    expect_float(
        t,
        "%.99f",
        0.10000000000000001,
        "0.100000000000000005551115123125782702118158340454101562500000000000000000000000000000000000000000000"
    )
    expect_float(
        t,
        "%.0f",
        1.0000000000000001e+300,
        "1000000000000000052504760255204420248704468581108159154915854115511802457988908195786371375080447864043704443832883878176942523235360430575644792184786706982848387200926575803737830233794788090059368953234970799945081119038967640880074652742780142494579258788820056842838115669472196386865459400540160"
    )
    expect_float(t, "%e", 12345.678, "1.234568e+04")
    expect_float(t, "%.3e", 12345.678, "1.235e+04")
    expect_float(t, "%E", 0.00012300000000000001, "1.230000E-04")
    expect_float(t, "%-12.2e", 1.0, "1.00e+00    ")
    expect_float(t, "%012.2e", -1.0, "-0001.00e+00")
    expect_float(t, "%#.0e", 2.0, "2.e+00")
    expect_float(t, "%e", 0.0, "0.000000e+00")
    expect_float(t, "%+e", 1e-300, "+1.000000e-300")
    expect_float(t, "%e", 4.9406564584124654e-324, "4.940656e-324")
    expect_float(t, "%g", 1.0, "1")
    expect_float(t, "%g", 1000000.0, "1e+06")
    expect_float(t, "%g", 100000.0, "100000")
    expect_float(t, "%g", 0.0001, "0.0001")
    expect_float(t, "%g", 1.0000000000000001e-05, "1e-05")
    expect_float(t, "%.3g", 0.00012339999999999999, "0.000123")
    expect_float(t, "%#g", 1.0, "1.00000")
    expect_float(t, "%#.3g", 2.0, "2.00")
    expect_float(t, "%G", 1e-10, "1E-10")
    expect_float(t, "%.0g", 123.0, "1e+02")
    expect_float(t, "%10.4g", 3.1415899999999999, "     3.142")
    expect_float(t, "%-10.4g", 3.1415899999999999, "3.142     ")
    expect_float(t, "%010.4g", -3.1415899999999999, "-00003.142")
    expect_float(t, "%.14g", 0.10000000000000001, "0.1")
    expect_float(t, "%.17g", 0.10000000000000001, "0.10000000000000001")
    expect_float(t, "%g", 100.0, "100")
    expect_float(t, "%+g", 0.5, "+0.5")
    expect_float(t, "% g", 2.0, " 2")
    expect_float(t, "%f", math.infinity_64(), "inf")
    expect_float(t, "%f", -math.infinity_64(), "-inf")
    expect_float(t, "%5g", math.infinity_64(), "  inf")
    expect_float(t, "%-6e", -math.infinity_64(), "-inf  ")
    expect_float(t, "%05g", math.infinity_64(), "  inf")
    expect_float(t, "%E", math.infinity_64(), "INF")
    expect_float(t, "%+G", math.infinity_64(), "+INF")
    expect_float(t, "%g", -math.nan_64(), "-nan") // Upstream: MSVC writes -nan(ind), glibc -nan
    return .Ok
}

formats_strings_and_characters_as_printf #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_string(t, "%s", "hello", "hello")
    expect_string(t, "%10s", "hello", "     hello")
    expect_string(t, "%-10s", "hello", "hello     ")
    expect_string(t, "%.3s", "hello", "hel")
    expect_string(t, "%10.3s", "hello", "       hel")
    expect_string(t, "%-10.3s", "hello", "hel       ")
    expect_string(t, "%.0s", "hello", "")
    expect_string(t, "%.10s", "hi", "hi")
    expect_string(t, "%5s", "", "     ")
    expect_char(t, "%c", 65, "A")
    expect_char(t, "%5c", 66, "    B")
    expect_char(t, "%-5c", 67, "C    ")
    return .Ok
}

/* upstream's own hexadecimal writer, which the test build uses (ltests.h), as the reference build does */
writes_hexadecimal_floats_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_hex(t, 1.5, "0x1.8p+0", "0X1.8P+0")
    expect_hex(t, 255.5, "0x1.ffp+7", "0X1.FFP+7")
    expect_hex(t, -0.0, "-0x0p+0", "-0X0P+0")
    expect_hex(t, 0.0, "0x0p+0", "0X0P+0")
    expect_hex(t, 0.10000000000000001, "0x1.999999999999ap-4", "0X1.999999999999AP-4")
    expect_hex(t, 1.0000000000000001e+300, "0x1.7e43c8800759cp+996", "0X1.7E43C8800759CP+996")
    expect_hex(t, 4.9406564584124654e-324, "0x1p-1074", "0X1P-1074")
    expect_hex(t, 2.2250738585072014e-308, "0x1p-1022", "0X1P-1022")
    expect_hex(t, -2.5, "-0x1.4p+1", "-0X1.4P+1")
    expect_hex(t, 0.33333333333333331, "0x1.5555555555555p-2", "0X1.5555555555555P-2")
    expect_hex(t, math.infinity_64(), "inf", "INF")
    expect_hex(t, -math.infinity_64(), "-inf", "-INF")
    expect_hex(t, 1.0, "0x1p+0", "0X1P+0")
    expect_hex(t, 9.2233720368547758e+18, "0x1p+63", "0X1P+63")
    return .Ok
}

positions_count_from_either_end #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, posrelatI(3, 10), 3, "a positive position is itself")
    testing.expect_eq(t, posrelatI(30, 10), 30, "past the end is kept: callers check")
    testing.expect_eq(t, posrelatI(0, 10), 1, "0 is 1")
    testing.expect_eq(t, posrelatI(-1, 10), 10, "-1 is the last byte")
    testing.expect_eq(t, posrelatI(-10, 10), 1, "-len is the first byte")
    testing.expect_eq(t, posrelatI(-11, 10), 1, "before the start clips to 1")
    testing.expect_eq(t, posrelatI(LUA_MININTEGER, 10), 1, "the smallest integer clips without overflowing")
    return .Ok
}

/** lmemfind's result on L, which has no budget so never raises; -2 if it raised all the same. */
memfind :: fn(L : ptr[mut lua_State], s1 : string, l1 : usize, s2 : string, l2 : usize) -> int {
    match lmemfind(L, s1, l1, s2, l2) {
        case Ok(at) => return at
        case Error(e) => {
            Thrown_release(e)
            return -2
        }
    }
}

finds_plain_substrings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := strlib_state()
    defer lua_close(L)
    testing.expect_eq(t, memfind(L, "hello", 5, "", 0), 0, "the empty string is at the start")
    testing.expect_eq(t, memfind(L, "hello", 5, "llo", 3), 2, "found at its end")
    testing.expect_eq(t, memfind(L, "hello", 5, "lo!", 3), -1, "a partial match at the end isn't one")
    testing.expect_eq(t, memfind(L, "hi", 2, "hello", 5), -1, "longer than what's searched")
    testing.expect_eq(t, memfind(L, "aab", 3, "ab", 2), 1, "a retry after a first byte that matched")
    testing.expect_eq(t, memfind(L, "a\u{0}b", 3, "\u{0}b", 2), 1, "'\\0' is a byte like any other")
    testing.expect_eq(t, memfind(L, "hello", 5, "hello", 5), 0, "the whole string")
    testing.expect_eq(t, memfind(L, "hello", 5, "o", 1), 4, "one byte, the last")
    testing.expect_eq(t, memfind(L, "hello", 5, "z", 1), -1, "one byte that isn't there")
    testing.expect_eq(t, memfind(L, "aaaab", 5, "aab", 3), 2, "first bytes found again and again before the match")
    testing.expect_eq(t, memfind(L, "abcab", 5, "abd", 3), -1, "the first byte twice, neither a match")
    testing.expect_eq(t, memfind(L, "xxab", 3, "ab", 2), -1, "only l1's bytes are searched")
    testing.expect_eq(t, nospecials("abc", 3), 1, "no magic characters")
    testing.expect_eq(t, nospecials("a.c", 3), 0, "a '.'")
    testing.expect_eq(t, nospecials("a\u{0}%", 3), 0, "a '%' after a '\\0' counts too")
    testing.expect_eq(t, nospecials("", 0), 1, "the empty pattern")
    return .Ok
}

/*
 * The library through Lua: each snippet runs as the body of a function under pcall, in a chunk named "=strlib" with a
 * helper join, so its results, or its error, come back as one string, "true,<results>" or "false,<message>". The
 * expected strings are the reference build's for the same chunk (its generator is gen2.lua in the agent's notes).
 */

/** The chunk's text before and after the snippet, the same as the reference build ran. */
LUA_PRELUDE :: "local function join(...) local s = \"\" for i = 1, select(\"#\", ...) do if i > 1 then s = s .. \",\" end s = s .. tostring((select(i, ...))) end return s end local function run() "
LUA_POSTLUDE :: " end return join(pcall(run))"

/** A state with the base and string libraries open, as lua.c's would have them. */
strlib_state :: fn() -> ptr[mut lua_State] {
    L := state_for_tests() or_else abort_state("no memory for a state")
    match open_strlib_libraries(L) {
        case Ok => {}
        case Error(e) => {
            Thrown_release(e)
            abort_state("opening the libraries raised")
        }
    }
    return L
}

/** Opens base and string, each as luaL_openlibs does. */
open_strlib_libraries :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    luaL_requiref(L, "_G", luaopen_base, 1)?
    lua_pop(L, 1)?
    luaL_requiref(L, "string", luaopen_string, 1)?
    lua_pop(L, 1)?
    return .Ok
}

/** Runs code's chunk, leaving its one result, the joined string, on top. */
run_strlib_chunk :: fn(L : ptr[mut lua_State], code : string) -> Result[i32, Thrown] {
    // the chunk as a Lua string, below the function loaded from it (luaL_loadbufferx keeps buff)
    text :: lua_pushfstring(L, "%s%s%s", LUA_PRELUDE, code, LUA_POSTLUDE)?
    status := luaL_loadbufferx(L, text, text.count, "=strlib", null)?
    if status != LUA_OK {
        return .Ok(status)
    }
    return lua_pcall(L, 0, 1, 0)
}

/**
 * Checks that code, run as run_strlib_chunk runs it, fails with "budget exceeded" raised in the library (no position):
 * with the state's budget exhausted no pcall catches it, the prelude's included (lua_setbudget), so the chunk itself
 * fails with it.
 */
expect_budget_exceeded :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code : string,
    location := #caller_location
) {
    match run_strlib_chunk(L, code) {
        case Ok(status) => {
            got := "(not a string)"
            match lua_tolstring(L, -1, null) {
                case Ok(s) => got = s or_else "(not a string)"
                case Error(e) => Thrown_release(e)
            }
            testing.expect_eq(t, status, LUA_ERRRUN, code, location)
            testing.expect_eq(t, got, "budget exceeded", code, location)
        }
        case Error(e) => {
            Thrown_release(e)
            testing.expect(t, false, "the chunk raised out of its protected call", location)
        }
    }
    test_done(lua_settop(L, 0))
}

/** Checks code's results, or its error, as run_strlib_chunk joins them, are expected. */
expect_lua :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code : string,
    expected : string,
    location := #caller_location
) {
    match run_strlib_chunk(L, code) {
        case Ok(status) => {
            got := "(not a string)"
            match lua_tolstring(L, -1, null) {
                case Ok(s) => got = s or_else "(not a string)"
                case Error(e) => Thrown_release(e)
            }
            if testing.expect_eq(t, status, LUA_OK, code, location) {
                testing.expect_eq(t, got, expected, code, location)
            }
            else {
                testing.expect_eq(t, got, "", code, location) // the chunk's own error, shown
            }
        }
        case Error(e) => {
            Thrown_release(e)
            testing.expect(t, false, "the chunk raised out of its protected call", location)
        }
    }
    match lua_settop(L, 0) {
        case Ok => {}
        case Error(e) => Thrown_release(e)
    }
}

/* upstream's behavior, case by case: every function's results, edge positions, and errors with their messages */
runs_the_string_library_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.len(\"\")", "true,0")
    expect_lua(t, L, "return string.len(\"a\\0b\")", "true,3")
    expect_lua(t, L, "return #\"abc\"", "true,3")
    expect_lua(t, L, "return (\"abc\"):len()", "true,3")
    expect_lua(t, L, "return string.sub(\"hello\", 2, 4)", "true,ell")
    expect_lua(t, L, "return string.sub(\"hello\", -3)", "true,llo")
    expect_lua(t, L, "return string.sub(\"hello\", 0)", "true,hello")
    expect_lua(t, L, "return string.sub(\"hello\", 4, 2)", "true,")
    expect_lua(t, L, "return string.sub(\"hello\", -100, 100)", "true,hello")
    expect_lua(t, L, "return string.sub(\"hello\", (-9223372036854775807 - 1), 9223372036854775807)", "true,hello")
    expect_lua(t, L, "return string.sub(\"hello\", 6)", "true,")
    expect_lua(
        t,
        L,
        "return string.sub(\"hello\")",
        "false,strlib:1: bad argument #2 to 'sub' (number expected, got no value)"
    )
    expect_lua(t, L, "return string.sub(\"hello\", 2.0, 3)", "true,el")
    expect_lua(
        t,
        L,
        "return string.sub(\"hello\", 1.5)",
        "false,strlib:1: bad argument #2 to 'sub' (number has no integer representation)"
    )
    expect_lua(t, L, "return string.sub(\"hello\", \"2\")", "true,ello")
    expect_lua(t, L, "return string.reverse(\"abc\")", "true,cba")
    expect_lua(t, L, "return string.reverse(\"\")", "true,")
    expect_lua(t, L, "return string.reverse(\"a\\0b\")", "true,b\0a")
    expect_lua(t, L, "return string.lower(\"HeLLo 123 \\xC0\") == \"hello 123 \\xC0\"", "true,true")
    expect_lua(t, L, "return string.upper(\"hello World \\xe0\") == \"HELLO WORLD \\xe0\"", "true,true")
    expect_lua(t, L, "return string.lower(12)", "true,12")
    expect_lua(t, L, "return string.rep(\"ab\", 3)", "true,ababab")
    expect_lua(t, L, "return string.rep(\"ab\", 3, \",\")", "true,ab,ab,ab")
    expect_lua(t, L, "return string.rep(\"ab\", 0)", "true,")
    expect_lua(t, L, "return string.rep(\"ab\", -1, \",\")", "true,")
    expect_lua(t, L, "return string.rep(\"\", 5)", "true,")
    expect_lua(t, L, "return string.rep(\"\", 3, \"x\")", "true,xx")
    expect_lua(t, L, "return string.rep(\"x\", 1, \",\")", "true,x")
    expect_lua(t, L, "return string.rep(\"x\", 9223372036854775807)", "false,strlib:1: resulting string too large")
    expect_lua(
        t,
        L,
        "return string.rep(\"xx\", 9223372036854775807 // 2 + 1)",
        "false,strlib:1: resulting string too large"
    )
    expect_lua(t, L, "return string.rep(\"\", 9223372036854775807)", "true,")
    expect_lua(t, L, "return string.byte(\"ABC\")", "true,65")
    expect_lua(t, L, "return string.byte(\"ABC\", 1, -1)", "true,65,66,67")
    expect_lua(t, L, "return select(\"#\", string.byte(\"ABC\", 3, 2))", "true,0")
    expect_lua(t, L, "return string.byte(\"ABC\", -2)", "true,66")
    expect_lua(t, L, "return string.byte(\"ABC\", 10)", "true")
    expect_lua(t, L, "return select(\"#\", string.byte(\"\"))", "true,0")
    expect_lua(t, L, "return string.byte(\"\\255\")", "true,255")
    expect_lua(t, L, "return string.char(72, 105)", "true,Hi")
    expect_lua(t, L, "return string.char()", "true,")
    expect_lua(t, L, "return string.char(0, 255) == \"\\0\\255\"", "true,true")
    expect_lua(t, L, "return string.char(256)", "false,strlib:1: bad argument #1 to 'char' (value out of range)")
    expect_lua(t, L, "return string.char(-1)", "false,strlib:1: bad argument #1 to 'char' (value out of range)")
    expect_lua(t, L, "return string.char(\"65\")", "true,A")
    expect_lua(t, L, "return string.char(65.0)", "true,A")
    expect_lua(
        t,
        L,
        "return string.char(65.5)",
        "false,strlib:1: bad argument #1 to 'char' (number has no integer representation)"
    )
    expect_lua(t, L, "return string.find(\"hello\", \"ll\")", "true,3,4")
    expect_lua(t, L, "return select(\"#\", string.find(\"hello\", \"ll\"))", "true,2")
    expect_lua(t, L, "return string.find(\"hello\", \"xyz\")", "true,nil")
    expect_lua(t, L, "return string.find(\"hello\", \"\")", "true,1,0")
    expect_lua(t, L, "return string.find(\"hello\", \"\", 10)", "true,nil")
    expect_lua(t, L, "return string.find(\"hello\", \"\", 6)", "true,6,5")
    expect_lua(t, L, "return string.find(\"a.b\", \".\", 1, true)", "true,2,2")
    expect_lua(t, L, "return string.find(\"hello\", \"l\", -2)", "true,4,4")
    expect_lua(t, L, "return string.find(\"a\\0b\", \"\\0b\")", "true,2,3")
    expect_lua(t, L, "return string.find(\"hello\", \"l\", 10)", "true,nil")
    expect_lua(t, L, "return string.format(\"%d|%5d|%-5d|%05d\", 42, 42, 42, 42)", "true,42|   42|42   |00042")
    expect_lua(t, L, "return string.format(\"%x %X %#x %o\", 255, 255, 255, 8)", "true,ff FF 0xff 10")
    expect_lua(t, L, "return string.format(\"%5.2f|%e|%g\", 3.14159, 1234.5, 0.0001)", "true, 3.14|1.234500e+03|0.0001")
    expect_lua(t, L, "return string.format(\"%s %s %s\", 1, 1.5, true)", "true,1 1.5 true")
    expect_lua(
        t,
        L,
        "return string.format(\"%10s|%-10s|%.2s\", \"hi\", \"hi\", \"hello\")",
        "true,        hi|hi        |he"
    )
    expect_lua(t, L, "return string.format(\"%c%c%c\", 76, 117, 97)", "true,Lua")
    expect_lua(t, L, "return string.format(\"%%\")", "true,%")
    expect_lua(t, L, "return string.format(\"a%%b%%\")", "true,a%b%")
    expect_lua(t, L, "return string.format(\"%d\", 3.0)", "true,3")
    expect_lua(
        t,
        L,
        "return string.format(\"%d\", 3.5)",
        "false,strlib:1: bad argument #2 to 'format' (number has no integer representation)"
    )
    expect_lua(t, L, "return string.format(\"%d\", \"10\")", "true,10")
    expect_lua(t, L, "return string.format(\"%d\")", "false,strlib:1: bad argument #2 to 'format' (no value)")
    expect_lua(
        t,
        L,
        "return string.format(\"%d\", \"x\")",
        "false,strlib:1: bad argument #2 to 'format' (number expected, got string)"
    )
    expect_lua(t, L, "return string.format(\"%\")", "false,strlib:1: bad argument #2 to 'format' (no value)")
    expect_lua(t, L, "return string.format(\"%y\", 1)", "false,strlib:1: invalid conversion '%y' to 'format'")
    expect_lua(t, L, "return string.format(\"%10.3q\", \"x\")", "false,strlib:1: specifier '%q' cannot have modifiers")
    expect_lua(t, L, "return string.format(\"%#d\", 1)", "false,strlib:1: invalid conversion specification: '%#d'")
    expect_lua(t, L, "return string.format(\"%+x\", 1)", "false,strlib:1: invalid conversion specification: '%+x'")
    expect_lua(t, L, "return string.format(\"%123d\", 1)", "false,strlib:1: invalid conversion specification: '%123d'")
    expect_lua(
        t,
        L,
        "return string.format(\"%.123d\", 1)",
        "false,strlib:1: invalid conversion specification: '%.123d'"
    )
    expect_lua(
        t,
        L,
        "return string.format(\"%0100d\", 1)",
        "false,strlib:1: invalid conversion specification: '%0100d'"
    )
    expect_lua(
        t,
        L,
        "return string.format(\"%-+ #0d\", 1)",
        "false,strlib:1: invalid conversion specification: '%-+ #0d'"
    )
    expect_lua(t, L, "return string.format(\"%0-5d|\", 1)", "true,1    |")
    expect_lua(t, L, "return string.format(\"%ld\", 1)", "false,strlib:1: invalid conversion '%l' to 'format'")
    expect_lua(t, L, "return string.format(\"%5.2s|\", \"abc\")", "true,   ab|")
    expect_lua(t, L, "return string.format(\"%5c|\", 65)", "true,    A|")
    expect_lua(t, L, "return string.format(\"%.3c\", 65)", "false,strlib:1: invalid conversion specification: '%.3c'")
    expect_lua(t, L, "return string.format(\"%i\", -7)", "true,-7")
    expect_lua(t, L, "return string.format(\"%u\", 7)", "true,7")
    expect_lua(
        t,
        L,
        "return string.format(\"%q\", \"a\\nb\\\"c\\\\d\\0e\\1f\\0012\\r\")",
        "true,\"a\\\nb\\\"c\\\\d\\0e\\1f\\0012\\13\""
    )
    expect_lua(t, L, "return string.format(\"%q\", 1)", "true,1")
    expect_lua(t, L, "return string.format(\"%q\", (-9223372036854775807 - 1))", "true,0x8000000000000000")
    expect_lua(t, L, "return string.format(\"%q\", 1.5)", "true,0x1.8p+0")
    expect_lua(t, L, "return string.format(\"%q\", 0.1)", "true,0x1.999999999999ap-4")
    expect_lua(t, L, "return string.format(\"%q\", 1/0)", "true,1e9999")
    expect_lua(t, L, "return string.format(\"%q\", -1/0)", "true,-1e9999")
    expect_lua(t, L, "return string.format(\"%q\", 0/0)", "true,(0/0)")
    expect_lua(t, L, "return string.format(\"%q\", nil)", "true,nil")
    expect_lua(t, L, "return string.format(\"%q\", true)", "true,true")
    expect_lua(
        t,
        L,
        "return string.format(\"%q\", {})",
        "false,strlib:1: bad argument #2 to 'format' (value has no literal form)"
    )
    expect_lua(t, L, "return string.format(\"%q\", 2^63)", "true,0x1p+63")
    expect_lua(t, L, "return string.format(\"%q\", -0.0)", "true,-0x0p+0")
    expect_lua(t, L, "return string.format(\"%a\", 1.5)", "true,0x1.8p+0")
    expect_lua(t, L, "return string.format(\"%A\", 0.1)", "true,0X1.999999999999AP-4")
    // the default build's %a has modifiers, as C99's printf (the test build's, as ltests.h's, has none)
    if !LUA_TESTS {
        expect_lua(t, L, "return string.format(\"%5a\", 1.5)", "true,0x1.8p+0")
        expect_lua(t, L, "return string.format(\"%.3a\", 1.5)", "true,0x1.800p+0")
    }
    else {
        expect_lua(
            t,
            L,
            "return string.format(\"%5a\", 1.5)",
            "false,strlib:1: modifiers for format '%a'/'%A' not implemented"
        )
    }
    expect_lua(
        t,
        L,
        "return string.format(\"%s\", setmetatable({}, {__tostring = function() return \"T\" end}))",
        "true,T"
    )
    expect_lua(t, L, "return string.format(\"%s\", setmetatable({}, {__name = \"MyType\"})):sub(1, 8)", "true,MyType: ")
    expect_lua(
        t,
        L,
        "return string.format(\"%10s\", \"a\\0b\")",
        "false,strlib:1: bad argument #2 to 'format' (string contains zeros)"
    )
    expect_lua(t, L, "return string.format(\"%s\", \"a\\0b\") == \"a\\0b\"", "true,true")
    expect_lua(t, L, "return string.format(\"%.20s\", string.rep(\"x\", 200)) == string.rep(\"x\", 20)", "true,true")
    expect_lua(t, L, "return string.format(\"%5s\", string.rep(\"x\", 200)) == string.rep(\"x\", 200)", "true,true")
    expect_lua(t, L, "return string.format(\"%-5s\", string.rep(\"x\", 99)):len()", "true,99")
    expect_lua(t, L, "return string.format(\"%.99f\", 1):len()", "true,101")
    expect_lua(t, L, "return string.format(\"%099.99f\", -1e308):len()", "true,410")
    expect_lua(t, L, "return string.format(\"%.0f\", 2^1023):len()", "true,308")
    expect_lua(t, L, "return string.format(\"%p\", nil)", "true,(null)")
    expect_lua(t, L, "return string.format(\"%10p|\", nil)", "true,    (null)|")
    expect_lua(t, L, "return string.format(\"%p\", 1)", "true,(null)")
    expect_lua(t, L, "return string.format(\"%p\", \"s\") ~= \"(null)\"", "true,true")
    expect_lua(t, L, "return string.format(\"%p\", {}) == string.format(\"%p\", {})", "true,false")
    expect_lua(t, L, "local t = {} return string.format(\"%p\", t) == string.format(\"%p\", t)", "true,true")
    expect_lua(t, L, "return string.format(\"%.3p\", {})", "false,strlib:1: invalid conversion specification: '%.3p'")
    expect_lua(t, L, "return string.format(\"%s\", 2^63)", "true,9.2233720368547758e+18")
    expect_lua(
        t,
        L,
        "return string.format(\"%d\", 2^63)",
        "false,strlib:1: bad argument #2 to 'format' (number has no integer representation)"
    )
    expect_lua(t, L, "return string.format(\"%d\", -0.0)", "true,0")
    expect_lua(t, L, "return string.format(\"%5.1s|\", \"ab\")", "true,    a|")
    expect_lua(t, L, "return string.format(\"%x\", -1)", "true,ffffffffffffffff")
    expect_lua(t, L, "return string.format(\"%g\", -0.0)", "true,-0")
    expect_lua(t, L, "return string.format(\"% d\", 0)", "true, 0")
    expect_lua(t, L, "return \"10\" + 1", "true,11")
    expect_lua(t, L, "return \"10\" * \"2\"", "true,20")
    expect_lua(t, L, "return \"3\" ^ 2", "true,9.0")
    expect_lua(t, L, "return \"7\" // 2", "true,3")
    expect_lua(t, L, "return \"7\" % \"3\"", "true,1")
    expect_lua(t, L, "return -\"2\"", "true,-2")
    expect_lua(t, L, "return \"1.5\" + 1", "true,2.5")
    expect_lua(t, L, "return \"0x10\" + 0", "true,16")
    expect_lua(t, L, "return \" 5 \" + 0", "true,5")
    expect_lua(t, L, "return \"10\" / 4", "true,2.5")
    expect_lua(t, L, "return \"abc\" + 1", "false,strlib:1: attempt to add a 'string' with a 'number'")
    expect_lua(t, L, "return 1 + \"abc\"", "false,strlib:1: attempt to add a 'number' with a 'string'")
    expect_lua(t, L, "return \"10\" + {}", "false,strlib:1: attempt to add a 'string' with a 'table'")
    expect_lua(t, L, "return {} + \"10\"", "false,strlib:1: attempt to add a 'table' with a 'string'")
    expect_lua(t, L, "return \"5\" + setmetatable({}, {__add = function(a, b) return \"mt\" end})", "true,mt")
    expect_lua(t, L, "return \"1e2\" + 0", "true,100.0")
    expect_lua(t, L, "return \"10\" - \"1\"", "true,9")
    expect_lua(t, L, "return \"5\\0\" + 1", "false,strlib:1: attempt to add a 'string' with a 'number'")
    expect_lua(t, L, "return (\"x\"):rep(3)", "true,xxx")
    expect_lua(t, L, "return getmetatable(\"\").__index == string", "true,true")
    expect_lua(t, L, "return (\"%d\"):format(5)", "true,5")
    expect_lua(t, L, "return (\"abc\"):upper()", "true,ABC")
    expect_lua(t, L, "return rawequal(getmetatable(\"a\"), getmetatable(\"b\"))", "true,true")
    expect_lua(t, L, "return string.dump(print)", "false,strlib:1: bad argument #1 to 'dump' (Lua function expected)")
    expect_lua(t, L, "return string.dump()", "false,strlib:1: bad argument #1 to 'dump' (Lua function expected)")
    expect_lua(t, L, "return string.len()", "false,strlib:1: bad argument #1 to 'len' (string expected, got no value)")
    expect_lua(t, L, "return string.len({})", "false,strlib:1: bad argument #1 to 'len' (string expected, got table)")
    expect_lua(
        t,
        L,
        "return string.sub(\"x\")",
        "false,strlib:1: bad argument #2 to 'sub' (number expected, got no value)"
    )
    expect_lua(t, L, "return string.sub()", "false,strlib:1: bad argument #1 to 'sub' (string expected, got no value)")
    expect_lua(
        t,
        L,
        "return string.rep(\"x\")",
        "false,strlib:1: bad argument #2 to 'rep' (number expected, got no value)"
    )
    expect_lua(t, L, "return string.byte({})", "false,strlib:1: bad argument #1 to 'byte' (string expected, got table)")
    expect_lua(
        t,
        L,
        "return string.upper(nil)",
        "false,strlib:1: bad argument #1 to 'upper' (string expected, got nil)"
    )
    expect_lua(
        t,
        L,
        "return string.format()",
        "false,strlib:1: bad argument #1 to 'format' (string expected, got no value)"
    )
    expect_lua(t, L, "return string.format(1)", "true,1")
    expect_lua(
        t,
        L,
        "return string.find(\"x\")",
        "false,strlib:1: bad argument #2 to 'find' (string expected, got no value)"
    )
    return .Ok
}

/* a plain find takes magic characters as themselves */
finds_magic_characters_plainly #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.find(\"a+b\", \"+\", 1, true)", "true,2,2")
    return .Ok
}

/* a string the format builds longer than the buffer's first space, so it moves to a box mid-format */
formats_past_the_buffers_first_space #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(
        t,
        L,
        "local s = string.format(\"%s|%099.2f|%s\", string.rep(\"a\", 2000), 1.5, string.rep(\"b\", 3000)) return #s, s:sub(1999, 2002), s:sub(-3001, -2999)",
        "true,5101,aa|0,|bb"
    )
    expect_lua(t, L, "return #string.rep(\"abc\", 1000, \"--\")", "true,4998")
    expect_lua(t, L, "return #string.format(\"%q\", string.rep(\"\\0\\n\", 1000))", "true,4002")
    return .Ok
}

/*
 * The review's format edges (l3_review libs 15), where glibc's printf is the expectation where MSVC's is wrong: the
 * UCRT writes "%#.0f" of inf as "i.nf" and "%#08.0e" of -inf as "-000.inf", where C99 has '#' and '0' no effect on
 * an infinity
 */
formats_the_review_s_edges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.format(\"%#.0f\", 1/0)", "true,inf")
    expect_lua(t, L, "return string.format(\"%#.0f\", -1/0)", "true,-inf")
    expect_lua(t, L, "return string.format(\"%#08.0e|\", -1/0)", "true,    -inf|")
    expect_lua(t, L, "return string.format(\"%08.3f|\", 1/0)", "true,     inf|")
    expect_lua(t, L, "return string.format(\"%5c\", 0) == \"    \\0\"", "true,true")
    expect_lua(t, L, "return string.format(\"%-3c|\", 0) == \"\\0  |\"", "true,true")
    expect_lua(t, L, "return string.format(\"%q\", \"\\0009\")", "true,\"\\0009\"")
    expect_lua(t, L, "return string.format(\"%q\", \"\\0\") == \"\\\"\\\\0\\\"\"", "true,true")
    expect_lua(t, L, "return string.format(\"%q\", \"\\r\")", "true,\"\\13\"")
    expect_lua(t, L, "return string.format(\"%q\", \"\\r9\")", "true,\"\\0139\"")
    expect_lua(t, L, "return string.format(\"%q\", \"\\255\") == \"\\\"\\255\\\"\"", "true,true")
    expect_lua(t, L, "return string.format(\"%q\", \"\\127\")", "true,\"\\127\"")
    expect_lua(t, L, "return string.format(\"%q\", 2^63)", "true,0x1p+63")
    expect_lua(t, L, "return string.format(\"%q\", 9223372036854775807)", "true,9223372036854775807")
    expect_lua(t, L, "return string.format(\"%s|%s\", \"a\\0b\", 1) == \"a\\0b|1\"", "true,true")
    expect_lua(
        t,
        L,
        "return string.format(\"%.1s\", \"a\\0b\")",
        "false,strlib:1: bad argument #2 to 'format' (string contains zeros)"
    )
    expect_lua(t, L, "return string.format(\"%\", 1)", "false,strlib:1: invalid conversion '%' to 'format'")
    expect_lua(t, L, "return string.format(\"abc%\", 1)", "false,strlib:1: invalid conversion '%' to 'format'")
    return .Ok
}

/*
 * The budget check (plan 9.5): luai_budgetcheck charges LUAI_BUDGETSTEP steps a call and raises "budget exceeded"
 * once fewer than that are left; with no budget it charges nothing.
 */

/** A C function calling luai_budgetcheck as many times as its integer argument says, then giving the budget left. */
budget_checks :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n :: lua_tointegerx(L, 1, null)
    for i in 0..<n {
        luai_budgetcheck(L)?
    }
    lua_pushinteger(L, lua_getbudget(L))
    return .Ok(1)
}

/** Calls budget_checks(n) protected on L, giving its status, with its result or error message left on top. */
call_budget_checks :: fn(L : ptr[mut lua_State], n : lua_Integer) -> i32 {
    lua_pushcfunction(L, budget_checks)
    lua_pushinteger(L, n)
    match lua_pcall(L, 1, 1, 0) {
        case Ok(status) => return status
        case Error(e) => {
            Thrown_release(e)
            return -1
        }
    }
}

charges_and_raises_on_the_budget #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := strlib_state()
    defer lua_close(L)
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "a state starts with no budget")
    testing.expect_eq(t, call_budget_checks(L, 1000), LUA_OK, "with no budget, checks never raise")
    testing.expect_eq(t, lua_tointegerx(L, -1, null), LUA_NOBUDGET, "and charge nothing")
    clear_stack(L)
    step :: cast[i64](LUAI_BUDGETSTEP)
    lua_setbudget(L, 3 * step + 5)
    testing.expect_eq(t, call_budget_checks(L, 3), LUA_OK, "three steps' worth fit")
    testing.expect_eq(t, lua_tointegerx(L, -1, null), 5, "each check takes LUAI_BUDGETSTEP off")
    clear_stack(L)
    testing.expect_eq(t, call_budget_checks(L, 1), LUA_ERRRUN, "fewer than a step's worth left raises")
    s := lua_tolstring(L, -1, null) or_else null
    testing.expect_eq(t, s or_else "(none)", "budget exceeded", "a runtime error with no position (a C function)")
    testing.expect_eq(t, lua_getbudget(L), 0, "the budget is spent")
    clear_stack(L)
    testing.expect_eq(t, call_budget_checks(L, 1), LUA_ERRRUN, "a spent budget raises at every check")
    clear_stack(L)
    testing.expect_eq(t, call_budget_checks(L, 0), LUA_OK, "no check, no raise")
    clear_stack(L)
    lua_setbudget(L, step)
    testing.expect_eq(t, call_budget_checks(L, 1), LUA_OK, "exactly a step's worth is enough for one check")
    testing.expect_eq(t, lua_tointegerx(L, -1, null), 0, "leaving nothing")
    clear_stack(L)
    return .Ok
}

/** Empties L's stack, releasing a raise (there's none: settop to 0 closes nothing in these tests). */
clear_stack :: fn(L : ptr[mut lua_State]) {
    match lua_settop(L, 0) {
        case Ok => {}
        case Error(e) => Thrown_release(e)
    }
}

/*
 * %a and %A as glibc's printf writes them (the default build's lua_number2strx): testdata/hexfloat_glibc.tsv holds
 * glibc 2.41's snprintf for 23 conversions (flags, widths, precisions 0 to 99) of 26 values (normal, subnormal, zero,
 * -0, ties at each digit for the rounding, the largest double, infinities, NaN and -NaN), one per line as
 * "<form>\t<the value's bits in hexadecimal>\t<glibc's text>", made on the Linux VM through Python's ctypes.
 */

/** testdata/hexfloat_glibc.tsv, as described above. */
HEXFLOAT_GLIBC :: #file_data("testdata/hexfloat_glibc.tsv")

/** The value of hexadecimal digits text, which has only '0'-'9' and 'a'-'f'. */
parse_hex_u64 :: fn(text : u8[]) -> u64 {
    v : u64 = 0
    for i in 0..<text.count {
        c :: cast[i32](text[i])
        d :: if c >= cast[i32]('a') { c - cast[i32]('a') + 10 } else { c - cast[i32]('0') }
        v = (v << 4) | cast[u64](d)
    }
    return v
}

writes_hexadecimal_floats_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    data :: string_bytes(string_of(&HEXFLOAT_GLIBC[0], HEXFLOAT_GLIBC.count))
    cases := 0
    at : usize = 0
    loop {
        if at >= data.count {
            break
        }
        // a line's three fields
        tab1 : usize = 0
        tab2 : usize = 0
        end := at
        loop {
            if end >= data.count || data[end] == cast[u8]('\n') {
                break
            }
            if data[end] == cast[u8]('\t') {
                if tab1 == 0 {
                    tab1 = end
                }
                else {
                    tab2 = end
                }
            }
            end += 1
        }
        if tab1 < at || tab2 <= tab1 || end <= tab2 || end > data.count {
            testing.expect(t, false, "a malformed line in hexfloat_glibc.tsv")
            return .Ok
        }
        form_bytes : u8[MAX_FORMAT]
        form := text_buffer.make(form_bytes)
        text_buffer.append(&form, bytes_string(data[at..<tab1]))
        x :: bit_cast[f64](parse_hex_u64(data[tab1 + 1..<tab2]))
        expected :: bytes_string(data[tab2 + 1..<end])
        buff : u8[MAX_ITEM]
        nb :: cast[usize](lua_hexfloat_format(buff, text_buffer.as_string(&form), x))
        testing.expect_eq(t, bytes_string(buff[..<min(nb, buff.count)]), expected, text_buffer.as_string(&form))
        cases += 1
        at = end + 1
    }
    testing.expect_eq(t, cases, 598, "every line ran")
    return .Ok
}

/*
 * Pattern matching, gsub, gmatch, pack and unpack through Lua, as runs_the_string_library_as_upstream: each section's
 * snippets and their expected strings come from the reference build (the agent's gen.lua over snippets.txt).
 */

/** expect_lua for a result that isn't text a Hemera literal can hold: expected is its bytes in hexadecimal. */
expect_lua_hex :: fn(
    t : ptr[mut testing.T],
    L : ptr[mut lua_State],
    code : string,
    expected : string,
    location := #caller_location
) {
    match run_strlib_chunk(L, code) {
        case Ok(status) => {
            got := ""
            match lua_tolstring(L, -1, null) {
                case Ok(s) => got = s or_else ""
                case Error(e) => Thrown_release(e)
            }
            hex_bytes : u8[512]
            hex := text_buffer.make(hex_bytes)
            bytes :: string_bytes(got)
            for i in 0..<bytes.count {
                text_buffer.append_unsigned(&hex, cast[u64](bytes[i]), 16, 2)
            }
            testing.expect_eq(t, status, LUA_OK, code, location)
            testing.expect_eq(t, text_buffer.as_string(&hex), expected, code, location)
        }
        case Error(e) => {
            Thrown_release(e)
            testing.expect(t, false, "the chunk raised out of its protected call", location)
        }
    }
    clear_stack(L)
}

/*
 * %a and %A through string.format in the default build, as glibc's printf writes them (the reference build, on the
 * UCRT, has no modifiers for them); %q of floats through the same writer, read back exactly
 */
formats_hexadecimal_floats_as_glibc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    if LUA_TESTS {
        return testing.skip(t, "the test build writes %a with upstream's own writer, which has no modifiers (README)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.format(\"%a|%A\", 1, -0.1)", "true,0x1p+0|-0X1.999999999999AP-4")
    expect_lua(t, L, "return string.format(\"%.3a|%+.2A|%.4A\", 0, 12, -12)", "true,0x0.000p+0|+0X1.80P+3|-0X1.8000P+3")
    expect_lua(t, L, "return string.format(\"[%12.1a]\", 1.96875)", "true,[    0x2.0p+0]")
    expect_lua(t, L, "return string.format(\"[%-#9.0a][%012a]\", 1, 2.5)", "true,[0x1.p+0  ][0x00001.4p+1]")
    expect_lua(t, L, "return (string.format(\"%a|%a|%A\", 1/0, -1/0, 0/0):gsub(\"%-\", \"\"))", "true,inf|inf|NAN")
    expect_lua(t, L, "return string.format(\"%a\", 2^-1074)", "true,0x0.0000000000001p-1022")
    expect_lua(t, L, "return string.format(\"%q\", 2^-1074)", "true,0x0.0000000000001p-1022")
    expect_lua(
        t,
        L,
        "return tonumber(string.format(\"%a\", 0.1)) == 0.1, tonumber(string.format(\"%A\", -1/3)) == -1/3, tonumber(string.format(\"%.20a\", 1e300)) == 1e300",
        "true,true,true,true"
    )
    expect_lua(
        t,
        L,
        "return load(\"return \" .. string.format(\"%q\", 0.1))() == 0.1, load(\"return \" .. string.format(\"%q\", 5e-324))() == 5e-324",
        "true,true,true"
    )
    expect_lua(t, L, "return #string.format(\"%099.99a\", -1)", "true,107")
    expect_lua(
        t,
        L,
        "return string.format(\"%10.100a\", 1)",
        "false,strlib:1: invalid conversion specification: '%10.100a'"
    )
    return .Ok
}

/*
 * The budget (plan 9.5) inside the matcher: a long match, a gsub calling a function at each match, gmatch across its
 * calls, and a %b scan each raise "budget exceeded" once the state's budget is spent, which no pcall catches then (the
 * budget is exhausted: lua_setbudget); with no budget (as every thread starts) the same work runs and nothing is
 * charged.
 */
raises_when_the_budget_runs_out_mid_match #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    // about 20000^2 / 2 steps: a '.-' tried from each start
    long_match :: "return string.find(string.rep(\"a\", 20000), \".-b\")"
    lua_setbudget(L, 100000)
    expect_budget_exceeded(t, L, long_match)
    testing.expect_eq(t, lua_getbudget(L), 0, "the budget is spent")
    // a spent budget raises again at the next check (a match's first is after LUAI_BUDGETSTEP steps)
    expect_budget_exceeded(t, L, "return string.find(string.rep(\"a\", 2000), \".-b\")")
    lua_setbudget(L, 100000)
    expect_budget_exceeded(
        t,
        L,
        "local n = 0 return string.gsub(string.rep(\"x\", 200000), \"x\", function(c) n = n + 1 return c end)"
    )
    lua_setbudget(L, 100000)
    expect_budget_exceeded(
        t,
        L,
        "local n = 0 for w in string.gmatch(string.rep(\"ab \", 100000), \"%a+\") do n = n + 1 end return n"
    )
    lua_setbudget(L, 100000)
    expect_budget_exceeded(t, L, "return string.find(string.rep(\"(\", 1000), \"%b()\")")
    lua_setbudget(L, 100000)
    expect_budget_exceeded(
        t,
        L,
        "local ok, e = pcall(string.find, string.rep(\"a\", 20000), \".-b\") return ok, e, string.find(\"abc\", \"b\")"
    )
    // enough budget: the match runs and is charged
    lua_setbudget(L, 1000000)
    expect_lua(t, L, "return string.find(string.rep(\"a\", 500), \".-b\")", "true,nil")
    testing.expect(t, lua_getbudget(L) > 0 && lua_getbudget(L) < 1000000, "a match is charged its steps")
    lua_setbudget(L, LUA_NOBUDGET)
    expect_lua(t, L, long_match, "true,nil")
    expect_lua(
        t,
        L,
        "local n = 0 for w in string.gmatch(string.rep(\"ab \", 100000), \"%a+\") do n = n + 1 end return n",
        "true,100000"
    )
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "with no budget nothing is charged")
    return .Ok
}

/*
 * The budget (plan 9.5) outside match_'s own steps: a plain find (by request, or a pattern with no special characters)
 * is charged the bytes lmemfind scans and compares, and a back reference the bytes it compares, so each raises "budget
 * exceeded" where uncharged it would run about 1e8 and 5e7 compares on a budget of 1e5 and 1e7 steps
 */
charges_plain_finds_and_back_references #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    // about 10000 * 10001 byte compares: the needle's 10000 a's match at each of the 10001 starts, then 'b' doesn't
    lua_setbudget(L, 100000)
    expect_budget_exceeded(
        t,
        L,
        "return string.find(string.rep(\"a\", 20000), string.rep(\"a\", 10000) .. \"b\", 1, true)"
    )
    lua_setbudget(L, 100000)
    expect_budget_exceeded(t, L, "return string.find(string.rep(\"a\", 20000), string.rep(\"a\", 10000) .. \"b\")")
    // the scan for the first byte is charged too: 1e7 bytes with no 'b'
    lua_setbudget(L, 100000)
    expect_budget_exceeded(t, L, "return string.find(string.rep(\"a\", 10000000), \"b\", 1, true)")
    // "^(a*)%1b": for each a* of i <= 10000 a's, match_capture compares i bytes, about 5e7 in all
    lua_setbudget(L, 10000000)
    expect_budget_exceeded(t, L, "return string.find(string.rep(\"a\", 20000), \"^(a*)%1b\")")
    // enough budget: the finds run and are charged
    lua_setbudget(L, 1000000)
    expect_lua(t, L, "return string.find(string.rep(\"a\", 20000) .. \"b\", \"b\", 1, true)", "true,20001,20001")
    testing.expect(t, lua_getbudget(L) > 0 && lua_getbudget(L) < 1000000, "a plain find is charged its bytes")
    lua_setbudget(L, LUA_NOBUDGET)
    expect_lua(
        t,
        L,
        "return string.find(string.rep(\"a\", 20000), string.rep(\"a\", 10000) .. \"b\", 1, true)",
        "true,nil"
    )
    testing.expect_eq(t, lua_getbudget(L), LUA_NOBUDGET, "with no budget nothing is charged")
    return .Ok
}

/*
 * A budget raise from inside a gsub, whose buffer has grown into a box, or between calls of its replacement function,
 * leaves the state sound: a collection after it, and a gsub after that, run as before
 */
keeps_the_state_sound_after_a_budget_raise_mid_gsub #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    lua_setbudget(L, 200000)
    expect_budget_exceeded(
        t,
        L,
        "local s = string.rep(\"ab\", 300000) local ok, e = pcall(string.gsub, s, \"(a)(b)\", \"%2%1%0\") collectgarbage() return ok, e, 0"
    )
    lua_setbudget(L, LUA_NOBUDGET)
    expect_lua(
        t,
        L,
        "collectgarbage() local r, n = string.gsub(string.rep(\"ab\", 1000), \"(a)(b)\", \"%2%1\") return #r, n, r:sub(1, 4)",
        "true,2000,1000,baba"
    )
    lua_setbudget(L, 200000)
    expect_budget_exceeded(
        t,
        L,
        "local n = 0 local ok, e = pcall(string.gsub, string.rep(\"x\", 400000), \"x\", function(c) n = n + 1 return c .. c end) collectgarbage() return ok, e, n > 0"
    )
    lua_setbudget(L, LUA_NOBUDGET)
    return .Ok
}

/*
 * The review's edges (L5): string.byte's slice past the stack's room, MAXCCALLS's last depth that fits and the first
 * that doesn't, a string with a '\0' in arithmetic, gmatch's init at the middle, from the end and past both ends, and
 * pack's size that overflows an int; the expected strings are the reference build's
 */
runs_the_l5_reviews_edges_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(
        t,
        L,
        "return string.byte(string.rep(\"a\", 2000000), 1, -1)",
        "false,strlib:1: stack overflow (string slice too long)"
    )
    expect_lua(
        t,
        L,
        "return pcall(string.byte, string.rep(\"a\", 2000000), 1, -1)",
        "true,false,stack overflow (string slice too long)"
    )
    expect_lua(t, L, "return string.find(string.rep(\"a\", 199), string.rep(\"a?\", 199))", "true,1,199")
    expect_lua(
        t,
        L,
        "return string.find(string.rep(\"a\", 200), string.rep(\"a?\", 200))",
        "false,strlib:1: pattern too complex"
    )
    expect_lua(t, L, "return \"10\\0\" + 1", "false,strlib:1: attempt to add a 'string' with a 'number'")
    expect_lua(t, L, "return \"10\" + 1, \"0x10\" + 0, \" 10 \" * 2", "true,11,16,20")
    expect_lua(
        t,
        L,
        "local s = \"\" for a in string.gmatch(\"abcdef\", \".\", 4) do s = s .. a end return s",
        "true,def"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for a in string.gmatch(\"abcdef\", \".\", -2) do s = s .. a end return s",
        "true,ef"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for a in string.gmatch(\"abcdef\", \"()\", 9223372036854775807) do s = s .. a end return s",
        "true,"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for a in string.gmatch(\"abcdef\", \".\", -9223372036854775807 - 1) do s = s .. a end return s",
        "true,abcdef"
    )
    expect_lua(t, L, "return string.pack(\"i4294967297\", 1)", "false,strlib:1: integral size (1) out of limits [1,16]")
    expect_lua(t, L, "return string.pack(\"i4294967296\", 1)", "false,strlib:1: integral size (0) out of limits [1,16]")
    expect_lua(t, L, "return string.pack(\"!4294967300\", 1)", "false,strlib:1: integral size (4) out of limits [1,16]")
    return .Ok
}

/*
 * pm.lua's first section: find with patterns, positions, anchors, init and plain finds; the expected strings are the
 * reference build's
 */
finds_with_patterns_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.find('', '')", "true,1,0")
    expect_lua(t, L, "return string.find('alo', '')", "true,1,0")
    expect_lua(t, L, "return string.find('a\\0o a\\0o a\\0o', 'a', 1)", "true,1,1")
    expect_lua(t, L, "return string.find('a\\0o a\\0o a\\0o', 'a\\0o', 2)", "true,5,7")
    expect_lua(t, L, "return string.find('a\\0a\\0a\\0a\\0\\0ab', '\\0ab', 2)", "true,9,11")
    expect_lua(t, L, "return string.find('a\\0a\\0a\\0a\\0\\0ab', 'b')", "true,11,11")
    expect_lua(t, L, "return string.find('a\\0a\\0a\\0a\\0\\0ab', 'b\\0')", "true,nil")
    expect_lua(t, L, "return string.find('', '\\0')", "true,nil")
    expect_lua(t, L, "return string.find('alo123alo', '12')", "true,4,5")
    expect_lua(t, L, "return string.find('alo123alo', '^12')", "true,nil")
    expect_lua(t, L, "return string.find('aaab', 'a*')", "true,1,3")
    expect_lua(t, L, "return string.find('aaa', '^.*$')", "true,1,3")
    expect_lua(t, L, "return string.find('aaa', 'b*')", "true,1,0")
    expect_lua(t, L, "return string.find('aaa', 'ab*a')", "true,1,2")
    expect_lua(t, L, "return string.find('aba', 'ab*a')", "true,1,3")
    expect_lua(t, L, "return string.find('aaab', 'a+')", "true,1,3")
    expect_lua(t, L, "return string.find('aaa', '^.+$')", "true,1,3")
    expect_lua(t, L, "return string.find('aaa', 'b+')", "true,nil")
    expect_lua(t, L, "return string.find('aaa', 'ab+a')", "true,nil")
    expect_lua(t, L, "return string.find('aba', 'ab+a')", "true,1,3")
    expect_lua(t, L, "return string.find('a$a', '.$')", "true,3,3")
    expect_lua(t, L, "return string.find('a$a', '.%$')", "true,1,2")
    expect_lua(t, L, "return string.find('a$a', '.$.')", "true,1,3")
    expect_lua(t, L, "return string.find('a$a', '$$')", "true,nil")
    expect_lua(t, L, "return string.find('a$b', 'a$')", "true,nil")
    expect_lua(t, L, "return string.find('a$a', '$')", "true,4,3")
    expect_lua(t, L, "return string.find('', 'b*')", "true,1,0")
    expect_lua(t, L, "return string.find('aaa', 'bb*')", "true,nil")
    expect_lua(t, L, "return string.find('aaab', 'a-')", "true,1,0")
    expect_lua(t, L, "return string.find('aaa', '^.-$')", "true,1,3")
    expect_lua(t, L, "return string.find('aabaaabaaabaaaba', 'b.*b')", "true,3,15")
    expect_lua(t, L, "return string.find('aabaaabaaabaaaba', 'b.-b')", "true,3,7")
    expect_lua(t, L, "return string.find('alo xo', '.o$')", "true,5,6")
    expect_lua(t, L, "return string.find(' \\n isto é assim', '%S%S*')", "true,4,7")
    expect_lua(t, L, "return string.find(' \\n isto é assim', '%S*$')", "true,12,16")
    expect_lua(t, L, "return string.find(' \\n isto é assim', '[a-z]*$')", "true,12,16")
    expect_lua(t, L, "return string.find('um caracter ? extra', '[^%sa-z]')", "true,13,13")
    expect_lua(t, L, "return string.find('', 'a?')", "true,1,0")
    expect_lua(t, L, "return string.find('ábl', 'á?b?l?')", "true,1,4")
    expect_lua(t, L, "return string.find('  ábl', 'á?b?l?')", "true,3,6")
    expect_lua(t, L, "return string.find('aa', '^aa?a?a')", "true,1,2")
    expect_lua(t, L, "return string.find(']]]áb', '[^]]')", "true,4,4")
    expect_lua(t, L, "return string.find(\"0alo alo\", \"%x*\")", "true,1,2")
    expect_lua(t, L, "return string.find(\"alo alo\", \"%C+\")", "true,1,7")
    expect_lua(t, L, "return string.find('(álo)', '%(á')", "true,1,3")
    expect_lua(t, L, "return string.find('alo', 'alo', -1)", "true,nil")
    expect_lua(t, L, "return string.find('alo', 'alo', -3)", "true,1,3")
    expect_lua(t, L, "return string.find('alo', 'lo', 10)", "true,nil")
    expect_lua(t, L, "return string.find('alo', '', 4)", "true,4,3")
    expect_lua(t, L, "return string.find('alo', '', 5)", "true,nil")
    expect_lua(t, L, "return string.find('a+b', '+', 1, true)", "true,2,2")
    expect_lua(t, L, "return string.find('a.b', '.', 2, true)", "true,2,2")
    expect_lua(t, L, "return string.find('abc', 'b()c')", "true,2,3,3")
    return .Ok
}

/*
 * pm.lua's string.match section: captures, position captures and back references; the expected strings are the
 * reference build's
 */
matches_captures_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.match(\"aaab\", \".*b\")", "true,aaab")
    expect_lua(t, L, "return string.match(\"aaa\", \".*$\")", "true,aaa")
    expect_lua(t, L, "return string.match(\"aaa\", \"b*\")", "true,")
    expect_lua(t, L, "return string.match(\"aaab\", \"a-b\")", "true,aaab")
    expect_lua(t, L, "return string.match(\"alo xyzK\", \"(%w+)K\")", "true,xyz")
    expect_lua(t, L, "return string.match(\"254 K\", \"(%d*)K\")", "true,")
    expect_lua(t, L, "return string.match(\"alo \", \"(%w*)$\")", "true,")
    expect_lua(t, L, "return string.match(\"alo \", \"(%w+)$\")", "true,nil")
    expect_lua(t, L, "return string.find(\"(álo)\", \"%((á)\")", "true,1,3,á")
    expect_lua_hex(
        t,
        L,
        "return string.match(\"âlo alo\", \"^(((.).).* (%w*))$\")",
        "747275652cc3a26c6f20616c6f2cc3a22cc32c616c6f"
    )
    expect_lua(t, L, "return string.match('0123456789', '(.+(.?)())')", "true,0123456789,,11")
    expect_lua(t, L, "return string.match(\"  x  y\", \"()x()\")", "true,3,4")
    expect_lua(
        t,
        L,
        "return string.match(\"hello world\", \"^(h)(e)(l)(l)(o)( )(w)(o)(r)(l)(d)$\")",
        "true,h,e,l,l,o, ,w,o,r,l,d"
    )
    expect_lua(t, L, "return string.match(\"abcabc\", \"(a(b)(c))%1\")", "true,abc,b,c")
    expect_lua(t, L, "return string.match(\"xuxx uu ppar r\", \"(.)%1\")", "true,x")
    expect_lua(t, L, "return string.match(\"hello\", \"(l)%1\")", "true,l")
    return .Ok
}

/* pm.lua's %f section, and %b; the expected strings are the reference build's */
matches_frontiers_and_balances_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.gsub(\"aaa aa a aaa a\", \"%f[%w]%a\", \"x\")", "true,xaa xa x xaa x,5")
    expect_lua(t, L, "return string.gsub(\"[[]] [][] [[[[\", \"%f[[].\", \"x\")", "true,x[]] x]x] x[[[,4")
    expect_lua(t, L, "return string.gsub(\"01abc45de3\", \"%f[%d]\", \".\")", "true,.01abc.45de.3,3")
    expect_lua(t, L, "return string.gsub(\"01abc45 de3x\", \"%f[%D]%w\", \".\")", "true,01.bc45 de3.,2")
    expect_lua(t, L, "return string.gsub(\"function\", \"%f[\\1-\\255]%w\", \".\")", "true,.unction,1")
    expect_lua(t, L, "return string.gsub(\"function\", \"%f[^\\1-\\255]\", \".\")", "true,function.,1")
    expect_lua(t, L, "return string.find(\"a\", \"%f[a]\")", "true,1,0")
    expect_lua(t, L, "return string.find(\"a\", \"%f[^%z]\")", "true,1,0")
    expect_lua(t, L, "return string.find(\"a\", \"%f[^%l]\")", "true,2,1")
    expect_lua(t, L, "return string.find(\"aba\", \"%f[a%z]\")", "true,3,2")
    expect_lua(t, L, "return string.find(\"aba\", \"%f[%z]\")", "true,4,3")
    expect_lua(t, L, "return string.find(\"aba\", \"%f[%l%z]\")", "true,nil")
    expect_lua(t, L, "return string.find(\"aba\", \"%f[^%l%z]\")", "true,nil")
    expect_lua(t, L, "return string.gsub(\"alo 'oi' alo\", \"%b''\", '\"')", "true,alo \" alo,1")
    expect_lua(t, L, "return string.gsub(\"alo(x(y)z) (w)\", \"%b()\", \"\")", "true,alo ,2")
    expect_lua(t, L, "return string.match(\"((a)b)\", \"%b()\")", "true,((a)b)")
    expect_lua(t, L, "return string.match(\"(a\", \"%b()\")", "true,nil")
    expect_lua(
        t,
        L,
        "return string.gsub(\"(x)\", \"%b\", \"\")",
        "false,strlib:1: malformed pattern (missing arguments to '%b')"
    )
    return .Ok
}

/*
 * pm.lua's character classes: each %x class, its complement, sets, ranges and escapes; the expected strings are the
 * reference build's
 */
matches_classes_and_sets_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%a\", \"a\")", "true,aaa 123 aaa !@#\t\n,6")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%A\", \"-\")", "true,abc-----ABC------,11")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%d\", \"d\")", "true,abc ddd ABC !@#\t\n,3")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%l\", \"l\")", "true,lll 123 ABC !@#\t\n,3")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%u\", \"u\")", "true,abc 123 uuu !@#\t\n,3")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%p\", \"p\")", "true,abc 123 ABC ppp\t\n,3")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%s\", \"s\")", "true,abcs123sABCs!@#ss,5")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%c\", \"c\")", "true,abc 123 ABC !@#cc,2")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%w\", \"w\")", "true,www www www !@#\t\n,9")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\nfF\", \"%x\", \"x\")", "true,xxx xxx xxx !@#\t\nxx,11")
    expect_lua(t, L, "return string.gsub(\"abc 123 ABC !@#\\t\\n\", \"%g\", \"g\")", "true,ggg ggg ggg ggg\t\n,12")
    expect_lua(t, L, "return string.gsub(\"a\\0b\\0c\", \"%z\", \"Z\")", "true,aZbZc,2")
    expect_lua(t, L, "return string.gsub(\"a\\0b\\0c\", \"[%z]\", \"Z\")", "true,aZbZc,2")
    expect_lua(t, L, "return string.gsub(\"a-b]c^d\", \"[%]^-]\", \"_\")", "true,a_b_c_d,3")
    expect_lua(t, L, "return string.gsub(\"abc-xyz\", \"[a-c%-]\", \"_\")", "true,____xyz,4")
    expect_lua(t, L, "return string.gsub(\"abcdef\", \"[^b-d]\", \"_\")", "true,_bcd__,3")
    expect_lua(t, L, "return string.gsub(\"a.b\", \"%.\", \"%%\")", "true,a%b,1")
    expect_lua(t, L, "return string.gsub(\"hello world\", \"[^%s]+\", \"X\")", "true,X X,2")
    expect_lua_hex(t, L, "return string.gsub(\"\\200\\201\\202\", \"[\\200-\\201]\", \"x\")", "747275652c7878ca2c32")
    return .Ok
}

/*
 * pm.lua's gsub section: string replacements with %0-%9 and %%, counts, anchors, empty matches; the expected strings
 * are the reference build's
 */
substitutes_strings_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.gsub('ülo ülo', 'ü', 'x')", "true,xlo xlo,2")
    expect_lua(t, L, "return string.gsub('alo úlo  ', ' +$', '')", "true,alo úlo,1")
    expect_lua(t, L, "return string.gsub('  alo alo  ', '^%s*(.-)%s*$', '%1')", "true,alo alo,1")
    expect_lua(t, L, "return string.gsub('alo  alo  \\n 123\\n ', '%s+', ' ')", "true,alo alo 123 ,3")
    expect_lua(t, L, "return string.gsub(\"abc\", \"%w\", \"%1%0\")", "true,aabbcc,3")
    expect_lua(t, L, "return string.gsub(\"abc\", \"%w+\", \"%0%1\")", "true,abcabc,1")
    expect_lua(t, L, "return string.gsub('áéí', '$', '\\0óú')", "true,áéí\0óú,1")
    expect_lua(t, L, "return string.gsub('', '^', 'r')", "true,r,1")
    expect_lua(t, L, "return string.gsub('', '$', 'r')", "true,r,1")
    expect_lua(
        t,
        L,
        "return string.gsub(\"um (dois) tres (quatro)\", \"(%(%w+%))\", string.upper)",
        "true,um (DOIS) tres (QUATRO),2"
    )
    expect_lua(t, L, "return string.gsub(\"hello world\", \"(%w+) (%w+)\", \"%2 %1\")", "true,world hello,1")
    expect_lua(t, L, "return string.gsub(\"abc\", \"\", \"-\")", "true,-a-b-c-,4")
    expect_lua(t, L, "return string.gsub(\"abc\", \".\", \"%%\")", "true,%%%,3")
    expect_lua(t, L, "return string.gsub(\"hello\", \"l\", \"L\", 1)", "true,heLlo,1")
    expect_lua(t, L, "return string.gsub(\"hello\", \"l\", \"L\", 0)", "true,hello,0")
    expect_lua(t, L, "return string.gsub(\"hello\", \"l\", \"L\", -1)", "true,hello,0")
    expect_lua(t, L, "return string.gsub(\"hello\", \"\", \"-\", 3)", "true,-h-e-llo,3")
    expect_lua(t, L, "return string.gsub(\"hello\", \"^h\", \"H\")", "true,Hello,1")
    expect_lua(t, L, "return string.gsub(\"hello\", \"^l\", \"L\")", "true,hello,0")
    expect_lua(t, L, "return string.gsub(\"abc\", \"()\", \"%1\")", "true,1a2b3c4,4")
    expect_lua(t, L, "return string.gsub(\"x y\", \"(x) (y)\", \"%2%9\")", "false,strlib:1: invalid capture index %9")
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"b\", \"%\")",
        "false,strlib:1: invalid use of '%' in replacement string"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"b\", \"%x\")",
        "false,strlib:1: invalid use of '%' in replacement string"
    )
    expect_lua(t, L, "return string.gsub(\"abc\", \"b\", 9)", "true,a9c,1")
    expect_lua(t, L, "return string.gsub(\"1 2 3\", \"%d\", 1.5)", "true,1.5 1.5 1.5,3")
    return .Ok
}

/*
 * pm.lua's gsub section: table and function replacements, nil and false keeping the match, bad values; the expected
 * strings are the reference build's
 */
substitutes_tables_and_functions_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.gsub(\"$name is $age\", \"%$(%w+)\", {name=\"Lua\", age=30})", "true,Lua is 30,2")
    expect_lua(t, L, "return string.gsub(\"$name is $x\", \"%$(%w+)\", {name=\"Lua\"})", "true,Lua is $x,2")
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"%w\", {a=false, b=true})",
        "false,strlib:1: invalid replacement value (a boolean)"
    )
    expect_lua(t, L, "return string.gsub(\"abc\", \"%w\", {a=1, b=2.5})", "true,12.5c,3")
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"%w\", {a={}})",
        "false,strlib:1: invalid replacement value (a table)"
    )
    expect_lua(t, L, "return string.gsub(\"abc\", \"(%w)(%w)\", function(a, b) return b .. a end)", "true,bac,1")
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"%w\", function(c) if c == \"b\" then return nil end return c:upper() end)",
        "true,AbC,3"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"()%w()\", function(i, j) return i .. \"-\" .. j end)",
        "true,1-22-33-4,3"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"%w\", function() return {} end)",
        "false,strlib:1: invalid replacement value (a table)"
    )
    expect_lua(t, L, "return string.gsub(\"hello world\", \"%w+\", function(w) return #w end)", "true,5 5,2")
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"%w\", setmetatable({}, {__index = function(t, k) return k .. k end}))",
        "true,aabbcc,3"
    )
    expect_lua(t, L, "return string.gsub(\"abc\", \"x*\", \"-\")", "true,-a-b-c-,4")
    expect_lua(t, L, "return string.gsub(\"a b c\", \" \", \"\", 1)", "true,ab c,1")
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"b\", nil)",
        "false,strlib:1: bad argument #3 to 'gsub' (string/function/table expected, got nil)"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"abc\", \"b\", true)",
        "false,strlib:1: bad argument #3 to 'gsub' (string/function/table expected, got boolean)"
    )
    return .Ok
}

/*
 * pm.lua's gmatch section: captures, positions, empty matches, init, and '^' matching nothing (5.4 on); the expected
 * strings are the reference build's
 */
iterates_matches_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(
        t,
        L,
        "local t = {} for w in string.gmatch(\"first second word\", \"%w+\") do t[#t + 1] = w end return t[1], t[2], t[3], #t",
        "true,first,second,word,3"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for k, v in string.gmatch(\"a=1, b=2, c=3\", \"(%w+)=(%w+)\") do s = s .. k .. v .. \";\" end return s",
        "true,a1;b2;c3;"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for i in string.gmatch(\"xuxx uu ppar r\", \"()(.)%2\") do s = s .. i .. \",\" end return s",
        "true,3,6,9,"
    )
    expect_lua(t, L, "local n = 0 for w in string.gmatch(\"abc\", \"\") do n = n + 1 end return n", "true,4")
    expect_lua(
        t,
        L,
        "local s = \"\" for w in string.gmatch(\"abc\", \"x*\") do s = s .. \"[\" .. w .. \"]\" end return s",
        "true,[][][][]"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for a in string.gmatch(\"abcde\", \"()\", 3) do s = s .. a end return s",
        "true,3456"
    )
    expect_lua(
        t,
        L,
        "local s = \"\" for a in string.gmatch(\"abcde\", \"()\", -2) do s = s .. a end return s",
        "true,456"
    )
    expect_lua(t, L, "local s = \"\" for a in string.gmatch(\"abcde\", \"()\", 10) do s = s .. a end return s", "true,")
    expect_lua(t, L, "local s = \"\" for a in string.gmatch(\"abc\", \"^.\") do s = s .. a end return s", "true,")
    expect_lua(t, L, "local f = string.gmatch(\"12 34\", \"%d+\") return f(), f(), f()", "true,12,34")
    return .Ok
}

/*
 * pm.lua's malformed patterns and limits: each error's message, MAXCCALLS ('pattern too complex'), LUA_MAXCAPTURES; the
 * expected strings are the reference build's
 */
raises_pattern_errors_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.find(\"a\", \"(\")", "false,strlib:1: unfinished capture")
    expect_lua(t, L, "return string.find(\"a\", \"%\")", "false,strlib:1: malformed pattern (ends with '%')")
    expect_lua(t, L, "return string.find(\"a\", \"[a\")", "false,strlib:1: malformed pattern (missing ']')")
    expect_lua(t, L, "return string.find(\"a\", \"[]\")", "false,strlib:1: malformed pattern (missing ']')")
    expect_lua(t, L, "return string.find(\"a\", \"[^]\")", "false,strlib:1: malformed pattern (missing ']')")
    expect_lua(t, L, "return string.find(\"a\", \"[a%]\")", "false,strlib:1: malformed pattern (missing ']')")
    expect_lua(t, L, "return string.find(\"a\", \"[a%\")", "false,strlib:1: malformed pattern (missing ']')")
    expect_lua(
        t,
        L,
        "return string.find(\"a\", \"%b\")",
        "false,strlib:1: malformed pattern (missing arguments to '%b')"
    )
    expect_lua(
        t,
        L,
        "return string.find(\"a\", \"%ba\")",
        "false,strlib:1: malformed pattern (missing arguments to '%b')"
    )
    expect_lua(t, L, "return string.find(\"a\", \"%f\")", "false,strlib:1: missing '[' after '%f' in pattern")
    expect_lua(t, L, "return string.find(\"a\", \"%fa\")", "false,strlib:1: missing '[' after '%f' in pattern")
    expect_lua(t, L, "return string.find(\"a\", \")\")", "true,nil")
    expect_lua(t, L, "return string.find(\"a\", \"()%2\")", "false,strlib:1: invalid capture index %2")
    expect_lua(t, L, "return string.find(\"a\", \"(.)%2\")", "false,strlib:1: invalid capture index %2")
    expect_lua(t, L, "return string.find(\"a\", \"%1\")", "false,strlib:1: invalid capture index %1")
    expect_lua(t, L, "return string.find(\"aa\", \"(.)(%1)\")", "true,1,2,a,a")
    expect_lua(t, L, "return string.match(\"a\", \"(()\")", "false,strlib:1: unfinished capture")
    expect_lua(t, L, "return string.gsub(\"alo\", \"(%a)\", \"%2\")", "false,strlib:1: invalid capture index %2")
    expect_lua(t, L, "return string.gsub(\"alo\", \"(%a\", \"%1\")", "false,strlib:1: unfinished capture")
    expect_lua(
        t,
        L,
        "return string.gsub(\"alo\", \".\", \"%x\")",
        "false,strlib:1: invalid use of '%' in replacement string"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"alo\", \".\", \"%\")",
        "false,strlib:1: invalid use of '%' in replacement string"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"alo\", \".\", {a = {}})",
        "false,strlib:1: invalid replacement value (a table)"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"alo\", \".\", function() return {} end)",
        "false,strlib:1: invalid replacement value (a table)"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"alo\", \".\", true)",
        "false,strlib:1: bad argument #3 to 'gsub' (string/function/table expected, got boolean)"
    )
    expect_lua(
        t,
        L,
        "return string.gsub(\"alo\", \".\")",
        "false,strlib:1: bad argument #3 to 'gsub' (string/function/table expected, got no value)"
    )
    expect_lua(
        t,
        L,
        "return string.find(string.rep(\"a\", 10), string.rep(\"(\", 33))",
        "false,strlib:1: too many captures"
    )
    expect_lua(t, L, "return pcall(string.rep, \"x\", -1)", "true,true,")
    expect_lua(t, L, "return #string.gsub(string.rep(\"a\", 1000), \"a\", \"%0%0\")", "true,2000")
    expect_lua(
        t,
        L,
        "return string.find(string.rep(\"a\", 300), string.rep(\"a?\", 300) .. string.rep(\"a\", 300))",
        "false,strlib:1: pattern too complex"
    )
    expect_lua(
        t,
        L,
        "return string.find(string.rep(\"a\", 200), string.rep(\"a?\", 200))",
        "false,strlib:1: pattern too complex"
    )
    expect_lua(
        t,
        L,
        "return string.match(string.rep(\"a\", 199) .. \"b\", string.rep(\".-\", 199) .. \"b\")",
        "true,aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaab"
    )
    expect_lua(
        t,
        L,
        "return string.match(string.rep(\"a\", 400), string.rep(\"a?\", 400))",
        "false,strlib:1: pattern too complex"
    )
    return .Ok
}

/*
 * tpack.lua: every option's size, round trips at each size, endianness and alignment, sign extension past 8 bytes, and
 * each error; the expected strings are the reference build's
 */
packs_and_unpacks_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(
        t,
        L,
        "return string.packsize(\"b\"), string.packsize(\"h\"), string.packsize(\"i\"), string.packsize(\"j\"), string.packsize(\"T\"), string.packsize(\"f\"), string.packsize(\"d\"), string.packsize(\"n\")",
        "true,1,2,4,8,8,4,8,8"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"b\", string.pack(\"b\", -128)), string.unpack(\"B\", string.pack(\"B\", 255))",
        "true,-128,255,2"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<h\", string.pack(\"<h\", -2)), string.unpack(\">H\", string.pack(\">H\", 65535))",
        "true,-2,65535,3"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"<i4\", 0x01020304) == \"\\4\\3\\2\\1\", string.pack(\">i4\", 0x01020304) == \"\\1\\2\\3\\4\"",
        "true,true,true"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<i3\", string.pack(\"<i3\", -8388608)), string.unpack(\">I3\", string.pack(\">I3\", 16777215))",
        "true,-8388608,16777215,4"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<j\", string.pack(\"<j\", -9223372036854775807 - 1)), string.unpack(\">J\", string.pack(\">J\", -1))",
        "true,-9223372036854775808,-1,9"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<i16\", string.pack(\"<i16\", -3)), string.unpack(\">i16\", string.pack(\">i16\", 3))",
        "true,-3,3,17"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"<i16\", -3) == \"\\253\" .. string.rep(\"\\255\", 15), string.pack(\">I16\", 7) == string.rep(\"\\0\", 15) .. \"\\7\"",
        "true,true,true"
    )
    expect_lua(t, L, "return string.unpack(\"<I9\", string.pack(\"<I9\", 1) )", "true,1,10")
    expect_lua(
        t,
        L,
        "return string.unpack(\"<i9\", \"\\0\\0\\0\\0\\0\\0\\0\\0\\1\")",
        "false,strlib:1: 9-byte integer does not fit into Lua Integer"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\">i9\", \"\\255\\128\\0\\0\\0\\0\\0\\0\\0\")",
        "true,-9223372036854775808,10"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<i9\", \"\\0\\0\\0\\0\\0\\0\\0\\128\\255\")",
        "true,-9223372036854775808,10"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<f\", string.pack(\"<f\", 1.5)), string.unpack(\">f\", string.pack(\">f\", -0.25))",
        "true,1.5,-0.25,5"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<d\", string.pack(\"<d\", 0.1)), string.unpack(\">n\", string.pack(\">n\", -1e300))",
        "true,0.1,-1e+300,9"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\">d\", 1.0) == \"\\63\\240\\0\\0\\0\\0\\0\\0\", string.pack(\"<f\", 1.0) == \"\\0\\0\\128\\63\"",
        "true,true,true"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<f\", string.pack(\"<f\", 1/0)), string.unpack(\"<d\", string.pack(\"<d\", -1/0))",
        "true,inf,-inf,9"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"z\", string.pack(\"z\", \"hello\")), #string.pack(\"z\", \"hello\")",
        "true,hello,6"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"s1\", string.pack(\"s1\", \"hi\")), string.pack(\">s2\", \"ab\") == \"\\0\\2ab\"",
        "true,hi,true"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"c5\", string.pack(\"c5\", \"ab\")) == \"ab\\0\\0\\0\", string.unpack(\"c0\", \"\")",
        "true,true,,1"
    )
    expect_lua(
        t,
        L,
        "return string.packsize(\"c10\"), string.packsize(\"!8 b d\"), string.packsize(\"!4 b d\"), string.packsize(\"!2 b i8\")",
        "true,10,16,12,10"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"!4 b i4\", 1, 2) == \"\\1\\0\\0\\0\\2\\0\\0\\0\", string.pack(\"!8 i1 Xi8 i1\", 1, 2) == \"\\1\\0\\0\\0\\0\\0\\0\\0\\2\"",
        "true,true,true"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"<!4 i3 x i2\", 1, 2) == \"\\1\\0\\0\\0\\2\\0\", string.pack(\"<!8 b Xh h\", 1, 2) == \"\\1\\0\\2\\0\"",
        "false,strlib:1: bad argument #1 to 'pack' (format asks for alignment not power of 2)"
    )
    expect_lua(t, L, "return string.unpack(\"!4 b i4\", string.pack(\"!4 b i4\", -1, -2))", "true,-1,-2,9")
    expect_lua(t, L, "return string.unpack(\"<!8 b d\", string.pack(\"<!8 b d\", 7, 2.5))", "true,7,2.5,17")
    expect_lua(
        t,
        L,
        "return string.pack(\"i1 i1 xx i1\", 1, 2, 3) == \"\\1\\2\\0\\0\\3\", string.packsize(\"i1 i1 xx i1\")",
        "true,true,5"
    )
    expect_lua(t, L, "return string.unpack(\"<i2 >i2 =i2\", string.pack(\"<i2 >i2 =i2\", 1, 2, 3))", "true,1,2,3,7")
    expect_lua(t, L, "return string.unpack(\"i4\", string.pack(\"i4 i4\", 1, 2), 5)", "true,2,9")
    expect_lua(t, L, "return string.unpack(\"i4\", string.pack(\"i4 i4\", 1, 2), -4)", "true,2,9")
    expect_lua(t, L, "return string.unpack(\"z B\", \"abc\\0\\7\")", "true,abc,7,6")
    expect_lua(
        t,
        L,
        "return string.unpack(\"s4\", string.pack(\"s4\", string.rep(\"x\", 300))) == string.rep(\"x\", 300)",
        "true,true"
    )
    expect_lua(t, L, "return string.pack(\"i1\", 128)", "false,strlib:1: bad argument #2 to 'pack' (integer overflow)")
    expect_lua(t, L, "return string.pack(\"I1\", 256)", "false,strlib:1: bad argument #2 to 'pack' (unsigned overflow)")
    expect_lua(t, L, "return string.pack(\"I1\", -1)", "false,strlib:1: bad argument #2 to 'pack' (unsigned overflow)")
    expect_lua(t, L, "return string.pack(\"i17\", 1)", "false,strlib:1: integral size (17) out of limits [1,16]")
    expect_lua(t, L, "return string.pack(\"i0\", 1)", "false,strlib:1: integral size (0) out of limits [1,16]")
    expect_lua(
        t,
        L,
        "return string.pack(\"c2\", \"abc\")",
        "false,strlib:1: bad argument #2 to 'pack' (string longer than given size)"
    )
    expect_lua(t, L, "return string.pack(\"c\", \"a\")", "false,strlib:1: missing size for format option 'c'")
    expect_lua(
        t,
        L,
        "return string.pack(\"z\", \"a\\0b\")",
        "false,strlib:1: bad argument #2 to 'pack' (string contains zeros)"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"s1\", string.rep(\"x\", 256))",
        "false,strlib:1: bad argument #2 to 'pack' (string length does not fit in given size)"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"!3 i4\", 1)",
        "false,strlib:1: bad argument #1 to 'pack' (format asks for alignment not power of 2)"
    )
    expect_lua(t, L, "return string.pack(\"!17 i4\", 1)", "false,strlib:1: integral size (17) out of limits [1,16]")
    expect_lua(
        t,
        L,
        "return string.pack(\"X\", 1)",
        "false,strlib:1: bad argument #1 to 'pack' (invalid next option for option 'X')"
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"Xc1\", 1)",
        "false,strlib:1: bad argument #1 to 'pack' (invalid next option for option 'X')"
    )
    expect_lua(t, L, "return string.pack(\"w\", 1)", "false,strlib:1: invalid format option 'w'")
    expect_lua(
        t,
        L,
        "return string.pack(\"i4\")",
        "false,strlib:1: bad argument #2 to 'pack' (number expected, got nil)"
    )
    expect_lua(
        t,
        L,
        "return string.packsize(\"s\")",
        "false,strlib:1: bad argument #1 to 'packsize' (variable-length format)"
    )
    expect_lua(
        t,
        L,
        "return string.packsize(\"z\")",
        "false,strlib:1: bad argument #1 to 'packsize' (variable-length format)"
    )
    expect_lua(
        t,
        L,
        "return string.packsize(\"c9223372036854775807 c9223372036854775807\")",
        "false,strlib:1: invalid format option '7'"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"i4\", \"abc\")",
        "false,strlib:1: bad argument #2 to 'unpack' (data string too short)"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"i4\", \"abcd\", 6)",
        "false,strlib:1: bad argument #3 to 'unpack' (initial position out of string)"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"z\", \"abc\")",
        "false,strlib:1: bad argument #2 to 'unpack' (unfinished string for format 'z')"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"s1\", \"\\5abc\")",
        "false,strlib:1: bad argument #2 to 'unpack' (data string too short)"
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<i9\", \"\\0\\0\\0\\0\\0\\0\\0\\0\\2\")",
        "false,strlib:1: 9-byte integer does not fit into Lua Integer"
    )
    expect_lua(t, L, "return string.unpack(\"<I9\", \"\\0\\0\\0\\0\\0\\0\\0\\128\\0\")", "true,-9223372036854775808,10")
    expect_lua(t, L, "return string.unpack(\"i4\", \"abcd\", 0)", "true,1684234849,5")
    expect_lua(t, L, "return string.unpack(\"i4\", \"abcd\", -10)", "true,1684234849,5")
    return .Ok
}

/* pack's 'l' and 'L' are the target's C long, as C Lua on the same target: 4 bytes on Windows, 8 elsewhere */
packs_longs_as_the_targets_c_long #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    four :: SIZEOF_LONG == 4
    expect_lua(
        t,
        L,
        "return string.packsize(\"l\"), string.packsize(\"L\")",
        if four { "true,4,4" } else { "true,8,8" }
    )
    expect_lua(
        t,
        L,
        "return string.unpack(\"<l\", string.pack(\"<l\", -2))",
        if four { "true,-2,5" } else { "true,-2,9" }
    )
    expect_lua(
        t,
        L,
        "return string.pack(\"l\", 2147483648) ~= nil",
        if four { "false,strlib:1: bad argument #2 to 'pack' (integer overflow)" } else { "true,true" }
    )
    return .Ok
}
