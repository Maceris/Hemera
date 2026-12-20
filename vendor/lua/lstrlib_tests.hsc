package lua

import math from "std:math"
import testing from "std:testing"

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
    testing.expect_eq(t, nospecials("abc", 3), 1, "no magic characters")
    testing.expect_eq(t, nospecials("a.c", 3), 0, "a '.'")
    testing.expect_eq(t, nospecials("a\u{0}%", 3), 0, "a '%' after a '\\0' counts too")
    testing.expect_eq(t, nospecials("", 0), 1, "the empty pattern")
    return .Ok
}
