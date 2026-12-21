package branch_hints

import intrinsics from "base:intrinsics"
import os

/**
 * Count with branch hints (docs/control_flow.md, Likely and Unlikely Branches) on every kind of condition: an if's, a
 * loop's while, one held in a variable, and an expect whose expected value is a variable rather than a constant. The
 * hints change nothing but speed, so each count is what it would be without them.
 *
 * @param one 1, given so nothing's folded away before it runs.
 * @return 21 in all: 7 for the rare branch's 7 runs out of 100, 10 for the loop, 3 for the held values and 1 for
 *     the expect.
 */
cases :: fn(one : int) -> int {
    rare := 0
    for i in 0..<100 * one {
        if intrinsics.unlikely(i % 15 == 0) {
            rare += 1
        }
    }
    counted := 0
    loop {
        counted += 1
    }
    while intrinsics.likely(counted < 10 * one)
    held := 0
    yes := intrinsics.likely(one == 1)
    no := intrinsics.unlikely(one == 2)
    held += if yes { 1 } else { 0 }
    held += if !no { 1 } else { 0 }
    held += if intrinsics.expect(one > 0, true) { 1 } else { 0 }
    expected := one == 1
    unexpected := if intrinsics.expect(one == 3, expected) { 1 } else { 0 }
    return rare + counted + held + 1 - unexpected
}

/** Whether a hook is set, branched on with unlikely, as an interpreter checks it before each instruction. */
hooked :: fn(trap : int) -> int {
    if intrinsics.unlikely(trap != 0) {
        return 7
    }
    return 3
}

AT_COMPILE_TIME :: #run cases(1)

/** 42: 21 from cases at compile time and 21 at run time, and hooked's 7 for a set hook, less 7. */
main :: fn() -> int {
    one :: cast[int](os.arguments().count)
    return AT_COMPILE_TIME + cases(one) + hooked(one) - 7
}
