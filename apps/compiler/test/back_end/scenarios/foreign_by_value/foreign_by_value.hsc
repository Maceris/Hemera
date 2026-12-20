/*
 * A #foreign function taking a struct by value with a Hemera string in it, which C has nothing like: the error names
 * this file, though the foreign function's code is made apart from any function's body. Never run.
 */

package foreign_by_value

KERNEL32 :: #library("kernel32")

Pair :: struct {
    a : string,
    b : u64,
}

takes_pair #foreign(KERNEL32) : fn(pair : Pair) -> u32 : ---

main :: fn() -> int {
    return cast[int](takes_pair(Pair.{a = "one", b = 2}))
}
