/*
 * Divisions whose divisors the bounds prover proves at least 1, which need no check for 0 (docs/operators.md), beside
 * one it can't prove, which keeps its check. Each function's divisions are what its name says; main adds up what they
 * give, 42.
 */
package proven_divisors

import os

// After d > 0: at least 1, but an int may be anything above, so only the check for 0 goes.
positive_int :: fn(x : int, d : int) -> int {
    if d > 0 {
        return x / d
    }
    return 0
}

// A u32 that isn't 0: at least 1, and at most what a u32 holds.
nonzero_u32 :: fn(x : u32, d : u32) -> u32 {
    if d != 0 {
        return x % d
    }
    return 0
}

// Leaving when it's 0, then dividing, and dividing into it.
after_return :: fn(x : u64, d : u64) -> u64 {
    if d == 0 {
        return 0
    }
    quotient := x / d
    quotient /= d
    return quotient
}

// A loop counting from 1.
over_range :: fn(x : int) -> int {
    total := 0
    for i in 1..<4 {
        total += x %% i
    }
    return total
}

// Nothing known of d: the check stays.
unproven :: fn(x : int, d : int) -> int {
    return x / d
}

main :: fn() -> int {
    // os.arguments().count is 1, so nothing's folded away before it runs
    one :: cast[int](os.arguments().count)
    a := positive_int(84 * one, 4 * one)
    b := cast[int](nonzero_u32(cast[u32](17 * one), cast[u32](5 * one)))
    c := cast[int](after_return(cast[u64](72 * one), cast[u64](3 * one)))
    d := over_range(7 * one)
    e := unproven(30 * one, 3 * one)
    // 21 + 2 + 8 + (0 + 1 + 1) + 10
    return a + b + c + d + e - 1
}
