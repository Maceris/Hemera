/*
 * std/containers/growable: a priority queue in both orders and its own, values taken out from the middle, and many in
 * random order coming out sorted; a deque used from both ends across its growing; a bit set growing, found in and
 * cleared; and each one's try_ form refusing when the allocator fails, left as it was.
 */
package growable_test

import growable from "std:containers/growable"
import memory from "std:memory"
import runtime from "base:runtime"
import random from "std:random"
import slices from "std:slices"
import testing from "std:testing"

/** A job with a priority, for a queue with an order of its own. */
Job :: struct {
    /** Its priority: higher comes first. */
    priority : int,
    /** Its name. */
    name : string,
}

/** Order jobs higher priority first. */
more_urgent :: fn(a : Job, b : Job) -> bool {
    return a.priority > b.priority
}

orders_a_priority_queue #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    smallest : growable.PriorityQueue[int, growable.ascending[int]]
    defer growable.queue_free(&smallest)
    testing.expect_eq(t, growable.queue_pop(&smallest), null, "empty: nothing")
    testing.expect_eq(t, growable.queue_peek(&smallest), null, "nothing to see")
    for value in int.[5, 3, 8, 1, 9, 2, 7, 3] {
        growable.queue_push(&smallest, value)
    }
    testing.expect_eq(t, growable.queue_count(&smallest), 8, "eight in")
    testing.expect_eq(t, growable.queue_peek(&smallest), 1, "the smallest first")
    out : int[..]
    defer runtime.array_free(&out)
    loop {
        array_add_int(&out, growable.queue_pop(&smallest) or_else -1)
    }
    while growable.queue_count(&smallest) > 0
    sorted :: int.[1, 2, 3, 3, 5, 7, 8, 9]
    _ = testing.expect_same_items(t, out, sorted, "smallest to largest")

    largest : growable.PriorityQueue[int, growable.descending[int]]
    defer growable.queue_free(&largest)
    for value in int.[5, 3, 8, 1] {
        growable.queue_push(&largest, value)
    }
    testing.expect_eq(t, growable.queue_pop(&largest), 8, "the largest first")
    testing.expect_eq(t, growable.queue_pop(&largest), 5, "then the next")

    jobs : growable.PriorityQueue[Job, more_urgent]
    defer growable.queue_free(&jobs)
    growable.queue_push(&jobs, Job.{priority = 1, name = "sweep"})
    growable.queue_push(&jobs, Job.{priority = 9, name = "page"})
    growable.queue_push(&jobs, Job.{priority = 4, name = "mail"})
    testing.expect_eq(t, (growable.queue_pop(&jobs) or_else Job.{}).name, "page", "its own order")
    growable.queue_clear(&jobs)
    testing.expect_eq(t, growable.queue_count(&jobs), 0, "cleared")
    return .Ok
}

/** Add to an int array, for the test's own lists. */
array_add_int :: fn(array : ptr[mut int[..]], value : int) {
    runtime.array_add(array, value)
}

takes_values_out_of_the_middle #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    queue : growable.PriorityQueue[int, growable.ascending[int]]
    defer growable.queue_free(&queue)
    for value in 0..<20 {
        growable.queue_push(&queue, (value * 7) % 20)
    }
    // Take out every multiple of 3, wherever each is
    removed := 0
    loop {
        items :: growable.queue_items(&queue)
        found : usize? = null
        for item, index in items {
            if item % 3 == 0 {
                found = index
                break
            }
        }
        index :: found or_else items.count
        if index >= items.count {
            break
        }
        taken :: growable.queue_remove_at(&queue, index) or_else -1
        testing.expect_eq(t, taken % 3, 0, "a multiple of 3")
        removed += 1
    }
    testing.expect_eq(t, removed, 7, "0, 3, 6, 9, 12, 15 and 18")
    testing.expect_eq(t, growable.queue_remove_at(&queue, 100), null, "past the end: null")
    previous := -1
    loop {
        next :: growable.queue_pop(&queue) or_else -1
        testing.expect_gt(t, next, previous, "still in order")
        testing.expect_ne(t, next % 3, 0, "and none left")
        previous = next
    }
    while growable.queue_count(&queue) > 0
    return .Ok
}

sorts_many_through_a_queue #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    generator := random.seeded(12345)
    values : int[1000]
    for index in 0..<values.count {
        values[index] = cast[int](random.generator_below(&generator, 10_000))
    }
    queue : growable.PriorityQueue[int, growable.ascending[int]]
    defer growable.queue_free(&queue)
    for value in values {
        growable.queue_push(&queue, value)
    }
    slices.sort(values[0..<1000])
    for value in values {
        testing.expect_eq(t, growable.queue_pop(&queue), value, "in sorted order")
    }
    return .Ok
}

uses_a_deque_from_both_ends #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    deque : growable.Deque[int]
    defer growable.deque_free(&deque)
    testing.expect_eq(t, growable.deque_pop_front(&deque), null, "empty at the front")
    testing.expect_eq(t, growable.deque_pop_back(&deque), null, "and the back")
    // Grown from both ends past several doublings: -30 ... -1 then 0 ... 29
    for value in 0..<30 {
        growable.deque_push_back(&deque, value)
        growable.deque_push_front(&deque, -1 - value)
    }
    testing.expect_eq(t, growable.deque_count(&deque), 60, "sixty in")
    for index in 0..<60 {
        testing.expect_eq(t, growable.deque_get(&deque, cast[usize](index)), index - 30, "in order by index")
    }
    testing.expect_eq(t, growable.deque_get(&deque, 60), null, "past the back: null")
    testing.expect(t, growable.deque_set(&deque, 0, 100), "replaced at the front")
    testing.expect(t, !growable.deque_set(&deque, 60, 1), "not past the back")
    testing.expect_eq(t, growable.deque_pop_front(&deque), 100, "the front")
    testing.expect_eq(t, growable.deque_pop_back(&deque), 29, "the back")
    // Round and round a ring that's partly full, without growing
    for round in 0..<100 {
        front :: growable.deque_pop_front(&deque) or_else 0
        growable.deque_push_back(&deque, front)
    }
    testing.expect_eq(t, growable.deque_count(&deque), 58, "still 58")
    total := 0
    for index in 0..<58 {
        total += growable.deque_get(&deque, cast[usize](index)) or_else 0
    }
    testing.expect_eq(t, total, -29 * 30 / 2 + 28 * 29 / 2, "every value still there")
    growable.deque_clear(&deque)
    testing.expect_eq(t, growable.deque_pop_back(&deque), null, "cleared")
    growable.deque_push_front(&deque, 7)
    testing.expect_eq(t, growable.deque_pop_back(&deque), 7, "usable again")
    return .Ok
}

keeps_a_bit_set #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    set : growable.BitSet
    defer growable.bit_set_free(&set)
    testing.expect(t, !growable.bit_set_test(&set, 5_000_000), "empty: every bit clear")
    testing.expect_eq(t, growable.bit_set_find_set(&set, 0), null, "none set")
    testing.expect_eq(t, growable.bit_set_find_clear(&set, 12), 12, "every one clear")
    for index in usize.[0, 63, 64, 1000] {
        growable.bit_set_set(&set, index)
    }
    testing.expect(t, growable.bit_set_test(&set, 1000), "grown to bit 1000")
    testing.expect(t, growable.bit_set_test(&set, 63) && growable.bit_set_test(&set, 64), "both sides of a word")
    testing.expect(t, !growable.bit_set_test(&set, 999), "the ones between clear")
    testing.expect_eq(t, growable.bit_set_count(&set), 4, "four set")
    testing.expect_eq(t, growable.bit_set_find_set(&set, 1), 63, "found after 0")
    testing.expect_eq(t, growable.bit_set_find_set(&set, 65), 1000, "found far on")
    testing.expect_eq(t, growable.bit_set_find_set(&set, 1001), null, "none after the last")
    testing.expect_eq(t, growable.bit_set_find_clear(&set, 63), 65, "the first clear after a run")
    for index in 0..<1100 {
        growable.bit_set_set(&set, cast[usize](index))
    }
    testing.expect_eq(t, growable.bit_set_find_clear(&set, 0), 1100, "past every one set")
    growable.bit_set_clear(&set, 64)
    growable.bit_set_clear(&set, 9_000_000)
    testing.expect(t, !growable.bit_set_test(&set, 64), "cleared")
    testing.expect_eq(t, growable.bit_set_count(&set), 1099, "one fewer")
    growable.bit_set_clear_all(&set)
    testing.expect_eq(t, growable.bit_set_count(&set), 0, "all cleared")
    return .Ok
}

refuses_without_memory #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    failing :: testing.require_some(t, memory.make_failing(1), "a failing allocator")?
    defer memory.free_failing(failing)
    push_context failing_context (allocator = memory.failing_allocator(failing)) {
        queue : growable.PriorityQueue[int, growable.ascending[int]]
        testing.expect_ne(t, growable.queue_try_push(&queue, 1), null, "a queue that can't grow")
        testing.expect_eq(t, growable.queue_count(&queue), 0, "is left empty")
        testing.expect_eq(t, growable.queue_try_push(&queue, 1), null, "but the next allocation works")
        growable.queue_free(&queue)
    }
    failing.fail_at = failing.allocations + 1
    push_context failing_context (allocator = memory.failing_allocator(failing)) {
        deque : growable.Deque[int]
        testing.expect_ne(t, growable.deque_try_push_back(&deque, 1), null, "a deque that can't grow")
        testing.expect_eq(t, growable.deque_count(&deque), 0, "is left empty")
        growable.deque_free(&deque)
    }
    failing.fail_at = failing.allocations + 1
    push_context failing_context (allocator = memory.failing_allocator(failing)) {
        set : growable.BitSet
        testing.expect_ne(t, growable.bit_set_try_set(&set, 70), null, "a bit set that can't grow")
        testing.expect(t, !growable.bit_set_test(&set, 70), "is left clear")
        growable.bit_set_free(&set)
    }
    testing.expect_eq(t, failing.live, 0, "and nothing left allocated")
    return .Ok
}
