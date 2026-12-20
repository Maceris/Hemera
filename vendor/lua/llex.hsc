package lua

/*
 * llex.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lexical Analyzer
 *
 * Upstream's LexState fields z, buff, L and h are pointers it assumes set; they're optionals here, and each function
 * unwraps the ones it reads with bit_cast, as upstream assumes them set: luaX_setinput sets z and L, luaY_parser buff,
 * dyd and h.
 */

/** Whether all of llex.c is ported. */
LLEX_PORTED :: true

/** Semantics information. */
SemInfo :: struct #union {
    r : lua_Number,
    i : lua_Integer,
    ts : ptr[mut TString]?,
}

Token :: struct {
    token : i32,
    seminfo : SemInfo,
}

/**
 * State of the scanner plus state of the parser when shared by all functions.
 *
 * Upstream: luaY_parser's local; on the heap here, as its FuncStates are, which keep it (README, Parser Frames). z,
 * buff and dyd point into f_parser's SParser, on the heap too.
 */
LexState :: struct {
    current    : i32, // current character (charint)
    linenumber : i32, // input line counter
    lastline   : i32, // line of last token 'consumed'
    t          : Token, // current token
    lookahead  : Token, // look ahead token
    fs         : ptr[mut FuncState]?, // current function (parser)
    L          : ptr[mut lua_State]?,
    z          : ptr[mut ZIO]?, // input stream
    buff       : ptr[mut Mbuffer]?, // buffer for tokens
    h          : ptr[mut Table]?, // to avoid collection/reuse strings
    dyd        : ptr[mut Dyndata]?, // dynamic structures used by the parser
    source     : ptr[mut TString]?, // current source name
    envn       : ptr[mut TString]?, // environment variable name
    brkn       : ptr[mut TString]?, // "break" name (used as a label)
    glbn       : ptr[mut TString]?, // "global" name (when not a reserved word)
}

TK_AND      :: 256
TK_BREAK    :: 257
TK_DO       :: 258
TK_ELSE     :: 259
TK_ELSEIF   :: 260
TK_END      :: 261
TK_FALSE    :: 262
TK_FOR      :: 263
TK_FUNCTION :: 264
TK_GLOBAL   :: 265
TK_GOTO     :: 266
TK_IF       :: 267
TK_IN       :: 268
TK_LOCAL    :: 269
TK_NIL      :: 270
TK_NOT      :: 271
TK_OR       :: 272
TK_REPEAT   :: 273
TK_RETURN   :: 274
TK_THEN     :: 275
TK_TRUE     :: 276
TK_UNTIL    :: 277
TK_WHILE    :: 278
TK_IDIV     :: 279
TK_CONCAT   :: 280
TK_DOTS     :: 281
TK_EQ       :: 282
TK_GE       :: 283
TK_LE       :: 284
TK_NE       :: 285
TK_SHL      :: 286
TK_SHR      :: 287
TK_DBCOLON  :: 288
TK_EOS      :: 289
TK_FLT      :: 290
TK_INT      :: 291
TK_NAME     :: 292
TK_STRING   :: 293

/** The first token past the single characters: reserved words' and other tokens' numbers start here. */
FIRST_RESERVED :: 255 + 1

/** The name of the upvalue holding a chunk's environment. */
LUA_ENV :: "_ENV"

/** How many reserved words there are: the tokens from TK_AND to TK_WHILE. */
NUM_RESERVED :: TK_WHILE - FIRST_RESERVED + 1

/**
 * Reads the stream's next character into ls.current: a byte, 0 to 255, or EOZ at its end (next).
 *
 * @return Raises what the reader raises.
 */
next :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    ls.current = zgetc(bit_cast[ptr[mut ZIO]](ls.z))?
    return .Ok
}

/* minimum size for string buffer */
/** The token buffer's size when a parse starts (luaX_setinput), in bytes. */
LUA_MINBUFFER :: 32

/** Whether ls.current is '\n' or '\r', either of which starts a line break (currIsNewline). */
currIsNewline :: fn(ls : ptr[LexState]) -> bool {
    return ls.current == cast[i32]('\n') || ls.current == cast[i32]('\r')
}

/* ORDER RESERVED */

/** Each token's text, from FIRST_RESERVED on: the reserved words first, then the other tokens. */
luaX_tokens :: string.[
    "and", "break", "do", "else", "elseif",
    "end", "false", "for", "function", "global", "goto", "if",
    "in", "local", "nil", "not", "or", "repeat",
    "return", "then", "true", "until", "while",
    "//", "..", "...", "==", ">=", "<=", "~=",
    "<<", ">>", "::", "<eof>",
    "<number>", "<integer>", "<name>", "<string>"
]

/**
 * Saves ls.current in the token buffer and reads the next character (save_and_next).
 *
 * @return Raises "lexical element too long", a memory error, or what the reader raises.
 */
save_and_next :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    save(ls, ls.current)?
    return next(ls)
}

/**
 * Appends byte c to the token buffer, growing it by half when it's full.
 *
 * @param c A byte, 0 to 255; only its low 8 bits are kept, as upstream's cast_char.
 * @return Raises "lexical element too long" (a syntax error) when the buffer would pass MAX_SIZE/1.5 bytes, or a
 *     memory error.
 */
save :: fn(ls : ptr[mut LexState], c : i32) -> Result[void, Thrown] {
    b := bit_cast[ptr[mut Mbuffer]](ls.buff)
    if luaZ_bufflen(b) + 1 > luaZ_sizebuffer(b) {
        newsize := luaZ_sizebuffer(b) // get old size
        if newsize >= (MAX_SIZE / 3 * 2) {
            // larger than MAX_SIZE/1.5 ?
            return .Error(lexerror(ls, "lexical element too long", 0))
        }
        newsize += (newsize >> 1) // new size is 1.5 times the old one
        luaZ_resizebuffer(bit_cast[ptr[mut lua_State]](ls.L), b, newsize)?
    }
    at := luaZ_bufflen(b)
    if at >= b.buffer.count {
        // Bounds: the buffer was grown above, from luaX_setinput's LUA_MINBUFFER bytes
        abort_state("save: past the token buffer")
    }
    b.buffer[at] = cast[u8](c & 0xFF)
    b.n += 1
    return .Ok
}

/**
 * count bytes of the token buffer from first, as text over the same memory: what upstream reads at
 * luaZ_buffer(ls->buff) + first. The text lasts till the buffer next grows.
 *
 * @param first Where the text starts, in bytes from the buffer's start.
 * @param count The text's length, in bytes; first + count must be at most luaZ_bufflen.
 */
tokentext :: fn(ls : ptr[LexState], first : usize, count : usize) -> string {
    b := bit_cast[ptr[mut Mbuffer]](ls.buff)
    bytes := luaZ_buffer(b)
    end := first + count
    if end < first || end > luaZ_bufflen(b) || end > bytes.count {
        // Bounds: callers read only bytes saved in the buffer
        abort_state("tokentext: past the token buffer's bytes in use")
    }
    return bytes_string(bytes[first..<end])
}

/**
 * Interns LUA_ENV's name and the reserved words, fixed so they're never collected, each reserved word's extra its
 * token's number from 1 (isreserved).
 *
 * @return Raises a memory error.
 */
luaX_init :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    e := luaS_newliteral(L, LUA_ENV)? // create env name
    luaC_fix(L, obj2gco(e)) // never collect this name
    for i in 0..<NUM_RESERVED {
        ts := luaS_new(L, luaX_tokens[i])?
        luaC_fix(L, obj2gco(ts)) // reserved words are never collected
        ts.extra = cast[lu_byte](i + 1) // reserved word
    }
    return .Ok
}

/**
 * A token's text for messages: a single-byte token quoted ('+'), or as '<\N>' when it isn't printable; a reserved
 * word or symbol quoted ('end', '..'); the others' names as they are, unquoted: <eof>, <number>, <integer>, <name>,
 * <string>.
 *
 * @param token A character, 0 to 255, or one of the TK_ tokens.
 * @return The text: pushed on L's stack when quoted, else a constant. Raises a memory error.
 */
luaX_token2str :: fn(ls : ptr[mut LexState], token : i32) -> Result[string, Thrown] {
    L := bit_cast[ptr[mut lua_State]](ls.L)
    if token < FIRST_RESERVED {
        // single-byte symbols?
        if lisprint(token) {
            return luaO_pushfstring(L, "'%c'", token)
        }
        else {
            // control character
            return luaO_pushfstring(L, "'<\\%d>'", token)
        }
    }
    else {
        at := cast[usize](token - FIRST_RESERVED)
        if at >= luaX_tokens.count {
            // Bounds: a token is a character or one of the TK_ tokens, each with its text
            abort_state("luaX_token2str: not a token")
        }
        s := luaX_tokens[at]
        if token < TK_EOS {
            // fixed format (symbols and reserved words)?
            return luaO_pushfstring(L, "'%s'", s)
        }
        else {
            // names, strings, and numerals
            return .Ok(s)
        }
    }
}

/**
 * A token's text for an error message: a name, string or numeral as the token buffer holds it, quoted, up to its
 * first '\0' (so a string's opening delimiter is in it, and what was read of it); any other token as
 * luaX_token2str gives it.
 *
 * @return The text, pushed on L's stack (or a constant). Raises a memory error.
 */
txtToken :: fn(ls : ptr[mut LexState], token : i32) -> Result[string, Thrown] {
    // Upstream: a switch on TK_ constants
    if token == TK_NAME || token == TK_STRING || token == TK_FLT || token == TK_INT {
        save(ls, 0)?
        b := bit_cast[ptr[mut Mbuffer]](ls.buff)
        return luaO_pushfstring(bit_cast[ptr[mut lua_State]](ls.L), "'%s'", tokentext(ls, 0, luaZ_bufflen(b)))
    }
    else {
        return luaX_token2str(ls, token)
    }
}

/**
 * Raises a syntax error: msg with "source:line: " before it (luaG_addinfo, at ls.linenumber), and " near TOKEN"
 * after it when token isn't 0, pushed on L's stack.
 *
 * @param token The token the error is near (txtToken), or 0 for none.
 * @return The raise, LUA_ERRSYNTAX; or a memory error, should building the message need memory there's none of.
 */
lexerror :: fn(ls : ptr[mut LexState], msg : string, token : i32) -> Thrown {
    L := bit_cast[ptr[mut lua_State]](ls.L)
    full := msg
    match luaG_addinfo(L, msg, ls.source, ls.linenumber) {
        case Ok(added) => full = added
        case Error(thrown) => return thrown
    }
    if token != 0 {
        near := ""
        match txtToken(ls, token) {
            case Ok(text) => near = text
            case Error(thrown) => return thrown
        }
        match luaO_pushfstring(L, "%s near %s", full, near) {
            case Ok(pushed) => {}
            case Error(thrown) => return thrown
        }
    }
    return luaD_throw(L, LUA_ERRSYNTAX)
}

/**
 * Raises a syntax error, msg near the current token (lexerror).
 *
 * @return The raise, LUA_ERRSYNTAX, or a memory error.
 */
luaX_syntaxerror :: fn(ls : ptr[mut LexState], msg : string) -> Thrown {
    return lexerror(ls, msg, ls.t.token)
}

/*
 ** Anchors a string in scanner's table so that it will not be collected
 ** until the end of the compilation; by that time it should be anchored
 ** somewhere. It also internalizes long strings, ensuring there is only
 ** one copy of each unique string.
 */
/**
 * The string in ls.h equal to ts, or ts itself, put there (as key and value) when there's none. L's stack must have a
 * free slot, as upstream assumes.
 *
 * @return The string to use: always the same one for the same contents, in one parse. Raises a memory error.
 */
anchorstr :: fn(ls : ptr[mut LexState], ts #escaping : ptr[mut TString]) -> Result[ptr[mut TString], Thrown] {
    L := bit_cast[ptr[mut lua_State]](ls.L)
    h := bit_cast[ptr[mut Table]](ls.h)
    oldts : TValue
    tag := luaH_getstr(h, ts, &oldts)
    if !tagisempty(tag) {
        // string already present?
        return .Ok(tsvalue(&oldts)) // use stored value
    }
    else {
        // create a new entry
        stv := s2v(L, L.top.p) // reserve stack space for string
        L.top.p += 1
        setsvalue(L, stv, ts) // push (anchor) the string on the stack
        luaH_set(L, h, stv, stv)? // t[string] = string
        // table is not a metatable, so it does not need to invalidate cache
        luaC_checkGC(L)?
        L.top.p -= 1 // remove string from stack
        return .Ok(ts)
    }
}

/*
 ** Creates a new string and anchors it in scanner's table.
 */
/**
 * The string of str's first l bytes, made and anchored in ls.h (anchorstr): the same one for the same contents, in
 * one parse.
 *
 * @param str At least l bytes; '\0's are bytes like any other.
 * @return The string. Raises a memory error, or "string length overflow" past MAX_SIZE.
 */
luaX_newstring :: fn(ls : ptr[mut LexState], str : string, l : usize) -> Result[ptr[mut TString], Thrown] {
    return anchorstr(ls, luaS_newlstr(bit_cast[ptr[mut lua_State]](ls.L), str, l)?)
}

/*
 ** increment line number and skips newline sequence (any of
 ** \n, \r, \n\r, or \r\n)
 */
/**
 * Skips the line break at ls.current, which must be '\n' or '\r' (with the other after it, when it's the other), and
 * counts a line.
 *
 * @return Raises "chunk has too many lines" at INT_MAX lines, or what the reader raises.
 */
inclinenumber :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    old := ls.current
    lua_assert(currIsNewline(ls))
    next(ls)? // skip '\n' or '\r'
    if currIsNewline(ls) && ls.current != old {
        next(ls)? // skip '\n\r' or '\r\n'
    }
    ls.linenumber += 1
    if ls.linenumber >= 0x7FFF_FFFF {
        // Upstream: INT_MAX
        return .Error(lexerror(ls, "chunk has too many lines", 0))
    }
    return .Ok
}

/**
 * Starts ls reading z, whose first character, already read, is firstchar: line 1, no token yet, no function, and the
 * token buffer (ls.buff, which the caller sets) LUA_MINBUFFER bytes. In compatibility mode (LUA_COMPAT_GLOBAL),
 * "global" stops being a reserved word, in the whole state.
 *
 * @param L The thread parsing; ls keeps it, as a handle.
 * @param z The stream; ls keeps it, so it must last as long as the parse.
 * @param source The chunk's name, for messages; ls keeps it.
 * @param firstchar A byte, 0 to 255, or EOZ.
 * @return Raises a memory error.
 */
luaX_setinput :: fn(
    L : ptr[mut lua_State],
    ls : ptr[mut LexState],
    z #escaping : ptr[mut ZIO],
    source #escaping : ptr[mut TString],
    firstchar : i32
) -> Result[void, Thrown] {
    ls.t.token = 0
    ls.L = cast[ptr[mut lua_State]](onheap(L))
    ls.current = firstchar
    ls.lookahead.token = TK_EOS // no look-ahead token
    ls.z = z
    ls.fs = null
    ls.linenumber = 1
    ls.lastline = 1
    ls.source = source
    /*
     * all three strings here ("_ENV", "break", "global") were fixed,
     * so they cannot be collected
     */
    ls.envn = luaS_newliteral(L, LUA_ENV)? // get env string
    ls.brkn = luaS_newliteral(L, "break")? // get "break" string
    if LUA_COMPAT_GLOBAL != 0 {
        // compatibility mode: "global" is not a reserved word
        glbn := luaS_newliteral(L, "global")? // get "global" string
        glbn.extra = 0 // mark it as not reserved
        ls.glbn = glbn
    }
    luaZ_resizebuffer(L, bit_cast[ptr[mut Mbuffer]](ls.buff), LUA_MINBUFFER)? // initialize buffer
    return .Ok
}

/*
 ** =======================================================
 ** LEXICAL ANALYZER
 ** =======================================================
 */

/**
 * Skips ls.current when it's c.
 *
 * @param c A byte, 0 to 255.
 * @return 1 when it was c, and was skipped (not saved); 0 when it wasn't. Raises what the reader raises.
 */
check_next1 :: fn(ls : ptr[mut LexState], c : i32) -> Result[i32, Thrown] {
    if ls.current == c {
        next(ls)?
        return .Ok(1)
    }
    else {
        return .Ok(0)
    }
}

/*
 ** Check whether current char is in set 'set' (with two chars) and
 ** saves it
 */
/**
 * Saves and skips ls.current when it's one of set's two bytes.
 *
 * @param set Two bytes.
 * @return 1 when it was, 0 when not. Raises as save_and_next.
 */
check_next2 :: fn(ls : ptr[mut LexState], set : string) -> Result[i32, Thrown] {
    lua_assert(set.count == 2) // Upstream: set[2] == '\0'
    if ls.current == cstr_at(set, 0) || ls.current == cstr_at(set, 1) {
        save_and_next(ls)?
        return .Ok(1)
    }
    else {
        return .Ok(0)
    }
}

/* LUA_NUMBER */
/*
 ** This function is quite liberal in what it accepts, as 'luaO_str2num'
 ** will reject ill-formed numerals. Roughly, it accepts the following
 ** pattern:
 **
 **   %d(%x|%.|([Ee][+-]?))* | 0[Xx](%x|%.|([Pp][+-]?))*
 **
 ** The only tricky part is to accept [+-] only after a valid exponent
 ** mark, to avoid reading '3-4' or '0xe+1' as a single number.
 **
 ** The caller might have already read an initial dot.
 */
/**
 * Reads a numeral starting at ls.current, a digit, into the token buffer (after the '.' a caller saved, if any), and
 * converts it (luaO_str2num) into seminfo.
 *
 * @return TK_INT with seminfo.i, or TK_FLT with seminfo.r. Raises "malformed number near 'TEXT'" when the text
 *     isn't a numeral (or touches a letter), "lexical element too long", or what the reader raises.
 */
read_numeral :: fn(ls : ptr[mut LexState], seminfo : ptr[mut SemInfo]) -> Result[i32, Thrown] {
    obj : TValue
    expo := "Ee"
    first := ls.current
    lua_assert(lisdigit(ls.current))
    save_and_next(ls)?
    if first == cast[i32]('0') && check_next2(ls, "xX")? != 0 {
        // hexadecimal?
        expo = "Pp"
    }
    loop {
        if check_next2(ls, expo)? != 0 {
            // exponent mark?
            _ = check_next2(ls, "-+")? // optional exponent sign
        }
        else if lisxdigit(ls.current) || ls.current == cast[i32]('.') {
            // '%x|%.'
            save_and_next(ls)?
        }
        else {
            break
        }
    }
    if lislalpha(ls.current) {
        // is numeral touching a letter?
        save_and_next(ls)? // force an error
    }
    save(ls, 0)?
    b := bit_cast[ptr[mut Mbuffer]](ls.buff)
    if luaO_str2num(tokentext(ls, 0, luaZ_bufflen(b)), &obj) == 0 {
        // format error?
        return .Error(lexerror(ls, "malformed number", TK_FLT))
    }
    if ttisinteger(&obj) {
        seminfo.i = ivalue(&obj)
        return .Ok(TK_INT)
    }
    else {
        lua_assert(ttisfloat(&obj))
        seminfo.r = fltvalue(&obj)
        return .Ok(TK_FLT)
    }
}

/*
 ** read a sequence '[=*[' or ']=*]', leaving the last bracket. If
 ** sequence is well formed, return its number of '='s + 2; otherwise,
 ** return 1 if it is a single bracket (no '='s and no 2nd bracket);
 ** otherwise (an unfinished '[==...') return 0.
 */
/**
 * Reads a long bracket's '[' or ']' (ls.current) and the '='s after it, saving them; see above for the result.
 *
 * @return Raises as save_and_next.
 */
skip_sep :: fn(ls : ptr[mut LexState]) -> Result[usize, Thrown] {
    count : usize = 0
    s := ls.current
    lua_assert(s == cast[i32]('[') || s == cast[i32](']'))
    save_and_next(ls)?
    loop {
        if ls.current != cast[i32]('=') {
            break
        }
        save_and_next(ls)?
        count += 1
    }
    return .Ok(if ls.current == s { count + 2 } else if count == 0 { 1 } else { 0 })
}

/**
 * Reads a long string or comment, from its opening bracket's second '[' (ls.current) to its closing bracket, whose
 * level sep (skip_sep) is the opening one's. A line break is read as '\n', and one right after the opening bracket is
 * skipped.
 *
 * @param seminfo Where the string goes; null for a comment, which isn't kept.
 * @return Raises "unfinished long string (starting at line N)" or "... comment ..." near <eof> at the stream's end,
 *     "chunk has too many lines", "lexical element too long", a memory error, or what the reader raises.
 */
// Upstream: seminfo is NULL for a comment; an optional here
read_long_string :: fn(ls : ptr[mut LexState], seminfo : ptr[mut SemInfo]?, sep : usize) -> Result[void, Thrown] {
    line := ls.linenumber // initial line (for error message)
    b := bit_cast[ptr[mut Mbuffer]](ls.buff)
    save_and_next(ls)? // skip 2nd '['
    if currIsNewline(ls) {
        // string starts with a newline?
        inclinenumber(ls)? // skip it
    }
    loop {
        if ls.current == EOZ {
            // error; Upstream: case EOZ, in the switch, which can't take a named constant
            what := if seminfo is_some { "string" } else { "comment" }
            msg := luaO_pushfstring(
                bit_cast[ptr[mut lua_State]](ls.L),
                "unfinished long %s (starting at line %d)",
                what,
                line
            )?
            return .Error(lexerror(ls, msg, TK_EOS))
        }
        ch := cast[char](ls.current) // Upstream: switch (ls->current)
        switch ch {
            case ']':
                if skip_sep(ls)? == sep {
                    save_and_next(ls)? // skip 2nd ']'
                    break 2 // Upstream: goto endloop
                }
            case '\n', '\r':
                save(ls, cast[i32]('\n'))?
                inclinenumber(ls)?
                if seminfo is_none {
                    luaZ_resetbuffer(b) // avoid wasting space
                }
            case _:
                if seminfo is_some {
                    save_and_next(ls)?
                }
                else {
                    next(ls)?
                }
        }
    }
    // endloop:
    if seminfo is_some {
        info := bit_cast[ptr[mut SemInfo]](seminfo)
        len := luaZ_bufflen(b) - 2 * sep
        info.ts = luaX_newstring(ls, tokentext(ls, sep, len), len)?
    }
    return .Ok
}

/**
 * Raises msg near the string read so far (TK_STRING) unless c holds, with ls.current saved first so the message
 * shows it (unless it's the stream's end).
 *
 * @param c The condition: a raise when false.
 * @return Raises the syntax error, or as save_and_next.
 */
// Upstream: c is an int; a bool here
esccheck :: fn(ls : ptr[mut LexState], c : bool, msg : string) -> Result[void, Thrown] {
    if !c {
        if ls.current != EOZ {
            save_and_next(ls)? // add current to buffer for error message
        }
        return .Error(lexerror(ls, msg, TK_STRING))
    }
    return .Ok
}

/**
 * Saves and skips ls.current, then reads ls.current as a hexadecimal digit, without skipping it.
 *
 * @return Its value, 0 to 15. Raises "hexadecimal digit expected" when it isn't one, or as save_and_next.
 */
gethexa :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    save_and_next(ls)?
    esccheck(ls, lisxdigit(ls.current), "hexadecimal digit expected")?
    return .Ok(cast[i32](luaO_hexavalue(ls.current)))
}

/**
 * Reads the two hexadecimal digits of a '\xXX' escape, ls.current at the 'x', leaving ls.current at the second digit
 * and the buffer as it was before the 'x'.
 *
 * @return The byte, 0 to 255. Raises as gethexa.
 */
readhexaesc :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    r := gethexa(ls)?
    r = (r << 4) + gethexa(ls)?
    luaZ_buffremove(bit_cast[ptr[mut Mbuffer]](ls.buff), 2) // remove saved chars from buffer
    return .Ok(r)
}

/*
 ** When reading a UTF-8 escape sequence, save everything to the buffer
 ** for error reporting in case of errors; 'i' counts the number of
 ** saved characters, so that they can be removed if case of success.
 */
/**
 * Reads a '\u{XXX}' escape, ls.current at the 'u', past its '}', removing it and the '\\' before it from the buffer.
 *
 * @return The code point, at most 0x7FFFFFFF. Raises "missing '{'", "hexadecimal digit expected", "UTF-8 value too
 *     large", "missing '}'", or as save_and_next.
 */
readutf8esc :: fn(ls : ptr[mut LexState]) -> Result[l_uint32, Thrown] {
    r : l_uint32
    i := 4 // number of chars to be removed: start with #"\u{X"
    save_and_next(ls)? // skip 'u'
    esccheck(ls, ls.current == cast[i32]('{'), "missing '{'")?
    r = cast[l_uint32](gethexa(ls)?) // must have at least one digit
    loop {
        save_and_next(ls)?
        if !lisxdigit(ls.current) {
            break
        }
        i += 1
        esccheck(ls, r <= (0x7FFF_FFFF >> 4), "UTF-8 value too large")?
        r = (r << 4) + cast[l_uint32](luaO_hexavalue(ls.current))
    }
    esccheck(ls, ls.current == cast[i32]('}'), "missing '}'")?
    next(ls)? // skip '}'
    luaZ_buffremove(bit_cast[ptr[mut Mbuffer]](ls.buff), cast[usize](i)) // remove saved chars from buffer
    return .Ok(r)
}

/**
 * Reads a '\u{XXX}' escape (readutf8esc) and saves its UTF-8 sequence, 1 to 6 bytes, in its place.
 *
 * @return Raises as readutf8esc and save.
 */
utf8esc :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    buff : u8[UTF8BUFFSZ]
    n := luaO_utf8esc(buff, readutf8esc(ls)?)
    loop {
        if n <= 0 {
            break
        }
        at := UTF8BUFFSZ - cast[usize](n)
        if at >= UTF8BUFFSZ {
            // Bounds: luaO_utf8esc gives 1 to 6 bytes
            abort_state("utf8esc: a sequence longer than the buffer")
        }
        save(ls, cast[i32](buff[at]))? // add 'buff' to string
        n -= 1
    }
    return .Ok
}

/**
 * Reads a '\ddd' escape's up to 3 decimal digits, from ls.current, leaving ls.current past them and the buffer as it
 * was before them.
 *
 * @return The byte, 0 to 255. Raises "decimal escape too large" past 255, or as save_and_next.
 */
readdecesc :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    i : i32 = 0
    r : i32 = 0 // result accumulator
    loop {
        if !(i < 3 && lisdigit(ls.current)) {
            break
        }
        // read up to 3 digits
        r = 10 * r + ls.current - cast[i32]('0')
        save_and_next(ls)?
        i += 1
    }
    esccheck(ls, r <= 255, "decimal escape too large")? // Upstream: UCHAR_MAX
    luaZ_buffremove(bit_cast[ptr[mut Mbuffer]](ls.buff), cast[usize](i)) // remove read digits from buffer
    return .Ok(r)
}

/** What read_string does after an escape: upstream's labels it jumps to. */
ESC_READ_SAVE :: 0 // read_save: skip ls.current, then as only_save
ESC_ONLY_SAVE :: 1 // only_save: replace the saved '\\' with the escape's byte
ESC_NO_SAVE :: 2 // no_save: nothing more

/**
 * Reads a short string, from its opening delimiter del (ls.current) past its closing one, its escapes replaced by
 * what they stand for, into seminfo.ts.
 *
 * @param del '"' or '\''.
 * @return Raises "unfinished string" near <eof> at the stream's end, or near the string at a line break; an escape's
 *     error near the string with the escape as read so far ("invalid escape sequence", "hexadecimal digit expected",
 *     "decimal escape too large", "missing '{'", "missing '}'", "UTF-8 value too large"); "chunk has too many lines",
 *     "lexical element too long", a memory error, or what the reader raises.
 */
read_string :: fn(ls : ptr[mut LexState], del : i32, seminfo : ptr[mut SemInfo]) -> Result[void, Thrown] {
    b := bit_cast[ptr[mut Mbuffer]](ls.buff)
    save_and_next(ls)? // keep delimiter (for error messages)
    loop {
        if ls.current == del {
            break
        }
        if ls.current == EOZ {
            // Upstream: case EOZ, in the switch, which can't take a named constant
            return .Error(lexerror(ls, "unfinished string", TK_EOS))
        }
        ch := cast[char](ls.current) // Upstream: switch (ls->current)
        switch ch {
            case '\n', '\r': return .Error(lexerror(ls, "unfinished string", TK_STRING))
            case '\\':
                // escape sequences
                c : i32 = 0 // final character to be saved
                how := ESC_READ_SAVE // Upstream: goto read_save, only_save or no_save
                save_and_next(ls)? // keep '\\' for error messages
                if ls.current == EOZ {
                    // Upstream: case EOZ, in the switch, which can't take a named constant
                    how = ESC_NO_SAVE // will raise an error next loop
                }
                else {
                    esc := cast[char](ls.current) // Upstream: switch (ls->current)
                    switch esc {
                        case 'a': c = 0x07 // '\a'
                        case 'b': c = 0x08 // '\b'
                        case 'f': c = 0x0C // '\f'
                        case 'n': c = cast[i32]('\n')
                        case 'r': c = cast[i32]('\r')
                        case 't': c = cast[i32]('\t')
                        case 'v': c = 0x0B // '\v'
                        case 'x': c = readhexaesc(ls)?
                        case 'u':
                            utf8esc(ls)?
                            how = ESC_NO_SAVE
                        case '\n', '\r':
                            inclinenumber(ls)?
                            c = cast[i32]('\n')
                            how = ESC_ONLY_SAVE
                        case '\\', '"', '\'': c = ls.current
                        case 'z':
                            // zap following span of spaces
                            luaZ_buffremove(b, 1) // remove '\\'
                            next(ls)? // skip the 'z'
                            loop {
                                if !lisspace(ls.current) {
                                    break
                                }
                                if currIsNewline(ls) {
                                    inclinenumber(ls)?
                                }
                                else {
                                    next(ls)?
                                }
                            }
                            how = ESC_NO_SAVE
                        case _:
                            esccheck(ls, lisdigit(ls.current), "invalid escape sequence")?
                            c = readdecesc(ls)? // digital escape '\ddd'
                            how = ESC_ONLY_SAVE
                    }
                }
                if how == ESC_READ_SAVE {
                    // read_save:
                    next(ls)?
                    // go through
                }
                if how != ESC_NO_SAVE {
                    // only_save:
                    luaZ_buffremove(b, 1) // remove '\\'
                    save(ls, c)?
                    // go through
                }
            // no_save: nothing more
            case _: save_and_next(ls)?
        }
    }
    save_and_next(ls)? // skip delimiter
    len := luaZ_bufflen(b) - 2
    seminfo.ts = luaX_newstring(ls, tokentext(ls, 1, len), len)?
    return .Ok
}

/**
 * Reads the next token, skipping spaces, line breaks and comments before it.
 *
 * @param seminfo Where a name's or string's TString, or a numeral's value, goes.
 * @return The token: a single character, 0 to 255, or a TK_ token (TK_EOS at the stream's end). Raises
 *     "invalid long string delimiter" near a '[=' with no second '[', the errors of the strings, comments and numerals
 *     it reads, a memory error, or what the reader raises.
 */
llex :: fn(ls : ptr[mut LexState], seminfo : ptr[mut SemInfo]) -> Result[i32, Thrown] {
    b := bit_cast[ptr[mut Mbuffer]](ls.buff)
    luaZ_resetbuffer(b)
    loop {
        if ls.current == EOZ {
            // Upstream: case EOZ, in the switch, which can't take a named constant
            return .Ok(TK_EOS)
        }
        ch := cast[char](ls.current) // Upstream: switch (ls->current)
        switch ch {
            case '\n', '\r':
                // line breaks
                inclinenumber(ls)?
            case ' ', '\t':
                // spaces
                next(ls)?
            case '-':
                // '-' or '--' (comment)
                next(ls)?
                if ls.current != cast[i32]('-') {
                    return .Ok(cast[i32]('-'))
                }
                // else is a comment
                next(ls)?
                if ls.current == cast[i32]('[') {
                    // long comment?
                    sep := skip_sep(ls)?
                    luaZ_resetbuffer(b) // 'skip_sep' may dirty the buffer
                    if sep >= 2 {
                        read_long_string(ls, null, sep)? // skip long comment
                        luaZ_resetbuffer(b) // previous call may dirty the buff.
                        break
                    }
                }
                // else short comment
                loop {
                    if currIsNewline(ls) || ls.current == EOZ {
                        break
                    }
                    next(ls)? // skip until end of line (or end of file)
                }
            case '[':
                // long string or simply '['
                sep := skip_sep(ls)?
                if sep >= 2 {
                    read_long_string(ls, seminfo, sep)?
                    return .Ok(TK_STRING)
                }
                else if sep == 0 {
                    // '[=...' missing second bracket?
                    return .Error(lexerror(ls, "invalid long string delimiter", TK_STRING))
                }
                return .Ok(cast[i32]('['))
            case '=':
                next(ls)?
                if check_next1(ls, cast[i32]('='))? != 0 {
                    return .Ok(TK_EQ) // '=='
                }
                else {
                    return .Ok(cast[i32]('='))
                }
            case '<':
                next(ls)?
                if check_next1(ls, cast[i32]('='))? != 0 {
                    return .Ok(TK_LE) // '<='
                }
                else if check_next1(ls, cast[i32]('<'))? != 0 {
                    return .Ok(TK_SHL) // '<<'
                }
                else {
                    return .Ok(cast[i32]('<'))
                }
            case '>':
                next(ls)?
                if check_next1(ls, cast[i32]('='))? != 0 {
                    return .Ok(TK_GE) // '>='
                }
                else if check_next1(ls, cast[i32]('>'))? != 0 {
                    return .Ok(TK_SHR) // '>>'
                }
                else {
                    return .Ok(cast[i32]('>'))
                }
            case '/':
                next(ls)?
                if check_next1(ls, cast[i32]('/'))? != 0 {
                    return .Ok(TK_IDIV) // '//'
                }
                else {
                    return .Ok(cast[i32]('/'))
                }
            case '~':
                next(ls)?
                if check_next1(ls, cast[i32]('='))? != 0 {
                    return .Ok(TK_NE) // '~='
                }
                else {
                    return .Ok(cast[i32]('~'))
                }
            case ':':
                next(ls)?
                if check_next1(ls, cast[i32](':'))? != 0 {
                    return .Ok(TK_DBCOLON) // '::'
                }
                else {
                    return .Ok(cast[i32](':'))
                }
            case '"', '\'':
                // short literal strings
                read_string(ls, ls.current, seminfo)?
                return .Ok(TK_STRING)
            case '.':
                // '.', '..', '...', or number
                save_and_next(ls)?
                if check_next1(ls, cast[i32]('.'))? != 0 {
                    if check_next1(ls, cast[i32]('.'))? != 0 {
                        return .Ok(TK_DOTS) // '...'
                    }
                    else {
                        return .Ok(TK_CONCAT) // '..'
                    }
                }
                else if !lisdigit(ls.current) {
                    return .Ok(cast[i32]('.'))
                }
                else {
                    return read_numeral(ls, seminfo)
                }
            case '0'..='9': return read_numeral(ls, seminfo)
            case _:
                if ls.current == 0x0C || ls.current == 0x0B {
                    // Upstream: case '\f' and '\v', with the spaces above; Hemera's characters have no such escapes
                    next(ls)?
                }
                else if lislalpha(ls.current) {
                    // identifier or reserved word?
                    loop {
                        save_and_next(ls)?
                        if !lislalnum(ls.current) {
                            break
                        }
                    }
                    // find or create string
                    ts := luaS_newlstr(
                        bit_cast[ptr[mut lua_State]](ls.L),
                        tokentext(ls, 0, luaZ_bufflen(b)),
                        luaZ_bufflen(b)
                    )?
                    if isreserved(ts) {
                        // reserved word?
                        return .Ok(cast[i32](ts.extra) - 1 + FIRST_RESERVED)
                    }
                    else {
                        seminfo.ts = anchorstr(ls, ts)?
                        return .Ok(TK_NAME)
                    }
                }
                else {
                    // single-char tokens ('+', '*', '%', '{', '}', ...)
                    c := ls.current
                    next(ls)?
                    return .Ok(c)
                }
        }
    }
}

/**
 * Moves to the next token: the look-ahead token if there's one, else one read (llex), into ls.t; ls.lastline is the
 * line the previous token ended on.
 *
 * @return Raises as llex.
 */
luaX_next :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    ls.lastline = ls.linenumber
    if ls.lookahead.token != TK_EOS {
        // is there a look-ahead token?
        ls.t = ls.lookahead // use this one
        ls.lookahead.token = TK_EOS // and discharge it
    }
    else {
        ls.t.token = llex(ls, &ls.t.seminfo)? // read next token
    }
    return .Ok
}

/**
 * Reads the token after the current one into ls.lookahead, which must be empty (TK_EOS); luaX_next moves to it.
 *
 * @return The token. Raises as llex.
 */
luaX_lookahead :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    lua_assert(ls.lookahead.token == TK_EOS)
    ls.lookahead.token = llex(ls, &ls.lookahead.seminfo)?
    return .Ok(ls.lookahead.token)
}
