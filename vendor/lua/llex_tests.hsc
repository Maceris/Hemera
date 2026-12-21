package lua

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of llex.hsc: the lexer driven directly, as luaY_parser will drive it (luaX_setinput over a ZIO, then
 * luaX_next), with upstream's behavior as the expectation; every error message is the one the reference build's
 * luac gives for the same text. Each run is on a state over a counting allocator, which closing checks was given back
 * every block, error or not.
 *
 * A run is written as text: "@N" when the line (ls.linenumber after the token) changes, then each token: a single
 * character as itself ("\N" when it isn't printable), a reserved word or symbol as its text, "<name:x>",
 * "<string:...>" (a byte past '~', before ' ', or a '\' as "\N"), "<integer:N>", "<number:N>" (as %.17g), and
 * "<eof>"; a raise as "error MESSAGE", or "memory error".
 */

/** The most pieces a run's reader gives its text in. */
LEX_PIECES :: 4

/** One run of the lexer over a text, and what it read. On the heap, as luaY_parser's state is. */
LexRun :: struct {
    pieces     : string[LEX_PIECES], // the text, given a piece a read
    npieces    : usize,
    given      : usize, // pieces given so far
    z          : ZIO,
    buff       : Mbuffer,
    firstline  : i32, // the line to start at; 0 for luaX_setinput's 1
    lookahead  : bool, // read each token's next with luaX_lookahead too
    errorafter : i32, // raise luaX_syntaxerror after this many tokens; 0 never
    out        : strings.Builder, // the run, as text
    line       : i32, // the last line written to out
    count      : i32, // tokens read
    strs       : Optional[ptr[mut TString]][16], // the strings of the first names and strings read
    nstrs      : usize,
}

/** A LexRun, on the heap: what lex_body makes of its ud. */
LexRunHandle :: distinct alias ptr[mut LexRun] #unrestricted

/** A lua_Reader over a LexRun: its pieces, one a read, then the end. */
read_lexpieces :: fn(L : ptr[mut lua_State], ud : rawptr, sz : ptr[mut usize]) -> Result[string, Thrown] #unrestricted {
    run := cast[ptr[mut LexRun]](ud)
    if run.given >= run.npieces || run.given >= LEX_PIECES {
        sz^ = 0
        return .Ok("")
    }
    piece := run.pieces[run.given]
    run.given += 1
    sz^ = piece.count
    return .Ok(piece)
}

/** Appends s to out with a byte before ' ', past '~', or a '\' as "\N". */
append_escaped :: fn(out : ptr[mut strings.Builder], s : string) {
    bytes :: string_bytes(s)
    for i in 0..<bytes.count {
        c := bytes[i]
        if c < 32 || c > 126 || c == 92 {
            strings.builder_append_format(out, "\\%", c)
        }
        else {
            strings.builder_append_byte(out, c)
        }
    }
}

/** Appends a token to run.out as the file's comment says, keeping its string, if any, in run.strs. */
describe_token :: fn(run : LexRunHandle, tok : ptr[Token]) {
    out := &run.out
    token := tok.token
    if token < FIRST_RESERVED {
        if lisprint(token) {
            strings.builder_append_byte(out, cast[u8](token))
        }
        else {
            strings.builder_append_format(out, "\\%", token)
        }
    }
    else if token == TK_NAME || token == TK_STRING {
        ts := bit_cast[ptr[mut TString]](tok.seminfo.ts)
        strings.builder_append(out, if token == TK_NAME { "<name:" } else { "<string:" })
        append_escaped(out, getstring(ts))
        strings.builder_append(out, ">")
        if run.nstrs < run.strs.count {
            run.strs[run.nstrs] = ts
            run.nstrs += 1
        }
    }
    else if token == TK_INT {
        strings.builder_append_format(out, "<integer:%>", tok.seminfo.i)
    }
    else if token == TK_FLT {
        strings.builder_append_format(out, "<number:%{.17g}>", tok.seminfo.r)
    }
    else {
        at := cast[usize](token - FIRST_RESERVED)
        if at < luaX_tokens.count {
            strings.builder_append(out, luaX_tokens[at])
        }
    }
}

/**
 * The Pfunc a run is made in: a LexState on the heap, the anchor table on the stack, as f_parser and luaY_parser
 * make them, then every token to the end, or the first raise.
 */
lex_body :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    run := cast[LexRunHandle](ud)
    ls := luaM_new(L, LexState)?
    defer luaM_free(L, ls)
    h := luaH_new(L)? // the scanner's table, anchored on the stack as f_parser's
    sethvalue2s(L, L.top.p, h)
    L.top.p += 1
    ls.h = h
    ls.buff = &run.buff
    source := luaS_new(L, "=test")?
    firstchar := zgetc(&run.z)?
    luaX_setinput(L, ls, &run.z, source, firstchar)?
    if run.firstline != 0 {
        ls.linenumber = run.firstline
        ls.lastline = run.firstline
    }
    loop {
        luaX_next(ls)?
        run.count += 1
        if ls.linenumber != run.line {
            strings.builder_append_format(&run.out, "@% ", ls.linenumber)
            run.line = ls.linenumber
        }
        describe_token(run, &ls.t)
        strings.builder_append(&run.out, " ")
        if run.errorafter != 0 && run.count == run.errorafter {
            return .Error(luaX_syntaxerror(ls, "oops"))
        }
        if ls.t.token == TK_EOS {
            break
        }
        if run.lookahead {
            _ = luaX_lookahead(ls)?
            strings.builder_append(&run.out, "?")
            describe_token(run, &ls.lookahead)
            strings.builder_append(&run.out, " ")
        }
    }
    return .Ok
}

/**
 * Lexes run's text on L, in a protected run, appending to run.out what it read and how it ended. Frees the token
 * buffer and leaves L's top as it was.
 *
 * @return The status: LUA_OK, LUA_ERRSYNTAX or LUA_ERRMEM.
 */
lex_run :: fn(L : ptr[mut lua_State], run : LexRunHandle) -> TStatus {
    luaZ_init(L, &run.z, read_lexpieces, cast[rawptr](run))
    luaZ_initbuffer(L, &run.buff)
    run.out = strings.make_builder()
    oldtop := L.top.p
    entered := enter_core(L) // the lexer leaves the core to read (luaZ_fill), which the test build checks
    status := luaD_rawrunprotected(L, lex_body, cast[rawptr](run))
    leave_core(L, entered)
    if status == LUA_ERRSYNTAX {
        strings.builder_append(&run.out, "error ")
        strings.builder_append(&run.out, parse_message(L))
    }
    else if status == LUA_ERRMEM {
        strings.builder_append(&run.out, "memory error")
    }
    L.top.p = oldtop
    luaM_freearray(L, run.buff.buffer)
    run.buff.buffer = lua_view[u8](null, 0)
    run.buff.buffsize = 0
    return status
}

/** A new LexRun over text, given in one piece. */
new_lexrun :: fn(text #escaping : string) -> LexRunHandle {
    run := cast[LexRunHandle](runtime.new(LexRun))
    run.pieces[0] = text
    run.npieces = 1
    return run
}

/** Frees run and its text. */
free_lexrun :: fn(run : LexRunHandle) {
    strings.free_builder(&run.out)
    runtime.free(cast[ptr[mut LexRun]](run))
}

/**
 * Lexes run on a new counted state, checks what it read is expected, then closes the state, checking it freed every
 * block, and frees run.
 */
expect_run :: fn(t : ptr[mut testing.T], run : LexRunHandle, expected : string, location := #caller_location) {
    counted := open_counted(0)
    L := counted.L or_else abort_state("no memory for a state")
    _ = lex_run(L, run)
    testing.expect_eq(t, strings.builder_string(&run.out), expected, "lexes as upstream", location)
    close_counted(t, counted, location)
    free_lexrun(run)
}

/** Lexes text, in one piece, expecting what it reads to be expected. */
expect_lex :: fn(t : ptr[mut testing.T], text #escaping : string, expected : string, location := #caller_location) {
    expect_run(t, new_lexrun(text), expected, location)
}

lexes_every_symbol #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    symbols :: "+ - * / % ^ # & ~ | << >> // == ~= <= >= < > = ( ) { } [ ] :: ; : , . .. ..."
    expect_lex(t, symbols, "@1 " + symbols + " <eof> ")
    // the longest symbol wins, with no spaces between
    expect_lex(
        t,
        "a<=b>>c~d..e...f//g::h<<i~=j==k>=l",
        "@1 <name:a> <= <name:b> >> <name:c> ~ <name:d> .. <name:e> ... <name:f> // <name:g> :: <name:h> << <name:i> ~= <name:j> == <name:k> >= <name:l> <eof> "
    )
    expect_lex(
        t,
        "a<b>c=d/e:f.g",
        "@1 <name:a> < <name:b> > <name:c> = <name:d> / <name:e> : <name:f> . <name:g> <eof> "
    )
    // a '-' not followed by another is a minus
    expect_lex(t, "a - -b", "@1 <name:a> - - <name:b> <eof> ")
    // a single byte that's no symbol is a token of its own, printable or not
    expect_lex(t, "@ $ ! ` ?", "@1 @ $ ! ` ? <eof> ")
    expect_lex(t, "\u{01}a\u{7F}", "@1 \\1 <name:a> \\127 <eof> ")
    // with LUA_UCID off, a byte past 127 isn't a letter
    expect_lex(t, "a\u{E9}", "@1 <name:a> \\195 \\169 <eof> ")
    expect_lex(t, "", "@1 <eof> ")
    return .Ok
}

lexes_reserved_words_and_names #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    words :: "and break do else elseif end false for function goto if in local nil not or repeat return then true until while"
    expect_lex(t, words, "@1 " + words + " <eof> ")
    if LUA_COMPAT_GLOBAL != 0 {
        // LUA_COMPAT_GLOBAL: "global" isn't reserved
        expect_lex(t, "global", "@1 <name:global> <eof> ")
    }
    else {
        // the test build's, without it: "global" is a reserved word
        expect_lex(t, "global", "@1 global <eof> ")
    }
    // a reserved word's case and its neighbors don't make it one
    expect_lex(
        t,
        "_ _x1 X9_y And endx _ENV do2",
        "@1 <name:_> <name:_x1> <name:X9_y> <name:And> <name:endx> <name:_ENV> <name:do2> <eof> "
    )
    // a space of each kind separates tokens: ' ', '\f', '\t', '\v'
    expect_lex(t, "a b\u{0C}c\td\u{0B}e", "@1 <name:a> <name:b> <name:c> <name:d> <name:e> <eof> ")
    return .Ok
}

lexes_integers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_lex(
        t,
        "3 345 0 007 0xff 0XBEBADA",
        "@1 <integer:3> <integer:345> <integer:0> <integer:7> <integer:255> <integer:12499674> <eof> "
    )
    // the largest integers; a decimal past them is a float, a hexadecimal wraps around
    expect_lex(
        t,
        "9223372036854775807 0x7fffffffffffffff 9223372036854775808 0xffffffffffffffff 0x10000000000000001",
        "@1 <integer:9223372036854775807> <integer:9223372036854775807> <number:9.2233720368547758e+18> <integer:-1> <integer:1> <eof> "
    )
    // a sign is read only after an exponent mark: '3-4' and '0xe+1' are three tokens
    expect_lex(t, "3-4 0xe+1", "@1 <integer:3> - <integer:4> <integer:14> + <integer:1> <eof> ")
    return .Ok
}

lexes_floats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_lex(
        t,
        "3.0 3.1416 314.16e-2 0.31416E1 34e1 .5 5. 3e+2 3E-2 1e308",
        "@1 <number:3> <number:3.1415999999999999> <number:3.1415999999999999> <number:3.1415999999999999> <number:340> <number:0.5> <number:5> <number:300> <number:0.029999999999999999> <number:1e+308> <eof> "
    )
    expect_lex(
        t,
        "0x0.1E 0xA23p-4 0X1.921FB54442D18P+1 0x.8 0x1P4 0xep1",
        "@1 <number:0.1171875> <number:162.1875> <number:3.1415926535897931> <number:0.5> <number:16> <number:28> <eof> "
    )
    // '..' after a numeral's digits is part of it, so malformed; with a space it's a concatenation
    expect_lex(t, "1 .. 2", "@1 <integer:1> .. <integer:2> <eof> ")
    return .Ok
}

reports_malformed_numbers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // each as the reference luac words it; the numeral is read on to where it stops looking like one
    expect_lex(t, "x = 3x", "@1 <name:x> = error test:1: malformed number near '3x'")
    expect_lex(t, "x = 0x", "@1 <name:x> = error test:1: malformed number near '0x'")
    expect_lex(t, "x = 1e", "@1 <name:x> = error test:1: malformed number near '1e'")
    expect_lex(t, "x = 1e+", "@1 <name:x> = error test:1: malformed number near '1e+'")
    expect_lex(t, "x = 3..2", "@1 <name:x> = error test:1: malformed number near '3..2'")
    expect_lex(t, "x = 1.2.3", "@1 <name:x> = error test:1: malformed number near '1.2.3'")
    expect_lex(t, "x = 0xep", "@1 <name:x> = error test:1: malformed number near '0xep'")
    expect_lex(t, "x = 0x1p", "@1 <name:x> = error test:1: malformed number near '0x1p'")
    expect_lex(t, "x = 3_", "@1 <name:x> = error test:1: malformed number near '3_'")
    expect_lex(t, "x = 0xg", "@1 <name:x> = error test:1: malformed number near '0xg'")
    // an exponent mark needs digits after it, a second exponent ends nothing, and "0x." has no digits
    expect_lex(t, "x = .5e", "@1 <name:x> = error test:1: malformed number near '.5e'")
    expect_lex(t, "x = 1e1e1", "@1 <name:x> = error test:1: malformed number near '1e1e1'")
    expect_lex(t, "x = 0x.p1", "@1 <name:x> = error test:1: malformed number near '0x.p1'")
    // a leading 0 isn't octal, and a hexadecimal numeral may end at its '.'
    expect_lex(t, "08 0x1.", "@1 <integer:8> <number:1> <eof> ")
    return .Ok
}

lexes_short_strings_and_escapes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_lex(t, "'' \"\" 'a\"b' \"a'b\"", "@1 <string:> <string:> <string:a\"b> <string:a'b> <eof> ")
    // each single-character escape
    expect_lex(t, "\"\\a\\b\\f\\n\\r\\t\\v\\\\\\\"\\'\"", "@1 <string:\\7\\8\\12\\10\\13\\9\\11\\92\"'> <eof> ")
    // hexadecimal and decimal escapes, a '\0' among them; a decimal escape takes at most 3 digits
    expect_lex(
        t,
        "'\\x41\\x7a\\x00' '\\65\\066\\0067' '\\255\\0'",
        "@1 <string:Az\\0> <string:AB\\67> <string:\\255\\0> <eof> "
    )
    // UTF-8 escapes, up to 2^31 - 1 in 6 bytes
    expect_lex(
        t,
        "'\\u{48}\\u{20AC}\\u{7FFFFFFF}\\u{000000041}'",
        "@1 <string:H\\226\\130\\172\\253\\191\\191\\191\\191\\191A> <eof> "
    )
    // '\z' skips spaces and line breaks, counting lines
    expect_lex(t, "'a\\z   \n\n  b' c", "@3 <string:ab> <name:c> <eof> ")
    expect_lex(t, "'a\\z'", "@1 <string:a> <eof> ")
    // a line break after '\' is a '\n', whichever pair it is
    expect_lex(
        t,
        "'a\\\nb' '\\\r\nc' '\\\n\rd' '\\\re'",
        "@2 <string:a\\10b> @3 <string:\\10c> @4 <string:\\10d> @5 <string:\\10e> <eof> "
    )
    return .Ok
}

reports_string_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // each as the reference luac words it: near the string as read so far, the offending character saved
    expect_lex(t, "x = \"abc", "@1 <name:x> = error test:1: unfinished string near <eof>")
    expect_lex(t, "x = \"abc\\", "@1 <name:x> = error test:1: unfinished string near <eof>")
    expect_lex(t, "x = \"abc\nd\"", "@1 <name:x> = error test:1: unfinished string near '\"abc'")
    expect_lex(t, "x = \"abc\rd\"", "@1 <name:x> = error test:1: unfinished string near '\"abc'")
    expect_lex(t, "x = \"\\q\"", "@1 <name:x> = error test:1: invalid escape sequence near '\"\\q'")
    expect_lex(t, "x = \"\\x4g\"", "@1 <name:x> = error test:1: hexadecimal digit expected near '\"\\x4g'")
    expect_lex(t, "x = \"\\xg\"", "@1 <name:x> = error test:1: hexadecimal digit expected near '\"\\xg'")
    expect_lex(t, "x = \"\\x", "@1 <name:x> = error test:1: hexadecimal digit expected near '\"\\x'")
    expect_lex(t, "x = \"\\256\"", "@1 <name:x> = error test:1: decimal escape too large near '\"\\256\"'")
    expect_lex(t, "x = \"\\9999\"", "@1 <name:x> = error test:1: decimal escape too large near '\"\\9999'")
    expect_lex(t, "\"\\u{80000000}\"", "error test:1: UTF-8 value too large near '\"\\u{80000000'")
    expect_lex(t, "x = \"\\u{AAAAAAAAA}\"", "@1 <name:x> = error test:1: UTF-8 value too large near '\"\\u{AAAAAAAA'")
    expect_lex(t, "x = \"\\u{12\"", "@1 <name:x> = error test:1: missing '}' near '\"\\u{12\"'")
    expect_lex(t, "x = \"\\u{7FFFFFF0", "@1 <name:x> = error test:1: missing '}' near '\"\\u{7FFFFFF0'")
    expect_lex(t, "x = \"\\u12\"", "@1 <name:x> = error test:1: missing '{' near '\"\\u1'")
    expect_lex(t, "x = \"\\u{}\"", "@1 <name:x> = error test:1: hexadecimal digit expected near '\"\\u{}'")
    // an escape cut short: by the string's end, by the text's end; '\z' skipping to the end leaves it unfinished
    expect_lex(t, "x = \"\\u{\"", "@1 <name:x> = error test:1: hexadecimal digit expected near '\"\\u{\"'")
    expect_lex(t, "x = '\\u", "@1 <name:x> = error test:1: missing '{' near ''\\u'")
    expect_lex(t, "x = 'abc\\z", "@1 <name:x> = error test:1: unfinished string near <eof>")
    // esccheck saves the character after the escape's digits before raising, so the quote ends past it
    expect_lex(t, "x = \"\\300a\"", "@1 <name:x> = error test:1: decimal escape too large near '\"\\300a'")
    return .Ok
}

/*
 * A '\0' byte is an ordinary character to the lexer, but upstream quotes a token's text with %s, which stops at it,
 * and token 0 is falsy to lexerror, which then names no token to be near.
 */
reads_nul_bytes_as_upstream #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_lex(t, "x = 'a\u{00}b\n", "@1 <name:x> = error test:1: unfinished string near ''a'")
    expect_lex(t, "x = 0x1p\u{00}", "@1 <name:x> = error test:1: malformed number near '0x1p'")
    expect_lex(
        t,
        "x = [==[a\u{00}b",
        "@1 <name:x> = error test:1: unfinished long string (starting at line 1) near <eof>"
    )
    // outside a token it's a token of its own, 0
    expect_lex(t, "x = 1\u{00}", "@1 <name:x> = <integer:1> \\0 <eof> ")
    expect_parse_error(t, "x = 1\u{00}", "test:1: unexpected symbol")?
    // a byte past 127 is a token too, named by its number ("\u{FF}" is UTF-8: C3 BF)
    expect_parse_error(t, "\u{FF}", "test:1: unexpected symbol near '<\\195>'")?
    return .Ok
}

lexes_long_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // levels must match; a first line break is skipped; each line break pair is read as one '\n'
    expect_lex(
        t,
        "[[abc]] [==[a]]b]=]c]==] [[\nskip]] [[\r\nskip2]] [[x\r\ny\n\rz]] [=[]=]",
        "@1 <string:abc> <string:a]]b]=]c> @2 <string:skip> @3 <string:skip2> @5 <string:x\\10y\\10z> <string:> <eof> "
    )
    // escapes aren't read in a long string
    expect_lex(t, "[[a\\nb]]", "@1 <string:a\\92nb> <eof> ")
    // a '[' with no long bracket after it is a '['
    expect_lex(t, "a[1] [ [", "@1 <name:a> [ <integer:1> ] [ [ <eof> ")
    expect_lex(t, "x = [=x", "@1 <name:x> = error test:1: invalid long string delimiter near '[='")
    expect_lex(t, "x = [==", "@1 <name:x> = error test:1: invalid long string delimiter near '[=='")
    expect_lex(t, "x = [[abc", "@1 <name:x> = error test:1: unfinished long string (starting at line 1) near <eof>")
    expect_lex(t, "x\n[[abc\n\n", "@1 <name:x> error test:4: unfinished long string (starting at line 2) near <eof>")
    return .Ok
}

skips_comments #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_lex(
        t,
        "a --short\nb --[[long\n]] c --[==[x]]\n]==] d --[ not long\ne --[=x\nf --\ng -- [[ x\nh --[[]]i",
        "@1 <name:a> @2 <name:b> @3 <name:c> @4 <name:d> @5 <name:e> @6 <name:f> @7 <name:g> @8 <name:h> <name:i> <eof> "
    )
    expect_lex(t, "x -- to the end", "@1 <name:x> <eof> ")
    expect_lex(t, "x --[[ to the end ]]", "@1 <name:x> <eof> ")
    // a long comment counts its line breaks, a "\r\n" as one
    expect_lex(t, "--[==[ \r\n\n ]==] x = ]", "@3 <name:x> = ] <eof> ")
    expect_lex(t, "\n--[==[abc", "error test:2: unfinished long comment (starting at line 2) near <eof>")
    expect_lex(
        t,
        "x --[[ a\n]=] ]==]",
        "@1 <name:x> error test:2: unfinished long comment (starting at line 1) near <eof>"
    )
    return .Ok
}

counts_every_line_break #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // '\n', '\r', '\r\n' and '\n\r' are one break each; '\n\n' and '\r\r' are two
    expect_lex(
        t,
        "a\nb\rc\r\nd\n\re\n\nf\r\rg\n\r\nh",
        "@1 <name:a> @2 <name:b> @3 <name:c> @4 <name:d> @5 <name:e> @7 <name:f> @9 <name:g> @11 <name:h> <eof> "
    )
    expect_lex(t, "a\n", "@1 <name:a> @2 <eof> ")
    // a pair split between two of the reader's blocks is still one break
    run := new_lexrun("a\r")
    run.pieces[1] = "\nb\n"
    run.pieces[2] = "\rc"
    run.npieces = 3
    expect_run(t, run, "@1 <name:a> @2 <name:b> @3 <name:c> <eof> ")
    return .Ok
}

reports_too_many_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // the line counter reaching INT_MAX is an error, with no token to be near
    run := new_lexrun("a\nb")
    run.firstline = INT_MAX - 1
    expect_run(t, run, "@2147483646 <name:a> error test:2147483647: chunk has too many lines")
    return .Ok
}

reads_ahead_with_lookahead #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    /*
     * luaX_lookahead reads the next token, which luaX_next then takes rather than reading another; the line is
     * where the reading has got to, past the token looked ahead at
     */
    run := new_lexrun("a = 'b'\nc")
    run.lookahead = true
    expect_run(t, run, "@1 <name:a> ?= = ?<string:b> <string:b> ?<name:c> @2 <name:c> ?<eof> <eof> ")
    return .Ok
}

reports_syntax_errors_near_each_token #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // luaX_syntaxerror after one token: a name, string or numeral as it was read, quoted; others by luaX_token2str
    cases :: string.["abc", "'str'", "[==[ab]==]", "3.50", "0x10", "+", "end", "...", "", "\u{01}", "<eof>"]
    expected :: string.[
        "@1 <name:abc> error test:1: oops near 'abc'",
        "@1 <string:str> error test:1: oops near ''str''",
        "@1 <string:ab> error test:1: oops near '[==[ab]==]'",
        "@1 <number:3.5> error test:1: oops near '3.50'",
        "@1 <integer:16> error test:1: oops near '0x10'",
        "@1 + error test:1: oops near '+'",
        "@1 end error test:1: oops near 'end'",
        "@1 ... error test:1: oops near '...'",
        "@1 <eof> error test:1: oops near <eof>",
        "@1 \\1 error test:1: oops near '<\\1>'",
        "@1 < error test:1: oops near '<'"
    ]
    for i in 0..<cases.count {
        run := new_lexrun(cases[i])
        run.errorafter = 1
        expect_run(t, run, expected[i])
    }
    return .Ok
}

anchors_one_string_per_contents #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // a name, a short string and a long one with the same contents are the same TString; long ones too
    long :: "0123456789012345678901234567890123456789012345678901234567890123456789"
    run := new_lexrun("x 'x' [[x]] y '" + long + "' [[" + long + "]]")
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    testing.expect_eq(t, lex_run(L, run), cast[TStatus](LUA_OK), "lexes")
    testing.expect_eq(t, run.nstrs, 6, "six strings")
    testing.expect(t, run.strs[0] == run.strs[1] && run.strs[1] == run.strs[2], "one TString for x")
    testing.expect(t, run.strs[3] != run.strs[0], "another for y")
    testing.expect(t, run.strs[4] == run.strs[5], "one for the long contents, a long string")
    ts := bit_cast[ptr[mut TString]](run.strs[4])
    testing.expect(t, !strisshr(ts), "which is a long string")
    close_counted(t, counted)
    free_lexrun(run)
    return .Ok
}

grows_the_token_buffer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // from LUA_MINBUFFER bytes, by half each time, for a long name and a long string
    name :: "n123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789"
    expect_lex(t, name + " '" + name + name + "'", "@1 <name:" + name + "> <string:" + name + name + "> <eof> ")
    return .Ok
}

/*
 * Upstream: every allocation the lexer makes can fail, raising LUA_ERRMEM, which the protected run catches; whatever
 * it had made is freed with the state.
 */
fails_cleanly_at_each_allocation_while_lexing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    long :: "0123456789012345678901234567890123456789012345678901234567890123456789"
    text :: "local name = [[" + long + "]] .. 'short' .. other -- done"
    succeeded := false
    failures := 0
    for k in 1..=200 {
        counted := open_counted(0)
        L := testing.require_some(t, counted.L, "a state")?
        stop_emergency_gc(L) // the one failure is final
        counted.failing.fail_at = counted.failing.allocations + cast[u64](k)
        run := new_lexrun(text)
        status := lex_run(L, run)
        if counted.failing.failed {
            testing.expect_eq(t, status, cast[TStatus](LUA_ERRMEM), "a failed allocation is a memory error")
            failures += 1
        }
        else {
            testing.expect_eq(t, status, cast[TStatus](LUA_OK), "with every allocation it wants, it lexes")
            succeeded = true
        }
        close_counted(t, counted)
        free_lexrun(run)
        if succeeded {
            break
        }
    }
    testing.expect(t, succeeded, "lexing ends within 200 allocations")
    testing.expect_gt(t, failures, 5, "the anchor table, the buffer and the strings each take allocations that fail")
    return .Ok
}

/*
 * The reader may give the text in blocks of any size, and the lexer reads across a block's end with zgetc wherever it
 * is: so a text read in two pieces, split at every byte, or in three, with a one-byte piece at every byte, lexes as it
 * does in one, inside every token, escape, line break pair and comment.
 */
lexes_the_same_split_at_every_byte #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    texts :: string.[
        "a = [==[x\r\ny]==] .. '\\u{20AC}\\x41\\65\\z  \n b' --[[c\r\n]] 0x1.8p+1 3e-2 ... :: ~= // >>",
        "x = '\\u{80000000}'",
        "x = 1e+",
        "a\n\rb\r\nc"
    ]
    for text in texts {
        whole := new_lexrun(text)
        counted := open_counted(0)
        L := testing.require_some(t, counted.L, "a state")?
        _ = lex_run(L, whole)
        expected := strings.clone(strings.builder_string(&whole.out)) or_else abort_state("no memory")
        defer strings.free_string(expected)
        close_counted(t, counted)
        free_lexrun(whole)
        bytes :: string_bytes(text)
        for k in 1..<bytes.count {
            run := new_lexrun(bytes_string(bytes[..<k]))
            run.pieces[1] = bytes_string(bytes[k..])
            run.npieces = 2
            expect_run(t, run, expected)
            if k + 1 < bytes.count {
                run3 := new_lexrun(bytes_string(bytes[..<k]))
                run3.pieces[1] = bytes_string(bytes[k..<k + 1])
                run3.pieces[2] = bytes_string(bytes[k + 1..])
                run3.npieces = 3
                expect_run(t, run3, expected)
            }
        }
    }
    return .Ok
}

/*
 * Raising a syntax error allocates too: lexerror's message, luaG_addinfo's "chunk:line:" prefix, the token's text. A
 * failure there must give LUA_ERRMEM, not a half-made message, and leak nothing: each allocation of a failing parse
 * fails in turn, and the parse ends with ERRMEM or the syntax error, every block freed.
 */
fails_cleanly_at_each_allocation_while_raising #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    texts :: string.["local function f() x = 'abc\\q' end", "local function f() do x = = end end", "x = 3x"]
    messages :: string.[
        "test:1: invalid escape sequence near ''abc\\q'",
        "test:1: unexpected symbol near '='",
        "test:1: malformed number near '3x'"
    ]
    for i in 0..<texts.count {
        counted := open_counted(0)
        L := testing.require_some(t, counted.L, "a state")?
        opened := counted.failing.allocations
        testing.expect_eq(t, parse_chunk(L, texts[i], TEST_CHUNK), cast[TStatus](LUA_ERRSYNTAX), "fails")
        testing.expect_eq(t, parse_message(L), messages[i], "message")
        total := counted.failing.allocations
        close_counted(t, counted)
        for fail_at in (opened + 1)..=total {
            failing := open_counted(fail_at)
            Lf := testing.require_some(t, failing.L, "a state")?
            status := parse_chunk(Lf, texts[i], TEST_CHUNK)
            if status == LUA_ERRMEM {
                testing.expect_eq(t, parse_message(Lf), "not enough memory", "memory message")
            }
            else {
                testing.expect_eq(t, status, cast[TStatus](LUA_ERRSYNTAX), "else the syntax error")
                testing.expect_eq(t, parse_message(Lf), messages[i], "its message")
            }
            close_counted(t, failing)
        }
    }
    return .Ok
}
