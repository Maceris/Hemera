/*
 * A hosted program dividing by a 0 it's given at run time: the check before the division fails through the hosted
 * context's assertion handler, naming where it was (docs/operators.md), and ends the program with
 * runtime.ASSERTION_EXIT_CODE rather than the CPU's fault.
 */
package division_by_zero

import os

main :: fn() -> int {
    divisor := cast[int](os.arguments().count) - 1
    return 84 / divisor
}
