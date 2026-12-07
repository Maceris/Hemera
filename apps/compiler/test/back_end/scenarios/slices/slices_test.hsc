/*
 * std/slices: sorts, stable and not, checked on fixed values and on drawn ones against what sorted
 * means; the searches against a plain scan; and the small whole-view functions.
 */

package slices_test

import slices from "std:slices"
import allocating from "std:slices/allocating"
import testing from "std:testing"

/** A value with a key to sort by, and where it started, to see whether equal keys stay in order. */
Keyed :: struct {
    /** What it's sorted by: a few values only, so many are equal. */
    key : u8,
    /** Where it was before sorting. */
    origin : u32,
}

key_of :: fn(item : Keyed) -> u8 {
    return item.key
}

greater :: fn(a : i32, b : i32) -> bool {
    return a > b
}

is_even :: fn(value : i32) -> bool {
    return value % 2 == 0
}

// The same values, counted by value, before and after: a sort only moves them
same_values :: fn(a : i32[64], b : i32[64], count : usize) -> bool {
    for i in 0..<count {
        if i >= 64 {
            return false
        }
        seen_a : usize = 0
        seen_b : usize = 0
        for j in 0..<count {
            if j < 64 && a[j] == a[i] {
                seen_a += 1
            }
            if j < 64 && b[j] == a[i] {
                seen_b += 1
            }
        }
        if seen_a != seen_b {
            return false
        }
    }
    return true
}

sorts_fixed_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    values := i32.[5, -3, 9, 0, 9, 2, -3, 7, 1, 1, 8, -100, 42, 6, 3, 4, 0, 11, -7, 13, 2]
    slices.sort(values)
    testing.expect(t, slices.is_sorted(values), "sort puts them in ascending order")
    testing.expect_eq(t, values[0], -100, "the smallest first")
    testing.expect_eq(t, values[20], 42, "the largest last")
    slices.sort_by(values, greater)
    testing.expect(t, slices.is_sorted_by(values, greater), "sort_by puts them in its order")
    testing.expect_eq(t, values[0], 42, "the largest first, by greater")

    empty : mut i32[]
    slices.sort(empty)
    slices.sort_stable(empty)
    testing.expect(t, slices.is_sorted(empty), "nothing is sorted")
    one := i32.[3]
    slices.sort(one)
    testing.expect_eq(t, one[0], 3, "one value stays")
    return .Ok
}

sorts_drawn_values #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    drawn :: testing.draw[i32[64]](source)
    count :: testing.draw_count(source, 64)
    if count > 64 {
        return .Ok
    }
    values := drawn
    slices.sort(values[0..<count])
    testing.expect(t, slices.is_sorted(values[0..<count]), "sort leaves them ascending")
    testing.expect(t, same_values(drawn, values, count), "and the same values")
    stable := drawn
    slices.sort_stable(stable[0..<count])
    testing.expect(t, slices.is_sorted(stable[0..<count]), "sort_stable leaves them ascending")
    testing.expect(t, slices.equal(values[0..<count], stable[0..<count]), "and the same as sort does")
    buffered := drawn
    scratch : i32[32]
    slices.sort_stable_buffered(buffered[0..<count], scratch)
    testing.expect(t, slices.equal(values[0..<count], buffered[0..<count]), "sort_stable_buffered sorts them the same")
    allocated := drawn
    allocating.sort_stable(allocated[0..<count])
    testing.expect(t, slices.equal(values[0..<count], allocated[0..<count]), "and so does allocating.sort_stable")
    // The heapsort the quicksort falls back on after too many lopsided partitions, which drawn values rarely reach
    heaped := drawn
    slices.heap_sort(heaped[0..<count], cast[u8](0), slices.ordered_less[i32])
    testing.expect(t, slices.equal(values[0..<count], heaped[0..<count]), "heapsort sorts them the same")
    return .Ok
}

sorts_many_equal_values #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    // Long enough for the quicksort's partitions and the stable sort's merges, with few distinct values
    values : i32[200]
    for &value in values {
        value^ = cast[i32](testing.draw_below(source, 4))
    }
    slices.sort(values)
    testing.expect(t, slices.is_sorted(values), "sort orders many equal values")
    return .Ok
}

keeps_equal_keys_in_order #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    items : Keyed[150]
    for &item, index in items {
        item^ = Keyed.{key = cast[u8](testing.draw_below(source, 5)), origin = cast[u32](index)}
    }
    slices.sort_stable_by_key(items, key_of)
    for i in 1..<items.count {
        testing.require(t, items[i - 1].key <= items[i].key, "sorted by key")?
        if items[i - 1].key == items[i].key {
            testing.require(t, items[i - 1].origin < items[i].origin, "equal keys keep their order")?
        }
    }
    unstable := items
    slices.sort_by_key(unstable, key_of)
    for i in 1..<unstable.count {
        testing.require(t, unstable[i - 1].key <= unstable[i].key, "sort_by_key sorts by key")?
    }
    return .Ok
}

/** How sort_with's test orders Keyed values, chosen at run time: by key or by origin, either way round. */
Ordering :: struct {
    /** Whether by origin rather than key. */
    by_origin : bool,
    /** Whether the largest go first. */
    descending : bool,
}

/** Whether a goes before b in the ordering. */
ordered_before :: fn(ordering : Ordering, a : Keyed, b : Keyed) -> bool {
    left : u32 = if ordering.by_origin { a.origin } else { cast[u32](a.key) }
    right : u32 = if ordering.by_origin { b.origin } else { cast[u32](b.key) }
    return if ordering.descending { left > right } else { left < right }
}

sorts_with_a_context #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    items : Keyed[150]
    for &item, index in items {
        item^ = Keyed.{key = cast[u8](testing.draw_below(source, 5)), origin = cast[u32](index)}
    }
    // Stably by key, largest first: equal keys keep their order
    descending_keys :: Ordering.{descending = true}
    slices.sort_stable_with(items, descending_keys, ordered_before)
    for i in 1..<items.count {
        testing.require(t, items[i - 1].key >= items[i].key, "sorted by key, largest first")?
        if items[i - 1].key == items[i].key {
            testing.require(t, items[i - 1].origin < items[i].origin, "equal keys keep their order")?
        }
    }
    // Back into where they were, by the other field, not stably: origins are all different
    slices.sort_with(items, Ordering.{by_origin = true}, ordered_before)
    for item, index in items {
        testing.require(t, item.origin == cast[u32](index), "back where each started")?
    }
    // The same stable order through scratch, and through allocated scratch
    buffered := items
    scratch : Keyed[75]
    slices.sort_stable_buffered_with(buffered, scratch, descending_keys, ordered_before)
    allocated := items
    allocating.sort_stable_with(allocated, descending_keys, ordered_before)
    slices.sort_stable_with(items, descending_keys, ordered_before)
    for item, index in items {
        testing.require(t, buffered[index].origin == item.origin, "sort_stable_buffered_with keeps the same order")?
        testing.require(t, allocated[index].origin == item.origin, "and so does allocating.sort_stable_with")?
    }
    return .Ok
}

sorts_long_drawn_values #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    // Long enough for the median of medians and for runs of equal values, from a few distinct values to many
    different :: 2 + testing.draw_below(source, 1000)
    values : i32[600]
    for &value in values {
        value^ = cast[i32](testing.draw_below(source, different))
    }
    merged := values
    scratch : i32[300]
    slices.sort(values)
    slices.sort_stable_buffered(merged, scratch)
    testing.expect(t, slices.is_sorted(values), "sort leaves them ascending")
    testing.expect(t, slices.equal(values, merged), "the same as the merge sort leaves them")
    return .Ok
}

/** a < b, counting each comparison in what counted points to. */
counted_less :: fn(counted : ptr[mut usize], a : i32, b : i32) -> bool {
    counted^ += 1
    return a < b
}

sorts_patterns_in_linear_time #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    values : i32[1000]
    // Already in order: seen in one pass
    for &value, index in values {
        value^ = cast[i32](index)
    }
    comparisons : usize = 0
    slices.sort_with(values, &comparisons, counted_less)
    testing.expect(t, slices.is_sorted(values), "values in order stay in order")
    testing.expect(t, comparisons < 2 * values.count, "in about one comparison each")
    // In reverse: reversed, then seen in order
    for &value, index in values {
        value^ = cast[i32](values.count - index)
    }
    comparisons = 0
    slices.sort_with(values, &comparisons, counted_less)
    testing.expect(t, slices.is_sorted(values), "values in reverse are sorted")
    testing.expect(t, comparisons < 2 * values.count, "in about one comparison each")
    // All equal
    slices.fill(values, 7)
    comparisons = 0
    slices.sort_with(values, &comparisons, counted_less)
    testing.expect(t, comparisons < 2 * values.count, "equal values in about one comparison each")
    // Shapes that defeat a plain quicksort's pivots: up then down, and a sawtooth
    for &value, index in values {
        value^ = cast[i32](if index < 500 { index } else { 1000 - index })
    }
    slices.sort(values)
    testing.expect(t, slices.is_sorted(values), "up then down is sorted")
    for &value, index in values {
        value^ = cast[i32](index % 37)
    }
    slices.sort(values)
    testing.expect(t, slices.is_sorted(values), "a sawtooth is sorted")
    return .Ok
}

keeps_equal_keys_in_order_through_scratch #test :: fn(
    t : ptr[mut testing.T],
    source : ptr[mut testing.Source]
) -> testing.Outcome {
    original : Keyed[150]
    for &item, index in original {
        item^ = Keyed.{key = cast[u8](testing.draw_below(source, 5)), origin = cast[u32](index)}
    }
    expected := original
    slices.sort_stable_by_key(expected, key_of)
    // Scratch for every merge, for some, and for none: the same order each way
    scratch : Keyed[75]
    whole := original
    slices.sort_stable_buffered_by_key(whole, scratch, key_of)
    some := original
    slices.sort_stable_buffered_by_key(some, scratch[0..<10], key_of)
    none := original
    slices.sort_stable_buffered_by_key(none, scratch[0..<0], key_of)
    allocated := original
    allocating.sort_stable_by_key(allocated, key_of)
    for item, index in expected {
        testing.require(t, whole[index].origin == item.origin, "scratch for every merge keeps equal keys in order")?
        testing.require(t, some[index].origin == item.origin, "and scratch for some")?
        testing.require(t, none[index].origin == item.origin, "and none")?
        testing.require(t, allocated[index].origin == item.origin, "and allocated scratch")?
    }
    by_greater := i32.[5, -3, 9, 0, 9, 2, -3, 7, 1, 1, 8, -100, 42, 6, 3, 4, 0, 11, -7, 13, 2, 30, 31, 2, -1]
    numbers : i32[12]
    slices.sort_stable_buffered_by(by_greater, numbers, greater)
    testing.expect(t, slices.is_sorted_by(by_greater, greater), "sort_stable_buffered_by puts them in its order")
    allocating.sort_stable_by(by_greater, greater)
    testing.expect(t, slices.is_sorted_by(by_greater, greater), "and allocating.sort_stable_by keeps it")
    return .Ok
}

searches_sorted_values #test :: fn(t : ptr[mut testing.T], source : ptr[mut testing.Source]) -> testing.Outcome {
    values : i32[40]
    for &value in values {
        value^ = cast[i32](testing.draw_below(source, 30))
    }
    slices.sort(values)
    wanted :: cast[i32](testing.draw_below(source, 32))
    low :: slices.lower_bound(values, wanted)
    high :: slices.upper_bound(values, wanted)
    // What a scan finds
    first_not_less := values.count
    first_greater := values.count
    for value, index in values {
        if value >= wanted && first_not_less == values.count {
            first_not_less = index
        }
        if value > wanted && first_greater == values.count {
            first_greater = index
        }
    }
    testing.expect_eq(t, low, first_not_less, "lower_bound is the first not less")
    testing.expect_eq(t, high, first_greater, "upper_bound is the first greater")
    match slices.binary_search(values, wanted) {
        case Some(index) => testing.expect_eq(t, index, first_not_less, "binary_search finds the first equal")
        case None => testing.expect_eq(t, low, high, "binary_search finds nothing only when nothing's equal")
    }
    return .Ok
}

works_on_whole_views #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    values := i32.[1, 2, 3, 4, 5]
    slices.reverse(values)
    testing.expect_eq(t, values, i32.[5, 4, 3, 2, 1], "reverse")
    slices.rotate(values, 2)
    testing.expect_eq(t, values, i32.[3, 2, 1, 5, 4], "rotate left by 2")
    slices.rotate(values, 7)
    testing.expect_eq(t, values, i32.[1, 5, 4, 3, 2], "rotate by more than the count goes round")
    slices.swap(values, 0, 4)
    testing.expect_eq(t, values, i32.[2, 5, 4, 3, 1], "swap")
    testing.expect(t, slices.contains(values, 4), "contains")
    testing.expect(t, !slices.contains(values, 9), "doesn't contain")
    testing.expect_eq(t, slices.index_of(values, 3), cast[usize?](3), "index_of")
    testing.expect_none(t, slices.index_of(values, 9), "index_of what isn't there")
    testing.expect_eq(t, slices.index_where(values, is_even), cast[usize?](0), "index_where")
    testing.expect_eq(t, slices.min_of(values), cast[i32?](1), "min_of")
    testing.expect_eq(t, slices.max_of(values), cast[i32?](5), "max_of")
    testing.expect_eq(t, slices.sum(values), 15, "sum")
    empty : mut i32[]
    testing.expect_none(t, slices.min_of(empty), "an empty view has no smallest")
    testing.expect_eq(t, slices.sum(empty), 0, "and sums to 0")
    testing.expect(t, slices.equal(values, i32.[2, 5, 4, 3, 1]), "equal")
    testing.expect(t, !slices.equal(values, i32.[2, 5, 4]), "a shorter view isn't equal")
    testing.expect_eq(t, slices.compare(i32.[1, 2], i32.[1, 3]), -1, "compare by the first unequal value")
    testing.expect_eq(t, slices.compare(i32.[1, 2], i32.[1]), 1, "a longer view goes after its prefix")
    testing.expect_eq(t, slices.compare(empty, empty), 0, "two empty views are equal")
    slices.fill(values, 7)
    testing.expect_eq(t, values, i32.[7, 7, 7, 7, 7], "fill")
    repeats := i32.[1, 1, 2, 2, 2, 3, 1, 1]
    kept :: slices.unique(repeats)
    testing.expect_eq(t, kept, 4, "unique keeps the first of each run")
    if kept == 4 {
        testing.expect(t, slices.equal(repeats[0..<4], i32.[1, 2, 3, 1]), "in their order")
    }
    return .Ok
}
