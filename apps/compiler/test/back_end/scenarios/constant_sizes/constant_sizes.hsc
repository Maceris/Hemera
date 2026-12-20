/*
 * Constants where types and values meet: #run as an array's count, a multi-dimensional array type in an expression,
 * a string literal's members, #file_path, constant counts, constants of && and strings joined with + (docs/compilation.md,
 * docs/types.md, docs/directives.md, docs/operators.md).
 */
package constant_sizes

import hex from "std:encoding/hex"
import testing from "std:testing"

/**
 * Work out a Fibonacci number the slow way, for #run to give an array's count.
 *
 * @param n Which number, from 0; below 2 it's n itself.
 * @return The nth Fibonacci number.
 */
fib :: fn(n: int) -> int {
    return if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

/** A ring of items whose capacity is a constant parameter. */
Ring :: struct[T, capacity: usize] {
    /** The items, capacity of them. */
    items : T[capacity],
}

/**
 * Tell whether text ends with suffix.
 *
 * @param text The text looked at.
 * @param suffix What it should end with; empty ends everything.
 * @return Whether text's last suffix.count bytes are suffix's.
 */
ends_with :: fn(text: string, suffix: string) -> bool {
    if suffix.count > text.count {
        return false
    }
    for i in 0..<suffix.count {
        at :: text.count - suffix.count + i
        if at < text.count && text[at] != suffix[i] {
            return false
        }
    }
    return true
}

sizes_arrays_by_run #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    numbers : int[#run fib(5)]
    testing.expect_eq(t, numbers.count, 5, "the fifth Fibonacci number is 5")
    ring : Ring[u8, #run fib(6)]
    testing.expect_eq(t, ring.items.count, 8, "a constant parameter takes #run's value too: the sixth is 8")
    return .Ok
}

sizes_multi_dimensional_array_types #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, size_of(i8[10][5]), 50, "fifty one-byte elements")
    testing.expect_eq(t, size_of(u16[3][2][2]), 24, "twelve two-byte elements")
    return .Ok
}

reads_a_string_literals_members #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, "abc".count, 3, "three bytes")
    testing.expect_eq(t, "abc"[1], 'b', "the second is b")
    return .Ok
}

gives_the_files_path #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    path :: #file_path
    testing.expect(t, ends_with(path, "constant_sizes.hsc"), "#file_path names the file it's in")
    return .Ok
}

/** Two fields, for offset_of in a package's constant. */
Laid :: struct {
    /** The first field, at offset 0. */
    first : u32,
    /** The second, at offset 4. */
    second : u32,
}

// offset_of's member is a name in the struct, not one in scope
SECOND_AT :: cast[u32](offset_of(Laid, second))
#assert SECOND_AT == 4

// A constant array's count is a constant too, from its literal or its type
NAMES :: string.["a", "b"]
TYPED : u32[3] : u32.[1, 2, 3]
#assert NAMES.count == 2
#assert TYPED.count == 3

takes_offsets_in_package_constants #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, SECOND_AT, 4, "the second u32 starts 4 bytes in")
    return .Ok
}

// Constants of && and ||, given where a value goes, and strings joined with +, in a constant array too
READY :: false && true
SET :: !READY || false
VERSION :: "1.0"
TITLE :: "Version " + VERSION
ENTRIES :: string.["v" + VERSION, TITLE + "!"]

ready :: fn(given : bool) -> bool {
    return given
}

works_out_joined_and_boolean_constants #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, !ready(READY) && ready(SET), "&& and || of constants")
    joined :: "(" + TITLE + ")"
    testing.expect_eq(t, joined, "(Version 1.0)", "a joined constant string")
    entries :: ENTRIES
    testing.expect_eq(t, entries[0], "v1.0", "a joined string in a constant array")
    testing.expect_eq(t, entries[1], "Version 1.0!", "and one joining another constant")
    testing.expect_eq(t, "0x" + hex.UPPER_DIGITS, "0x0123456789ABCDEF", "another package's constant joined")
    return .Ok
}

// In a function body, #assert sees the function's constants, each as it was where it's defined
LIMIT :: 100

pick :: fn(i : usize) -> string {
    names :: string.["a", "b"]
    #assert names.count == 2
    n :: 2
    doubled :: n * 2 + 1
    #assert doubled == 5
    LIMIT :: 5
    #assert LIMIT == 5
    if i > 0 {
        n :: 10
        #assert n == 10 && doubled == 5
    }
    return names[i % names.count]
}

asserts_on_a_functions_constants #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, pick(3), "b", "the function's constants are its own")
    testing.expect_eq(t, LIMIT, 100, "and the package's are still its")
    return .Ok
}

// A table of rows: an array literal whose elements are arrays names their type, dimensions and all
ROW_LENGTH :: 3
ROWS :: u8[ROW_LENGTH].[u8.[1, 2, 3], u8.[4, 5, 6]]
#assert ROWS.count == 2

makes_tables_of_rows #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    rows := ROWS
    testing.expect_eq(t, rows[1][2], cast[u8](6), "a package table's row")
    formats :: string[2].[string.["%", "%{x}"], string.["%{.1}", "%{.3}"]]
    testing.expect_eq(t, formats.count, 2, "a local table's rows")
    testing.expect_eq(t, formats[1][0], "%{.1}", "and an element of one")
    cube :: int[2][2].[int[2].[int.[1, 2], int.[3, 4]], int[2].[int.[5, 6], int.[7, 8]]]
    testing.expect_eq(t, cube[1][0][1], 6, "rows of rows")
    return .Ok
}

/** A record whose second field follows a pointer, for offset_of as a count. */
Follower :: struct {
    /** Anything a pointer's size. */
    lead : rawptr,
    /** The field after it. */
    follows : i64,
}

/** As many bytes as come before Follower's follows: offset_of as a struct field's count, with commas inside. */
Leader :: struct #union {
    /** The last word. */
    last : u32,
    /** Room up to follows. */
    padding : u8[offset_of(Follower, follows)],
}

sizes_arrays_by_measuring_calls #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    before : u8[offset_of(Follower, follows)]
    measured : u16[size_of(Follower)]
    testing.expect_eq(t, before.count, size_of(rawptr), "offset_of as an array's count")
    testing.expect_eq(t, measured.count, size_of(Follower), "size_of as one")
    testing.expect_eq(t, size_of(Leader), size_of(rawptr), "and as a field's count")
    ring : Ring[u8, offset_of(Follower, follows)]
    twice : Ring[u16, size_of(Follower) * 2]
    testing.expect_eq(t, ring.items.count, size_of(rawptr), "offset_of as a generic's value")
    testing.expect_eq(t, twice.items.count, 2 * size_of(Follower), "size_of in arithmetic as one")
    return .Ok
}
