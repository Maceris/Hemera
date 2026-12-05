package local_generic_functions

import testing from "std:testing"

/*
 * Generic functions declared in a function (docs/functions.md, Nesting Functions): one with a type parameter, one with
 * a compile-time value, one using a type declared before it, and one in a generic function's instances, using that
 * instance's T, each called with more than one set of arguments.
 */

Mode :: enum {
    DOUBLE,
    TRIPLE,
}

/**
 * Call generic functions declared here with two types and two modes.
 *
 * @return 2 + 3 (larger of each pair) + 8 + 9 (scaled) + 5 (boxed and unboxed): 27.
 */
plain :: fn() -> int {
    larger :: fn[T](a: T, b: T) -> T {
        return if a > b { a } else { b }
    }
    scaled :: fn[mode](value: int, mode: Mode) -> int {
        #if mode == .DOUBLE {
            return value * 2
        } #else {
            return value * 3
        }
    }
    Box :: struct[U] {
        held : U,
    }
    unboxed :: fn[U](box: Box[U]) -> U {
        return box.held
    }
    small :: larger(cast[u8](1), cast[u8](2))
    wide :: larger(3.0, 1.5)
    return cast[int](small) + cast[int](wide) + scaled(4, .DOUBLE) + scaled(3, .TRIPLE) + unboxed(Box[int].{ held = 5 })
}

/**
 * Call a generic function declared in a generic function, which uses the instance's T.
 *
 * @param value Paired with an i64; only its type matters.
 * @return The size of a T plus 8, an i64's.
 */
outer :: fn[T](value: T) -> usize {
    sized :: fn[U](other: U) -> usize {
        return size_of(T) + size_of(U)
    }
    return sized(cast[i64](0))
}

calls_generic_functions_declared_in_functions #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, plain(), 27, "2 + 3 + 8 + 9 + 5")
    return .Ok
}

uses_the_instances_types #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, outer(cast[u8](1)), 9, "a u8 and an i64")
    testing.expect_eq(t, outer(cast[u32](1)), 12, "a u32 and an i64")
    return .Ok
}
