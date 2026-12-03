package slices

import compiler from "base:compiler"

/*
 * Searching, sorted views or not, and the small things done to a whole view.
 */

/**
 * Find a value in ascending values by binary search.
 *
 * @tparam T The values' type, bound by the arguments: an integer, float or char.
 * @param items The values, in ascending order (sort or is_sorted); otherwise what's found is meaningless.
 * @param value The value to find.
 * @return The index of the first value equal to it; null when none is.
 */
binary_search :: fn[T : compiler.Ordered](items : T[], value : T) -> usize? {
    index := lower_bound(items, value)
    if index < items.count && items[index] == value {
        return index
    }
    return null
}

/**
 * Find where a value goes in ascending values, before any equal to it, by binary search.
 *
 * @tparam T The values' type, bound by the arguments: an integer, float or char.
 * @param items The values, in ascending order.
 * @param value The value.
 * @return The index of the first value that isn't less than it: items.count when every one is.
 */
lower_bound :: fn[T : compiler.Ordered](items : T[], value : T) -> usize {
    low : usize = 0
    high := items.count
    loop {
        if low >= high {
            break
        }
        probe := low + (high - low) / 2
        if probe < items.count && items[probe] < value {
            low = probe + 1
        }
        else {
            high = probe
        }
    }
    return low
}

/**
 * Find where a value goes in ascending values, after any equal to it, by binary search.
 *
 * @tparam T The values' type, bound by the arguments: an integer, float or char.
 * @param items The values, in ascending order.
 * @param value The value.
 * @return The index of the first value greater than it: items.count when none is. With lower_bound, the range of
 *     values equal to it.
 */
upper_bound :: fn[T : compiler.Ordered](items : T[], value : T) -> usize {
    low : usize = 0
    high := items.count
    loop {
        if low >= high {
            break
        }
        probe := low + (high - low) / 2
        if probe < items.count && !(value < items[probe]) {
            low = probe + 1
        }
        else {
            high = probe
        }
    }
    return low
}

/**
 * Tell whether a view holds a value.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, in any order.
 * @param value The value to look for.
 * @return True when an element is == to it; false otherwise, and for an empty view.
 */
contains :: fn[T : compiler.Equatable](items : T[], value : T) -> bool {
    for item in items {
        if item == value {
            return true
        }
    }
    return false
}

/**
 * Find a value in a view, from the start.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, in any order.
 * @param value The value to look for.
 * @return The index of the first element == to it; null when there's none.
 */
index_of :: fn[T : compiler.Equatable](items : T[], value : T) -> usize? {
    for item, index in items {
        if item == value {
            return index
        }
    }
    return null
}

/**
 * Find the first value in a view that something holds for.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, in any order.
 * @param matches Whether it holds for a value, called on each from the start until it gives true.
 * @return The index of the first element it gave true for; null when there's none.
 */
index_where :: fn[T](items : T[], matches : (fn(item : T) -> bool)) -> usize? {
    for item, index in items {
        if matches(item) {
            return index
        }
    }
    return null
}

/**
 * Reverse a view's values in place.
 *
 * @tparam T The values' type, bound by the argument.
 * @param items The values: the first swaps with the last, and so on inwards.
 */
reverse :: fn[T](items : mut T[]) {
    if items.count < 2 {
        return void
    }
    for i in 0..<items.count / 2 {
        exchange(items, i, items.count - 1 - i)
    }
}

/**
 * Set every value in a view to the same one.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values to set.
 * @param value What each becomes, a copy of it.
 */
fill :: fn[T](items : mut T[], value : T) {
    for &item in items {
        item^ = value
    }
}

/**
 * Swap two values of a view.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The view.
 * @param a The first's index, below items.count.
 * @param b The second's index, below items.count; the same as a changes nothing. An index past the end fails an assert.
 */
swap :: fn[T](items : mut T[], a : usize, b : usize) {
    assert(a < items.count && b < items.count, "slices.swap's indexes are within the view")
    exchange(items, a, b)
}

/**
 * Rotate a view's values to the left, in place: the first by values go to the end, keeping their order.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values.
 * @param by How many places, taken modulo items.count, so by items.count changes nothing.
 */
rotate :: fn[T](items : mut T[], by : usize) {
    if items.count < 2 {
        return void
    }
    rotate_range(items, 0, by % items.count, items.count)
}

/**
 * Tell whether two views hold equal values in the same order.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param a The first view.
 * @param b The second view.
 * @return True when they have the same count and each element is == to the other's at its index; two empty views are
 *     equal.
 */
equal :: fn[T : compiler.Equatable](a : T[], b : T[]) -> bool {
    if a.count != b.count {
        return false
    }
    for item, index in a {
        if index >= b.count || item != b[index] {
            return false
        }
    }
    return true
}

/**
 * Compare two views as words are ordered in a dictionary: by their first unequal values, or a view that runs out
 * first goes before.
 *
 * @tparam T The values' type, bound by the arguments: an integer, float or char.
 * @param a The first view.
 * @param b The second view.
 * @return -1 when a goes before b, 1 when it goes after, and 0 when they're equal.
 */
compare :: fn[T : compiler.Ordered](a : T[], b : T[]) -> int {
    for item, index in a {
        if index >= b.count {
            return 1
        }
        if item < b[index] {
            return -1
        }
        if b[index] < item {
            return 1
        }
    }
    return if a.count < b.count { -1 } else { 0 }
}

/**
 * Give a view's smallest value.
 *
 * @tparam T The values' type, bound by the argument: an integer, float or char.
 * @param items The values.
 * @return The first of the smallest, as builtin min chooses; null for an empty view.
 */
min_of :: fn[T : compiler.Ordered](items : T[]) -> T? {
    if items.count == 0 {
        return null
    }
    smallest := items[0]
    for item in items {
        smallest = min(smallest, item)
    }
    return smallest
}

/**
 * Give a view's largest value.
 *
 * @tparam T The values' type, bound by the argument: an integer, float or char.
 * @param items The values.
 * @return The first of the largest, as builtin max chooses; null for an empty view.
 */
max_of :: fn[T : compiler.Ordered](items : T[]) -> T? {
    if items.count == 0 {
        return null
    }
    largest := items[0]
    for item in items {
        largest = max(largest, item)
    }
    return largest
}

/**
 * Add up a view's values.
 *
 * @tparam T The values' type, bound by the argument: an integer or float.
 * @param items The values.
 * @return Their sum, of their type, wrapping as + does for integers; 0 for an empty view.
 */
sum :: fn[T : compiler.Numeric](items : T[]) -> T {
    total : T = 0
    for item in items {
        total += item
    }
    return total
}

/**
 * Drop repeats of a value that follow one another, keeping the first of each run; on sorted values, every repeat.
 *
 * @tparam T The values' type, bound by the argument.
 * @param items The values: the kept ones are moved to the start, in their order, and what's after them is left in
 *     some order.
 * @return How many are kept, items[0..<kept]; 0 for an empty view.
 */
unique :: fn[T : compiler.Equatable](items : mut T[]) -> usize {
    if items.count == 0 {
        return 0
    }
    kept : usize = 1
    for i in 1..<items.count {
        if kept - 1 < items.count && items[i] != items[kept - 1] {
            exchange(items, i, kept)
            kept += 1
        }
    }
    return kept
}
