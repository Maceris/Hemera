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

/** x through lua_number2strx's "%a" and "%A". */
expect_hex :: fn(t : ptr[mut testing.T], x : lua_Number, lower : string, upper : string, location := #caller_location) {
    L := state_for_tests() or_else abort_state("no memory for a state")
    defer lua_close(L)
    buff : u8[MAX_ITEM]
    nb := 0
    match lua_number2strx(L, buff, MAX_ITEM, "%a", x) {
        case Ok(n) => nb = n
        case Error(e) => {
            Thrown_release(e)
            testing.expect(t, false, "%a raised", location)
            return void
        }
    }
    testing.expect_eq(t, bytes_string(buff[..<min(cast[usize](nb), buff.count)]), lower, "%a", location)
    match lua_number2strx(L, buff, MAX_ITEM, "%A", x) {
        case Ok(n) => nb = n
        case Error(e) => {
            Thrown_release(e)
            testing.expect(t, false, "%A raised", location)
            return void
        }
    }
    testing.expect_eq(t, bytes_string(buff[..<min(cast[usize](nb), buff.count)]), upper, "%A", location)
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

/* upstream's own hexadecimal writer, which the reference build uses too (its %5.2a raises, as here) */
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

finds_plain_substrings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, lmemfind("hello", 5, "", 0), 0, "the empty string is at the start")
    testing.expect_eq(t, lmemfind("hello", 5, "llo", 3), 2, "found at its end")
    testing.expect_eq(t, lmemfind("hello", 5, "lo!", 3), -1, "a partial match at the end isn't one")
    testing.expect_eq(t, lmemfind("hi", 2, "hello", 5), -1, "longer than what's searched")
    testing.expect_eq(t, lmemfind("aab", 3, "ab", 2), 1, "a retry after a first byte that matched")
    testing.expect_eq(t, lmemfind("a\u{0}b", 3, "\u{0}b", 2), 1, "'\\0' is a byte like any other")
    testing.expect_eq(t, lmemfind("hello", 5, "hello", 5), 0, "the whole string")
    testing.expect_eq(t, lmemfind("hello", 5, "o", 1), 4, "one byte, the last")
    testing.expect_eq(t, lmemfind("hello", 5, "z", 1), -1, "one byte that isn't there")
    testing.expect_eq(t, lmemfind("aaaab", 5, "aab", 3), 2, "first bytes found again and again before the match")
    testing.expect_eq(t, lmemfind("abcab", 5, "abd", 3), -1, "the first byte twice, neither a match")
    testing.expect_eq(t, lmemfind("xxab", 3, "ab", 2), -1, "only l1's bytes are searched")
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
    expect_lua(
        t,
        L,
        "return string.format(\"%5a\", 1.5)",
        "false,strlib:1: modifiers for format '%a'/'%A' not implemented"
    )
    expect_lua(
        t,
        L,
        "return string.format(\"%.3a\", 1.5)",
        "false,strlib:1: modifiers for format '%a'/'%A' not implemented"
    )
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

/* what L3 leaves for L5 raises a Lua error a script can catch, rather than ending the program */
raises_for_what_isnt_ported_yet #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := strlib_state()
    defer lua_close(L)
    expect_lua(t, L, "return string.find(\"hello\", \"l+\")", "false,strlib:1: pattern matching is not ported yet")
    expect_lua(t, L, "return string.match(\"hello\", \"l\")", "false,strlib:1: pattern matching is not ported yet")
    expect_lua(t, L, "return string.gmatch(\"hello\", \"l\")", "false,strlib:1: pattern matching is not ported yet")
    expect_lua(
        t,
        L,
        "return string.gsub(\"hello\", \"l\", \"L\")",
        "false,strlib:1: pattern matching is not ported yet"
    )
    expect_lua(t, L, "return string.pack(\"i4\", 1)", "false,strlib:1: 'string.pack' is not ported yet")
    expect_lua(t, L, "return string.unpack(\"i4\", \"abcd\")", "false,strlib:1: 'string.unpack' is not ported yet")
    expect_lua(t, L, "return string.packsize(\"i4\")", "false,strlib:1: 'string.packsize' is not ported yet")
    expect_lua(t, L, "return string.dump(function() end)", "false,strlib:1: 'string.dump' is not ported yet")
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
    lua_pushinteger(L, L.budget)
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
    testing.expect_eq(t, L.budget, LUA_NOBUDGET, "a thread starts with no budget")
    testing.expect_eq(t, call_budget_checks(L, 1000), LUA_OK, "with no budget, checks never raise")
    testing.expect_eq(t, lua_tointegerx(L, -1, null), LUA_NOBUDGET, "and charge nothing")
    clear_stack(L)
    step :: cast[i64](LUAI_BUDGETSTEP)
    L.budget = 3 * step + 5
    testing.expect_eq(t, call_budget_checks(L, 3), LUA_OK, "three steps' worth fit")
    testing.expect_eq(t, lua_tointegerx(L, -1, null), 5, "each check takes LUAI_BUDGETSTEP off")
    clear_stack(L)
    testing.expect_eq(t, call_budget_checks(L, 1), LUA_ERRRUN, "fewer than a step's worth left raises")
    s := lua_tolstring(L, -1, null) or_else null
    testing.expect_eq(t, s or_else "(none)", "budget exceeded", "a runtime error with no position (a C function)")
    testing.expect_eq(t, L.budget, 0, "the budget is spent")
    clear_stack(L)
    testing.expect_eq(t, call_budget_checks(L, 1), LUA_ERRRUN, "a spent budget raises at every check")
    clear_stack(L)
    testing.expect_eq(t, call_budget_checks(L, 0), LUA_OK, "no check, no raise")
    clear_stack(L)
    L.budget = step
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
