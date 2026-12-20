/*
 * Forms found porting a large C++ library (docs/types.md, docs/operators.md): a generic bound through
 * ptr[mut (mut T[])], another package's type with dimensions as an array literal's elements, a function's constant
 * sizing an array, ptr[mut T]? passed as ptr[T]?, .{} clearing a fixed array, match on a cast, an array literal of
 * optional pointers, and or_else with a block that leaves. Each check that fails gives its own exit code; 42 is all
 * of them passing.
 */

package literal_and_unwrap_forms

import shapes from "./shapes"

Kind :: enum {
    A,
    B,
}

Thing :: struct {
    value : i32,
}

Holder :: struct {
    items : mut i32[],
}

/** Empties the view out points to; T is bound by what it's a view of. */
empty :: fn[T](out : ptr[mut (mut T[])]) {
    out^ = out^[0..<0]
}

/** A thing's value, or 0 for none. */
read_value :: fn(thing : ptr[Thing]?) -> i32 {
    match thing {
        case Some(it) => return it.value
        case None => return 0
    }
}

/** 1 for Kind.A, 2 for Kind.B. */
pick :: fn(n : i32) -> i32 {
    match cast[Kind](n) {
        case .A => return 1
        case .B => return 2
    }
}

/** null for n below 0, otherwise kept. */
find :: fn(n : i32, kept : ptr[i32]) -> ptr[i32]? {
    if n < 0 {
        return null
    }
    return kept
}

/** What find(n) gives, or 40 straight from the block when it gives nothing. */
found_or_forty :: fn(n : i32, kept : ptr[i32]) -> i32 {
    x :: find(n, kept) or_else {
        return 40
    }
    return x^
}

/** The sum of values up to the first below 0, the loop left from or_else's block there. */
sum_until_missing :: fn(values : i32[]) -> i32 {
    sum : i32 = 0
    for &value in values {
        found :: find(value^, value) or_else {
            break
        }
        sum += found^
    }
    return sum
}

main :: fn() -> i32 {
    h := Holder.{}
    empty(&h.items)
    if h.items.count != 0 {
        return 1
    }
    rows :: shapes.Point[1].[shapes.Point.[shapes.Point.{x = 5}], shapes.Point.[shapes.Point.{x = 6}]]
    if rows.count != 2 || rows[1][0].x != 6 {
        return 2
    }
    COUNT :: 3
    values : f32[COUNT]
    if values.count != 3 {
        return 3
    }
    thing := Thing.{value = 4}
    changeable : ptr[mut Thing]? = &thing
    if read_value(changeable) != 4 {
        return 4
    }
    flags : bool[16]
    flags[3] = true
    flags = .{}
    if flags[3] {
        return 5
    }
    if pick(1) != 2 || pick(0) != 1 {
        return 6
    }
    kept : i32 = 7
    pointers :: ptr[i32]?.[find(1, &kept), find(-1, &kept)]
    if pointers.count != 2 || pointers[1] != null || pointers[0] == null {
        return 7
    }
    if found_or_forty(-1, &kept) != 40 || found_or_forty(1, &kept) != 7 {
        return 8
    }
    if sum_until_missing(i32.[1, 2, -1, 3]) != 3 {
        return 9
    }
    return 42
}
