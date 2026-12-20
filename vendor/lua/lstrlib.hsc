package lua

/*
 * lstrlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard library for string operations and pattern-matching
 */

/** Whether all of lstrlib.c is ported. */
LSTRLIB_PORTED :: false

str_Writer :: struct {
    init : i32,
    B : luaL_Buffer,
}

MatchState_capture :: struct {
    init : string,
    len : int,
}

MatchState :: struct {
    src_init   : string,
    src_end    : string,
    p_end      : string,
    L          : ptr[mut lua_State]?,
    matchdepth : i32,
    level      : i32,
    capture    : MatchState_capture,
}

GMatchState :: struct {
    src       : string,
    p         : string,
    lastmatch : string,
    ms        : MatchState,
}

Header :: struct {
    L : ptr[mut lua_State]?,
    islittle : i32,
    maxalign : u32,
}

KOption :: enum #backed_by(u8) {
    Kint,
    Kuint,
    Kfloat,
    Knumber,
    Kdouble,
    Kchar,
    Kstring,
    Kzstr,
    Kpadding,
    Kpaddalign,
    Knop,
}

/*
 * Upstream's stringmetamethods, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg stringmetamethods[] = {
 *   {"__add", arith_add},
 *   {"__sub", arith_sub},
 *   {"__mul", arith_mul},
 *   {"__mod", arith_mod},
 *   {"__pow", arith_pow},
 *   {"__div", arith_div},
 *   {"__idiv", arith_idiv},
 *   {"__unm", arith_unm},
 *   {"__index", NULL},  / * placeholder * /
 *   {NULL, NULL}
 * };
 */

/*
 * Upstream's nativeendian, to port as a constant (README, Writing the Code):
 *
 * } nativeendian = {1};
 */

/*
 * Upstream's strlib, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg strlib[] = {
 *   {"byte", str_byte},
 *   {"char", str_char},
 *   {"dump", str_dump},
 *   {"find", str_find},
 *   {"format", str_format},
 *   {"gmatch", gmatch},
 *   {"gsub", str_gsub},
 *   {"len", str_len},
 *   {"lower", str_lower},
 *   {"match", str_match},
 *   {"rep", str_rep},
 *   {"reverse", str_reverse},
 *   {"sub", str_sub},
 *   {"upper", str_upper},
 *   {"pack", str_pack},
 *   {"packsize", str_packsize},
 *   {"unpack", str_unpack},
 *   {NULL, NULL}
 * };
 */

// Upstream: a lua_CFunction; its type is that function type's
str_len :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_len isn't ported")
}

/*
 ** translate a relative initial string position
 ** (negative means back from end): clip result to [1, inf).
 ** The length of any string in Lua must fit in a lua_Integer,
 ** so there are no overflows in the casts.
 ** The inverted comparison avoids a possible overflow
 ** computing '-pos'.
 */
posrelatI :: fn(pos : lua_Integer, len : usize) -> usize {
    not_ported("lstrlib.c's posrelatI isn't ported")
}

/*
 ** Gets an optional ending string position from argument 'arg',
 ** with default value 'def'.
 ** Negative means back from end: clip result to [0, len]
 */
getendpos :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Integer, len : usize) -> Result[usize, Thrown] {
    not_ported("lstrlib.c's getendpos isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_sub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_sub isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_reverse :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_reverse isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_lower :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_lower isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_upper :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_upper isn't ported")
}

/*
 ** MAX_SIZE is limited both by size_t and lua_Integer.
 ** When x <= MAX_SIZE, x can be safely cast to size_t or lua_Integer.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_rep :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_rep isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_byte :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_byte isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_char :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_char isn't ported")
}

// Upstream: a lua_Writer; its type is that function type's
writer :: fn(L : ptr[mut lua_State], b : rawptr, size : usize, ud : rawptr) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's writer isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_dump :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_dump isn't ported")
}

tonum :: fn(L : ptr[mut lua_State], arg : i32) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's tonum isn't ported")
}

/*
 ** To be here, either the first operand was a string or the first
 ** operand didn't have a corresponding metamethod. (Otherwise, that
 ** other metamethod would have been called.) So, if this metamethod
 ** doesn't work, the only other option would be for the second
 ** operand to have a different metamethod.
 */
trymt :: fn(L : ptr[mut lua_State], mtkey : string, opname : string) -> Result[void, Thrown] {
    not_ported("lstrlib.c's trymt isn't ported")
}

arith :: fn(L : ptr[mut lua_State], op : i32, mtname : string) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_add :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_add isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_sub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_sub isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_mul :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_mul isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_mod :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_mod isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_pow :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_pow isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_div :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_div isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_idiv :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_idiv isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
arith_unm :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's arith_unm isn't ported")
}

check_capture :: fn(ms : ptr[mut MatchState], l : i32) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's check_capture isn't ported")
}

capture_to_close :: fn(ms : ptr[mut MatchState]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's capture_to_close isn't ported")
}

classend :: fn(ms : ptr[mut MatchState], p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's classend isn't ported")
}

match_class :: fn(c : i32, cl : i32) -> i32 {
    not_ported("lstrlib.c's match_class isn't ported")
}

matchbracketclass :: fn(c : i32, p : string, ec : string) -> i32 {
    not_ported("lstrlib.c's matchbracketclass isn't ported")
}

singlematch :: fn(ms : ptr[mut MatchState], s : string, p : string, ep : string) -> i32 {
    not_ported("lstrlib.c's singlematch isn't ported")
}

matchbalance :: fn(ms : ptr[mut MatchState], s : string, p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's matchbalance isn't ported")
}

max_expand :: fn(ms : ptr[mut MatchState], s : string, p : string, ep : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's max_expand isn't ported")
}

min_expand :: fn(ms : ptr[mut MatchState], s : string, p : string, ep : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's min_expand isn't ported")
}

start_capture :: fn(ms : ptr[mut MatchState], s : string, p : string, what : i32) -> Result[string, Thrown] {
    not_ported("lstrlib.c's start_capture isn't ported")
}

end_capture :: fn(ms : ptr[mut MatchState], s : string, p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's end_capture isn't ported")
}

match_capture :: fn(ms : ptr[mut MatchState], s : string, l : i32) -> Result[string, Thrown] {
    not_ported("lstrlib.c's match_capture isn't ported")
}

// Upstream: match, renamed: it's one of Hemera's keywords
match_ :: fn(ms : ptr[mut MatchState], s : string, p : string) -> Result[string, Thrown] {
    not_ported("lstrlib.c's match isn't ported")
}

lmemfind :: fn(s1 : string, l1 : usize, s2 : string, l2 : usize) -> string {
    not_ported("lstrlib.c's lmemfind isn't ported")
}

/*
 ** get information about the i-th capture. If there are no captures
 ** and 'i==0', return information about the whole match, which
 ** is the range 's'..'e'. If the capture is a string, return
 ** its length and put its address in '*cap'. If it is an integer
 ** (a position), push it on the stack and return CAP_POSITION.
 */
get_onecapture :: fn(
    ms : ptr[mut MatchState],
    i : i32,
    s : string,
    e : string,
    cap : ptr[mut string]
) -> Result[int, Thrown] {
    not_ported("lstrlib.c's get_onecapture isn't ported")
}

/*
 ** Push the i-th capture on the stack.
 */
push_onecapture :: fn(ms : ptr[mut MatchState], i : i32, s : string, e : string) -> Result[void, Thrown] {
    not_ported("lstrlib.c's push_onecapture isn't ported")
}

push_captures :: fn(ms : ptr[mut MatchState], s : string, e : string) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's push_captures isn't ported")
}

/* check whether pattern has no special characters */
nospecials :: fn(p : string, l : usize) -> i32 {
    not_ported("lstrlib.c's nospecials isn't ported")
}

/*
 ** Prepare state for matches. These fields are not affected by each match.
 */
prepstate :: fn(ms : ptr[mut MatchState], L : ptr[mut lua_State], s : string, ls : usize, p : string, lp : usize) {
    not_ported("lstrlib.c's prepstate isn't ported")
}

/*
 ** (Re)prepare state for a match, setting fields that change during
 ** each match.
 */
reprepstate :: fn(ms : ptr[mut MatchState]) {
    not_ported("lstrlib.c's reprepstate isn't ported")
}

str_find_aux :: fn(L : ptr[mut lua_State], find : i32) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_find_aux isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_find :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_find isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_match :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_match isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
gmatch_aux :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's gmatch_aux isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
gmatch :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's gmatch isn't ported")
}

add_s :: fn(ms : ptr[mut MatchState], b : ptr[mut luaL_Buffer], s : string, e : string) -> Result[void, Thrown] {
    not_ported("lstrlib.c's add_s isn't ported")
}

/*
 ** Add the replacement value to the string buffer 'b'.
 ** Return true if the original string was changed. (Function calls and
 ** table indexing resulting in nil or false do not change the subject.)
 */
add_value :: fn(
    ms : ptr[mut MatchState],
    b : ptr[mut luaL_Buffer],
    s : string,
    e : string,
    tr : i32
) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's add_value isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_gsub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_gsub isn't ported")
}

/*
 ** Add integer part of 'x' to buffer and return new 'x'
 */
adddigit :: fn(buff : mut u8[], n : u32, x : lua_Number) -> lua_Number {
    not_ported("lstrlib.c's adddigit isn't ported")
}

num2straux :: fn(buff : mut u8[], sz : u32, x : lua_Number) -> i32 {
    not_ported("lstrlib.c's num2straux isn't ported")
}

lua_number2strx :: fn(
    L : ptr[mut lua_State],
    buff : mut u8[],
    sz : u32,
    fmt : string,
    x : lua_Number
) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's lua_number2strx isn't ported")
}

addquoted :: fn(b : ptr[mut luaL_Buffer], s : string, len : usize) -> Result[void, Thrown] {
    not_ported("lstrlib.c's addquoted isn't ported")
}

/*
 ** Serialize a floating-point number in such a way that it can be
 ** scanned back by Lua. Use hexadecimal format for "common" numbers
 ** (to preserve precision); inf, -inf, and NaN are handled separately.
 ** (NaN cannot be expressed as a numeral, so we write '(0/0)' for it.)
 */
quotefloat :: fn(L : ptr[mut lua_State], buff : mut u8[], n : lua_Number) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's quotefloat isn't ported")
}

addliteral :: fn(L : ptr[mut lua_State], b : ptr[mut luaL_Buffer], arg : i32) -> Result[void, Thrown] {
    not_ported("lstrlib.c's addliteral isn't ported")
}

get2digits :: fn(s : string) -> string {
    not_ported("lstrlib.c's get2digits isn't ported")
}

/*
 ** Check whether a conversion specification is valid. When called,
 ** first character in 'form' must be '%' and last character must
 ** be a valid conversion specifier. 'flags' are the accepted flags;
 ** 'precision' signals whether to accept a precision.
 */
checkformat :: fn(L : ptr[mut lua_State], form : string, flags : string, precision : i32) -> Result[void, Thrown] {
    not_ported("lstrlib.c's checkformat isn't ported")
}

/*
 ** Get a conversion specification and copy it to 'form'.
 ** Return the address of its last character.
 */
getformat :: fn(L : ptr[mut lua_State], strfrmt : string, form : mut u8[]) -> Result[string, Thrown] {
    not_ported("lstrlib.c's getformat isn't ported")
}

/*
 ** add length modifier into formats
 */
addlenmod :: fn(form : mut u8[], lenmod : string) {
    not_ported("lstrlib.c's addlenmod isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_format :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_format isn't ported")
}

/*
 ** Read an integer numeral from string 'fmt' or return 'df' if
 ** there is no numeral
 */
digit :: fn(c : i32) -> i32 {
    not_ported("lstrlib.c's digit isn't ported")
}

getnum :: fn(fmt : ptr[mut string], df : usize) -> usize {
    not_ported("lstrlib.c's getnum isn't ported")
}

/*
 ** Read an integer numeral and raises an error if it is larger
 ** than the maximum size of integers.
 */
getnumlimit :: fn(h : ptr[mut Header], fmt : ptr[mut string], df : usize) -> Result[u32, Thrown] {
    not_ported("lstrlib.c's getnumlimit isn't ported")
}

/*
 ** Initialize Header
 */
initheader :: fn(L : ptr[mut lua_State], h : ptr[mut Header]) {
    not_ported("lstrlib.c's initheader isn't ported")
}

/*
 ** Read and classify next option. 'size' is filled with option's size.
 */
getoption :: fn(h : ptr[mut Header], fmt : ptr[mut string], size : ptr[mut usize]) -> Result[KOption, Thrown] {
    not_ported("lstrlib.c's getoption isn't ported")
}

/*
 ** Read, classify, and fill other details about the next option.
 ** 'psize' is filled with option's size, 'notoalign' with its
 ** alignment requirements.
 ** Local variable 'size' gets the size to be aligned. (Kpadal option
 ** always gets its full alignment, other options are limited by
 ** the maximum alignment ('maxalign'). Kchar option needs no alignment
 ** despite its size.
 */
getdetails :: fn(
    h : ptr[mut Header],
    totalsize : usize,
    fmt : ptr[mut string],
    psize : ptr[mut usize],
    ntoalign : ptr[mut u32]
) -> Result[KOption, Thrown] {
    not_ported("lstrlib.c's getdetails isn't ported")
}

/*
 ** Pack integer 'n' with 'size' bytes and 'islittle' endianness.
 ** The final 'if' handles the case when 'size' is larger than
 ** the size of a Lua integer, correcting the extra sign-extension
 ** bytes if necessary (by default they would be zeros).
 */
packint :: fn(
    b : ptr[mut luaL_Buffer],
    n : lua_Unsigned,
    islittle : i32,
    size : u32,
    neg : i32
) -> Result[void, Thrown] {
    not_ported("lstrlib.c's packint isn't ported")
}

/*
 ** Copy 'size' bytes from 'src' to 'dest', correcting endianness if
 ** given 'islittle' is different from native endianness.
 */
copywithendian :: fn(dest : mut u8[], src : string, size : u32, islittle : i32) {
    not_ported("lstrlib.c's copywithendian isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_pack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_pack isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_packsize :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_packsize isn't ported")
}

/*
 ** Unpack an integer with 'size' bytes and 'islittle' endianness.
 ** If size is smaller than the size of a Lua integer and integer
 ** is signed, must do sign extension (propagating the sign to the
 ** higher bits); if size is larger than the size of a Lua integer,
 ** it must check the unread bytes to see whether they do not cause an
 ** overflow.
 */
unpackint :: fn(
    L : ptr[mut lua_State],
    str : string,
    islittle : i32,
    size : i32,
    issigned : i32
) -> Result[lua_Integer, Thrown] {
    not_ported("lstrlib.c's unpackint isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
str_unpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's str_unpack isn't ported")
}

createmetatable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lstrlib.c's createmetatable isn't ported")
}

/*
 ** Open string library
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_string :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lstrlib.c's luaopen_string isn't ported")
}
