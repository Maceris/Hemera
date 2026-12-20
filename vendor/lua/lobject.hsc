package lua

/*
 * lobject.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Some generic functions over Lua objects
 */

/** Whether all of lobject.c is ported. */
LOBJECT_PORTED :: false

BuffFS :: struct {
    L        : ptr[mut lua_State]?,
    b        : mut u8[],
    buffsize : usize,
    blen     : usize,
    err      : i32,
    space    : u8[219],
}

/*
 ** Computes ceil(log2(x)), which is the smallest integer n such that
 ** x <= (1 << n).
 */
luaO_ceillog2 :: fn(x : u32) -> lu_byte {
    not_ported("lobject.c's luaO_ceillog2 isn't ported")
}

/*
 ** Encodes 'p'% as a floating-point byte, represented as (eeeexxxx).
 ** The exponent is represented using excess-7. Mimicking IEEE 754, the
 ** representation normalizes the number when possible, assuming an extra
 ** 1 before the mantissa (xxxx) and adding one to the exponent (eeee)
 ** to signal that. So, the real value is (1xxxx) * 2^(eeee - 7 - 1) if
 ** eeee != 0, and (xxxx) * 2^-7 otherwise (subnormal numbers).
 */
luaO_codeparam :: fn(p : u32) -> lu_byte {
    not_ported("lobject.c's luaO_codeparam isn't ported")
}

/*
 ** Computes 'p' times 'x', where 'p' is a floating-point byte. Roughly,
 ** we have to multiply 'x' by the mantissa and then shift accordingly to
 ** the exponent.  If the exponent is positive, both the multiplication
 ** and the shift increase 'x', so we have to care only about overflows.
 ** For negative exponents, however, multiplying before the shift keeps
 ** more significant bits, as long as the multiplication does not
 ** overflow, so we check which order is best.
 */
luaO_applyparam :: fn(p : lu_byte, x : l_mem) -> l_mem {
    not_ported("lobject.c's luaO_applyparam isn't ported")
}

intarith :: fn(L : ptr[mut lua_State], op : i32, v1 : lua_Integer, v2 : lua_Integer) -> Result[lua_Integer, Thrown] {
    not_ported("lobject.c's intarith isn't ported")
}

numarith :: fn(L : ptr[mut lua_State], op : i32, v1 : lua_Number, v2 : lua_Number) -> lua_Number {
    not_ported("lobject.c's numarith isn't ported")
}

luaO_rawarith :: fn(
    L : ptr[mut lua_State],
    op : i32,
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : ptr[mut TValue]
) -> Result[i32, Thrown] {
    not_ported("lobject.c's luaO_rawarith isn't ported")
}

luaO_arith :: fn(
    L : ptr[mut lua_State],
    op : i32,
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId
) -> Result[void, Thrown] {
    not_ported("lobject.c's luaO_arith isn't ported")
}

luaO_hexavalue :: fn(c : i32) -> lu_byte {
    not_ported("lobject.c's luaO_hexavalue isn't ported")
}

isneg :: fn(s : ptr[mut string]) -> i32 {
    not_ported("lobject.c's isneg isn't ported")
}

/*
 ** convert a hexadecimal numeric string to a number, following
 ** C99 specification for 'strtod'
 */
lua_strx2number :: fn(s : string, endptr : ptr[mut (mut u8[])]) -> lua_Number {
    not_ported("lobject.c's lua_strx2number isn't ported")
}

/*
 ** Convert string 's' to a Lua number (put in 'result'). Return NULL on
 ** fail or the address of the ending '\0' on success. ('mode' == 'x')
 ** means a hexadecimal numeral.
 */
l_str2dloc :: fn(s : string, result : ptr[mut lua_Number], mode : i32) -> string {
    not_ported("lobject.c's l_str2dloc isn't ported")
}

/*
 ** Convert string 's' to a Lua number (put in 'result') handling the
 ** current locale.
 ** This function accepts both the current locale or a dot as the radix
 ** mark. If the conversion fails, it may mean number has a dot but
 ** locale accepts something else. In that case, the code copies 's'
 ** to a buffer (because 's' is read-only), changes the dot to the
 ** current locale radix mark, and tries to convert again.
 ** The variable 'mode' checks for special characters in the string:
 ** - 'n' means 'inf' or 'nan' (which should be rejected)
 ** - 'x' means a hexadecimal numeral
 ** - '.' just optimizes the search for the common case (no special chars)
 */
l_str2d :: fn(s : string, result : ptr[mut lua_Number]) -> string {
    not_ported("lobject.c's l_str2d isn't ported")
}

l_str2int :: fn(s : string, result : ptr[mut lua_Integer]) -> string {
    not_ported("lobject.c's l_str2int isn't ported")
}

luaO_str2num :: fn(s : string, o : ptr[mut TValue]) -> usize {
    not_ported("lobject.c's luaO_str2num isn't ported")
}

luaO_utf8esc :: fn(buff : mut u8[], x : l_uint32) -> i32 {
    not_ported("lobject.c's luaO_utf8esc isn't ported")
}

/*
 ** Convert a float to a string, adding it to a buffer. First try with
 ** a not too large number of digits, to avoid noise (for instance,
 ** 1.1 going to "1.1000000000000001"). If that lose precision, so
 ** that reading the result back gives a different number, then do the
 ** conversion again with extra precision. Moreover, if the numeral looks
 ** like an integer (without a decimal point or an exponent), add ".0" to
 ** its end.
 */
tostringbuffFloat :: fn(n : lua_Number, buff : mut u8[]) -> i32 {
    not_ported("lobject.c's tostringbuffFloat isn't ported")
}

/*
 ** Convert a number object to a string, adding it to a buffer.
 */
luaO_tostringbuff :: fn(obj : ptr[TValue], buff : mut u8[]) -> u32 {
    not_ported("lobject.c's luaO_tostringbuff isn't ported")
}

/*
 ** Convert a number object to a Lua string, replacing the value at 'obj'
 */
luaO_tostring :: fn(L : ptr[mut lua_State], obj : ptr[mut TValue]) -> Result[void, Thrown] {
    not_ported("lobject.c's luaO_tostring isn't ported")
}

initbuff :: fn(L : ptr[mut lua_State], buff : ptr[mut BuffFS]) {
    not_ported("lobject.c's initbuff isn't ported")
}

/*
 ** Push final result from 'luaO_pushvfstring'. This function may raise
 ** errors explicitly or through memory errors, so it must run protected.
 */
// Upstream: a Pfunc; its type is that function type's
pushbuff :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("lobject.c's pushbuff isn't ported")
}

clearbuff :: fn(buff : ptr[mut BuffFS]) -> string {
    not_ported("lobject.c's clearbuff isn't ported")
}

addstr2buff :: fn(buff : ptr[mut BuffFS], str : string, slen : usize) -> Result[void, Thrown] {
    not_ported("lobject.c's addstr2buff isn't ported")
}

/*
 ** Add a numeral to the buffer.
 */
addnum2buff :: fn(buff : ptr[mut BuffFS], num : ptr[mut TValue]) -> Result[void, Thrown] {
    not_ported("lobject.c's addnum2buff isn't ported")
}

/*
 ** this function handles only '%d', '%c', '%f', '%p', '%s', and '%%'
 * conventional formats, plus Lua-specific '%I' and '%U'
 */
luaO_pushvfstring :: fn(L : ptr[mut lua_State], fmt : string, argp : any[]) -> Result[string, Thrown] {
    not_ported("lobject.c's luaO_pushvfstring isn't ported")
}

luaO_pushfstring :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Result[string, Thrown] {
    not_ported("lobject.c's luaO_pushfstring isn't ported")
}

luaO_chunkid :: fn(out : mut u8[], source : string, srclen : usize) {
    not_ported("lobject.c's luaO_chunkid isn't ported")
}
