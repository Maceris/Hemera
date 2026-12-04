package growable

import runtime from "base:runtime"

/**
 * A double-ended queue: values added and taken out at either end in O(1) time (amortized, as it grows), and read by
 * index from the front. It's a ring in a dynamic array that doubles when it's full.
 *
 *     work : Deque[Job]
 *     deque_push_back(&work, job)
 *     next :: deque_pop_front(&work)       // null once it's empty
 *     deque_free(&work)
 *
 * Its zero value is empty and has no memory. Each time it grows, the new memory comes from context.allocator, and the
 * old goes back to the allocator it came from. Values are kept by value. Nothing in it is locked, so threads sharing
 * one need a lock.
 *
 * @tparam T The values' type.
 */
Deque :: struct[T] {
    /** The ring: every slot is the deque's, count of them from head on hold values, wrapping around. */
    slots : T[..],
    /** The index in slots of the front value; below slots.count, or 0 while it has none. */
    head : usize,
    /** How many values it holds, at most slots.count. */
    count : usize,
}

/** The fewest slots a deque has once it has any. */
DEQUE_MINIMUM_SLOTS :: 8

/**
 * Add a value at the back.
 *
 * If the deque has to grow and the memory can't be had, context.assertion_handler is called, which ends the program;
 * deque_try_push_back gives the error instead.
 *
 * @tparam T The values' type.
 * @param deque The deque, one value longer afterwards. Growing moves its values.
 * @param value The value, kept by value.
 * @param location Where the call is, for the report if growing fails; the caller's by default.
 */
deque_push_back :: fn[T](deque : ptr[mut Deque[T]], value #escaping : T, location := #caller_location) {
    if deque_try_push_back(deque, value, location) != null {
        context.assertion_handler(location, "a deque couldn't grow: out of memory")
    }
}

/**
 * Add a value at the front.
 *
 * If the deque has to grow and the memory can't be had, context.assertion_handler is called, which ends the program;
 * deque_try_push_front gives the error instead.
 *
 * @tparam T The values' type.
 * @param deque The deque, one value longer afterwards, the value now at index 0. Growing moves its values.
 * @param value The value, kept by value.
 * @param location Where the call is, for the report if growing fails; the caller's by default.
 */
deque_push_front :: fn[T](deque : ptr[mut Deque[T]], value #escaping : T, location := #caller_location) {
    if deque_try_push_front(deque, value, location) != null {
        context.assertion_handler(location, "a deque couldn't grow: out of memory")
    }
}

/**
 * Add a value at the back, as deque_push_back does, but give the error rather than stopping without the memory.
 *
 * @tparam T The values' type.
 * @param deque The deque, one value longer afterwards, or as it was on an error.
 * @param value The value, kept by value.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 * @return Null once it's added; the allocator's error, OutOfMemory when there wasn't the memory, with the deque as it
 *     was.
 */
deque_try_push_back :: fn[T](
    deque : ptr[mut Deque[T]],
    value #escaping : T,
    location := #caller_location
) -> runtime.AllocatorError? {
    error :: deque_make_room(deque, location)
    if error != null {
        return error
    }
    slots :: deque.slots[0..<deque.slots.count]
    at :: (deque.head + deque.count) % slots.count
    if at < slots.count {
        slots[at] = value
    }
    deque.count += 1
    return null
}

/**
 * Add a value at the front, as deque_push_front does, but give the error rather than stopping without the memory.
 *
 * @tparam T The values' type.
 * @param deque The deque, one value longer afterwards, or as it was on an error.
 * @param value The value, kept by value.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 * @return Null once it's added; the allocator's error, OutOfMemory when there wasn't the memory, with the deque as it
 *     was.
 */
deque_try_push_front :: fn[T](
    deque : ptr[mut Deque[T]],
    value #escaping : T,
    location := #caller_location
) -> runtime.AllocatorError? {
    error :: deque_make_room(deque, location)
    if error != null {
        return error
    }
    slots :: deque.slots[0..<deque.slots.count]
    at :: (deque.head + slots.count - 1) % slots.count
    if at < slots.count {
        slots[at] = value
    }
    deque.head = at
    deque.count += 1
    return null
}

/**
 * Take out the front value.
 *
 * @tparam T The values' type.
 * @param deque The deque, one value shorter afterwards; its memory stays.
 * @return The value; null when it's empty.
 */
deque_pop_front :: fn[T](deque : ptr[mut Deque[T]]) -> T? {
    slots :: deque.slots
    if deque.count == 0 || deque.head >= slots.count {
        return null
    }
    taken :: slots[deque.head]
    deque.head = (deque.head + 1) % slots.count
    deque.count -= 1
    if deque.count == 0 {
        deque.head = 0
    }
    return taken
}

/**
 * Take out the back value.
 *
 * @tparam T The values' type.
 * @param deque The deque, one value shorter afterwards; its memory stays.
 * @return The value; null when it's empty.
 */
deque_pop_back :: fn[T](deque : ptr[mut Deque[T]]) -> T? {
    slots :: deque.slots
    if deque.count == 0 || slots.count == 0 {
        return null
    }
    at :: (deque.head + deque.count - 1) % slots.count
    if at >= slots.count {
        return null
    }
    taken :: slots[at]
    deque.count -= 1
    if deque.count == 0 {
        deque.head = 0
    }
    return taken
}

/**
 * Read a value by its index from the front.
 *
 * @tparam T The values' type.
 * @param deque The deque; only read.
 * @param index The index: 0 is the front, deque_count - 1 the back.
 * @return The value; null when index is past the back.
 */
deque_get :: fn[T](deque : ptr[Deque[T]], index : usize) -> T? {
    slots :: deque.slots
    if index >= deque.count || slots.count == 0 {
        return null
    }
    at :: (deque.head + index) % slots.count
    if at >= slots.count {
        return null
    }
    return slots[at]
}

/**
 * Replace a value by its index from the front.
 *
 * @tparam T The values' type.
 * @param deque The deque.
 * @param index The index: 0 is the front, deque_count - 1 the back.
 * @param value The new value, kept by value.
 * @return True once it's replaced; false, changing nothing, when index is past the back.
 */
deque_set :: fn[T](deque : ptr[mut Deque[T]], index : usize, value #escaping : T) -> bool {
    slots :: deque.slots[0..<deque.slots.count]
    if index >= deque.count || slots.count == 0 {
        return false
    }
    at :: (deque.head + index) % slots.count
    if at >= slots.count {
        return false
    }
    slots[at] = value
    return true
}

/**
 * Count the values in a deque.
 *
 * @tparam T The values' type.
 * @param deque The deque; only read.
 * @return How many it holds.
 */
deque_count :: fn[T](deque : ptr[Deque[T]]) -> usize {
    return deque.count
}

/**
 * Empty a deque, keeping its memory for what's added next.
 *
 * @tparam T The values' type.
 * @param deque The deque, empty afterwards. Its values aren't released.
 */
deque_clear :: fn[T](deque : ptr[mut Deque[T]]) {
    deque.head = 0
    deque.count = 0
}

/**
 * Give a deque's memory back to the allocator it came from.
 *
 * @tparam T The values' type.
 * @param deque The deque, empty with no memory afterwards, and usable again. Its values aren't released.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
deque_free :: fn[T](deque : ptr[mut Deque[T]], location := #caller_location) {
    runtime.array_free(&deque.slots, location)
    deque.head = 0
    deque.count = 0
}

/**
 * Make sure a deque has a free slot, doubling its slots when they're full, with the values moved to the front of the
 * new ones in order.
 *
 * @tparam T The values' type.
 * @param deque The deque.
 * @param location Where the call is, which the allocator may report.
 * @return Null when there's a free slot; the allocator's error, with the deque as it was, when there's none and the
 *     memory for more couldn't be had.
 */
deque_make_room :: fn[T](deque : ptr[mut Deque[T]], location : runtime.SourceCodeLocation) -> runtime.AllocatorError? {
    old :: deque.slots
    if deque.count < old.count {
        return null
    }
    wanted : usize = if old.count < DEQUE_MINIMUM_SLOTS { DEQUE_MINIMUM_SLOTS } else { old.count * 2 }
    grown : T[..]
    error :: runtime.array_try_resize(&grown, wanted, location)
    if error != null {
        return error
    }
    if old.count > 0 {
        for index in 0..<deque.count {
            from :: (deque.head + index) % old.count
            if from < old.count && index < grown.count {
                grown[index] = old[from]
            }
        }
    }
    runtime.array_free(&deque.slots, location)
    deque.slots = grown
    deque.head = 0
    return null
}
