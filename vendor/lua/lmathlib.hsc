package lua

import intrinsics from "base:intrinsics"
import math from "std:math"

/*
 * lmathlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard mathematical library
 *
 * l_mathop(f) is std:math's function of the same meaning (plan 2.9), or an intrinsic where the CPU has the
 * instruction (floor, ceil, sqrt, fabs as copy_sign). The intrinsics are exact, as C's are. std:math's functions agree
 * with C's on the signs of zeros, on infinities, and on which results are NaN, but not always on a NaN's sign or on a
 * result's last bit: lmathlib_tests.hsc lists where they differ from C's libm.
 */

/** Whether all of lmathlib.c is ported. */
LMATHLIB_PORTED :: true

/**
 * Whether the deprecated atan2, cosh, sinh, tanh, pow and log10 are in the library (LUA_COMPAT_MATHLIB): only in the
 * test build, as ltests.h defines it (README, The Test Build).
 */
LUA_COMPAT_MATHLIB :: LUA_TESTS

/**
 * Whether the generator works on pairs of 32-bit halves (LUA_RAND32), upstream's code for machines without a 64-bit
 * integer: only in the test build, as ltests.h defines it, so the suite exercises it. Both give the same numbers.
 */
LUA_RAND32 :: LUA_TESTS

/** π, as a lua_Number (PI). */
PI : lua_Number : 3.141592653589793238462643383279502884

/**
 * math.abs(x): |x|. An integer's, wrapping for math.mininteger (which stays itself), or a float's (+0.0 for -0.0).
 *
 * @return 1 result, of x's subtype. Raises a type error for a non-number.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_abs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isinteger(L, 1) != 0 {
        n := lua_tointeger(L, 1)
        if n < 0 {
            n = cast[lua_Integer](0 - cast[lua_Unsigned](n))
        }
        lua_pushinteger(L, n)
    }
    else {
        lua_pushnumber(L, intrinsics.copy_sign(luaL_checknumber(L, 1)?, 1.0)) // Upstream: fabs
    }
    return .Ok(1)
}

/** math.sin(x), x in radians. @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_sin :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.sin(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.cos(x), x in radians. @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_cos :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.cos(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.tan(x), x in radians. @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_tan :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.tan(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.asin(x), in radians; NaN outside [-1, 1]. @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_asin :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.asin(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.acos(x), in radians; NaN outside [-1, 1]. @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_acos :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.acos(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/**
 * math.atan(y [, x]): the angle of (x, y) in radians, in [-pi, pi], as C's atan2; x is 1 by default.
 *
 * @return 1 result, a float. Raises a type error for a non-number.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_atan :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    y := luaL_checknumber(L, 1)?
    x := luaL_optnumber(L, 2, 1)?
    lua_pushnumber(L, math.atan2(y, x))
    return .Ok(1)
}

/**
 * math.tointeger(x): x as an integer, when it's an integer, a float with an exact integer value, or a string of one.
 *
 * @return 1 result, the integer, or fail (nil). Raises "bad argument #1 to 'tointeger' (value expected)" with none.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_toint :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    valid : i32 = 0
    luai_strtoncharge(L, 1)? // Upstream: plan 9.5, an addition
    n := lua_tointegerx(L, 1, &valid)
    if intrinsics.likely(valid != 0) {
        lua_pushinteger(L, n)
    }
    else {
        luaL_checkany(L, 1)?
        luaL_pushfail(L) // value is not convertible to integer
    }
    return .Ok(1)
}

/** Pushes d as an integer when it has an exact lua_Integer value (d is integral), else as the float. */
pushnumint :: fn(L : ptr[mut lua_State], d : lua_Number) {
    n : lua_Integer = 0
    if lua_numbertointeger(d, &n) {
        // does 'd' fit in an integer?
        lua_pushinteger(L, n) // result is integer
    }
    else {
        lua_pushnumber(L, d) // result is float
    }
}

/**
 * math.floor(x): the largest integral value not above x.
 *
 * @return 1 result: x itself for an integer; else an integer when the floor fits one, the float floor otherwise
 *     (infinities, NaN, out of the integers' range). Raises a type error for a non-number.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_floor :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isinteger(L, 1) != 0 {
        lua_settop(L, 1)? // integer is its own floor
    }
    else {
        d := intrinsics.floor(luaL_checknumber(L, 1)?)
        pushnumint(L, d)
    }
    return .Ok(1)
}

/** math.ceil(x): the smallest integral value not below x; results as math.floor's. */
// Upstream: a lua_CFunction; its type is that function type's
math_ceil :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isinteger(L, 1) != 0 {
        lua_settop(L, 1)? // integer is its own ceiling
    }
    else {
        d := intrinsics.ceil(luaL_checknumber(L, 1)?)
        pushnumint(L, d)
    }
    return .Ok(1)
}

/**
 * math.fmod(x, y): the remainder of x / y with the quotient rounded toward zero, of x's sign. For two integers an
 * integer (0 for y -1, so mininteger doesn't overflow); else C's fmod on floats: NaN for y 0 or x infinite, x for
 * y infinite.
 *
 * @return 1 result. Raises "bad argument #2 to 'fmod' (zero)" for an integer y of 0, a type error for a non-number.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_fmod :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isinteger(L, 1) != 0 && lua_isinteger(L, 2) != 0 {
        d := lua_tointeger(L, 2)
        if cast[lua_Unsigned](d) + 1 <= 1 {
            // special cases: -1 or 0
            luaL_argcheck(L, d != 0, 2, "zero")?
            lua_pushinteger(L, 0) // avoid overflow with 0x80000... / -1
        }
        else {
            lua_pushinteger(L, lua_tointeger(L, 1) % d)
        }
    }
    else {
        /*
         * Upstream: both checks are fmod's arguments, in an order C leaves unspecified; here argument 1 is checked
         * first, so math.fmod("a", "b") blames #1 where the clang-built reference blames #2.
         */
        x := luaL_checknumber(L, 1)?
        y := luaL_checknumber(L, 2)?
        lua_pushnumber(L, l_fmod(x, y))
    }
    return .Ok(1)
}

/*
 ** next function does not use 'modf', avoiding problems with 'double*'
 ** (which is not compatible with 'float*') when lua_Number is not
 ** 'double'.
 */
/**
 * math.modf(x): x's integral part, rounded toward zero, and its fractional part.
 *
 * @return 2 results: for an integer, x and 0.0; for a float, the integral part (an integer when it fits one, as
 *     math.floor's) and the fraction, 0.0 for an infinity, NaN for NaN. Raises a type error for a non-number.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_modf :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isinteger(L, 1) != 0 {
        lua_settop(L, 1)? // number is its own integer part
        lua_pushnumber(L, 0) // no fractional part
    }
    else {
        n := luaL_checknumber(L, 1)?
        // integer part (rounds toward zero)
        ip := if n < 0 { intrinsics.ceil(n) } else { intrinsics.floor(n) }
        pushnumint(L, ip)
        // fractional part (test needed for inf/-inf)
        lua_pushnumber(L, if n == ip { 0.0 } else { n - ip })
    }
    return .Ok(2)
}

/** math.sqrt(x), correctly rounded; NaN for x < 0, -0.0 for -0.0. @return 1 result. Raises a type error. */
// Upstream: a lua_CFunction; its type is that function type's
math_sqrt :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, intrinsics.square_root(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/**
 * math.ult(m, n): whether m < n compared as unsigned integers.
 *
 * @return 1 result, a boolean. Raises a type error, or "number has no integer representation".
 */
// Upstream: a lua_CFunction; its type is that function type's
math_ult :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    a := luaL_checkinteger(L, 1)?
    b := luaL_checkinteger(L, 2)?
    lua_pushboolean(L, if cast[lua_Unsigned](a) < cast[lua_Unsigned](b) { 1 } else { 0 })
    return .Ok(1)
}

/**
 * math.log(x [, base]): the natural logarithm, or log2 for base 2.0, log10 for base 10.0, else log(x) / log(base).
 *
 * @return 1 result, a float (-inf for 0, NaN for x < 0). Raises a type error for a non-number.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_log :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    x := luaL_checknumber(L, 1)?
    res : lua_Number = 0
    if lua_isnoneornil(L, 2) {
        res = math.log(x)
    }
    else {
        base := luaL_checknumber(L, 2)?
        // Upstream: log2 only when !LUA_USE_C89, as the port always is
        if base == 2.0 {
            res = math.log2(x)
        }
        else if base == 10.0 {
            res = math.log10(x)
        }
        else {
            res = math.log(x) / math.log(base)
        }
    }
    lua_pushnumber(L, res)
    return .Ok(1)
}

/** math.exp(x): e^x. @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_exp :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.exp(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.deg(x): x radians in degrees, x * (180 / pi). @return 1 result, a float. Raises a type error. */
// Upstream: a lua_CFunction; its type is that function type's
math_deg :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, luaL_checknumber(L, 1)? * (180.0 / PI))
    return .Ok(1)
}

/** math.rad(x): x degrees in radians, x * (pi / 180). @return 1 result, a float. Raises a type error. */
// Upstream: a lua_CFunction; its type is that function type's
math_rad :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, luaL_checknumber(L, 1)? * (PI / 180.0))
    return .Ok(1)
}

/**
 * math.frexp(x): m and e with x = m * 2^e, |m| in [0.5, 1), as C's frexp.
 *
 * @return 2 results, a float and an integer; x and 0 for zeros, infinities and NaN. Raises a type error.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_frexp :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    x := luaL_checknumber(L, 1)?
    m, ep := math.fraction_and_exponent(x)
    lua_pushnumber(L, m)
    lua_pushinteger(L, cast[lua_Integer](ep))
    return .Ok(2)
}

/**
 * math.ldexp(m, e): m * 2^e, rounded once, as C's ldexp; e is cut to an int as C's (int) cast does.
 *
 * @return 1 result, a float. Raises a type error, or "number has no integer representation" for e.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_ldexp :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    x := luaL_checknumber(L, 1)?
    ep := cast[i32](luaL_checkinteger(L, 2)?)
    lua_pushnumber(L, math.scale_by_power_of_two(x, ep))
    return .Ok(1)
}

/**
 * math.min(x, ...): the argument that's least by '<' (metamethods included), the first of equals.
 *
 * @return 1 result, that argument unchanged. Raises "bad argument #1 to 'min' (value expected)" with none, or what
 *     '<' raises.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_min :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L) // number of arguments
    imin : i32 = 1 // index of current minimum value
    luaL_argcheck(L, n >= 1, 1, "value expected")?
    for i in 2..=n {
        if lua_compare(L, i, imin, LUA_OPLT)? != 0 {
            imin = i
        }
    }
    lua_pushvalue(L, imin)
    return .Ok(1)
}

/** math.max(x, ...): the argument that's greatest by '<', the first of equals; as math.min. */
// Upstream: a lua_CFunction; its type is that function type's
math_max :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L) // number of arguments
    imax : i32 = 1 // index of current maximum value
    luaL_argcheck(L, n >= 1, 1, "value expected")?
    for i in 2..=n {
        if lua_compare(L, imax, i, LUA_OPLT)? != 0 {
            imax = i
        }
    }
    lua_pushvalue(L, imax)
    return .Ok(1)
}

/**
 * math.type(x): "integer" or "float" for a number.
 *
 * @return 1 result; fail (nil) for a value that isn't a number (a numeric string included). Raises "bad argument #1
 *     to 'type' (value expected)" with none.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_type :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_type(L, 1) == LUA_TNUMBER {
        lua_pushstring(L, if lua_isinteger(L, 1) != 0 { "integer" } else { "float" })?
    }
    else {
        luaL_checkany(L, 1)?
        luaL_pushfail(L)
    }
    return .Ok(1)
}

/*
 ** {==================================================================
 ** Pseudo-Random Number Generator based on 'xoshiro256**'.
 ** ===================================================================
 */

/*
 ** This code uses lots of shifts. ISO C does not allow shifts greater
 ** than or equal to the width of the type being shifted, so some shifts
 ** are written in convoluted ways to match that restriction. For
 ** preprocessor tests, it assumes a width of 32 bits, so the maximum
 ** shift there is 31 bits.
 */

/* number of binary digits in the mantissa of a float */
FIGS :: 53 // Upstream: l_floatatt(MANT_DIG), a double's (no more than 64)

/*
 ** LUA_RAND32 forces the use of 32-bit integers in the implementation
 ** of the PRN generator (mainly for testing).
 */

#if !LUA_RAND32 {
    /*
     ** Standard implementation, using 64-bit integers.
     ** If 'Rand64' has more than 64 bits, the extra bits do not interfere
     ** with the 64 initial bits, except in a right shift. Moreover, the
     ** final result has to discard the extra bits.
     */

    /** A 64-bit random value (Rand64): a u64, as upstream's unsigned long. */
    Rand64 :: alias u64

    /* avoid using extra bits when needed */
    // Upstream: trim64(x), (x) & 0xffffffffffffffffu, is the identity on a u64 and left out

    /* rotate left 'x' by 'n' bits */
    /** x rotated left n bits, n in [1, 63]. */
    rotl :: fn(x : Rand64, n : i32) -> Rand64 {
        return (x << cast[u32](n)) | (x >> cast[u32](64 - n))
    }

    /**
     * Advances the generator (xoshiro256**) and gives its next 64 bits.
     *
     * Upstream: takes state->s, a Rand64 *; here the RanState holding it.
     */
    nextrand :: fn(state : ptr[mut RanState]) -> Rand64 {
        state0 := state.s[0]
        state1 := state.s[1]
        state2 := state.s[2] ~ state0
        state3 := state.s[3] ~ state1
        res := rotl(state1 * 5, 7) * 9
        state.s[0] = state0 ~ state3
        state.s[1] = state1 ~ state2
        state.s[2] = state2 ~ (state1 << 17)
        state.s[3] = rotl(state3, 45)
        return res
    }

    /*
     ** Convert bits from a random integer into a float in the
     ** interval [0,1), getting the higher FIG bits from the
     ** random unsigned integer and converting that to a float.
     ** Some old Microsoft compilers cannot cast an unsigned long
     ** to a floating-point number, so we use a signed long as an
     ** intermediary. When lua_Number is float or double, the shift ensures
     ** that 'sx' is non negative; in that case, a good compiler will remove
     ** the correction.
     */

    /* must throw out the extra (64 - FIGS) bits */
    shift64_FIG : u32 : 64 - FIGS

    /* 2^(-FIGS) == 2^-1 / 2^(FIGS-1) */
    scaleFIG : lua_Number : 0.5 / 4503599627370496.0 // Upstream: 0.5 / ((Rand64)1 << (FIGS - 1)), 2^52

    /** x's top FIGS bits as a float in [0, 1). */
    I2d :: fn(x : Rand64) -> lua_Number {
        sx := cast[i64](x >> shift64_FIG)
        res := cast[lua_Number](sx) * scaleFIG
        if sx < 0 {
            res += 1.0 // correct the two's complement if negative
        }
        lua_assert(0 <= res && res < 1)
        return res
    }

    /* convert a 'Rand64' to a 'lua_Unsigned' */
    /** x as a lua_Unsigned (I2UInt). */
    I2UInt :: fn(x : Rand64) -> lua_Unsigned {
        return x
    }

    /* convert a 'lua_Unsigned' to a 'Rand64' */
    /** n as a Rand64 (Int2I). */
    Int2I :: fn(n : lua_Unsigned) -> Rand64 {
        return n
    }
}
#else {
    /*
     ** Use two 32-bit integers to represent a 64-bit quantity.
     */
    /** A 64-bit random value as two 32-bit halves (Rand64 under LUA_RAND32). */
    Rand64 :: struct {
        h : l_uint32, // higher half
        l : l_uint32, // lower half
    }

    /*
     ** If 'l_uint32' has more than 32 bits, the extra bits do not interfere
     ** with the 32 initial bits, except in a right shift and comparisons.
     ** Moreover, the final result has to discard the extra bits.
     */

    /* avoid using extra bits when needed */
    // Upstream: trim32(x), (x) & 0xffffffffu, is the identity on a u32 and left out

    /*
     ** basic operations on 'Rand64' values
     */

    /* build a new Rand64 value */
    /** The Rand64 with halves h and l. */
    packI :: fn(h : l_uint32, l : l_uint32) -> Rand64 {
        result : Rand64
        result.h = h
        result.l = l
        return result
    }

    /* return i << n */
    /** i shifted left n bits, n in [1, 31]. */
    Ishl :: fn(i : Rand64, n : i32) -> Rand64 {
        lua_assert(n > 0 && n < 32)
        return packI((i.h << cast[u32](n)) | (i.l >> cast[u32](32 - n)), i.l << cast[u32](n))
    }

    /* i1 ^= i2 */
    /** i1 ^= i2. */
    Ixor :: fn(i1 : ptr[mut Rand64], i2 : Rand64) {
        i1.h ~= i2.h
        i1.l ~= i2.l
    }

    /* return i1 + i2 */
    /** i1 + i2, wrapping. */
    Iadd :: fn(i1 : Rand64, i2 : Rand64) -> Rand64 {
        result := packI(i1.h + i2.h, i1.l + i2.l)
        if result.l < i1.l {
            // carry?
            result.h += 1
        }
        return result
    }

    /* return i * 5 */
    /** i * 5, wrapping. */
    times5 :: fn(i : Rand64) -> Rand64 {
        return Iadd(Ishl(i, 2), i) // i * 5 == (i << 2) + i
    }

    /* return i * 9 */
    /** i * 9, wrapping. */
    times9 :: fn(i : Rand64) -> Rand64 {
        return Iadd(Ishl(i, 3), i) // i * 9 == (i << 3) + i
    }

    /* return 'i' rotated left 'n' bits */
    /** i rotated left n bits, n in [1, 31]. */
    rotl :: fn(i : Rand64, n : i32) -> Rand64 {
        lua_assert(n > 0 && n < 32)
        return packI(
            (i.h << cast[u32](n)) | (i.l >> cast[u32](32 - n)),
            (i.h >> cast[u32](32 - n)) | (i.l << cast[u32](n))
        )
    }

    /* for offsets larger than 32, rotate right by 64 - offset */
    /** i rotated left by_ bits, by_ in [33, 63], as a rotation right by 64 - by_. */
    rotl1 :: fn(i : Rand64, by_ : i32) -> Rand64 {
        lua_assert(by_ > 32 && by_ < 64)
        n := 64 - by_
        return packI(
            (i.h >> cast[u32](n)) | (i.l << cast[u32](32 - n)),
            (i.h << cast[u32](32 - n)) | (i.l >> cast[u32](n))
        )
    }

    /*
     ** implementation of 'xoshiro256**' algorithm on 'Rand64' values
     */
    /**
     * Advances the generator (xoshiro256**) and gives its next 64 bits.
     *
     * Upstream: takes state->s, a Rand64 *; here the RanState holding it.
     */
    nextrand :: fn(state : ptr[mut RanState]) -> Rand64 {
        res := times9(rotl(times5(state.s[1]), 7))
        t := Ishl(state.s[1], 17)
        Ixor(&state.s[2], state.s[0])
        Ixor(&state.s[3], state.s[1])
        Ixor(&state.s[1], state.s[2])
        Ixor(&state.s[0], state.s[3])
        Ixor(&state.s[2], t)
        state.s[3] = rotl1(state.s[3], 45)
        return res
    }

    /*
     ** Converts a 'Rand64' into a float.
     */

    /* an unsigned 1 with proper type */
    UONE : l_uint32 : 1

    // Upstream: the I2d for FIGS <= 32 isn't ported, since FIGS is 53

    /* 2^(-FIGS) = 1.0 / 2^30 / 2^3 / 2^(FIGS-33) */
    scaleFIG : lua_Number : 1.0 / 1073741824.0 / 8.0 / 1048576.0 // Upstream: (UONE << 30), (UONE << (FIGS - 33))

    /*
     ** use FIGS - 32 bits from lower half, throwing out the other
     ** (32 - (FIGS - 32)) = (64 - FIGS) bits
     */
    shiftLOW : u32 : 64 - FIGS

    /*
     ** higher 32 bits go after those (FIGS - 32) bits: shiftHI = 2^(FIGS - 32)
     */
    shiftHI : lua_Number : 1048576.0 * 2.0 // Upstream: (lua_Number)(UONE << (FIGS - 33)) * 2.0

    /** x's top FIGS bits as a float in [0, 1). */
    I2d :: fn(x : Rand64) -> lua_Number {
        h := cast[lua_Number](x.h) * shiftHI
        l := cast[lua_Number](x.l >> shiftLOW)
        return (h + l) * scaleFIG
    }

    /* convert a 'Rand64' to a 'lua_Unsigned' */
    /** x as a lua_Unsigned (I2UInt). */
    I2UInt :: fn(x : Rand64) -> lua_Unsigned {
        return ((cast[lua_Unsigned](x.h) << 31) << 1) | cast[lua_Unsigned](x.l)
    }

    /* convert a 'lua_Unsigned' to a 'Rand64' */
    /** n as a Rand64 (Int2I). */
    Int2I :: fn(n : lua_Unsigned) -> Rand64 {
        return packI(cast[l_uint32]((n >> 31) >> 1), cast[l_uint32](n & 0xFFFF_FFFF))
    }
}

/*
 ** A state uses four 'Rand64' values.
 */
/** The generator's state: the userdata math.random and math.randomseed share as their upvalue. */
RanState :: struct {
    s : Rand64[4],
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
/** ran projected uniformly into [0, n]: its bits below n's top bit, drawing again from state while above n. */
project :: fn(ran_ : lua_Unsigned, n : lua_Unsigned, state : ptr[mut RanState]) -> lua_Unsigned {
    ran := ran_
    lim := n // to compute the Mersenne number
    sh : u32 = 1 // how much to spread bits to the right in 'lim'
    // spread '1' bits in 'lim' until it becomes a Mersenne number
    loop {
        lim |= (lim >> sh) // spread '1's to the right
        sh *= 2
    }
    while (lim & (lim + 1)) != 0
    loop {
        // project 'ran' into [0..lim] and test
        ran &= lim
        if ran <= n {
            break
        }
        ran = I2UInt(nextrand(state)) // not inside [0..n]? try again
    }
    return ran
}

/**
 * math.random([m [, n]]): with no arguments a float in [0, 1); with m, an integer in [1, m] (m 0: any integer); with
 * m and n, an integer in [m, n]. Each call advances the generator once (more while project draws again).
 *
 * @return 1 result. Raises "wrong number of arguments" with more than 2, "bad argument #1 to 'random' (interval is
 *     empty)" when m > n (or m < 1 alone), or a type error.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_random :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    low : lua_Integer = 0
    up : lua_Integer = 0
    state := cast[ptr[mut RanState]](lua_touserdata(L, lua_upvalueindex(1)))
    rv := nextrand(state) // next pseudo-random value
    // Upstream: a switch on lua_gettop(L)
    top := lua_gettop(L) // check number of arguments
    if top == 0 {
        // no arguments
        lua_pushnumber(L, I2d(rv)) // float between 0 and 1
        return .Ok(1)
    }
    else if top == 1 {
        // only upper limit
        low = 1
        up = luaL_checkinteger(L, 1)?
        if up == 0 {
            // single 0 as argument?
            lua_pushinteger(L, l_castU2S(I2UInt(rv))) // full random integer
            return .Ok(1)
        }
    }
    else if top == 2 {
        // lower and upper limits
        low = luaL_checkinteger(L, 1)?
        up = luaL_checkinteger(L, 2)?
    }
    else {
        return luaL_error(L, "wrong number of arguments")
    }
    // random integer in the interval [low, up]
    luaL_argcheck(L, low <= up, 1, "interval is empty")?
    // project random integer into the interval [0, up - low]
    p := project(I2UInt(rv), l_castS2U(up) - l_castS2U(low), state)
    lua_pushinteger(L, l_castU2S(p + l_castS2U(low)))
    return .Ok(1)
}

/**
 * Seeds the generator with n1 and n2, discards its first 16 values, and pushes n1 and n2 as integers.
 *
 * Upstream: takes state->s, a Rand64 *; here the RanState holding it.
 */
setseed :: fn(L : ptr[mut lua_State], state : ptr[mut RanState], n1 : lua_Unsigned, n2 : lua_Unsigned) {
    state.s[0] = Int2I(n1)
    state.s[1] = Int2I(0xff) // avoid a zero state
    state.s[2] = Int2I(n2)
    state.s[3] = Int2I(0)
    for i in 0..<16 {
        nextrand(state) // discard initial values to "spread" seed
    }
    lua_pushinteger(L, l_castU2S(n1))
    lua_pushinteger(L, l_castU2S(n2))
}

/**
 * math.randomseed([n1 [, n2]]): seeds the generator with n1 and n2 (0 by default), or with no arguments with
 * luaL_makeseed's value and the generator's next.
 *
 * @return 2 results, the two seeds as integers. Raises a type error.
 */
// Upstream: a lua_CFunction; its type is that function type's
math_randomseed :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    state := cast[ptr[mut RanState]](lua_touserdata(L, lua_upvalueindex(1)))
    n1 : lua_Unsigned = 0
    n2 : lua_Unsigned = 0
    if lua_isnone(L, 1) {
        n1 = cast[lua_Unsigned](luaL_makeseed(L)) // "random" seed
        n2 = I2UInt(nextrand(state)) // in case seed is not that random...
    }
    else {
        n1 = l_castS2U(luaL_checkinteger(L, 1)?)
        n2 = l_castS2U(luaL_optinteger(L, 2, 0)?)
    }
    setseed(L, state, n1, n2)
    return .Ok(2) // return seeds
}

/** math.random and math.randomseed, which luaopen_math gives the generator's state as their upvalue. */
randfuncs :: luaL_Reg.[
    .{name = "random", func = math_random},
    .{name = "randomseed", func = math_randomseed}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/*
 ** Register the random functions and initialize their state.
 */
/**
 * Sets math.random and math.randomseed in the table on top, sharing a new generator state seeded with the state's
 * own seed (lua_newstate's).
 *
 * Upstream: seeds with luaL_makeseed(L); here with the seed the state was made with, so math.random is seeded per VM
 * and a state made with a fixed seed draws the same numbers every run (plan 4.1).
 *
 * @return Raises a memory error.
 */
setrandfunc :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    state := cast[ptr[mut RanState]]((lua_newuserdatauv(L, size_of(RanState), 0)?).data)
    setseed(L, state, cast[lua_Unsigned](G(L).seed), 0) // initialize with random seed
    lua_pop(L, 2)? // remove pushed seeds
    luaL_setfuncs(L, randfuncs, 1)?
    return .Ok
}

/* }================================================================== */

/*
 ** {==================================================================
 ** Deprecated functions (for compatibility only)
 ** ===================================================================
 */

/** math.cosh(x) (LUA_COMPAT_MATHLIB). @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_cosh :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.cosh(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.sinh(x) (LUA_COMPAT_MATHLIB). @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_sinh :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.sinh(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.tanh(x) (LUA_COMPAT_MATHLIB). @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_tanh :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.tanh(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

/** math.pow(x, y), C's pow (LUA_COMPAT_MATHLIB). @return 1 result, a float. Raises a type error. */
// Upstream: a lua_CFunction; its type is that function type's
math_pow :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    x := luaL_checknumber(L, 1)?
    y := luaL_checknumber(L, 2)?
    lua_pushnumber(L, l_pow(x, y))
    return .Ok(1)
}

/** math.log10(x) (LUA_COMPAT_MATHLIB). @return 1 result, a float. Raises a type error for a non-number. */
// Upstream: a lua_CFunction; its type is that function type's
math_log10 :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushnumber(L, math.log10(luaL_checknumber(L, 1)?))
    return .Ok(1)
}

// Upstream: the five are compiled only under LUA_COMPAT_MATHLIB; here always, and listed in mathlib only under it

/* }================================================================== */

#if LUA_COMPAT_MATHLIB {
    /** The math library's functions, the deprecated ones, then placeholders for what luaopen_math sets. */
    mathlib :: luaL_Reg.[
        .{name = "abs", func = math_abs},
        .{name = "acos", func = math_acos},
        .{name = "asin", func = math_asin},
        .{name = "atan", func = math_atan},
        .{name = "ceil", func = math_ceil},
        .{name = "cos", func = math_cos},
        .{name = "deg", func = math_deg},
        .{name = "exp", func = math_exp},
        .{name = "tointeger", func = math_toint},
        .{name = "floor", func = math_floor},
        .{name = "fmod", func = math_fmod},
        .{name = "frexp", func = math_frexp},
        .{name = "ult", func = math_ult},
        .{name = "ldexp", func = math_ldexp},
        .{name = "log", func = math_log},
        .{name = "max", func = math_max},
        .{name = "min", func = math_min},
        .{name = "modf", func = math_modf},
        .{name = "rad", func = math_rad},
        .{name = "sin", func = math_sin},
        .{name = "sqrt", func = math_sqrt},
        .{name = "tan", func = math_tan},
        .{name = "type", func = math_type},
        .{name = "atan2", func = math_atan},
        .{name = "cosh", func = math_cosh},
        .{name = "sinh", func = math_sinh},
        .{name = "tanh", func = math_tanh},
        .{name = "pow", func = math_pow},
        .{name = "log10", func = math_log10},
        // placeholders
        .{name = "random", func = null},
        .{name = "randomseed", func = null},
        .{name = "pi", func = null},
        .{name = "huge", func = null},
        .{name = "maxinteger", func = null},
        .{name = "mininteger", func = null}
        // Upstream: ends in {NULL, NULL}; the view's count ends it here
    ]
}
#else {
    /** The math library's functions, then placeholders for what luaopen_math sets. */
    mathlib :: luaL_Reg.[
        .{name = "abs", func = math_abs},
        .{name = "acos", func = math_acos},
        .{name = "asin", func = math_asin},
        .{name = "atan", func = math_atan},
        .{name = "ceil", func = math_ceil},
        .{name = "cos", func = math_cos},
        .{name = "deg", func = math_deg},
        .{name = "exp", func = math_exp},
        .{name = "tointeger", func = math_toint},
        .{name = "floor", func = math_floor},
        .{name = "fmod", func = math_fmod},
        .{name = "frexp", func = math_frexp},
        .{name = "ult", func = math_ult},
        .{name = "ldexp", func = math_ldexp},
        .{name = "log", func = math_log},
        .{name = "max", func = math_max},
        .{name = "min", func = math_min},
        .{name = "modf", func = math_modf},
        .{name = "rad", func = math_rad},
        .{name = "sin", func = math_sin},
        .{name = "sqrt", func = math_sqrt},
        .{name = "tan", func = math_tan},
        .{name = "type", func = math_type},
        // placeholders
        .{name = "random", func = null},
        .{name = "randomseed", func = null},
        .{name = "pi", func = null},
        .{name = "huge", func = null},
        .{name = "maxinteger", func = null},
        .{name = "mininteger", func = null}
        // Upstream: ends in {NULL, NULL}; the view's count ends it here
    ]
}

/*
 ** Open math library
 */
/**
 * Opens the math library: mathlib, pi, huge, maxinteger, mininteger, and random and randomseed over a new generator.
 *
 * @return 1 result, the library's table. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_math :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, mathlib)?
    lua_pushnumber(L, PI)
    lua_setfield(L, -2, "pi")?
    lua_pushnumber(L, math.infinity[lua_Number]()) // Upstream: (lua_Number)HUGE_VAL
    lua_setfield(L, -2, "huge")?
    lua_pushinteger(L, LUA_MAXINTEGER)
    lua_setfield(L, -2, "maxinteger")?
    lua_pushinteger(L, LUA_MININTEGER)
    lua_setfield(L, -2, "mininteger")?
    setrandfunc(L)?
    return .Ok(1)
}
