package runtime

import intrinsics from "base:intrinsics"

/*
 * What no processor has an instruction for on an i128 or u128: division, and conversion to and from floats. The compiler
 * calls these where a program does either, since the C library's helpers for them (__udivti3 and the rest) aren't there
 * without one.
 */

/**
 * Divide a u128 by a u64, when the quotient fits a u64.
 *
 * @param high The number's top half, below divisor: otherwise the quotient doesn't fit, and is wrong.
 * @param low Its bottom half.
 * @param divisor What it's divided by, not 0.
 * @return The quotient, and what's left over, below divisor.
 */
// SPEC: Knuth, The Art of Computer Programming, volume 2, 4.3.1, algorithm D, of two digits of 32 bits
divide_u128_by_u64 #no_context :: fn(high : u64, low : u64, divisor : u64) -> (u64, u64) {
    // With the divisor's top bit set, a digit guessed from its top half is at most 2 too large
    shift :: intrinsics.leading_zeros(divisor)
    by := divisor << shift
    by_high :: by >> 32
    by_low :: by & 0xffff_ffff
    top :: if shift == 0 { high } else { high << shift | low >> (64 - shift) }
    rest :: low << shift

    first := top / by_high
    left := top - first * by_high
    for step in 0..<2 {
        if left < 1 << 32 && (first >= 1 << 32 || first * by_low > (left << 32 | rest >> 32)) {
            first -= 1
            left += by_high
        }
    }
    // These wrap: what's left is below the divisor
    middle :: (top << 32 | rest >> 32) - first * by
    second := middle / by_high
    left = middle - second * by_high
    for step in 0..<2 {
        if left < 1 << 32 && (second >= 1 << 32 || second * by_low > (left << 32 | (rest & 0xffff_ffff))) {
            second -= 1
            left += by_high
        }
    }
    over :: (middle << 32 | (rest & 0xffff_ffff)) - second * by
    return (first << 32) + second, over >> shift
}

/**
 * Divide a u128.
 *
 * @param number The number.
 * @param divisor What it's divided by, not 0: the compiler checks before it calls this.
 * @return The quotient, rounded down.
 */
divide_u128 #no_context :: fn(number : u128, divisor : u128) -> u128 {
    high :: cast[u64](number >> 64)
    low :: cast[u64](number)
    by_high :: cast[u64](divisor >> 64)
    by_low :: cast[u64](divisor)
    if by_high == 0 {
        if high == 0 {
            return low / by_low
        }
        quotient, _ :: divide_u128_by_u64(high % by_low, low, by_low)
        return cast[u128](high / by_low) << 64 | quotient
    }
    if number < divisor {
        return 0
    }
    /*
     * The quotient fits a u64. Of half the number by the divisor's top 64 bits, it's right or 1 too large, so 1 less is
     * right or 1 too small.
     */
    // SPEC: Warren, Hacker's Delight, 9-5, unsigned doubleword division
    shift :: intrinsics.leading_zeros(by_high)
    halved :: number >> 1
    guess, _ :: divide_u128_by_u64(cast[u64](halved >> 64), cast[u64](halved), cast[u64](divisor << shift >> 64))
    quotient := cast[u128](guess) << shift >> 63
    if quotient != 0 {
        quotient -= 1
    }
    if number - quotient * divisor >= divisor {
        quotient += 1
    }
    return quotient
}

/**
 * What dividing a u128 leaves over.
 *
 * @param number The number.
 * @param divisor What it's divided by, not 0.
 * @return The remainder, below divisor.
 */
remainder_u128 #no_context :: fn(number : u128, divisor : u128) -> u128 {
    return number - divide_u128(number, divisor) * divisor
}

/** How far an i128 is from 0, which a u128 holds for every one. */
magnitude_i128 #no_context :: fn(number : i128) -> u128 {
    bits :: bit_cast[u128](number)
    return if number < 0 { 0 - bits } else { bits }
}

/**
 * Divide an i128.
 *
 * @param number The number.
 * @param divisor What it's divided by, not 0. The least i128 by -1 wraps to itself.
 * @return The quotient, rounded toward 0.
 */
divide_i128 #no_context :: fn(number : i128, divisor : i128) -> i128 {
    quotient :: bit_cast[i128](divide_u128(magnitude_i128(number), magnitude_i128(divisor)))
    return if (number < 0) != (divisor < 0) { 0 - quotient } else { quotient }
}

/**
 * What dividing an i128 leaves over.
 *
 * @param number The number.
 * @param divisor What it's divided by, not 0.
 * @return The remainder, nearer 0 than divisor is, with number's sign.
 */
remainder_i128 #no_context :: fn(number : i128, divisor : i128) -> i128 {
    return number - divide_i128(number, divisor) * divisor
}

/**
 * Split a u128 past a u64's range into its top 64 bits and how far they were moved, for a float to be made of.
 *
 * @param number The number, 2^64 or more.
 * @return The top 64 bits, the lowest of them set if any below was, so that rounding them to fewer rounds the number;
 *     and how many bits were below, 1 to 64: the number is about the first × 2^the second.
 */
top_of_u128 #no_context :: fn(number : u128) -> (u64, u32) {
    below :: 64 - cast[u32](intrinsics.leading_zeros(cast[u64](number >> 64)))
    top :: cast[u64](number >> below)
    lost :: number != cast[u128](top) << below
    return if lost { top | 1 } else { top }, below
}

/** A u128 as an f64: the nearest, or of two as near the even one. */
f64_of_u128 #no_context :: fn(number : u128) -> f64 {
    if number >> 64 == 0 {
        return cast[f64](cast[u64](number))
    }
    top, below :: top_of_u128(number)
    return cast[f64](top) * bit_cast[f64]((1023 + cast[u64](below)) << 52)
}

/** A u128 as an f32: the nearest, or of two as near the even one; infinity from 2^128 - 2^103 on. */
f32_of_u128 #no_context :: fn(number : u128) -> f32 {
    if number >> 64 == 0 {
        return cast[f32](cast[u64](number))
    }
    top, below :: top_of_u128(number)
    return cast[f32](top) * bit_cast[f32]((127 + below) << 23)
}

/** A u128 as an f16: the nearest, or of two as near the even one; infinity from 65520 on. */
f16_of_u128 #no_context :: fn(number : u128) -> f16 {
    return cast[f16](cast[u64](min(number, 0xffff_ffff)))
}

/** An i128 as an f64, as f64_of_u128 rounds. */
f64_of_i128 #no_context :: fn(number : i128) -> f64 {
    size :: f64_of_u128(magnitude_i128(number))
    return if number < 0 { -size } else { size }
}

/** An i128 as an f32, as f32_of_u128 rounds. */
f32_of_i128 #no_context :: fn(number : i128) -> f32 {
    size :: f32_of_u128(magnitude_i128(number))
    return if number < 0 { -size } else { size }
}

/** An i128 as an f16, as f16_of_u128 rounds. */
f16_of_i128 #no_context :: fn(number : i128) -> f16 {
    size :: f16_of_u128(magnitude_i128(number))
    return if number < 0 { -size } else { size }
}

/** How far a number is from 0, its fraction dropped: 2^128 - 1 from there on, and 0 for a NaN. */
magnitude_of_f64 #no_context :: fn(number : f64) -> u128 {
    bits :: bit_cast[u64](number)
    exponent :: (bits >> 52) & 0x7ff
    fraction :: bits & 0x000f_ffff_ffff_ffff
    if exponent < 1023 || (exponent == 0x7ff && fraction != 0) {
        return 0
    }
    power :: exponent - 1023
    if power >= 128 {
        return ~cast[u128](0)
    }
    significand :: cast[u128](fraction | 0x0010_0000_0000_0000)
    return if power >= 52 { significand << (power - 52) } else { significand >> (52 - power) }
}

/** An f64 as a u128, its fraction dropped: 0 below 0 and for a NaN, and the most a u128 is past that. */
u128_of_f64 #no_context :: fn(number : f64) -> u128 {
    return if number < 0.0 { 0 } else { magnitude_of_f64(number) }
}

/** An f64 as an i128, its fraction dropped: the least or most an i128 is past those, and 0 for a NaN. */
i128_of_f64 #no_context :: fn(number : f64) -> i128 {
    size :: magnitude_of_f64(number)
    limit :: cast[u128](1) << 127
    if number < 0.0 {
        return bit_cast[i128](0 - min(size, limit))
    }
    return bit_cast[i128](min(size, limit - 1))
}
