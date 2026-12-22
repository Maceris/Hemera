/*
 * std:testing over Results that own what they hold: each expectation releases what it's given and doesn't hand back,
 * once. And a failure's text that's too long, which is cut at a whole character, with a mark. main gives 42, or the
 * number of the first check that failed.
 */

package testing_owned

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"

/** An error that owns something, and counts its release where released points. */
Problem :: struct #owned(release_problem) {
    code : int,
    released : ptr[mut int],
}

release_problem :: fn(problem : Problem) {
    problem.released^ += 1
    compiler.forget(problem)
}

/** Fails with code, or gives 5 for 0. */
attempt :: fn(code : int, released #escaping : ptr[mut int]) -> Result[int, Problem] {
    if code != 0 {
        return .Error(Problem.{code, released})
    }
    return .Ok(5)
}

/** An owner that's the value, not the error. */
make :: fn(good : bool, released #escaping : ptr[mut int]) -> Result[Problem, bool] {
    if !good {
        return .Error(false)
    }
    return .Ok(Problem.{1, released})
}

/** Every expectation that takes a Result; the last fails, after 3 released. */
expects :: fn(t : ptr[mut testing.T], released #escaping : ptr[mut int]) -> testing.Outcome {
    value :: testing.require_ok(t, attempt(0, released), "it works")?
    testing.expect_eq(t, value, 5, "what it gives is handed back")
    testing.expect_ok(t, attempt(0, released), "it works again")
    testing.expect_any_error(t, attempt(3, released), "it fails")
    made := testing.require_ok(t, make(true, released), "it's made")?
    testing.expect_eq(t, released^, 1, "what's handed back isn't released")
    compiler.release(made)
    testing.expect_ok(t, make(true, released), "one only looked at is released")
    testing.expect_eq(t, released^, 3, "once each")
    testing.require_ok(t, attempt(9, released), "this one fails")?
    return .Ok
}

/** A note of 99 two-byte characters after an a, which the limit would cut in half. */
fails_at_length :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text : u8[199]
    text[0] = 'a'
    for i in 0..<99 {
        text[1 + i * 2] = 0xC3
        text[2 + i * 2] = 0xA9
    }
    testing.fail(t, bit_cast[string](text[..]))
    return .Ok
}

main :: fn() -> int {
    released := runtime.new(int)
    defer runtime.free(released)
    t := testing.T.{}
    _ = expects(&t, released)
    if t.failure_count != 1 {
        return 1
    }
    if released^ != 4 {
        return 2
    }
    long := testing.T.{}
    _ = fails_at_length(&long)
    if long.failure_count != 1 {
        return 3
    }
    // 160 bytes at most: the a, whole characters, and the mark, so one byte is left over
    message :: long.failures[0].message
    if message.count != 160 {
        return cast[int](message.count)
    }
    return 42
}
