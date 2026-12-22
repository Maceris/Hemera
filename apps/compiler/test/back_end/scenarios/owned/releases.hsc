/*
 * What releases an owner, counted: #release however a function is left, owners moved into unions and out of them,
 * unions that are #owned themselves, and dynamic arrays of owners filled in a loop.
 */

package owned_test

import compiler from "base:compiler"
import runtime from "base:runtime"
import testing from "std:testing"

/** An owner that counts its release where released points. */
Counted :: struct #owned(release_counted) {
    id : int,
    released : ptr[mut int],
}

release_counted :: fn(counted : Counted) {
    counted.released^ += 1
    compiler.forget(counted)
}

/** A plain struct, which owns nothing. */
Plain :: struct {
    id : int,
}

plain_of :: fn(counted : ptr[Counted]) -> Result[Plain, string] {
    if counted.id < 0 {
        return .Error("negative")
    }
    return .Ok(Plain.{id = counted.id})
}

returns_from_arms :: fn(id : int, released #escaping : ptr[mut int]) -> Plain {
    counted #release := Counted.{id = id, released = released}
    match plain_of(&counted) {
        case Ok(plain) => return plain
        case Error(why) => return Plain.{id = cast[int](why.count)}
    }
}

returns_a_number :: fn(id : int, released #escaping : ptr[mut int]) -> int {
    counted #release := Counted.{id = id, released = released}
    return counted.id * 2
}

/** Its result is worked out before what it's from is released. */
returns_from_a_case :: fn(id : int, released #escaping : ptr[mut int]) -> int {
    switch id {
        case 1:
            first #release := Counted.{id = 10, released = released}
            return first.id
        case 2: {
            second #release := Counted.{id = 20, released = released}
            return second.id
        }
    }
    return 0
}

takes_two :: fn(a #release : Counted, b #release : Counted, early : bool) -> int {
    if early {
        return a.id
    }
    return a.id + b.id
}

leaves_loops :: fn(released #escaping : ptr[mut int]) -> int {
    total := 0
    for i in 0..<5 {
        counted #release := Counted.{id = i, released = released}
        if i == 1 {
            continue
        }
        if i == 3 {
            break
        }
        total += counted.id
    }
    return total
}

passes_errors_on :: fn(fails : bool, released #escaping : ptr[mut int]) -> Result[int, string] {
    counted #release := Counted.{id = if fails { -1 } else { 4 }, released = released}
    plain := plain_of(&counted)?
    return .Ok(plain.id)
}

releases_however_a_function_is_left #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    released := runtime.new(int)
    defer runtime.free(released)
    testing.expect_eq(t, returns_from_arms(7, released).id, 7, "the arm's result is whole")
    testing.expect_eq(t, released^, 1, "a return from a match's arm releases")
    testing.expect_eq(t, returns_from_arms(-1, released).id, 8, "the other arm's too")
    testing.expect_eq(t, released^, 2, "and the other arm's return")
    testing.expect_eq(t, returns_a_number(4, released), 8, "a number worked out from the owner")
    testing.expect_eq(t, released^, 3, "a plain return releases")
    testing.expect_eq(t, returns_from_a_case(1, released) + returns_from_a_case(2, released), 30, "both cases")
    testing.expect_eq(t, released^, 5, "a case's own local is released, in a block or not")
    testing.expect_eq(t, returns_from_a_case(3, released), 0, "no case")
    testing.expect_eq(t, released^, 5, "nothing was made, so nothing's released")

    a :: Counted.{id = 1, released = released}
    b :: Counted.{id = 2, released = released}
    testing.expect_eq(t, takes_two(a, b, true), 1, "left early")
    testing.expect_eq(t, released^, 7, "both parameters are released, though one wasn't used")

    testing.expect_eq(t, leaves_loops(released), 2, "0 and 2: 1 went on, and 3 left")
    testing.expect_eq(t, released^, 11, "each time around releases its own, and so do continue and break")

    testing.expect_ok(t, passes_errors_on(false, released), "4 isn't negative")
    testing.expect_error(t, passes_errors_on(true, released), "negative", "the error is passed on")
    testing.expect_eq(t, released^, 13, "? releases as it leaves")
    return .Ok
}

/** Released in the reverse of the order they were made, as defers run. */
releases_newest_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    order := runtime.new(int[..])
    defer runtime.free(order)
    defer runtime.array_free(order)
    {
        first #release := Ordered.{id = 1, order = order}
        second #release := Ordered.{id = 2, order = order}
        defer runtime.array_add(order, 3)
        testing.expect_eq(t, first.id + second.id, 3, "both are there until the block ends")
    }
    want :: int.[3, 2, 1]
    testing.expect_same_items(t, order^[..], want[..], "the defer, then the second, then the first")
    return .Ok
}

Ordered :: struct #owned(release_ordered) {
    id : int,
    order : ptr[mut int[..]],
}

release_ordered :: fn(ordered : Ordered) {
    runtime.array_add(ordered.order, ordered.id)
    compiler.forget(ordered)
}

/** An owner of what it holds, if anything. */
Slot :: union #owned(release_slot) {
    Empty,
    Number(int),
    Full(Counted),
}

release_slot :: fn(slot : Slot) {
    match slot {
        case Full(counted) => counted.released^ += 1
        case _ => {}
    }
    compiler.forget(slot)
}

held_by :: fn(slot : ptr[Slot]) -> int {
    match slot^ {
        case Empty => return 1
        case Number(n) => return n
        case Full(counted) => return counted.id
    }
}

makes :: fn(good : bool, released #escaping : ptr[mut int]) -> Result[Counted, Counted] {
    counted := Counted.{id = 1, released = released}
    if good {
        return .Ok(counted)
    }
    return .Error(counted)
}

/** What makes gives, its error moved from one Result into another. */
makes_a_number :: fn(good : bool, released #escaping : ptr[mut int]) -> Result[int, Counted] {
    match makes(good, released) {
        case Ok(counted) => {
            compiler.release(counted)
            return .Ok(5)
        }
        case Error(counted) => return .Error(counted)
    }
}

moves_owners_into_unions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    released := runtime.new(int)
    defer runtime.free(released)
    testing.expect_ok(t, makes_a_number(true, released), "made, and released where it was used")
    testing.expect_eq(t, released^, 1, "once")
    match makes_a_number(false, released) {
        case Ok(n) => testing.fail(t, "it was told to fail")
        case Error(counted) => compiler.release(counted)
    }
    testing.expect_eq(t, released^, 2, "the error came through both, and is released here")

    {
        empty #release := Slot.Empty
        number #release := Slot.Number(3)
        full #release := Slot.Full(Counted.{id = 2, released = released})
        testing.expect_eq(
            t,
            held_by(&empty) + held_by(&number) * 10 + held_by(&full) * 100,
            231,
            "each holds what it was made with"
        )
    }
    testing.expect_eq(t, released^, 3, "only the full one held an owner")
    return .Ok
}

fills_arrays_in_loops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    released := runtime.new(int)
    defer runtime.free(released)
    slots : Slot[..]
    for i in 0..<4 {
        if i == 0 {
            runtime.array_add(&slots, Slot.Empty)
            continue
        }
        counted := Counted.{id = i, released = released}
        runtime.array_add(&slots, Slot.Full(counted))
    }
    testing.expect_eq(t, slots.count, 4, "one each time around")
    runtime.array_release(slots, release_slot)
    testing.expect_eq(t, released^, 3, "each of those that held one")
    return .Ok
}
