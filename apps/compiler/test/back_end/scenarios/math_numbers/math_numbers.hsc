/*
 * std/math's whole-number helpers: gcd and lcm, sign, integer_power and floor_log2, saturating and checked arithmetic
 * at their types' edges, and lerp and round for floats.
 */
package math_numbers

import math from "std:math"
import testing from "std:testing"

divides #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, math.gcd(12, 18), 6, "12 and 18")
    testing.expect_eq(t, math.gcd(-12, 18), 6, "a negative one")
    testing.expect_eq(t, math.gcd(12, -18), 6, "the other negative")
    testing.expect_eq(t, math.gcd(0, 7), 7, "with 0")
    testing.expect_eq(t, math.gcd(0, 0), 0, "both 0")
    testing.expect_eq(t, math.gcd(cast[u64](1) << 40, cast[u64](1) << 20), cast[u64](1) << 20, "unsigned")
    testing.expect_eq(t, math.gcd(min_value(i32), 0), min_value(i32), "MIN's magnitude wraps")
    testing.expect_eq(t, math.lcm(4, 6), 12, "4 and 6")
    testing.expect_eq(t, math.lcm(-4, 6), 12, "a negative one")
    testing.expect_eq(t, math.lcm(0, 6), 0, "with 0")
    testing.expect_none(t, math.lcm(cast[u8](16), cast[u8](17)), "past u8")
    testing.expect_eq(t, math.lcm(cast[u8](15), cast[u8](17)), 255, "just within u8")
    return .Ok
}

signs #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, math.sign(-5), -1, "negative")
    testing.expect_eq(t, math.sign(0), 0, "zero")
    testing.expect_eq(t, math.sign(min_value(i64)), -1, "the least i64")
    testing.expect_eq(t, math.sign(2.5), 1.0, "a float")
    testing.expect_eq(t, math.sign(-0.25), -1.0, "a negative float")
    nan :: math.sign(0.0 / 0.0)
    testing.expect(t, nan != nan, "a NaN")
    return .Ok
}

raises_powers #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, math.integer_power(3, 4), 81, "3^4")
    testing.expect_eq(t, math.integer_power(-2, 3), -8, "a negative base")
    testing.expect_eq(t, math.integer_power(0, 0), 1, "0^0")
    testing.expect_eq(t, math.integer_power(cast[u64](2), 63), cast[u64](1) << 63, "the top bit")
    testing.expect_none(t, math.integer_power(cast[u64](2), 64), "past u64")
    testing.expect_none(t, math.integer_power(cast[i32](10), 10), "past i32")
    testing.expect_eq(t, math.integer_power(cast[i8](-2), 7), -128, "the least i8")
    testing.expect_eq(t, math.floor_log2(cast[u32](1)), 0, "of 1")
    testing.expect_eq(t, math.floor_log2(cast[u32](1000)), 9, "of 1000")
    testing.expect_eq(t, math.floor_log2(max_value(u64)), 63, "of the largest u64")
    testing.expect_none(t, math.floor_log2(cast[u16](0)), "of 0")
    return .Ok
}

saturates #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, math.saturating_add(cast[u8](200), cast[u8](100)), 255, "up to the top")
    testing.expect_eq(t, math.saturating_add(cast[i8](-100), cast[i8](-100)), -128, "down to the bottom")
    testing.expect_eq(t, math.saturating_add(cast[i8](100), cast[i8](-100)), 0, "within range")
    testing.expect_eq(t, math.saturating_subtract(cast[u8](1), cast[u8](2)), 0, "unsigned below 0")
    testing.expect_eq(t, math.saturating_subtract(cast[i8](100), cast[i8](-100)), 127, "signed above the top")
    testing.expect_eq(t, math.saturating_subtract(cast[i8](-100), cast[i8](100)), -128, "signed below the bottom")
    return .Ok
}

checks #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, math.checked_divide(7, 2), 3, "truncated")
    testing.expect_eq(t, math.checked_divide(-7, 2), -3, "toward zero")
    testing.expect_none(t, math.checked_divide(7, 0), "by 0")
    testing.expect_none(t, math.checked_divide(min_value(i32), -1), "MIN / -1")
    testing.expect_eq(t, math.checked_divide(max_value(u32), cast[u32](1)), max_value(u32), "unsigned")
    testing.expect_eq(t, math.checked_negate(5), -5, "negated")
    testing.expect_none(t, math.checked_negate(min_value(i16)), "MIN")
    testing.expect_none(t, math.checked_negate(cast[u8](1)), "unsigned")
    testing.expect_eq(t, math.checked_negate(cast[u8](0)), 0, "unsigned 0")
    testing.expect_eq(t, math.checked_shift_left(cast[u8](0x81), 1), 0x02, "the top bit dropped")
    testing.expect_none(t, math.checked_shift_left(cast[u8](1), 8), "as wide as u8")
    testing.expect_eq(t, math.checked_shift_right(cast[i8](-128), 7), -1, "the sign copied")
    testing.expect_none(t, math.checked_shift_right(cast[u64](1), 64), "as wide as u64")
    return .Ok
}

interpolates_and_rounds #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, math.lerp(10.0, 20.0, 0.0), 10.0, "at the start")
    testing.expect_eq(t, math.lerp(10.0, 20.0, 1.0), 20.0, "at the end")
    testing.expect_eq(t, math.lerp(10.0, 20.0, 0.25), 12.5, "a quarter of the way")
    testing.expect_eq(t, math.lerp(cast[f32](0.1), cast[f32](0.7), cast[f32](1.0)), cast[f32](0.7), "f32's end exactly")
    testing.expect_eq(t, math.lerp(10.0, 20.0, 2.0), 30.0, "past the end")
    testing.expect_eq(t, math.round(2.5), 3.0, "a half up")
    testing.expect_eq(t, math.round(-2.5), -3.0, "a half down")
    testing.expect_eq(t, math.round(2.4999), 2.0, "under a half")
    testing.expect_eq(t, math.round(0.49999999999999994), 0.0, "the float just under a half")
    testing.expect_eq(t, math.round(cast[f32](-7.5)), cast[f32](-8.0), "f32")
    testing.expect_eq(t, math.round(4503599627370497.0), 4503599627370497.0, "already whole")
    return .Ok
}
