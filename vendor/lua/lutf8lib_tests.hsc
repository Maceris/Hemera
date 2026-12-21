package lua

import testing from "std:testing"

/*
 * lutf8lib.c's utf8 library, through Lua snippets as ltablib_tests runs them, each expected string the reference
 * build's for the same chunk: sequences of every length, overlong and truncated ones, surrogates and code points past
 * MAXUNICODE (strict and lax), positions at and past both ends, and continuation bytes where a character must start.
 */

runs_the_utf8_library_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !LVM_PORTED {
        return testing.skip(t, "needs lvm (luaV_execute)")
    }
    L := tabmath_state()
    defer lua_close(L)
    // char: one and many code points, up to MAXUTF, and the range error
    expect_lua(
        t,
        L,
        "return utf8.char(72, 228, 8364, 0x10FFFF) == \"H\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBF\", utf8.char(0x7FFFFFFF) == \"\\xFD\\xBF\\xBF\\xBF\\xBF\\xBF\", utf8.char(65), utf8.char(), #utf8.char(0)",
        "true,true,true,A,,1"
    )
    expect_lua(t, L, "return utf8.char(-1)", "false,strlib:1: bad argument #1 to 'char' (value out of range)")
    expect_lua(
        t,
        L,
        "return utf8.char(65, 0x80000000)",
        "false,strlib:1: bad argument #2 to 'char' (value out of range)"
    )
    expect_lua(
        t,
        L,
        "return utf8.char(\"x\")",
        "false,strlib:1: bad argument #1 to 'char' (number expected, got string)"
    )
    expect_lua(
        t,
        L,
        "return utf8.charpattern == \"[\\0-\\x7F\\xC2-\\xFD][\\x80-\\xBF]*\", #utf8.charpattern",
        "true,true,14"
    )
    // len: counts, ranges, the first invalid position, strict and lax, bounds errors
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBFz\" return utf8.len(s), utf8.len(s, 2, -2), utf8.len(s, 3), utf8.len(s, 11), utf8.len(s, 12), utf8.len(\"\")",
        "true,5,3,nil,1,0,0"
    )
    expect_lua(
        t,
        L,
        "return utf8.len(\"a\\xFFb\"), utf8.len(\"\\xC0\\x80\"), utf8.len(\"\\xE2\\x82\"), utf8.len(\"\\x80\"), utf8.len(\"ab\\xF8\\x88\\x80\\x80\\x80\")",
        "true,nil,nil,nil,nil,nil,3"
    )
    expect_lua(
        t,
        L,
        "return utf8.len(\"\\xED\\xA0\\x80\"), utf8.len(\"\\xED\\xA0\\x80\", 1, -1, true), utf8.len(\"\\xF7\\xBF\\xBF\\xBF\"), utf8.len(\"\\xF7\\xBF\\xBF\\xBF\", 1, -1, true), utf8.len(\"\\xFD\\xBF\\xBF\\xBF\\xBF\\xBF\", 1, -1, true), utf8.len(\"\\xFE\")",
        "true,nil,1,nil,1,1,nil,1"
    )
    // lax 5- and 6-byte forms: the shortest of each, their overlongs, and 0xFE/0xFF, which start no sequence
    expect_lua(
        t,
        L,
        "return utf8.len(\"\\xF8\\x88\\x80\\x80\\x80\", 1, -1, true), utf8.len(\"\\xFC\\x84\\x80\\x80\\x80\\x80\", 1, -1, true), utf8.len(\"\\xFC\\x80\\x80\\x80\\x80\\x80\", 1, -1, true), utf8.len(\"\\xF8\\x87\\xBF\\xBF\\xBF\", 1, -1, true), utf8.len(\"\\xFE\", 1, -1, true), utf8.len(\"\\xFF\\x80\", 1, -1, true)",
        "true,1,1,nil,nil,nil,nil,1"
    )
    expect_lua(
        t,
        L,
        "return utf8.char(0x200000) == \"\\xF8\\x88\\x80\\x80\\x80\", utf8.char(0x4000000) == \"\\xFC\\x84\\x80\\x80\\x80\\x80\", utf8.char(0x3FFFFFF) == \"\\xFB\\xBF\\xBF\\xBF\\xBF\"",
        "true,true,true,true"
    )
    expect_lua(
        t,
        L,
        "return utf8.codepoint(\"\\xF8\\x88\\x80\\x80\\x80\", 1, 1, true), utf8.codepoint(\"\\xFC\\x84\\x80\\x80\\x80\\x80\", 1, 1, true), utf8.codepoint(\"\\xFD\\xBF\\xBF\\xBF\\xBF\\xBF\", 1, 1, true)",
        "true,2097152,67108864,2147483647"
    )
    expect_lua(
        t,
        L,
        "return utf8.codepoint(\"\\xFC\\x80\\x80\\x80\\x80\\x80\", 1, 1, true)",
        "false,strlib:1: invalid UTF-8 code"
    )
    expect_lua(
        t,
        L,
        "return utf8.codepoint(\"\\xFC\\x84\\x80\\x80\\x80\\x80\", 1, 1)",
        "false,strlib:1: invalid UTF-8 code"
    )
    expect_lua(
        t,
        L,
        "return utf8.len(\"abc\", 5)",
        "false,strlib:1: bad argument #2 to 'len' (initial position out of bounds)"
    )
    expect_lua(
        t,
        L,
        "return utf8.len(\"abc\", 0)",
        "false,strlib:1: bad argument #2 to 'len' (initial position out of bounds)"
    )
    expect_lua(
        t,
        L,
        "return utf8.len(\"abc\", 1, 4)",
        "false,strlib:1: bad argument #3 to 'len' (final position out of bounds)"
    )
    expect_lua(t, L, "return utf8.len(\"abc\", 4), utf8.len(\"abc\", 1, -10), utf8.len(\"abc\", -2)", "true,0,0,2")
    expect_lua(
        t,
        L,
        "return utf8.len(\"abc\", -10)",
        "false,strlib:1: bad argument #2 to 'len' (initial position out of bounds)"
    )
    // codepoint: ranges, empty ranges, bounds, invalid sequences, lax
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBFz\" return utf8.codepoint(s, 1, -1)",
        "true,104,228,8364,1114111,122"
    )
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\" return utf8.codepoint(s, 2), select(\"#\", utf8.codepoint(s, 5, 4)), utf8.codepoint(s)",
        "true,228,0,104"
    )
    expect_lua(t, L, "return utf8.codepoint(\"h\\xC3\\xA4\", 3)", "false,strlib:1: invalid UTF-8 code")
    expect_lua(
        t,
        L,
        "return utf8.codepoint(\"abc\", 0)",
        "false,strlib:1: bad argument #2 to 'codepoint' (out of bounds)"
    )
    expect_lua(
        t,
        L,
        "return utf8.codepoint(\"abc\", 1, 4)",
        "false,strlib:1: bad argument #3 to 'codepoint' (out of bounds)"
    )
    expect_lua(
        t,
        L,
        "return utf8.codepoint(\"\\xED\\xA0\\x80\", 1, -1, true), utf8.codepoint(\"\\xF4\\x90\\x80\\x80\", 1, 1, true)",
        "true,55296,1114112"
    )
    expect_lua(t, L, "return utf8.codepoint(\"\\xED\\xA0\\x80\")", "false,strlib:1: invalid UTF-8 code")
    expect_lua(t, L, "return utf8.codepoint(\"\\xE2\\x82\", 1)", "false,strlib:1: invalid UTF-8 code")
    // offset: forward, backward, 0 (the character holding a byte), past the ends, continuation bytes
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBFz\" return utf8.offset(s, 1), utf8.offset(s, 2), utf8.offset(s, 3), utf8.offset(s, 4)",
        "true,1,2,4,7,10"
    )
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBFz\" return utf8.offset(s, 5), utf8.offset(s, 6), utf8.offset(s, 7)",
        "true,11,12,nil"
    )
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBFz\" return utf8.offset(s, -1), utf8.offset(s, -2), utf8.offset(s, -5), utf8.offset(s, -6)",
        "true,11,7,1,nil"
    )
    expect_lua(
        t,
        L,
        "local s = \"h\\xC3\\xA4\\xE2\\x82\\xAC\\xF4\\x8F\\xBF\\xBFz\" return utf8.offset(s, 0, 3), utf8.offset(s, 0, 5), utf8.offset(s, 0, 1), utf8.offset(s, 0, 12), utf8.offset(s, 2, 2), utf8.offset(s, -1, 4)",
        "true,2,4,1,12,4,2,3"
    )
    expect_lua(
        t,
        L,
        "return utf8.offset(\"h\\xC3\\xA4\", 1, 3)",
        "false,strlib:1: initial position is a continuation byte"
    )
    expect_lua(
        t,
        L,
        "return utf8.offset(\"abc\", 1, 5)",
        "false,strlib:1: bad argument #3 to 'offset' (position out of bounds)"
    )
    expect_lua(
        t,
        L,
        "return utf8.offset(\"abc\", 1, 0)",
        "false,strlib:1: bad argument #3 to 'offset' (position out of bounds)"
    )
    expect_lua(
        t,
        L,
        "return utf8.offset(\"\", 1), utf8.offset(\"\", 0), utf8.offset(\"\", -1), utf8.offset(\"\", 2)",
        "true,1,1,nil,nil"
    )
    expect_lua(t, L, "return utf8.offset(\"\\x80\", 1)", "false,strlib:1: initial position is a continuation byte")
    expect_lua(t, L, "return utf8.offset(\"a\\x80\", 1, 1)", "true,1,1")
    // codes: positions and code points, strict and lax, invalid sequences, a start mid-character
    expect_lua(
        t,
        L,
        "local r = {} for p, c in utf8.codes(\"h\\xC3\\xA4\\xE2\\x82\\xACz\") do r[#r+1] = p .. \"=\" .. c end return table.concat(r, \" \")",
        "true,1=104 2=228 4=8364 7=122"
    )
    expect_lua(t, L, "for p, c in utf8.codes(\"a\\xFFb\") do end", "false,strlib:1: invalid UTF-8 code")
    expect_lua(t, L, "utf8.codes(\"\\x80\")", "false,strlib:1: bad argument #1 to 'codes' (invalid UTF-8 code)")
    expect_lua(
        t,
        L,
        "local r = {} for p, c in utf8.codes(\"\\xED\\xA0\\x80x\", true) do r[#r+1] = p .. \"=\" .. c end return table.concat(r, \" \")",
        "true,1=55296 4=120"
    )
    expect_lua(t, L, "for p, c in utf8.codes(\"\\xED\\xA0\\x80x\") do end", "false,strlib:1: invalid UTF-8 code")
    expect_lua(t, L, "for p, c in utf8.codes(\"a\\xC3\\xA4\\x80\") do end", "false,strlib:1: invalid UTF-8 code")
    // codes: lax 5- and 6-byte forms; errors from a truncated sequence, a strict 5-byte one, a lax overlong one
    expect_lua(
        t,
        L,
        "local r = {} for p, c in utf8.codes(\"\\xF8\\x88\\x80\\x80\\x80\\xFD\\xBF\\xBF\\xBF\\xBF\\xBFa\", true) do r[#r+1] = p .. \"=\" .. c end return table.concat(r, \" \")",
        "true,1=2097152 6=2147483647 12=97"
    )
    expect_lua(
        t,
        L,
        "for p, c in utf8.codes(\"\\xF8\\x88\\x80\\x80\\x80\") do end",
        "false,strlib:1: invalid UTF-8 code"
    )
    expect_lua(t, L, "for p, c in utf8.codes(\"ab\\xE4\", true) do end", "false,strlib:1: invalid UTF-8 code")
    expect_lua(
        t,
        L,
        "for p, c in utf8.codes(\"\\xFC\\x80\\x80\\x80\\x80\\x80\", true) do end",
        "false,strlib:1: invalid UTF-8 code"
    )
    /*
     * the iterator called directly: the control past the end, a string, nil or a float as the control (read as
     * lua_tointeger reads it, 0 when it isn't an integer), a control inside a character (skipped to the next), a
     * continuation byte after a character, a non-string subject; which iterator, strict or lax, codes returned
     */
    expect_lua(t, L, "local f, s, i = utf8.codes(\"abc\") return f(s, -5), f(s, 3), f(s, 2)", "true,nil,nil,3,99")
    expect_lua(
        t,
        L,
        "local f, s = utf8.codes(\"abc\") return f(s, 10), f(s, 3), f(s, \"1\"), f(s, nil), f(s, 0)",
        "true,nil,nil,2,1,1,97"
    )
    expect_lua(t, L, "local f = utf8.codes(\"a\") return f(\"abc\", 1.5)", "true,1,97")
    expect_lua(
        t,
        L,
        "local f = utf8.codes(\"a\") return f(\"a\\xC3\\xA4b\", 2), f(\"a\\xC3\\xA4b\", 1), f(\"\\x80\\x80b\", 0)",
        "true,4,2,3,98"
    )
    expect_lua(t, L, "local f = utf8.codes(\"a\") return f(\"a\\xC3\\xA4b\", 3)", "true,4,98")
    expect_lua(t, L, "local f = utf8.codes(\"a\") return f(\"ab\\x80\", 1)", "false,strlib:1: invalid UTF-8 code")
    expect_lua(
        t,
        L,
        "local f = utf8.codes(\"a\") return f({}, 1)",
        "false,strlib:1: bad argument #1 to 'f' (string expected, got table)"
    )
    expect_lua(t, L, "local f = utf8.codes(\"a\", true) return f(\"\\xED\\xA0\\x80\", 0)", "true,1,55296")
    expect_lua(
        t,
        L,
        "local f = utf8.codes(\"a\") return f(\"\\xED\\xA0\\x80\", 0)",
        "false,strlib:1: invalid UTF-8 code"
    )
    expect_lua(t, L, "local r = {} for p, c in utf8.codes(\"\") do r[#r+1] = p end return #r", "true,0")
    return .Ok
}
