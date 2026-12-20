package lua

/*
 * llex.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lexical Analyzer
 */

/** Whether all of llex.c is ported. */
LLEX_PORTED :: false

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

save :: fn(ls : ptr[mut LexState], c : i32) -> Result[void, Thrown] {
    not_ported("llex.c's save isn't ported")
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

luaX_token2str :: fn(ls : ptr[mut LexState], token : i32) -> Result[string, Thrown] {
    not_ported("llex.c's luaX_token2str isn't ported")
}

txtToken :: fn(ls : ptr[mut LexState], token : i32) -> Result[string, Thrown] {
    not_ported("llex.c's txtToken isn't ported")
}

lexerror :: fn(ls : ptr[mut LexState], msg : string, token : i32) -> Thrown {
    not_ported("llex.c's lexerror isn't ported")
}

luaX_syntaxerror :: fn(ls : ptr[mut LexState], msg : string) -> Thrown {
    not_ported("llex.c's luaX_syntaxerror isn't ported")
}

/*
 ** Anchors a string in scanner's table so that it will not be collected
 ** until the end of the compilation; by that time it should be anchored
 ** somewhere. It also internalizes long strings, ensuring there is only
 ** one copy of each unique string.
 */
anchorstr :: fn(ls : ptr[mut LexState], ts : ptr[mut TString]) -> Result[ptr[mut TString], Thrown] {
    not_ported("llex.c's anchorstr isn't ported")
}

/*
 ** Creates a new string and anchors it in scanner's table.
 */
luaX_newstring :: fn(ls : ptr[mut LexState], str : string, l : usize) -> Result[ptr[mut TString], Thrown] {
    not_ported("llex.c's luaX_newstring isn't ported")
}

/*
 ** increment line number and skips newline sequence (any of
 ** \n, \r, \n\r, or \r\n)
 */
inclinenumber :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("llex.c's inclinenumber isn't ported")
}

luaX_setinput :: fn(
    L : ptr[mut lua_State],
    ls : ptr[mut LexState],
    z #escaping : ptr[mut ZIO],
    source #escaping : ptr[mut TString],
    firstchar : i32
) -> Result[void, Thrown] {
    not_ported("llex.c's luaX_setinput isn't ported")
}

check_next1 :: fn(ls : ptr[mut LexState], c : i32) -> Result[i32, Thrown] {
    not_ported("llex.c's check_next1 isn't ported")
}

/*
 ** Check whether current char is in set 'set' (with two chars) and
 ** saves it
 */
check_next2 :: fn(ls : ptr[mut LexState], set : string) -> Result[i32, Thrown] {
    not_ported("llex.c's check_next2 isn't ported")
}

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
read_numeral :: fn(ls : ptr[mut LexState], seminfo : ptr[mut SemInfo]) -> Result[i32, Thrown] {
    not_ported("llex.c's read_numeral isn't ported")
}

/*
 ** read a sequence '[=*[' or ']=*]', leaving the last bracket. If
 ** sequence is well formed, return its number of '='s + 2; otherwise,
 ** return 1 if it is a single bracket (no '='s and no 2nd bracket);
 ** otherwise (an unfinished '[==...') return 0.
 */
skip_sep :: fn(ls : ptr[mut LexState]) -> Result[usize, Thrown] {
    not_ported("llex.c's skip_sep isn't ported")
}

read_long_string :: fn(ls : ptr[mut LexState], seminfo : ptr[mut SemInfo], sep : usize) -> Result[void, Thrown] {
    not_ported("llex.c's read_long_string isn't ported")
}

esccheck :: fn(ls : ptr[mut LexState], c : i32, msg : string) -> Result[void, Thrown] {
    not_ported("llex.c's esccheck isn't ported")
}

gethexa :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    not_ported("llex.c's gethexa isn't ported")
}

readhexaesc :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    not_ported("llex.c's readhexaesc isn't ported")
}

/*
 ** When reading a UTF-8 escape sequence, save everything to the buffer
 ** for error reporting in case of errors; 'i' counts the number of
 ** saved characters, so that they can be removed if case of success.
 */
readutf8esc :: fn(ls : ptr[mut LexState]) -> Result[l_uint32, Thrown] {
    not_ported("llex.c's readutf8esc isn't ported")
}

utf8esc :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("llex.c's utf8esc isn't ported")
}

readdecesc :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    not_ported("llex.c's readdecesc isn't ported")
}

read_string :: fn(ls : ptr[mut LexState], del : i32, seminfo : ptr[mut SemInfo]) -> Result[void, Thrown] {
    not_ported("llex.c's read_string isn't ported")
}

llex :: fn(ls : ptr[mut LexState], seminfo : ptr[mut SemInfo]) -> Result[i32, Thrown] {
    not_ported("llex.c's llex isn't ported")
}

luaX_next :: fn(ls : ptr[mut LexState]) -> Result[void, Thrown] {
    not_ported("llex.c's luaX_next isn't ported")
}

luaX_lookahead :: fn(ls : ptr[mut LexState]) -> Result[i32, Thrown] {
    not_ported("llex.c's luaX_lookahead isn't ported")
}
