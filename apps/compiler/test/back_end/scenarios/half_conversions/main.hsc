package main

/** What an f16 of these bits is, worked out from what its bits mean, as an f64, which holds each exactly. Not a NaN. */
value_of_bits :: fn(bits : u16) -> f64 {
    exponent := cast[int]((bits >> 10) & 0x1F)
    significand := cast[f64](bits & 0x3FF)
    scale : f64 = 1.0 / 16777216.0 // 2^-24, what a subnormal's fraction counts
    if exponent != 0 {
        significand += 1024.0
        for step in 1..<exponent {
            scale *= 2.0
        }
    }
    value := significand * scale
    return if (bits & 0x8000) != 0 { -value } else { value }
}

bits_of :: fn(half : f16) -> u16 {
    return bit_cast[u16](half)
}

/**
 * Converts every f16 to and from f32 and f64, and what's halfway between each and the next, and just past it: 0 if all
 * are what IEEE 754 says, or which kind of case wasn't.
 */
check :: fn(count : u32) -> int {
    for i in 0..<count {
        bits := cast[u16](i)
        half := bit_cast[f16](bits)
        if (bits & 0x7C00) == 0x7C00 {
            single := cast[f32](half)
            double := cast[f64](half)
            if (bits & 0x3FF) != 0 {
                /*
                 * A NaN stays one both ways, with its sign and payload; one there and back optimized away isn't made
                 * quiet
                 */
                if single == single || double == double {
                    return 1
                }
                if (bits_of(cast[f16](single)) | 0x200) != (bits | 0x200)
                    || (bits_of(cast[f16](double)) | 0x200) != (bits | 0x200) {
                    return 2
                }
            }
            else {
                if single * 0.5 != single || (single > 0.0) != (bits < 0x8000) {
                    return 3
                }
                if bits_of(cast[f16](single)) != bits || bits_of(cast[f16](double)) != bits {
                    return 4
                }
            }
            continue
        }
        exact := value_of_bits(bits)
        if cast[f64](half) != exact || cast[f64](cast[f32](half)) != exact {
            return 5
        }
        // -0 too, whose sign == doesn't see
        if bits_of(cast[f16](exact)) != bits || bits_of(cast[f16](cast[f32](half))) != bits {
            return 6
        }
        // Halfway to the next, away from 0, goes to the even one; the largest's next would be 65536, and gives infinity
        next := bits + 1
        after := if (next & 0x7FFF) == 0x7C00 { exact + exact / 2047.0 } else { value_of_bits(next) }
        middle := (exact + after) / 2.0
        even := if (bits & 1) == 0 { bits } else { next }
        if bits_of(cast[f16](middle)) != even || bits_of(cast[f16](cast[f32](middle))) != even {
            return 7
        }
        // The f64s and f32s either side of halfway go to the nearer
        below := bit_cast[f64](bit_cast[u64](middle) - 1)
        above := bit_cast[f64](bit_cast[u64](middle) + 1)
        if bits_of(cast[f16](below)) != bits || bits_of(cast[f16](above)) != next {
            return 8
        }
        single_middle := bit_cast[u32](cast[f32](middle))
        if bits_of(cast[f16](bit_cast[f32](single_middle - 1))) != bits {
            return 9
        }
        if bits_of(cast[f16](bit_cast[f32](single_middle + 1))) != next {
            return 10
        }
    }
    // Far outside: infinity, and 0 with the sign, subnormal f32s and f64s included
    huge : f64 = 1e300
    tiny : f64 = -1e-300
    if bits_of(cast[f16](huge)) != 0x7C00 || bits_of(cast[f16](cast[f32](-1e38))) != 0xFC00 {
        return 11
    }
    if bits_of(cast[f16](tiny)) != 0x8000 || bits_of(cast[f16](bit_cast[f64](cast[u64](1)))) != 0 {
        return 12
    }
    if bits_of(cast[f16](bit_cast[f32](cast[u32](0x80000001)))) != 0x8000 {
        return 13
    }
    return 0
}

/** f16's own arithmetic and conversions from integers, a scalar's and a vector's. */
arithmetic :: fn(n : int) -> int {
    a := cast[f16](n)
    b := a / 3.0
    if bits_of(b) != 0x5300 {
        return 14
    } // 56
    lanes := vector[f32, 4].{1.0, 0.5, cast[f32](n), -2.0}
    halves := cast[vector[f16, 4]](lanes)
    back := cast[vector[f32, 4]](halves + halves)
    if back[0] != 2.0 || back[1] != 1.0 || back[2] != cast[f32](n * 2) || back[3] != -4.0 {
        return 15
    }
    return 0
}

/** Some of them at compile time too. */
AT_COMPILE_TIME :: #run check(600)

/** 42 when every conversion is right; otherwise which wasn't, and 100 more for one at compile time. */
main :: fn() -> int {
    if AT_COMPILE_TIME != 0 {
        return 100 + AT_COMPILE_TIME
    }
    found := check(65536)
    if found != 0 {
        return found
    }
    found = arithmetic(168)
    if found != 0 {
        return found
    }
    return 42
}
