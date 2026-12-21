/*
 * Results and optionals of 16 bytes or less, carried in pieces as wide as their alignment and in registers (docs/
 * calling_convention.md, Large Values), with an error whose payload sits in the first piece beside the tag: built,
 * returned, passed, unwrapped with ?, or_return and or_else, matched, compared, nested, made by generics and as
 * constants, read by size_of. And locations passed by pointer to a constant: #caller_location and #source_location.
 */
package unions_in_registers

import runtime from "base:runtime"
import testing from "std:testing"

Failed :: struct {
    code : u8,
}

Pair :: struct {
    low : u32,
    high : u32,
}

failure :: fn(code : u8) -> Failed {
    f : Failed
    f.code = code
    return f
}

// A pointer, or an error at offset 1, in the tag's piece.
pick_ptr :: fn(x : usize) -> Result[rawptr, Failed] {
    if x == 0 {
        return .Error(failure(7))
    }
    return .Ok(cast[rawptr](x))
}

// ? passes the error on; the pointer comes back whole.
use_ptr :: fn(x : usize) -> Result[usize, Failed] {
    p := pick_ptr(x)?
    return .Ok(cast[usize](p) + 1)
}

pick_int :: fn(x : i64) -> Result[i64, Failed] {
    if x < 0 {
        return .Error(failure(cast[u8](-x)))
    }
    return .Ok(x * 3)
}

pick_float :: fn(x : f64) -> Result[f64, Failed] {
    if x < 0.0 {
        return .Error(failure(2))
    }
    return .Ok(x / 2.0)
}

pick_pair :: fn(x : u32) -> Result[Pair, Failed] {
    if x == 0 {
        return .Error(failure(3))
    }
    return .Ok(Pair.{ low = x, high = x + 1 })
}

maybe_int :: fn(x : int) -> int? {
    if x == 0 {
        return null
    }
    return x + 100
}

maybe_byte :: fn(x : u8) -> u8? {
    if x == 0 {
        return null
    }
    return x
}

maybe_u32 :: fn(x : u32) -> u32? {
    if x == 0 {
        return null
    }
    return x * 2
}

// An optional inside a result.
nested :: fn(x : int) -> Result[int?, Failed] {
    if x < 0 {
        return .Error(failure(9))
    }
    return .Ok(maybe_int(x))
}

// A generic's instances, each with its own payload.
wrap :: fn[T](value : T, fail : bool) -> Result[T, Failed] {
    if fail {
        return .Error(failure(5))
    }
    return .Ok(value)
}

// Passed by value, and given back.
through :: fn(r : Result[rawptr, Failed]) -> Result[rawptr, Failed] {
    return r
}

ptr_or_zero :: fn(x : usize) -> usize {
    p := pick_ptr(x) or_return 0
    return cast[usize](p)
}

NONE_INT : int? : null
SOME_INT : int? : 44
OK_INT :: Result[i64, Failed].Ok(12)
ERROR_INT :: Result[i64, Failed].Error(Failed.{ code = 4 })
COMPUTED : int? : #run maybe_int(5)

returns_pointers_and_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    match use_ptr(41) {
        case Ok(v) => testing.expect_eq(t, v, 42, "the pointer comes back whole, through ?")
        case Error(_) => testing.expect(t, false, "41 is a pointer")
    }
    match use_ptr(0) {
        case Ok(_) => testing.expect(t, false, "0 is an error")
        case Error(e) => testing.expect_eq(t, e.code, 7, "the error's byte beside the tag comes back")
    }
    match through(pick_ptr(0x1234_5678_9abc)) {
        case Ok(p) => testing.expect_eq(t, cast[usize](p), 0x1234_5678_9abc, "passed by value and back")
        case Error(_) => testing.expect(t, false, "not an error")
    }
    testing.expect_eq(t, ptr_or_zero(99), 99, "or_return unwraps")
    testing.expect_eq(t, ptr_or_zero(0), 0, "or_return returns")
    return .Ok
}

returns_numbers_and_structs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, pick_int(14) or_else 0, 42, "an integer")
    match pick_int(-6) {
        case Ok(_) => testing.expect(t, false, "negative is an error")
        case Error(e) => testing.expect_eq(t, e.code, 6, "its code")
    }
    testing.expect_eq(t, pick_float(5.0) or_else 0.0, 2.5, "a float")
    testing.expect(t, pick_float(-1.0) is_error, "a float's error")
    pair := pick_pair(20) or_else Pair.{}
    testing.expect_eq(t, pair.low + pair.high, 41, "a struct of two u32s")
    testing.expect(t, pick_pair(0) is_error, "a struct's error")
    return .Ok
}

carries_optionals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, maybe_int(1) or_else 0, 101, "an int")
    testing.expect(t, maybe_int(0) is_none, "an int's None")
    testing.expect_eq(t, maybe_byte(200) or_else 0, 200, "a byte")
    testing.expect(t, maybe_byte(0) is_none, "a byte's None")
    testing.expect_eq(t, maybe_u32(21) or_else 0, 42, "a u32")
    testing.expect(t, maybe_u32(21) == maybe_u32(21), "equal optionals")
    testing.expect(t, maybe_u32(21) != maybe_u32(20), "unequal optionals")
    testing.expect(t, maybe_u32(0) == maybe_u32(0), "two Nones")
    match nested(3) {
        case Ok(inner) => testing.expect_eq(t, inner or_else 0, 103, "an optional in a result")
        case Error(_) => testing.expect(t, false, "3 is fine")
    }
    match nested(0) {
        case Ok(inner) => testing.expect(t, inner is_none, "None in a result")
        case Error(_) => testing.expect(t, false, "0 is fine")
    }
    testing.expect(t, nested(-1) is_error, "the result's error")
    return .Ok
}

instantiates_generics_and_constants #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, wrap(cast[u16](7), false) or_else 0, 7, "a u16")
    testing.expect_eq(t, wrap(cast[i64](-8), false) or_else 0, -8, "an i64")
    testing.expect_eq(t, cast[usize](wrap(cast[rawptr](0x40), false) or_else null), 0x40, "a pointer")
    testing.expect(t, wrap(true, true) is_error, "a bool's error")
    testing.expect(t, NONE_INT is_none, "a None constant")
    testing.expect_eq(t, SOME_INT or_else 0, 44, "a Some constant")
    testing.expect_eq(t, OK_INT or_else 0, 12, "an Ok constant")
    match ERROR_INT {
        case Ok(_) => testing.expect(t, false, "an Error constant")
        case Error(e) => testing.expect_eq(t, e.code, 4, "its code")
    }
    testing.expect_eq(t, COMPUTED or_else 0, 105, "an optional worked out at compile time")
    testing.expect_eq(t, size_of(Result[rawptr, Failed]), 16, "a Result's layout is its own")
    testing.expect_eq(t, align_of(Result[rawptr, Failed]), 8, "and its alignment")
    testing.expect_eq(t, size_of(u8?), 2, "an optional byte")
    testing.expect_eq(t, size_of(Result[u16, Failed]), 4, "a tag, a byte and a u16")
    return .Ok
}

// Where a location is, through a pointer to a constant.
where :: fn(location := #caller_location) -> runtime.SourceCodeLocation {
    return location
}

line_of :: fn(location : runtime.SourceCodeLocation) -> u32 {
    return location.line
}

passes_locations #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    here := where()
    testing.expect_eq(t, here.line, 198, "#caller_location's line")
    testing.expect_eq(t, here.column, 17, "and column")
    testing.expect(t, here.function == "passes_locations", "and function")
    testing.expect(t, here.file_path == "unions_in_registers.hsc", "and file")
    testing.expect_eq(t, line_of(#source_location), 203, "#source_location as an argument")
    again := where()
    testing.expect_eq(t, again.line, 204, "another call, another location")
    return .Ok
}
