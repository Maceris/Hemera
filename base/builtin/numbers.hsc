package builtin

import compiler from "base:compiler"

/*
 * The comparisons and roundings nearly every program writes for itself. A package that declares
 * one of these names uses its own (docs/packages.md, Builtins).
 */

/**
 * Give the smaller of two values.
 *
 * @tparam T Their type, bound by the arguments: an integer, float or char.
 * @param a The first value.
 * @param b The second value.
 * @return b when it's less than a; a otherwise, so a when they're equal or unordered, as when either is a NaN.
 */
min #no_context :: fn[T : compiler.Ordered](a : T, b : T) -> T {
    return if b < a { b } else { a }
}

/**
 * Give the larger of two values.
 *
 * @tparam T Their type, bound by the arguments: an integer, float or char.
 * @param a The first value.
 * @param b The second value.
 * @return b when a is less than it; a otherwise, so a when they're equal or unordered, as when either is a NaN.
 */
max #no_context :: fn[T : compiler.Ordered](a : T, b : T) -> T {
    return if a < b { b } else { a }
}

/**
 * Give a value held within a range: low when it's below it, high when it's above it.
 *
 * @tparam T Their type, bound by the arguments: an integer, float or char.
 * @param value The value to hold within the range.
 * @param low The range's smallest value.
 * @param high The range's largest value, at least low. When it's less, the result is low for a value below low
 *     and high for any other.
 * @return low when value is less than low; otherwise high when high is less than value; otherwise value, which a NaN
 *     value is too.
 */
clamp #no_context :: fn[T : compiler.Ordered](value : T, low : T, high : T) -> T {
    if value < low {
        return low
    }
    return if high < value { high } else { value }
}

/**
 * Round a number up to a multiple of an alignment, like a size up to whole pages.
 *
 * @tparam T Their type, bound by the arguments: an unsigned integer.
 * @param value The number to round.
 * @param alignment What to round to: a power of two, 1 or more. Anything else gives a meaningless result.
 * @return The smallest multiple of alignment that's at least value: value itself when it's one already. When that
 *     multiple is more than T holds, it wraps to 0.
 */
align_up #no_context :: fn[T : compiler.Unsigned](value : T, alignment : T) -> T {
    return (value + (alignment - 1)) & ~(alignment - 1)
}

/**
 * Round a number down to a multiple of an alignment, like an address down to its page's start.
 *
 * @tparam T Their type, bound by the arguments: an unsigned integer.
 * @param value The number to round.
 * @param alignment What to round to: a power of two, 1 or more. Anything else gives a meaningless result.
 * @return The largest multiple of alignment that's at most value: value itself when it's one already.
 */
align_down #no_context :: fn[T : compiler.Unsigned](value : T, alignment : T) -> T {
    return value & ~(alignment - 1)
}

/**
 * Tell whether a number is a power of two: exactly one of its bits is set.
 *
 * @tparam T Its type, bound by the argument: an unsigned integer.
 * @param value The number.
 * @return True for 1, 2, 4, 8 and so on; false for 0 and for any number with more than one bit set.
 */
is_power_of_two #no_context :: fn[T : compiler.Unsigned](value : T) -> bool {
    return value != 0 && value & (value - 1) == 0
}

/**
 * Round a number up to a power of two, like a table's capacity up to one a mask can wrap.
 *
 * @tparam T Its type, bound by the argument: an unsigned integer.
 * @param value The number.
 * @return The smallest power of two that's at least value: value itself when it's one already, and 1 for 0. When
 *     value is more than T's largest power of two, it's 0.
 */
next_power_of_two #no_context :: fn[T : compiler.Unsigned](value : T) -> T {
    if value <= 1 {
        return 1
    }
    // Every bit below value - 1's highest set, then one more
    bits := value - 1
    shift : T = 1
    loop {
        bits |= bits >> shift
        shift <<= 1
    }
    while shift < cast[T](size_of(T) * 8)
    return bits + 1
}
