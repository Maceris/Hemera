package lua

/*
 * lmathlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard mathematical library
 */

/** Whether all of lmathlib.c is ported. */
LMATHLIB_PORTED :: false

/*
 * To port with the rest (L5): the test build (LUA_TESTS) must define what ltests.h does here. LUA_RAND32 makes the
 * generator (xoshiro256**) run on pairs of 32-bit halves, upstream's code for machines without a 64-bit integer, so the
 * test build exercises it; and LUA_COMPAT_MATHLIB adds atan2, cosh, sinh, tanh, pow and log10 to mathlib. Each a
 * constant following the setting, as ltests.h's limits are (README, The Test Build).
 */

RanState :: struct {
    s : lua_Unsigned[4],
}

/*
 * Upstream's randfuncs, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg randfuncs[] = {
 *   {"random", math_random},
 *   {"randomseed", math_randomseed},
 *   {NULL, NULL}
 * };
 */

/*
 * Upstream's mathlib, to port as a constant (README, Writing the Code):
 *
 * static const luaL_Reg mathlib[] = {
 *   {"abs",   math_abs},
 *   {"acos",  math_acos},
 *   {"asin",  math_asin},
 *   {"atan",  math_atan},
 *   {"ceil",  math_ceil},
 *   {"cos",   math_cos},
 *   {"deg",   math_deg},
 *   {"exp",   math_exp},
 *   {"tointeger", math_toint},
 *   {"floor", math_floor},
 *   {"fmod",   math_fmod},
 *   {"frexp", math_frexp},
 *   {"ult",   math_ult},
 *   {"ldexp", math_ldexp},
 *   {"log",   math_log},
 *   {"max",   math_max},
 *   {"min",   math_min},
 *   {"modf",   math_modf},
 *   {"rad",   math_rad},
 *   {"sin",   math_sin},
 *   {"sqrt",  math_sqrt},
 *   {"tan",   math_tan},
 *   {"type", math_type},
 * #if defined(LUA_COMPAT_MATHLIB)
 *   {"atan2", math_atan},
 *   {"cosh",   math_cosh},
 *   {"sinh",   math_sinh},
 *   {"tanh",   math_tanh},
 *   {"pow",   math_pow},
 *   {"log10", math_log10},
 * #endif
 *   / * placeholders * /
 *   {"random", NULL},
 *   {"randomseed", NULL},
 *   {"pi", NULL},
 *   {"huge", NULL},
 *   {"maxinteger", NULL},
 *   {"mininteger", NULL},
 *   {NULL, NULL}
 * };
 */

// Upstream: a lua_CFunction; its type is that function type's
math_abs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_abs isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_sin :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_sin isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_cos :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_cos isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_tan :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_tan isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_asin :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_asin isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_acos :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_acos isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_atan :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_atan isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_toint :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_toint isn't ported")
}

pushnumint :: fn(L : ptr[mut lua_State], d : lua_Number) {
    not_ported("lmathlib.c's pushnumint isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_floor :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_floor isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_ceil :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_ceil isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_fmod :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_fmod isn't ported")
}

/*
 ** next function does not use 'modf', avoiding problems with 'double*'
 ** (which is not compatible with 'float*') when lua_Number is not
 ** 'double'.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_modf :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_modf isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_sqrt :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_sqrt isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_ult :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_ult isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_log :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_log isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_exp :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_exp isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_deg :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_deg isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_rad :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_rad isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_frexp :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_frexp isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_ldexp :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_ldexp isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_min :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_min isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_max :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_max isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_type :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_type isn't ported")
}

/* rotate left 'x' by 'n' bits */
rotl :: fn(x : lua_Unsigned, n : i32) -> lua_Unsigned {
    not_ported("lmathlib.c's rotl isn't ported")
}

nextrand :: fn(state : ptr[mut lua_Unsigned]) -> lua_Unsigned {
    not_ported("lmathlib.c's nextrand isn't ported")
}

I2d :: fn(x : lua_Unsigned) -> lua_Number {
    not_ported("lmathlib.c's I2d isn't ported")
}

/*
 ** Project the random integer 'ran' into the interval [0, n].
 ** Because 'ran' has 2^B possible values, the projection can only be
 ** uniform when the size of the interval is a power of 2 (exact
 ** division). So, to get a uniform projection into [0, n], we
 ** first compute 'lim', the smallest Mersenne number not smaller than
 ** 'n'. We then project 'ran' into the interval [0, lim].  If the result
 ** is inside [0, n], we are done. Otherwise, we try with another 'ran',
 ** until we have a result inside the interval.
 */
project :: fn(ran : lua_Unsigned, n : lua_Unsigned, state : ptr[mut RanState]) -> lua_Unsigned {
    not_ported("lmathlib.c's project isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_random :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_random isn't ported")
}

setseed :: fn(L : ptr[mut lua_State], state : ptr[mut lua_Unsigned], n1 : lua_Unsigned, n2 : lua_Unsigned) {
    not_ported("lmathlib.c's setseed isn't ported")
}

// Upstream: a lua_CFunction; its type is that function type's
math_randomseed :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's math_randomseed isn't ported")
}

/*
 ** Register the random functions and initialize their state.
 */
setrandfunc :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lmathlib.c's setrandfunc isn't ported")
}

/*
 ** Open math library
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_math :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("lmathlib.c's luaopen_math isn't ported")
}
