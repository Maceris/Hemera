package growable

import compiler from "base:compiler"
import runtime from "base:runtime"

/**
 * A priority queue: values taken out first by an order its type is made with, kept as a binary heap in a dynamic
 * array, so adding and taking out take O(log n) time and the first is seen in O(1).
 *
 *     timers : PriorityQueue[Timer, earlier]          // earlier :: fn(a : Timer, b : Timer) -> bool
 *     queue_push(&timers, timer)
 *     next :: queue_pop(&timers)                       // the earliest; null once it's empty
 *     queue_free(&timers)
 *
 *     numbers : PriorityQueue[int, ascending[int]]     // smallest first; descending[int] for largest first
 *
 * Its zero value is empty and has no memory. Its memory comes from context.allocator the first time it needs some,
 * and goes back to that allocator. Values are kept by value. Values the order counts as equal come out in no
 * particular order. Nothing in it is locked, so threads sharing one need a lock.
 *
 * @tparam T The values' type.
 * @tparam less Whether its first argument comes out before its second: a strict weak order, false for equal values.
 */
PriorityQueue :: struct[T, less : (fn(a : T, b : T) -> bool)] {
    /** The values, in heap order: each comes out no later than the two at 2i + 1 and 2i + 2. */
    items : T[..],
}

/**
 * Order values smallest first, as a PriorityQueue's order.
 *
 * @tparam T The values' type: an integer, float or char.
 * @param a The value asked about.
 * @param b The value it's compared to.
 * @return Whether a < b. NaNs are unordered, so a queue of floats with NaNs in it comes out in no reliable order.
 */
ascending :: fn[T : compiler.Ordered](a : T, b : T) -> bool {
    return a < b
}

/**
 * Order values largest first, as a PriorityQueue's order.
 *
 * @tparam T The values' type: an integer, float or char.
 * @param a The value asked about.
 * @param b The value it's compared to.
 * @return Whether a > b.
 */
descending :: fn[T : compiler.Ordered](a : T, b : T) -> bool {
    return a > b
}

/**
 * Add a value to a priority queue.
 *
 * If the queue has to grow and the memory can't be had, context.assertion_handler is called, which ends the program;
 * queue_try_push gives the error instead.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, one value longer afterwards. Growing moves its values, so pointers into queue_items are no
 *     longer good.
 * @param value The value, kept by value.
 * @param location Where the call is, for the report if growing fails; the caller's by default.
 */
queue_push :: fn[T, less : (fn(a : T, b : T) -> bool)](
    queue : ptr[mut PriorityQueue[T, less]],
    value #escaping : T,
    location := #caller_location
) {
    runtime.array_add(&queue.items, value, location)
    sift_up[T, less](queue, queue.items.count - 1)
}

/**
 * Add a value to a priority queue, as queue_push does, but give the error rather than stopping without the memory.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, one value longer afterwards, or as it was on an error.
 * @param value The value, kept by value.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 * @return Null once it's added; the allocator's error, OutOfMemory when there wasn't the memory, with the queue as it
 *     was.
 */
queue_try_push :: fn[T, less : (fn(a : T, b : T) -> bool)](
    queue : ptr[mut PriorityQueue[T, less]],
    value #escaping : T,
    location := #caller_location
) -> runtime.AllocatorError? {
    error :: runtime.array_try_add(&queue.items, value, location)
    if error != null {
        return error
    }
    sift_up[T, less](queue, queue.items.count - 1)
    return null
}

/**
 * Look at the value that comes out next, leaving it in.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue; only read.
 * @return The first value by the queue's order; null when it's empty.
 */
queue_peek :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[PriorityQueue[T, less]]) -> T? {
    items :: queue.items
    if items.count == 0 {
        return null
    }
    return items[0]
}

/**
 * Take out the value that comes first by the queue's order.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, one value shorter afterwards; its memory stays for what's added next.
 * @return The value taken out; null when it's empty.
 */
queue_pop :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[mut PriorityQueue[T, less]]) -> T? {
    return queue_remove_at(queue, 0)
}

/**
 * Take out the value at an index of queue_items, wherever it is in the order, as for cancelling a timer that a caller
 * found there.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, one value shorter afterwards when index is in it. Other values move, so indexes found
 *     before are no longer good.
 * @param index The value's index in queue_items, counted from 0.
 * @return The value taken out; null, with the queue as it was, when index is past its last.
 */
queue_remove_at :: fn[T, less : (fn(a : T, b : T) -> bool)](
    queue : ptr[mut PriorityQueue[T, less]],
    index : usize
) -> T? {
    items :: queue.items[0..<queue.items.count]
    count :: items.count
    if index >= count {
        return null
    }
    taken :: items[index]
    last :: count - 1
    if index != last {
        items[index] = items[last]
    }
    runtime.array_resize(&queue.items, last)
    if index < last {
        // The value moved in may belong above or below where it is
        sift_up[T, less](queue, index)
        sift_down[T, less](queue, index)
    }
    return taken
}

/**
 * Count the values in a priority queue.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue; only read.
 * @return How many values it holds.
 */
queue_count :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[PriorityQueue[T, less]]) -> usize {
    return queue.items.count
}

/**
 * See a priority queue's values, in heap order rather than the order they come out: the first is the next, the rest in
 * no order a caller can count on.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue; only read.
 * @return A view of its values, good until it next changes; for queue_remove_at's index.
 */
queue_items :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[PriorityQueue[T, less]]) -> T[] {
    return queue.items
}

/**
 * Empty a priority queue, keeping its memory for what's added next.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, empty afterwards. Its values aren't released.
 */
queue_clear :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[mut PriorityQueue[T, less]]) {
    runtime.array_reset(&queue.items)
}

/**
 * Give a priority queue's memory back to the allocator it came from.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, empty with no memory afterwards, and usable again. Its values aren't released.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
queue_free :: fn[T, less : (fn(a : T, b : T) -> bool)](
    queue : ptr[mut PriorityQueue[T, less]],
    location := #caller_location
) {
    runtime.array_free(&queue.items, location)
}

/**
 * Move a value up the heap while it comes out before its parent.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, every value but the one at start in heap order.
 * @param start The value's index; past the end does nothing.
 */
sift_up :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[mut PriorityQueue[T, less]], start : usize) {
    items :: queue.items[0..<queue.items.count]
    at := start
    if at >= items.count {
        return void
    }
    loop {
        parent :: (at - 1) / 2
        if parent >= items.count || at >= items.count || !less(items[at], items[parent]) {
            break
        }
        moved :: items[at]
        items[at] = items[parent]
        items[parent] = moved
        at = parent
    }
    while at > 0
}

/**
 * Move a value down the heap while a child comes out before it.
 *
 * @tparam T The values' type.
 * @tparam less The queue's order.
 * @param queue The queue, every value but the one at start in heap order.
 * @param start The value's index; past the end does nothing.
 */
sift_down :: fn[T, less : (fn(a : T, b : T) -> bool)](queue : ptr[mut PriorityQueue[T, less]], start : usize) {
    items :: queue.items[0..<queue.items.count]
    count :: items.count
    at := start
    loop {
        left :: 2 * at + 1
        if left >= count {
            break
        }
        first := left
        right :: left + 1
        if right < count && less(items[right], items[left]) {
            first = right
        }
        if at >= count || !less(items[first], items[at]) {
            break
        }
        moved :: items[at]
        items[at] = items[first]
        items[first] = moved
        at = first
    }
}
