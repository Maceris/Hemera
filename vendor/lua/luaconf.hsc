package lua

import intrinsics from "base:intrinsics"
import math from "std:math"

/*
 * luaconf.h's choices, from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 *
 * The port fixes them (README, luaconf.h): lua_Integer is i64 and lua_Number f64 (LUA_INT_LONGLONG and
 * LUA_FLOAT_DOUBLE), no compatibility options, no C locale. The others of luaconf.h's macros are where they're used:
 * paths in loadlib.hsc, number formats in lobject.hsc, the API's export markers nowhere.
 */

LUA_INT_INT          :: 1
LUA_INT_LONG         :: 2
LUA_INT_LONGLONG     :: 3
LUA_FLOAT_FLOAT      :: 1
LUA_FLOAT_DOUBLE     :: 2
LUA_FLOAT_LONGDOUBLE :: 3
LUA_COMPAT_GLOBAL : i32 : #run (if LUA_TESTS { 0 } else { 1 }) // ltests.h turns it off

/** The longest a chunk's name is shown in messages, '\0' included. */
LUA_IDSIZE :: 60

/** The mark after which a module's name is ignored when making its global name or its luaopen_ function's. */
LUA_IGMARK :: "-"

/** The most slots a Lua stack may have. */
// ltests.h: 68000, to make stack-overflow tests run faster
LUAI_MAXSTACK : i32 : #run (if LUA_TESTS { 68000 } else { 1000000 })

/** The largest lua_Integer. */
LUA_MAXINTEGER : lua_Integer : 0x7FFF_FFFF_FFFF_FFFF

/** The smallest lua_Integer. */
LUA_MININTEGER : lua_Integer : -0x7FFF_FFFF_FFFF_FFFF - 1

/** The largest lua_Unsigned. */
LUA_MAXUNSIGNED : lua_Unsigned : 0xFFFF_FFFF_FFFF_FFFF

/** Whether an int has at least 32 bits (LUAI_IS32INT): 1, as Hemera's i32. */
LUAI_IS32INT :: 1

/** The room before each thread's lua_State for the host's own use, in bytes: a pointer's size, in every build. */
LUA_EXTRASPACE : usize : size_of(rawptr)

/**
 * The room before a thread's extra space for the test build's lock checks (ltests.h's struct L_EXTRA, the lock and its
 * pointer), in bytes: 16 in the test build, none otherwise.
 *
 * Upstream: ltests.h makes LUA_EXTRASPACE sizeof(struct L_EXTRA) and keeps the lock in it, leaving the host none;
 * here the lock has room of its own beside it, so a host (and the unit tests) has LUA_EXTRASPACE in every build.
 */
LUAI_LOCKSPACE : usize : #run (if LUA_TESTS { 16 } else { 0 })

/** The size of an auxiliary library buffer's first block, in bytes. */
LUAL_BUFFERSIZE : usize : #run (if LUA_TESTS { 23 } else { 16 * 8 * 8 }) // ltests.h: 23, to give some bugs a chance

/** How floats are written (LUA_NUMBER_FMT), and with enough digits to read back the same (LUA_NUMBER_FMT_N). */
LUA_NUMBER_FMT :: "%.15g"
LUA_NUMBER_FMT_N :: "%.17g"

/** The decimal point numbers are read and written with; always '.' (upstream's lua_getlocaledecpoint). */
lua_getlocaledecpoint :: fn() -> u8 {
    return '.' // Upstream: no C locale
}

/** The largest integral float not above x (l_floor). */
l_floor :: fn(x : lua_Number) -> lua_Number {
    return intrinsics.floor(x)
}

/** x - n × y, n the quotient x / y rounded toward zero: C's fmod. NaN for y 0. */
l_fmod :: fn(x : lua_Number, y : lua_Number) -> lua_Number {
    /*
     * Upstream: the C library's fmod, whose NaN's sign is the library's: MSVC's is positive, so lua.exe prints
     * 5.5 % 0, inf % 2 and 3 % -0.0 as "nan". std's truncated_remainder makes its NaN as (x*y)/(x*y), x86's default
     * NaN, whose sign bit is set (the one MSVC's printf shows as "-nan(ind)"): the port prints them "-nan". Kept:
     * upstream leaves the sign to the C library (lvm_tests' float_mod_nan_is_negative).
     */
    return math.truncated_remainder(x, y)
}

/** x to the power y: C's pow. */
l_pow :: fn(x : lua_Number, y : lua_Number) -> lua_Number {
    return math.power(x, y)
}
