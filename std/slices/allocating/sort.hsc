package allocating

import compiler from "base:compiler"
import runtime from "base:runtime"
import slices from "std:slices"

/*
 * Each sort allocates items.count / 2 values from context.allocator, sorts through them with
 * slices.sort_stable_buffered_with, and gives them back. When the allocator can't give them, it
 * sorts in place as slices.sort_stable_with does, more slowly but just as stably, so a sort always
 * finishes sorted.
 */

/**
 * Sort values into ascending order, equal ones staying in the order they were, in O(n log n).
 *
 * @tparam T The values' type, bound by the argument: an integer, float or char.
 * @param items The values, sorted where they are.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
sort_stable :: fn[T : compiler.Ordered](items : mut T[], location := #caller_location) {
    sort_stable_with(items, cast[u8](0), slices.ordered_less[T], location)
}

/**
 * Sort values into the order a comparison gives, equal ones staying in the order they were, in O(n log n).
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param less Whether its first argument goes before its second: a strict weak order, false for equal values, or
 *     equal ones aren't kept in order.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
sort_stable_by :: fn[T](items : mut T[], less : (fn(a : T, b : T) -> bool), location := #caller_location) {
    sort_stable_with(items, less, slices.call_less[T], location)
}

/**
 * Sort values into ascending order of a key worked out from each, values with equal keys staying in the order they
 * were, in O(n log n).
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam K The keys' type: an integer, float or char.
 * @param items The values, sorted where they are.
 * @param key The key of a value, called about twice per comparison, so it should be cheap.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
sort_stable_by_key :: fn[T, K : compiler.Ordered](
    items : mut T[],
    key : (fn(item : T) -> K),
    location := #caller_location
) {
    sort_stable_with(items, key, slices.key_less[T, K], location)
}

/**
 * Sort values into the order a comparison gives that needs more than the two values, equal ones staying in the order
 * they were, in O(n log n).
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam C The state's type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param state What less is given with each two values, as slices.sort_with takes its context: not named context
 *     here, which would hide the context the scratch memory comes from.
 * @param less Whether a goes before b given the state: a strict weak order, false for equal values, or equal ones
 *     aren't kept in order.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
sort_stable_with :: fn[T, C](
    items : mut T[],
    state : C,
    less : (fn(state : C, a : T, b : T) -> bool),
    location := #caller_location
) {
    scratch, error :: runtime.new_array(T, items.count / 2, context.allocator, location)
    if error != null {
        slices.sort_stable_with(items, state, less)
        return void
    }
    slices.sort_stable_buffered_with(items, scratch, state, less)
    runtime.free_array(scratch, context.allocator, location)
}
