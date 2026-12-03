package main

/**
 * Integer division and shifts at their edges (docs/operators.md): the signed minimum over -1 wraps, and a shift by the
 * width or more shifts every bit out. How many of the cases hold, each worth one, as many at compile time as at run
 * time.
 *
 * @param one 1, given so nothing's folded away before it runs.
 * @return How many hold, 19 of 19.
 */
cases :: fn(one : i64) -> int {
    held := 0
    // The minimum over -1: -x, which wraps to x; % and %% give 0
    smallest := cast[i32](-2147483647) - cast[i32](one)
    minus := -cast[i32](one)
    held += if smallest / minus == smallest { 1 } else { 0 }
    held += if smallest % minus == 0 { 1 } else { 0 }
    held += if smallest %% minus == 0 { 1 } else { 0 }
    wide := cast[i64](-9223372036854775807) - one
    held += if wide / -one == wide { 1 } else { 0 }
    // Other divisors of -1 still negate
    held += if cast[i32](7) * cast[i32](one) / minus == -7 { 1 } else { 0 }
    held += if cast[i32](-7) * cast[i32](one) %% cast[i32](3) == 2 { 1 } else { 0 }
    // Shifts by the width or more: 0, or the sign in every bit for a signed >>
    width := cast[u64](64) * cast[u64](one)
    bit := cast[u64](one)
    held += if bit << width == 0 { 1 } else { 0 }
    held += if bit >> width == 0 { 1 } else { 0 }
    held += if (bit << 63) >> (width + 7) == 0 { 1 } else { 0 }
    negative := -one
    held += if negative >> width == -1 { 1 } else { 0 }
    held += if (one << 40) >> width == 0 { 1 } else { 0 }
    held += if negative >>> width == 0 { 1 } else { 0 }
    // Just below the width, still a shift
    held += if bit << (width - 1) == cast[u64](1) << 63 { 1 } else { 0 }
    held += if negative >>> (width - 1) == 1 { 1 } else { 0 }
    // A wider amount than the value: 256 doesn't wrap to 0 for a u8
    small := cast[u8](one)
    held += if small << (cast[u64](256) * cast[u64](one)) == 0 { 1 } else { 0 }
    held += if small << (cast[u64](7) * cast[u64](one)) == 128 { 1 } else { 0 }
    // Compound assignment
    shifted := bit
    shifted <<= width
    held += if shifted == 0 { 1 } else { 0 }
    quotient := smallest
    quotient /= minus
    held += if quotient == smallest { 1 } else { 0 }
    // Element by element
    divided := i32.[-2147483647 - 1, 9, -9, 4] / i32.[-1, -1, 3, 2] * i32.[1, 1, 1, 1] * cast[i32](one)
    held += if divided == i32.[-2147483647 - 1, -9, -3, 2] { 1 } else { 0 }
    return held
}

AT_COMPILE_TIME :: #run cases(1)

/** 42: 19 cases at compile time and at run time, 38, and 4 more. */
main :: fn() -> int {
    return AT_COMPILE_TIME + cases(1) + 4
}
