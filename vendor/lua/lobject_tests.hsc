package lua

import testing from "std:testing"

/*
 * lobject.c's and lctype.c's functions that need no lua_State, against upstream's behavior (the C build's results,
 * or what the C library calls upstream makes give). Those that need a state are in lobject_state_tests.hsc.
 */

/** Reads text as luaO_str2num does, checking it's the integer expected. */
expect_str2int :: fn(t : ptr[mut testing.T], text : string, expected : lua_Integer, why : string) {
    o : TValue
    size := luaO_str2num(text, &o)
    if !testing.expect_eq(t, size, text.count + 1, why) {
        return void
    }
    if testing.expect(t, ttisinteger(&o), why) {
        testing.expect_eq(t, ivalue(&o), expected, why)
    }
}

/** Reads text as luaO_str2num does, checking it's the float expected, bit for bit. */
expect_str2flt :: fn(t : ptr[mut testing.T], text : string, expected : lua_Number, why : string) {
    o : TValue
    size := luaO_str2num(text, &o)
    if !testing.expect_eq(t, size, text.count + 1, why) {
        return void
    }
    if testing.expect(t, ttisfloat(&o), why) {
        testing.expect_eq(t, bit_cast[u64](fltvalue(&o)), bit_cast[u64](expected), why)
    }
}

/** Checks luaO_str2num refuses text, leaving o as it was. */
expect_str2none :: fn(t : ptr[mut testing.T], text : string, why : string) {
    o : TValue
    setbtvalue(&o)
    testing.expect_eq(t, luaO_str2num(text, &o), 0, why)
    testing.expect(t, ttistrue(&o), why)
}

reads_decimal_integers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_str2int(t, "10", 10, "a plain integer")
    expect_str2int(t, "0", 0, "zero")
    expect_str2int(t, "-0", 0, "minus zero is the integer 0")
    expect_str2int(t, "+7", 7, "a plus sign is allowed")
    expect_str2int(t, "  42  ", 42, "spaces around the numeral are skipped")
    expect_str2int(t, "\t\n\r\u{C}\u{B} 5 \t", 5, "every C space is skipped")
    expect_str2int(t, "9223372036854775807", LUA_MAXINTEGER, "the largest integer fits")
    expect_str2int(t, "-9223372036854775808", LUA_MININTEGER, "the smallest integer fits, its last digit one more")
    expect_str2int(t, "007", 7, "leading zeros")
    return .Ok
}

reads_overflowing_decimal_integers_as_floats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_str2flt(t, "9223372036854775808", 9223372036854775808.0, "one past the largest integer becomes a float")
    expect_str2flt(t, "-9223372036854775809", -9223372036854775808.0, "one below the smallest becomes a float")
    expect_str2flt(t, "100000000000000000000", 1e20, "far past the largest becomes a float")
    return .Ok
}

reads_hexadecimal_integers_wrapping #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_str2int(t, "0x10", 16, "a hexadecimal integer")
    expect_str2int(t, "0XfF", 255, "either case, 0X too")
    expect_str2int(t, "-0x10", -16, "a signed hexadecimal integer")
    expect_str2int(t, "0x7fffffffffffffff", LUA_MAXINTEGER, "the largest integer in hexadecimal")
    expect_str2int(t, "0xffffffffffffffff", -1, "hexadecimal wraps around: all ones is -1")
    expect_str2int(t, "0x10000000000000000", 0, "past 64 bits the high digits are lost")
    expect_str2int(t, "0x1000000000000000a", 10, "past 64 bits only the low 64 stay")
    expect_str2int(t, " 0x1 ", 1, "spaces around a hexadecimal numeral")
    return .Ok
}

reads_decimal_floats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_str2flt(t, "1.5", 1.5, "a decimal point")
    expect_str2flt(t, ".5", 0.5, "no digits before the point")
    expect_str2flt(t, "5.", 5.0, "no digits after the point")
    expect_str2flt(t, "1e3", 1000.0, "an exponent makes a float")
    expect_str2flt(t, "1E+3", 1000.0, "an upper-case exponent with a sign")
    expect_str2flt(t, "25e-2", 0.25, "a negative exponent")
    expect_str2flt(t, "0.1", 0.1, "0.1 rounds to the nearest double")
    expect_str2flt(t, "-0.0", -0.0, "a float minus zero keeps its sign")
    expect_str2flt(t, " 3.25 ", 3.25, "spaces around a float")
    expect_str2flt(t, "1e400", math_huge(), "past the largest double is infinity, as strtod gives")
    expect_str2flt(t, "-1e400", -math_huge(), "and minus infinity")
    expect_str2flt(t, "1e-400", 0.0, "below the least subnormal is 0")
    expect_str2flt(t, "4.9406564584124654e-324", bit_cast[f64](cast[u64](1)), "the least subnormal")
    expect_str2flt(t, "123456789012345678901234567890", 123456789012345678901234567890.0, "many digits, rounded once")
    return .Ok
}

reads_hexadecimal_floats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_str2flt(t, "0x1p4", 16.0, "a binary exponent")
    expect_str2flt(t, "0x.8", 0.5, "a hexadecimal fraction")
    expect_str2flt(t, "0xA.8p1", 21.0, "digits, a fraction and an exponent")
    expect_str2flt(t, "0x1P-2", 0.25, "a negative exponent, upper-case P")
    expect_str2flt(t, "-0x1p1", -2.0, "a sign")
    expect_str2flt(t, "0x1.8", 1.5, "a point alone makes a hexadecimal numeral a float")
    expect_str2flt(t, "0x0.0", 0.0, "zeros only")
    expect_str2flt(t, "0x1p-1074", bit_cast[f64](cast[u64](1)), "the least subnormal")
    expect_str2flt(t, "0x1p1024", math_huge(), "past the largest double is infinity")
    return .Ok
}

refuses_what_isnt_a_numeral #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_str2none(t, "", "empty")
    expect_str2none(t, "   ", "spaces only")
    expect_str2none(t, "0x", "0x with no digits")
    expect_str2none(t, "0xg", "0x with no hexadecimal digit")
    expect_str2none(t, "0x1p", "a binary exponent with no digits")
    expect_str2none(t, "inf", "inf, which strtod reads, is refused")
    expect_str2none(t, "-INF", "in any case")
    expect_str2none(t, "nan", "nan is refused")
    expect_str2none(t, "NaN", "in any case")
    expect_str2none(t, "infinity", "infinity is refused")
    expect_str2none(t, "1e", "an exponent with no digits")
    expect_str2none(t, "e1", "no digits before the exponent")
    expect_str2none(t, ".", "a point alone")
    expect_str2none(t, "1 2", "two numerals")
    expect_str2none(t, "1.2.3", "two points")
    expect_str2none(t, "- 1", "a space after the sign")
    expect_str2none(t, "--1", "two signs")
    expect_str2none(t, "1x", "trailing letters")
    expect_str2none(t, "0x1.8.", "a second point in a hexadecimal numeral")
    return .Ok
}

stops_at_a_zero_byte #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    o : TValue
    // upstream reads a C string: a '\0' ends it, and the size given tells the caller
    testing.expect_eq(t, luaO_str2num("12\0" + "3", &o), 3, "the size counts up to the '\\0', not the whole string")
    testing.expect(t, ttisinteger(&o) && ivalue(&o) == 12, "what's before the '\\0' is read")
    return .Ok
}

/** luaO_tostringbuff of o as text, for checking. */
expect_tostring :: fn(t : ptr[mut testing.T], o : ptr[TValue], expected : string, why : string) {
    buff : u8[LUA_N2SBUFFSZ]
    len := luaO_tostringbuff(o, buff)
    testing.expect_eq(t, buffstring(buff, cast[i32](len)), expected, why)
}

/** luaO_tostringbuff of float n. */
expect_flt2str :: fn(t : ptr[mut testing.T], n : lua_Number, expected : string, why : string) {
    o : TValue
    setfltvalue(&o, n)
    expect_tostring(t, &o, expected, why)
}

/** luaO_tostringbuff of integer i. */
expect_int2str :: fn(t : ptr[mut testing.T], i : lua_Integer, expected : string, why : string) {
    o : TValue
    setivalue(&o, i)
    expect_tostring(t, &o, expected, why)
}

/** math.huge: infinity. */
math_huge :: fn() -> lua_Number {
    return bit_cast[f64](cast[u64](0x7FF0_0000_0000_0000))
}

writes_integers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_int2str(t, 0, "0", "zero")
    expect_int2str(t, -17, "-17", "a negative integer")
    expect_int2str(t, LUA_MAXINTEGER, "9223372036854775807", "the largest integer")
    expect_int2str(t, LUA_MININTEGER, "-9223372036854775808", "the smallest integer")
    return .Ok
}

writes_floats_as_lua_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_flt2str(t, 1.0, "1.0", "an integral float gets .0")
    expect_flt2str(t, -0.0, "-0.0", "minus zero keeps its sign, and gets .0")
    expect_flt2str(t, 0.0, "0.0", "zero")
    expect_flt2str(t, 123.0, "123.0", "an integral float")
    expect_flt2str(t, -5.5, "-5.5", "a fraction")
    expect_flt2str(t, 1.1, "1.1", "15 digits read back, so no noise")
    expect_flt2str(t, 0.1 + 0.2, "0.30000000000000004", "15 digits don't read back, so 17")
    expect_flt2str(t, 1.0 / 3.0, "0.33333333333333331", "a third needs 17 digits")
    expect_flt2str(t, 1e14, "100000000000000.0", "%%.15g writes 1e14 out whole, so .0 is added")
    expect_flt2str(t, 1e15, "1e+15", "%%.15g writes 1e15 with an exponent, so no .0")
    expect_flt2str(t, 9007199254740992.0, "9007199254740992.0", "2^53 needs 17 digits, and looks integral")
    expect_flt2str(t, 1e100, "1e+100", "a large power of ten")
    expect_flt2str(t, 1e-5, "1e-05", "%%g's two exponent digits")
    expect_flt2str(t, 0.0001, "0.0001", "fixed notation down to 1e-4")
    expect_flt2str(
        t,
        bit_cast[f64](cast[u64](1)),
        "4.94065645841247e-324",
        "the least subnormal reads back from 15 digits"
    )
    expect_flt2str(t, 1.7976931348623157e308, "1.7976931348623157e+308", "the largest double")
    expect_flt2str(t, 9223372036854775808.0, "9.2233720368547758e+18", "2^63")
    return .Ok
}

writes_infinities_and_nans_as_printf #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_flt2str(t, math_huge(), "inf", "infinity, with no .0")
    expect_flt2str(t, -math_huge(), "-inf", "minus infinity")
    expect_flt2str(t, bit_cast[f64](cast[u64](0x7FF8_0000_0000_0000)), "nan", "a NaN")
    expect_flt2str(t, bit_cast[f64](cast[u64](0xFFF8_0000_0000_0000)), "-nan", "a NaN with its sign bit, as glibc")
    return .Ok
}

round_trips_floats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    values :: f64.[
        0.1, 1.1, 1.0 / 3.0, 2.0 / 3.0, 1e300, 1e-300, 123456789.123456789, 5e-324, 2.2250738585072014e-308,
        0.30000000000000004, 1.7976931348623157e308, -7.0e22, 6.02214076e23
    ]
    for v in values {
        buff : u8[LUA_N2SBUFFSZ]
        o : TValue
        setfltvalue(&o, v)
        len := luaO_tostringbuff(&o, buff)
        back : TValue
        text := buffstring(buff, cast[i32](len))
        testing.expect_eq(t, luaO_str2num(text, &back), text.count + 1, "what's written reads back: %1")
        if ttisfloat(&back) {
            testing.expect_eq(t, bit_cast[u64](fltvalue(&back)), bit_cast[u64](v), "to the same double")
        }
        else {
            testing.fail(t, "a float's text reads back as a float")
        }
    }
    return .Ok
}

computes_ceillog2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, luaO_ceillog2(1), 0, "1 is 2^0")
    testing.expect_eq(t, luaO_ceillog2(2), 1, "2 is 2^1")
    testing.expect_eq(t, luaO_ceillog2(3), 2, "3 rounds up to 2^2")
    testing.expect_eq(t, luaO_ceillog2(4), 2, "4 is 2^2")
    testing.expect_eq(t, luaO_ceillog2(5), 3, "5 rounds up to 2^3")
    testing.expect_eq(t, luaO_ceillog2(255), 8, "the table's end")
    testing.expect_eq(t, luaO_ceillog2(256), 8, "256 is 2^8")
    testing.expect_eq(t, luaO_ceillog2(257), 9, "past the table, one more shift")
    testing.expect_eq(t, luaO_ceillog2(0x8000_0000), 31, "2^31")
    testing.expect_eq(t, luaO_ceillog2(0x8000_0001), 32, "past 2^31")
    testing.expect_eq(t, luaO_ceillog2(0xFFFF_FFFF), 32, "the largest u32")
    return .Ok
}

codes_and_applies_params #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, luaO_codeparam(0), 0, "0%% is 0")
    testing.expect_eq(t, luaO_codeparam(100), 0x40, "100%% as upstream codes it")
    testing.expect_eq(t, luaO_codeparam(396800), 0xFF, "past the largest, the largest")
    testing.expect_eq(t, luaO_applyparam(luaO_codeparam(100), 1000), 1000, "100%% of 1000")
    testing.expect_eq(t, luaO_applyparam(luaO_codeparam(200), 1000), 2000, "200%% of 1000")
    testing.expect_eq(t, luaO_applyparam(0xFF, MAX_LMEM / 2), MAX_LMEM, "an overflow is MAX_LMEM")
    testing.expect_eq(t, luaO_applyparam(luaO_codeparam(10), 1000), 101, "10%% of 1000, rounded up in the code")
    return .Ok
}

/** luaO_utf8esc of x, as text. */
expect_utf8esc :: fn(t : ptr[mut testing.T], x : l_uint32, expected : string, why : string) {
    buff : u8[UTF8BUFFSZ]
    n := luaO_utf8esc(buff, x)
    testing.expect_eq(t, bytes_string(bytes_from(buff, UTF8BUFFSZ - cast[usize](n))), expected, why)
}

escapes_utf8 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_utf8esc(t, 0x41, "A", "ASCII is one byte")
    expect_utf8esc(t, 0, "\0", "0 is one byte")
    expect_utf8esc(t, 0x7F, "\u{7F}", "the last one-byte code point")
    expect_utf8esc(t, 0x80, "\u{80}", "the first two-byte one")
    expect_utf8esc(t, 0x7FF, "\u{7FF}", "the last two-byte one")
    expect_utf8esc(t, 0x800, "\u{800}", "the first three-byte one")
    expect_utf8esc(t, 0xFFFF, "\u{FFFF}", "the last three-byte one")
    expect_utf8esc(t, 0x10FFFF, "\u{10FFFF}", "Unicode's last")
    seq5 : u8[UTF8BUFFSZ]
    n := luaO_utf8esc(seq5, 0x3FFFFFF)
    testing.expect_eq(t, n, 5, "2^26 - 1 takes five bytes, as upstream's extended UTF-8")
    testing.expect_eq(t, seq5[3], 0xFB, "its first byte")
    seq6 : u8[UTF8BUFFSZ]
    n = luaO_utf8esc(seq6, 0x7FFFFFFF)
    testing.expect_eq(t, n, 6, "2^31 - 1 takes six")
    testing.expect_eq(t, seq6[2], 0xFD, "its first byte")
    testing.expect_eq(t, seq6[7], 0xBF, "its last byte")
    return .Ok
}

/** luaO_chunkid of source, as text. */
expect_chunkid :: fn(t : ptr[mut testing.T], source : string, expected : string, why : string) {
    out : u8[LUA_IDSIZE]
    luaO_chunkid(out, source, source.count)
    testing.expect_eq(t, cstr_string(out), expected, why)
}

/** n copies of c, at most 100. */
repeated :: fn(storage : mut u8[], c : u8, n : usize) -> string {
    for i in 0..<storage.count {
        storage[i] = c
    }
    return bytes_string(storage[..<if n < storage.count { n } else { storage.count }])
}

names_chunks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_chunkid(t, "=stdin", "stdin", "a literal source without its =")
    expect_chunkid(t, "=", "", "an empty literal source")
    expect_chunkid(t, "@file.lua", "file.lua", "a file name without its @")
    expect_chunkid(t, "print(1)", "[string \"print(1)\"]", "a string source")
    expect_chunkid(t, "line1\nline2", "[string \"line1...\"]", "a string source stops at its first newline")
    expect_chunkid(t, "\nx", "[string \"...\"]", "a newline first leaves nothing of it")

    a : u8[100]
    b : u8[100]
    // A literal: LUA_IDSIZE with its '=' fits (59 bytes and the '\0'); one more is cut to 59
    lit60 := repeated(a, cast[u8]('a'), 60)
    a[0] = cast[u8]('=')
    expect_chunkid(t, lit60, repeated(b, cast[u8]('a'), 59), "60 bytes with the = fit")
    lit70 := repeated(a, cast[u8]('a'), 70)
    a[0] = cast[u8]('=')
    expect_chunkid(t, lit70, repeated(b, cast[u8]('a'), 59), "a long literal is cut to 59 bytes")

    // A file name: one too long keeps its end, after "..."
    file70 := repeated(a, cast[u8]('f'), 70)
    a[0] = cast[u8]('@')
    a[69] = cast[u8]('Z')
    out : u8[LUA_IDSIZE]
    luaO_chunkid(out, file70, file70.count)
    name := cstr_string(out)
    testing.expect_eq(t, name.count, 59, "a long file name fills the buffer")
    testing.expect(
        t,
        name.count == 59 && out[0] == cast[u8]('.') && out[1] == cast[u8]('.') && out[2] == cast[u8]('.'),
        "it starts with ..."
    )
    testing.expect_eq(t, out[58], cast[u8]('Z'), "and keeps the name's end")

    // A string: up to 44 bytes on one line fit; 45 are cut to 45 and "..."
    s44 := repeated(a, cast[u8]('s'), 44)
    expect_chunkid(t, s44, "[string \"" + "ssssssssssssssssssssssssssssssssssssssssssss" + "\"]", "44 bytes fit")
    s45 := repeated(a, cast[u8]('s'), 45)
    expect_chunkid(
        t,
        s45,
        "[string \"" + "sssssssssssssssssssssssssssssssssssssssssssss" + "...\"]",
        "45 bytes don't, and are cut to 45 with ..."
    )
    s70 := repeated(a, cast[u8]('s'), 70)
    expect_chunkid(
        t,
        s70,
        "[string \"" + "sssssssssssssssssssssssssssssssssssssssssssss" + "...\"]",
        "a long string is cut to 45"
    )
    return .Ok
}

/** A lua_State that luaO_rawarith never reads unless it raises. */
arith_state :: fn() -> lua_State {
    L : lua_State
    return L
}

/** luaO_rawarith of two integers, expecting an integer. */
expect_iarith :: fn(
    t : ptr[mut testing.T],
    op : i32,
    a : lua_Integer,
    b : lua_Integer,
    expected : lua_Integer,
    why : string
) {
    L := arith_state()
    p1 : TValue
    p2 : TValue
    res : TValue
    setivalue(&p1, a)
    setivalue(&p2, b)
    ok := luaO_rawarith(&L, op, &p1, &p2, &res) or_else 0
    if testing.expect_eq(t, ok, 1, why) && testing.expect(t, ttisinteger(&res), why) {
        testing.expect_eq(t, ivalue(&res), expected, why)
    }
}

/** luaO_rawarith of two numbers, expecting a float, bit for bit (any NaN for a NaN). */
expect_farith :: fn(
    t : ptr[mut testing.T],
    op : i32,
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    expected : lua_Number,
    why : string
) {
    L := arith_state()
    res : TValue
    ok := luaO_rawarith(&L, op, p1, p2, &res) or_else 0
    if testing.expect_eq(t, ok, 1, why) && testing.expect(t, ttisfloat(&res), why) {
        if expected != expected {
            testing.expect(t, fltvalue(&res) != fltvalue(&res), why)
        }
        else {
            testing.expect_eq(t, bit_cast[u64](fltvalue(&res)), bit_cast[u64](expected), why)
        }
    }
}

/** A float TValue. */
flt :: fn(n : lua_Number) -> TValue {
    o : TValue
    setfltvalue(&o, n)
    return o
}

/** An integer TValue. */
int_ :: fn(i : lua_Integer) -> TValue {
    o : TValue
    setivalue(&o, i)
    return o
}

does_integer_arithmetic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_iarith(t, LUA_OPADD, LUA_MAXINTEGER, 1, LUA_MININTEGER, "+ wraps around")
    expect_iarith(t, LUA_OPMUL, LUA_MAXINTEGER, 2, -2, "* wraps around")
    expect_iarith(t, LUA_OPIDIV, 7, 2, 3, "// rounds down")
    expect_iarith(t, LUA_OPIDIV, 7, -2, -4, "// rounds down for a negative divisor")
    expect_iarith(t, LUA_OPIDIV, -7, 2, -4, "and for a negative dividend")
    expect_iarith(t, LUA_OPIDIV, -7, -2, 3, "and both")
    expect_iarith(t, LUA_OPIDIV, LUA_MININTEGER, -1, LUA_MININTEGER, "minint // -1 wraps")
    expect_iarith(t, LUA_OPMOD, 7, -3, -2, "%% has the divisor's sign")
    expect_iarith(t, LUA_OPMOD, -7, 3, 2, "%% has the divisor's sign, for a negative dividend")
    expect_iarith(t, LUA_OPMOD, -6, 3, 0, "an exact division leaves 0")
    expect_iarith(t, LUA_OPMOD, LUA_MININTEGER, -1, 0, "minint %% -1 is 0")
    expect_iarith(t, LUA_OPUNM, LUA_MININTEGER, LUA_MININTEGER, LUA_MININTEGER, "-minint wraps to itself")
    expect_iarith(t, LUA_OPBNOT, 0, 0, -1, "~0 is all ones")
    expect_iarith(t, LUA_OPBXOR, 5, 3, 6, "~ is xor")
    return .Ok
}

shifts_as_lua_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_iarith(t, LUA_OPSHL, 1, 63, LUA_MININTEGER, "1 << 63 is the sign bit")
    expect_iarith(t, LUA_OPSHL, 1, 64, 0, "a shift by 64 or more gives 0")
    expect_iarith(t, LUA_OPSHL, 1, 1000, 0, "far past 63")
    expect_iarith(t, LUA_OPSHL, 4, -1, 2, "a negative left shift shifts right")
    expect_iarith(t, LUA_OPSHL, 1, -64, 0, "right by 64 gives 0")
    expect_iarith(t, LUA_OPSHR, -1, 1, LUA_MAXINTEGER, ">> is logical: zeros come in")
    expect_iarith(t, LUA_OPSHR, -1, 63, 1, "down to the last bit")
    expect_iarith(t, LUA_OPSHR, -1, 64, 0, "past it, 0")
    expect_iarith(t, LUA_OPSHR, 1, -2, 4, "a negative right shift shifts left")
    expect_iarith(t, LUA_OPSHR, 1, LUA_MININTEGER, 0, "-minint wraps, still a shift past 63")
    return .Ok
}

does_float_arithmetic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    one := flt(1.0)
    mone := flt(-1.0)
    zero := flt(0.0)
    five := flt(5.0)
    mfive := flt(-5.0)
    huge := flt(math_huge())
    expect_farith(t, LUA_OPIDIV, &one, &zero, math_huge(), "1.0 // 0.0 is inf")
    expect_farith(t, LUA_OPIDIV, &mone, &zero, -math_huge(), "-1.0 // 0.0 is -inf")
    expect_farith(t, LUA_OPIDIV, &zero, &zero, 0.0 / zero.value_.n, "0.0 // 0.0 is NaN")
    expect_farith(t, LUA_OPMOD, &five, &zero, 0.0 / zero.value_.n, "5.0 %% 0.0 is NaN")
    expect_farith(t, LUA_OPMOD, &five, &huge, 5.0, "5 %% inf is 5")
    expect_farith(t, LUA_OPMOD, &mfive, &huge, math_huge(), "-5 %% inf is inf: the divisor's sign")
    half := flt(5.5)
    mtwo := int_(-2)
    expect_farith(t, LUA_OPMOD, &half, &mtwo, -0.5, "5.5 %% -2 is -0.5")
    three := int_(3)
    expect_farith(t, LUA_OPADD, &three, &half, 8.5, "an integer and a float give a float")
    two := int_(2)
    expect_farith(t, LUA_OPPOW, &two, &two, 4.0, "^ always gives a float")
    seven := int_(7)
    expect_farith(t, LUA_OPDIV, &seven, &two, 3.5, "/ always gives a float")
    expect_farith(t, LUA_OPDIV, &one, &zero, math_huge(), "1 / 0 is inf")
    return .Ok
}

converts_or_refuses_operands #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    L := arith_state()
    res : TValue
    a := flt(3.0)
    b := int_(1)
    testing.expect_eq(t, luaO_rawarith(&L, LUA_OPBAND, &a, &b, &res) or_else 0, 1, "an integral float does & ")
    testing.expect(t, ttisinteger(&res) && ivalue(&res) == 1, "and gives an integer")
    c := flt(3.5)
    setbtvalue(&res)
    testing.expect_eq(t, luaO_rawarith(&L, LUA_OPBAND, &c, &b, &res) or_else 1, 0, "a float with a fraction doesn't")
    testing.expect(t, ttistrue(&res), "res is left as it was")
    big := flt(1e100)
    testing.expect_eq(t, luaO_rawarith(&L, LUA_OPSHL, &big, &b, &res) or_else 1, 0, "nor one past the integers")
    d : TValue
    setbtvalue(&d)
    testing.expect_eq(t, luaO_rawarith(&L, LUA_OPADD, &d, &b, &res) or_else 1, 0, "a boolean isn't a number")
    testing.expect_eq(t, luaO_rawarith(&L, LUA_OPPOW, &b, &d, &res) or_else 1, 0, "on either side")
    return .Ok
}

reads_hexadecimal_digits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, luaO_hexavalue(C('0')), 0, "a digit")
    testing.expect_eq(t, luaO_hexavalue(C('9')), 9, "the last digit")
    testing.expect_eq(t, luaO_hexavalue(C('a')), 10, "a lower-case letter")
    testing.expect_eq(t, luaO_hexavalue(C('F')), 15, "an upper-case letter")
    return .Ok
}

classifies_characters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(
        t,
        lisdigit(C('5')) && !lisdigit(C('a')) && !lisdigit(C('/')) && !lisdigit(C(':')),
        "digits are 0 to 9"
    )
    testing.expect(
        t,
        lisxdigit(C('F')) && lisxdigit(C('a')) && lisxdigit(C('0')) && !lisxdigit(C('g')),
        "hexadecimal digits"
    )
    testing.expect(
        t,
        lislalpha(C('_')) && lislalpha(C('z')) && lislalpha(C('A')) && !lislalpha(C('1')),
        "letters include _"
    )
    testing.expect(
        t,
        lislalnum(C('_')) && lislalnum(C('9')) && !lislalnum(C('-')),
        "alphanumerics are letters and digits"
    )
    testing.expect(
        t,
        lisspace(C(' ')) && lisspace(C('\t')) && lisspace(C('\n')) && lisspace(11) && lisspace(12) && lisspace(C('\r')),
        "C's six spaces"
    )
    testing.expect(t, !lisspace(0) && !lisspace(C('a')), "and nothing else")
    testing.expect(
        t,
        lisprint(C(' ')) && lisprint(C('~')) && !lisprint(127) && !lisprint(31),
        "printable is C(' ') to C('~')"
    )
    testing.expect(t, !lislalnum(-1) && !lisspace(-1) && !lisprint(-1), "EOZ, -1, has no class")
    testing.expect(t, !lislalpha(200) && !lisprint(0xE9) && !lisspace(0xA0), "bytes past ASCII have none")
    testing.expect_eq(t, ltolower(C('A')), C('a'), "an upper-case letter in lower case")
    testing.expect_eq(t, ltolower(C('z')), C('z'), "a lower-case one stays")
    testing.expect_eq(t, ltolower(C('.')), C('.'), "a point stays")
    return .Ok
}

/** c as the i32 lctype's functions take. */
C :: fn(c : char) -> i32 {
    return cast[i32](c)
}
