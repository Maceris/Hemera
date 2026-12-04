/*
 * Dynamic arrays: growing, inserting, removing, resizing, finding, copying and cloning, with ints, strings and
 * structs, refused memory leaving them as they were, and every block given back to the allocator it came from.
 */
package arrays_test

import runtime from "base:runtime"
import memory from "std:memory"
import testing from "std:testing"

/** What a counting allocator passes requests on to, and what it's counted. */
Counter :: struct {
    /** The allocator requests are passed on to. */
    parent : runtime.Allocator,
    /** Blocks handed out and not had back. */
    live : int,
    /** Blocks handed out in all, resized ones among them. */
    allocations : int,
}

/**
 * Pass a request on to the Counter's parent, counting the blocks handed out and had back.
 *
 * As runtime.AllocatorFn says; allocator_data is the Counter.
 */
counting_function : runtime.AllocatorFn : fn(
    allocator_data: rawptr,
    size: usize,
    alignment: usize,
    old_memory: rawptr,
    old_size: usize,
    location := #caller_location,
) -> (mut u8[], runtime.AllocatorError?) {
    counter :: cast[ptr[mut Counter]](allocator_data)
    if old_memory != null {
        counter.live -= 1
    }
    memory, error :: counter.parent.function(counter.parent.data, size, alignment, old_memory, old_size, location)
    if size > 0 && error == null {
        counter.live += 1
        counter.allocations += 1
    }
    return memory, error
}

/** A struct held in an array. */
Point :: struct {
    /** Any value. */
    x : int,
    /** Any value. */
    y : int,
}

grows_removes_and_finds_ints #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    numbers : int[..]
    defer runtime.array_free(&numbers)
    for i in 0..<100 {
        runtime.array_add(&numbers, i)
    }
    testing.expect_eq(t, numbers.count, 100, "every number added is kept")
    testing.expect_eq(t, numbers.capacity, 128, "the capacity doubles, to the power of two past 100")
    total := 0
    for number in numbers {
        total += number
    }
    testing.expect_eq(t, total, 4950, "0 to 99 add to 4950: each is there once")
    testing.expect_eq(t, runtime.pop(&numbers), 99, "pop takes the last added")
    testing.expect_eq(t, runtime.peek(numbers), 98, "peek sees the new last")
    testing.expect_eq(t, numbers.count, 99, "pop took one")
    // 0 1 2 3 ... 98: removing 0 keeps the order, so 1 is first
    runtime.array_remove(&numbers, 0)
    testing.require_eq(t, numbers.count, 98, "array_remove takes one")?
    if 0 < numbers.count {
        testing.expect_eq(t, numbers[0], 1, "removing in order moves the rest down")
    }
    testing.expect_eq(t, runtime.peek(numbers), 98, "and leaves the last where it was")
    // Removing the first quickly moves the last, 98, into its place
    runtime.array_remove_fast(&numbers, 0)
    testing.require_eq(t, numbers.count, 97, "array_remove_fast takes one")?
    if 0 < numbers.count {
        testing.expect_eq(t, numbers[0], 98, "removing fast moves the last into the gap")
    }
    testing.expect_eq(t, runtime.peek(numbers), 97, "so the one before it is last")
    found :: runtime.array_find(numbers, 50)
    index :: testing.require_some(t, found, "50 is still there")?
    if index < numbers.count {
        testing.expect_eq(t, numbers[index], 50, "array_find gives where it is")
    }
    else {
        testing.fail(t, "array_find gives an index inside the array")
    }
    missing :: runtime.array_find(numbers, 1000)
    testing.expect_none(t, missing, "1000 was never added")
    // Reset keeps the memory
    runtime.array_reset(&numbers)
    testing.expect_eq(t, numbers.count, 0, "a reset empties the array")
    testing.expect_eq(t, numbers.capacity, 128, "but keeps its memory")
    runtime.array_free(&numbers)
    testing.expect_eq(t, numbers.count, 0, "a freed array is empty")
    testing.expect_eq(t, numbers.capacity, 0, "and has no memory")
    return .Ok
}

holds_strings_and_structs #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    names : string[..]
    defer runtime.array_free(&names)
    runtime.array_add(&names, "alpha")
    runtime.array_add(&names, "beta")
    runtime.array_add(&names, "gamma")
    testing.require_eq(t, names.count, 3, "three names added")?
    if names.count == 3 {
        // Read before any call, which could change the array
        second :: names[1]
        third :: names[2]
        // Open slices: from an index to the end, and from the start to one
        start : usize = 2
        from_second :: names[1..].count
        before_second :: names[..<1].count
        through_second :: names[..=1].count
        from_start :: names[start..].count
        testing.expect_eq(t, second.count, 4, "the second is beta")
        testing.expect_eq(t, third, "gamma", "the third is gamma")
        testing.expect_eq(t, from_second, 2, "from the second to the end")
        testing.expect_eq(t, before_second, 1, "up to the second, not including it")
        testing.expect_eq(t, through_second, 2, "up to the second, including it")
        testing.expect_eq(t, from_start, 1, "from a variable index to the end")
    }

    points : Point[..]
    defer runtime.array_free(&points)
    runtime.array_reserve(&points, 10)
    testing.expect_eq(t, points.capacity, 10, "reserve makes room for as many as asked")
    testing.expect_eq(t, points.count, 0, "without adding any")
    for i in 0..<10 {
        runtime.array_add(&points, Point.{x = i, y = i * i})
    }
    // Still in the memory reserve made
    testing.expect_eq(t, points.capacity, 10, "ten fit the room reserved, so it doesn't grow")
    testing.require_eq(t, points.count, 10, "all ten are added")?
    if 9 < points.count {
        testing.expect_eq(t, points[9].y, 81, "the last struct is whole")
    }
    return .Ok
}

copies_from_views_and_arrays #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    fixed : int[3]
    fixed[0] = 7
    fixed[1] = 8
    fixed[2] = 9
    copied : int[..]
    defer runtime.array_free(&copied)
    runtime.array_copy(fixed, &copied)
    runtime.array_copy(copied, &copied)
    testing.require_eq(t, copied.count, 6, "a fixed array's three, then the array's own three again")?
    if copied.count == 6 {
        fourth :: copied[3]
        sixth :: copied[5]
        testing.expect_eq(t, fourth, 7, "copying an array onto itself starts its copy after its end")
        testing.expect_eq(t, sixth, 9, "and copies all it had")
    }
    return .Ok
}

inserts_resizes_and_clones #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    numbers : int[..]
    defer runtime.array_free(&numbers)
    // Insert at the end, the start and the middle, growing from nothing
    runtime.array_insert(&numbers, 0, 2)
    runtime.array_insert(&numbers, 0, 0)
    runtime.array_insert(&numbers, 1, 1)
    runtime.array_insert(&numbers, numbers.count, 3)
    testing.require_eq(t, numbers.count, 4, "four inserted")?
    if numbers.count == 4 {
        // Read before any call, which could change the array
        first, second, third, fourth :: numbers[0], numbers[1], numbers[2], numbers[3]
        testing.expect_eq(t, first, 0, "the one inserted at the start")
        testing.expect_eq(t, second, 1, "the one inserted in the middle")
        testing.expect_eq(t, third, 2, "the first one inserted")
        testing.expect_eq(t, fourth, 3, "the one inserted at the end")
    }
    // Many at the front, growing past several blocks
    for i in 0..<100 {
        runtime.array_insert(&numbers, 0, -1 - i)
    }
    testing.require_eq(t, numbers.count, 104, "a hundred more at the front")?
    if numbers.count == 104 {
        first, moved, last :: numbers[0], numbers[100], numbers[103]
        testing.expect_eq(t, first, -100, "the last inserted is first")
        testing.expect_eq(t, moved, 0, "the first four moved up past them")
        testing.expect_eq(t, last, 3, "and kept their order")
    }
    // Remove the hundred at the front, then none, then the middle two
    runtime.array_remove_range(&numbers, 0, 100)
    testing.require_eq(t, numbers.count, 4, "a hundred removed")?
    if numbers.count == 4 {
        first :: numbers[0]
        testing.expect_eq(t, first, 0, "the rest moved down")
    }
    runtime.array_remove_range(&numbers, 2, 2)
    testing.expect_eq(t, numbers.count, 4, "an empty range removes none")
    runtime.array_remove_range(&numbers, 1, 3)
    testing.require_eq(t, numbers.count, 2, "the middle two removed")?
    if numbers.count == 2 {
        second :: numbers[1]
        testing.expect_eq(t, second, 3, "and the last moved down")
    }
    // Grow with zeroes past the capacity, then cut short keeping it
    runtime.array_resize(&numbers, 300)
    testing.require_eq(t, numbers.count, 300, "resized up")?
    if numbers.count == 300 {
        kept, new, last :: numbers[1], numbers[2], numbers[299]
        testing.expect_eq(t, kept, 3, "keeping what was there")
        testing.expect_eq(t, new, 0, "the new ones zero")
        testing.expect_eq(t, last, 0, "to the last")
    }
    testing.expect_eq(t, numbers.capacity, 300, "in a block of exactly that")
    runtime.array_resize(&numbers, 1)
    testing.expect_eq(t, numbers.count, 1, "resized down")
    testing.expect_eq(t, numbers.capacity, 300, "keeping the block")
    // Grown again in its capacity, the elements come back zeroed
    runtime.array_resize(&numbers, 3)
    testing.require_eq(t, numbers.count, 3, "resized up in its block")?
    if numbers.count == 3 {
        second :: numbers[1]
        testing.expect_eq(t, second, 0, "zeroed, not the old 3")
    }
    // A clone has its own memory
    clone, error :: runtime.array_clone(numbers[0..<numbers.count])
    copy := clone
    defer runtime.array_free(&copy)
    testing.expect_none(t, error, "cloned")
    testing.require_eq(t, copy.count, 3, "with every element")?
    testing.expect_eq(t, copy.capacity, 3, "and room for exactly them")
    if numbers.count == 3 {
        numbers[0] = 42
    }
    if copy.count == 3 {
        first :: copy[0]
        testing.expect_eq(t, first, 0, "not changed with the original")
    }
    empty, empty_error :: runtime.array_clone(numbers[0..<0])
    testing.expect_none(t, empty_error, "an empty clone")
    testing.expect_eq(t, empty.capacity, 0, "has no memory")
    return .Ok
}

insert_and_resize_fail_without_memory #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    failing :: testing.require_some(t, memory.make_failing(2), "a failing allocator")?
    defer memory.free_failing(failing)
    numbers : int[..]
    push_context refused (allocator = memory.failing_allocator(failing)) {
        runtime.array_insert(&numbers, 0, 5)
    }
    defer runtime.array_free(&numbers)
    runtime.array_reserve(&numbers, 0)
    for i in numbers.count..<numbers.capacity {
        runtime.array_insert(&numbers, 0, cast[int](i))
    }
    full :: numbers.count
    testing.expect_eq(t, runtime.array_try_insert(&numbers, 0, 7), runtime.AllocatorError.OutOfMemory, "insert refused")
    testing.expect_eq(t, numbers.count, full, "leaving the array as it was")
    // The next allocation fails too
    failing.fail_at = failing.allocations + 1
    resized :: runtime.array_try_resize(&numbers, full * 4)
    testing.expect_eq(t, resized, runtime.AllocatorError.OutOfMemory, "resize refused")
    testing.expect_eq(t, numbers.count, full, "leaving it as it was again")
    testing.expect_none(t, runtime.array_try_resize(&numbers, 1), "cutting short needs no memory")
    if numbers.count == 1 {
        front :: numbers[0]
        testing.expect_eq(t, front, cast[int](full - 1), "the last one inserted at the front kept")
    }
    return .Ok
}

gives_back_every_block #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    counter :: runtime.new(Counter)
    defer runtime.free(counter)
    counter.parent = context.allocator
    counting :: runtime.Allocator.{counting_function, cast[rawptr](counter)}
    push_context counted (allocator = counting) {
        _ = grows_removes_and_finds_ints(t)
        _ = holds_strings_and_structs(t)
        _ = copies_from_views_and_arrays(t)
        _ = inserts_resizes_and_clones(t)
    }
    testing.expect_eq(t, counter.live, 0, "each array is freed, and growing gives back the block it outgrew")
    testing.expect_ge(t, counter.allocations, 8, "the arrays grew several times, through the context's allocator")
    return .Ok
}

keeps_the_allocator_it_started_with #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    counter :: runtime.new(Counter)
    defer runtime.free(counter)
    counter.parent = context.allocator
    counting :: runtime.Allocator.{counting_function, cast[rawptr](counter)}
    held : int[..]
    push_context counted (allocator = counting) {
        runtime.array_add(&held, 1)
    }
    before :: counter.allocations
    for i in 0..<10 {
        runtime.array_add(&held, i)
    }
    testing.expect_gt(t, counter.allocations, before, "growing outside the push_context still goes through the counter")
    testing.expect_eq(t, counter.live, 1, "the block outgrown is given back to it too")
    runtime.array_free(&held)
    testing.expect_eq(t, counter.live, 0, "freeing gives the last block back to it")
    return .Ok
}
