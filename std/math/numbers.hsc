package math

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"

/*
 * Whole-number helpers every language's math library has: greatest common divisor and least common multiple, sign,
 * whole powers and base-2 logarithms, arithmetic that saturates or says when it can't be done, and for floats, linear
 * interpolation and rounding halves away from zero.
 */

/**
 * Give the greatest common divisor of two integers: the largest that divides both.
 *
 * @tparam T Their type, bound by the arguments: an integer, signed or not.
 * @param a One integer, of any sign.
 * @param b The other.
 * @return The divisor, never negative; gcd(a, 0) is a's magnitude, and gcd(0, 0) is 0. For a signed T, when the answer
 *     is T's least value's magnitude, which T can't hold, as for gcd(MIN, 0) and gcd(MIN, MIN), it wraps to MIN.
 */
gcd :: fn[T](a : T, b : T) -> T {
    x := a
    y := b
    loop {
        if y == 0 {
            break
        }
        next :: x % y
        x = y
        y = next
    }
    return if x < 0 { 0 - x } else { x }
}

/**
 * Give the least common multiple of two integers: the smallest that both divide.
 *
 * @tparam T Their type, bound by the arguments: an integer, signed or not.
 * @param a One integer, of any sign.
 * @param b The other.
 * @return The multiple, never negative; 0 when either is 0. Null when it's more than T holds.
 */
lcm :: fn[T](a : T, b : T) -> T? {
    if a == 0 || b == 0 {
        return 0
    }
    divisor :: gcd(a, b)
    if divisor <= 0 {
        return null
    }
    product :: checked_multiply(a / divisor, b)?
    if product >= 0 {
        return product
    }
    return checked_negate(product)
}

/**
 * Give a number's sign.
 *
 * @tparam T Its type, bound by the argument: a signed integer or a float.
 * @param x The number.
 * @return 1 when it's above zero, -1 when it's below; x itself otherwise, so 0 for 0, -0.0 for -0.0 and a NaN for a
 *     NaN.
 */
sign :: fn[T](x : T) -> T {
    #assert compiler.satisfies(compiler.Signed(T)) || compiler.satisfies(compiler.Float(T))
    if x > 0 {
        return 1
    }
    if x < 0 {
        return 0 - 1
    }
    return x
}

/**
 * Raise an integer to a whole power, by squaring.
 *
 * @tparam T The integer's type, bound by the argument, signed or not.
 * @param base The integer.
 * @param exponent The power; 0 gives 1, even for a base of 0.
 * @return base to the exponent; null when that's past T's range.
 */
integer_power :: fn[T](base : T, exponent : u32) -> T? {
    result : T = 1
    square := base
    left := exponent
    loop {
        if left & 1 != 0 {
            result = checked_multiply(result, square)?
        }
        left >>= 1
        if left == 0 {
            break
        }
        square = checked_multiply(square, square)?
    }
    return result
}

/**
 * Give an integer's base-2 logarithm, rounded down: the index of its highest set bit.
 *
 * @tparam T Its type, bound by the argument: an unsigned integer.
 * @param x The integer.
 * @return The logarithm, 0 for 1 up to the bit width less one; null for 0, which has none.
 */
floor_log2 :: fn[T](x : T) -> u32? {
    if x == 0 {
        return null
    }
    return cast[u32](size_of(T) * 8 - 1) - cast[u32](intrinsics.leading_zeros(x))
}

/**
 * Add two integers, holding the sum to their type's range rather than wrapping.
 *
 * @tparam T Their type, bound by the arguments: an integer, signed or not.
 * @param a The first.
 * @param b The second.
 * @return a + b; T's largest value when the true sum is above it, its least when below.
 */
saturating_add :: fn[T](a : T, b : T) -> T {
    if intrinsics.add_overflows(a, b) {
        return if b > 0 { max_value(T) } else { min_value(T) }
    }
    return a + b
}

/**
 * Subtract one integer from another, holding the difference to their type's range rather than wrapping.
 *
 * @tparam T Their type, bound by the arguments: an integer, signed or not.
 * @param a What's subtracted from.
 * @param b What's subtracted.
 * @return a - b; T's least value when the true difference is below it, as 0 - 1 is for an unsigned T, its largest when
 *     above.
 */
saturating_subtract :: fn[T](a : T, b : T) -> T {
    if intrinsics.subtract_overflows(a, b) {
        return if b > 0 { min_value(T) } else { max_value(T) }
    }
    return a - b
}

/**
 * Divide one integer by another, truncating toward zero as / does, unless that can't be done.
 *
 * @tparam T Their type, bound by the arguments: an integer, signed or not.
 * @param a What's divided.
 * @param b What it's divided by.
 * @return a / b; null when b is 0, or for a signed T when a is its least value and b is -1, whose quotient it can't
 *     hold.
 */
checked_divide :: fn[T](a : T, b : T) -> T? {
    if b == 0 {
        return null
    }
    #if compiler.satisfies(compiler.Signed(T)) {
        if a == min_value(T) && b == -1 {
            return null
        }
    }
    return a / b
}

/**
 * Negate an integer, unless its type can't hold the result.
 *
 * @tparam T Its type, bound by the argument: an integer, signed or not.
 * @param a The integer.
 * @return -a; null for a signed T's least value, and for any unsigned value but 0.
 */
checked_negate :: fn[T](a : T) -> T? {
    if a == 0 {
        return 0
    }
    if min_value(T) == 0 || a == min_value(T) {
        return null
    }
    return 0 - a
}

/**
 * Shift an integer's bits left, unless the shift is as wide as its type or wider.
 *
 * @tparam T Its type, bound by the argument: an integer, signed or not.
 * @param a The integer.
 * @param by How many bits.
 * @return a << by, the bits shifted past the top dropped; null when by is at least T's width in bits.
 */
checked_shift_left :: fn[T](a : T, by : u32) -> T? {
    if cast[usize](by) >= size_of(T) * 8 {
        return null
    }
    return a << by
}

/**
 * Shift an integer's bits right, unless the shift is as wide as its type or wider.
 *
 * @tparam T Its type, bound by the argument: an integer, signed or not.
 * @param a The integer.
 * @param by How many bits.
 * @return a >> by, which copies the sign bit down for a signed T; null when by is at least T's width in bits.
 */
checked_shift_right :: fn[T](a : T, by : u32) -> T? {
    if cast[usize](by) >= size_of(T) * 8 {
        return null
    }
    return a >> by
}

/**
 * Interpolate between two floats in a straight line.
 *
 * @tparam F Their type, bound by the arguments: a float.
 * @param a Where it starts, at t = 0.
 * @param b Where it ends, at t = 1.
 * @param t How far from a to b: 0 gives a and 1 gives b exactly; between, a point between them, and outside, a point
 *     past them on the same line.
 * @return (1 - t) × a + t × b.
 */
lerp :: fn[F](a : F, b : F, t : F) -> F {
    return (1 - t) * a + t * b
}

/**
 * Round a float to the nearest whole number, halfway cases away from zero, as C's round does: 2.5 gives 3 and -2.5
 * gives -3. intrinsics.round_even rounds them to the even one instead.
 *
 * @tparam F Its type, bound by the argument: a float.
 * @param x The float.
 * @return The whole number, of the same type and sign: -0.4 gives -0.0. Whole numbers, infinities and NaNs as they are.
 */
round :: fn[F](x : F) -> F {
    whole :: intrinsics.trunc(x)
    if abs(x - whole) >= 0.5 {
        return whole + intrinsics.copy_sign(cast[F](1), x)
    }
    return whole
}
