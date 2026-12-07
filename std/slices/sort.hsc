package slices

import compiler from "base:compiler"

/*
 * Sorting in place. The unstable sorts are an introsort: quicksort with a median of three, heapsort
 * once it has recursed 2 × log2(count) deep, and insertion sort for 16 or fewer, so O(n log n) at
 * worst. The stable sorts are insertion sort on blocks of 20, merged in place by SymMerge (Kim and
 * Kutzner, 2004) as Go's sort.Stable does: O(n log² n) comparisons and swaps, and no memory.
 *
 * Both take what they compare through a context and a function of it, so sort, sort_by and
 * sort_by_key share one algorithm without closures. sort_with and sort_stable_with offer that to
 * callers whose comparison needs more than the two values.
 */

/** At or below this many, the introsort sorts by insertion. */
INSERTION_LIMIT :: 16
/** The blocks the stable sort sorts by insertion before merging. */
STABLE_BLOCK :: 20

/**
 * Sort values into ascending order, equal ones in no particular order.
 *
 * @tparam T The values' type, bound by the argument: an integer, float or char.
 * @param items The values, sorted where they are. NaNs, being unordered, end up anywhere.
 */
sort :: fn[T : compiler.Ordered](items : mut T[]) {
    sort_with(items, cast[u8](0), ordered_less[T])
}

/**
 * Sort values into the order a comparison gives, equal ones in no particular order.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param less Whether its first argument goes before its second: a strict weak order, false for equal values. One
 *     that isn't, like a <= b, still ends, in some order.
 */
sort_by :: fn[T](items : mut T[], less : (fn(a : T, b : T) -> bool)) {
    sort_with(items, less, call_less[T])
}

/**
 * Sort values into ascending order of a key worked out from each, equal keys in no particular order.
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam K The keys' type: an integer, float or char.
 * @param items The values, sorted where they are.
 * @param key The key of a value, called about twice per comparison, so it should be cheap.
 */
sort_by_key :: fn[T, K : compiler.Ordered](items : mut T[], key : (fn(item : T) -> K)) {
    sort_with(items, key, key_less[T, K])
}

/**
 * Sort values into ascending order, equal ones staying in the order they were.
 *
 * @tparam T The values' type, bound by the argument: an integer, float or char.
 * @param items The values, sorted where they are.
 */
sort_stable :: fn[T : compiler.Ordered](items : mut T[]) {
    sort_stable_with(items, cast[u8](0), ordered_less[T])
}

/**
 * Sort values into the order a comparison gives, equal ones staying in the order they were.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param less Whether its first argument goes before its second: a strict weak order, false for equal values, or
 *     equal ones aren't kept in order.
 */
sort_stable_by :: fn[T](items : mut T[], less : (fn(a : T, b : T) -> bool)) {
    sort_stable_with(items, less, call_less[T])
}

/**
 * Sort values into ascending order of a key worked out from each, values with equal keys staying in the order they
 * were: sorting by one key, then stably by another, orders by the second, then the first.
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam K The keys' type: an integer, float or char.
 * @param items The values, sorted where they are.
 * @param key The key of a value, called about twice per comparison, so it should be cheap.
 */
sort_stable_by_key :: fn[T, K : compiler.Ordered](items : mut T[], key : (fn(item : T) -> K)) {
    sort_stable_with(items, key, key_less[T, K])
}

/**
 * Sort values into the order a comparison gives that needs more than the two values, equal ones in no particular
 * order. A comparison worked out at run time, like by a field named by the user, or one way or the other, goes in the
 * context, as Hemera has no closures.
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam C The context's type, bound by the arguments: often a struct of what the comparison needs.
 * @param items The values, sorted where they are.
 * @param context What less is given with each two values, the same every time; it's copied, so less can't change it,
 *     though what it points to may change.
 * @param less Whether a goes before b given the context, as sort_by takes it: a strict weak order, false for equal
 *     values. One that isn't still ends, in some order.
 */
sort_with :: fn[T, C](items : mut T[], context : C, less : (fn(context : C, a : T, b : T) -> bool)) {
    // 2 × log2(count), past which the rest is heapsorted
    depth : usize = 0
    remaining := items.count
    loop {
        remaining >>= 1
        depth += 2
    }
    while remaining > 1
    introsort(items, context, less, depth)
}

/**
 * Sort values into the order a comparison gives that needs more than the two values, equal ones staying in the order
 * they were. The stable sort_with: insertion sort on blocks, merged in place, doubling the blocks each round.
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam C The context's type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param context What less is given with each two values, as sort_with takes it.
 * @param less Whether a goes before b given the context: a strict weak order, false for equal values, or equal ones
 *     aren't kept in order.
 */
sort_stable_with :: fn[T, C](items : mut T[], context : C, less : (fn(context : C, a : T, b : T) -> bool)) {
    count := items.count
    start : usize = 0
    loop {
        stop := start + STABLE_BLOCK
        if stop > count {
            stop = count
        }
        if start < stop {
            insertion_sort(items[start..<stop], context, less)
        }
        start = stop
    }
    while start < count
    block : usize = STABLE_BLOCK
    loop {
        if block >= count {
            break
        }
        first : usize = 0
        loop {
            middle := first + block
            if middle >= count {
                break
            }
            stop := middle + block
            if stop > count {
                stop = count
            }
            merge(items, context, less, first, middle, stop)
            first = stop
        }
        block *= 2
    }
}

/**
 * Tell whether values are in ascending order.
 *
 * @tparam T The values' type, bound by the argument: an integer, float or char.
 * @param items The values.
 * @return True when no value is less than the one before it, so for 0 or 1 values; false otherwise.
 */
is_sorted :: fn[T : compiler.Ordered](items : T[]) -> bool {
    if items.count < 2 {
        return true
    }
    for i in 1..<items.count {
        if items[i] < items[i - 1] {
            return false
        }
    }
    return true
}

/**
 * Tell whether values are in the order a comparison gives.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values.
 * @param less Whether its first argument goes before its second, as sort_by takes it.
 * @return True when no value goes before the one before it, so for 0 or 1 values; false otherwise.
 */
is_sorted_by :: fn[T](items : T[], less : (fn(a : T, b : T) -> bool)) -> bool {
    if items.count < 2 {
        return true
    }
    for i in 1..<items.count {
        if less(items[i], items[i - 1]) {
            return false
        }
    }
    return true
}

/*
 * What the sorts compare through: a context, and whether one value goes before another given it.
 */

/** a < b, for sort's context, which is unused. */
ordered_less :: fn[T : compiler.Ordered](unused : u8, a : T, b : T) -> bool {
    return a < b
}

/** sort_by's comparison, its context. */
call_less :: fn[T](less : (fn(a : T, b : T) -> bool), a : T, b : T) -> bool {
    return less(a, b)
}

/** Whether a's key is less than b's, the key function being sort_by_key's context. */
key_less :: fn[T, K : compiler.Ordered](key : (fn(item : T) -> K), a : T, b : T) -> bool {
    return key(a) < key(b)
}

/*
 * Indexing the sorts can't prove in bounds, each checked: an index past the end is never given, but
 * if it were, the element is left alone rather than read or written outside the view.
 */

/** Whether items[a] goes before items[b]; false when either is past the end. */
less_at :: fn[T, C](
    items : T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize
) -> bool {
    if a >= items.count || b >= items.count {
        return false
    }
    return less(context, items[a], items[b])
}

/** Swap items[a] and items[b]; nothing when either is past the end. */
exchange :: fn[T](items : mut T[], a : usize, b : usize) {
    if a >= items.count || b >= items.count {
        return void
    }
    held := items[a]
    items[a] = items[b]
    items[b] = held
}

introsort :: fn[T, C](items : mut T[], context : C, less : (fn(context : C, a : T, b : T) -> bool), depth : usize) {
    view := items
    left_depth := depth
    loop {
        if view.count <= INSERTION_LIMIT {
            insertion_sort(view, context, less)
            return void
        }
        if left_depth == 0 {
            heap_sort(view, context, less)
            return void
        }
        left_depth -= 1
        pivot := partition(view, context, less)
        if pivot >= view.count {
            return void
        }
        before := view[0..<pivot]
        after := view[pivot + 1..<view.count]
        // The smaller side by recursion, the larger by going round, so the stack is at most log2(count) deep
        if before.count < after.count {
            introsort(before, context, less, left_depth)
            view = after
        }
        else {
            introsort(after, context, less, left_depth)
            view = before
        }
    }
}

/**
 * Partition around the median of the first, middle and last values: those before the pivot go before it, and none
 * after it does.
 *
 * @return Where the pivot ends up, below items.count; items.count has at least 3.
 */
partition :: fn[T, C](items : mut T[], context : C, less : (fn(context : C, a : T, b : T) -> bool)) -> usize {
    if items.count < 3 {
        return 0
    }
    final := items.count - 1
    middle := items.count / 2
    // The three in order, then the median moved to the end as the pivot
    if less_at(items, context, less, middle, 0) {
        exchange(items, middle, 0)
    }
    if less_at(items, context, less, final, 0) {
        exchange(items, final, 0)
    }
    if less_at(items, context, less, final, middle) {
        exchange(items, final, middle)
    }
    exchange(items, middle, final)
    pivot := items[final]
    store : usize = 0
    for i in 0..<final {
        if less(context, items[i], pivot) {
            exchange(items, i, store)
            store += 1
        }
    }
    exchange(items, store, final)
    return store
}

insertion_sort :: fn[T, C](items : mut T[], context : C, less : (fn(context : C, a : T, b : T) -> bool)) {
    if items.count < 2 {
        return void
    }
    for i in 1..<items.count {
        j := i
        loop {
            if j == 0 || !less_at(items, context, less, j, j - 1) {
                break
            }
            exchange(items, j, j - 1)
            j -= 1
        }
    }
}

heap_sort :: fn[T, C](items : mut T[], context : C, less : (fn(context : C, a : T, b : T) -> bool)) {
    if items.count < 2 {
        return void
    }
    // A max-heap, from the last parent down
    root := items.count / 2
    loop {
        root -= 1
        sift_down(items, context, less, root, items.count)
    }
    while root > 0
    // The largest to the end, and the heap made one smaller, until one is left
    size := items.count - 1
    loop {
        exchange(items, 0, size)
        sift_down(items, context, less, 0, size)
        size -= 1
    }
    while size > 0
}

/** Move items[root] down the heap of the first count values until neither child is larger. */
sift_down :: fn[T, C](
    items : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    root : usize,
    count : usize
) {
    node := root
    loop {
        child := node * 2 + 1
        if child >= count {
            break
        }
        if child + 1 < count && less_at(items, context, less, child, child + 1) {
            child += 1
        }
        if !less_at(items, context, less, node, child) {
            break
        }
        exchange(items, node, child)
        node = child
    }
}

/**
 * Merge the sorted runs items[a..<m] and items[m..<b] stably, in place (SymMerge): find where to rotate so the first
 * run's tail and the second's head trade places, then merge the two halves that leaves.
 */
merge :: fn[T, C](
    items : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    m : usize,
    b : usize
) {
    if a >= m || m >= b {
        return void
    }
    // One value in the first run: put it where it goes in the second, after any equal to it
    if m - a == 1 {
        low := m
        high := b
        loop {
            if low >= high {
                break
            }
            probe := low + (high - low) / 2
            if less_at(items, context, less, probe, a) {
                low = probe + 1
            }
            else {
                high = probe
            }
        }
        k := a
        loop {
            if k + 1 >= low {
                break
            }
            exchange(items, k, k + 1)
            k += 1
        }
        return void
    }
    // One value in the second run: put it where it goes in the first, before any equal to it
    if b - m == 1 {
        low := a
        high := m
        loop {
            if low >= high {
                break
            }
            probe := low + (high - low) / 2
            if !less_at(items, context, less, m, probe) {
                low = probe + 1
            }
            else {
                high = probe
            }
        }
        k := m
        loop {
            if k <= low {
                break
            }
            exchange(items, k, k - 1)
            k -= 1
        }
        return void
    }
    half := a + (b - a) / 2
    sum := half + m
    start : usize = a
    stop : usize = m
    if m > half {
        start = sum - b
        stop = half
    }
    last_index := sum - 1
    loop {
        if start >= stop {
            break
        }
        probe := start + (stop - start) / 2
        if !less_at(items, context, less, last_index - probe, probe) {
            start = probe + 1
        }
        else {
            stop = probe
        }
    }
    end_of_rotation := sum - start
    if start < m && m < end_of_rotation {
        rotate_range(items, start, m, end_of_rotation)
    }
    if a < start && start < half {
        merge(items, context, less, a, start, half)
    }
    if half < end_of_rotation && end_of_rotation < b {
        merge(items, context, less, half, end_of_rotation, b)
    }
}

/** Swap items[a..<m] with items[m..<b], keeping each part's order: rotate the range left by m - a. */
rotate_range :: fn[T](items : mut T[], a : usize, m : usize, b : usize) {
    if a >= m || m >= b {
        return void
    }
    i := m - a
    j := b - m
    loop {
        if i == j {
            break
        }
        if i > j {
            swap_ranges(items, m - i, m, j)
            i -= j
        }
        else {
            swap_ranges(items, m - i, m + j - i, i)
            j -= i
        }
    }
    swap_ranges(items, m - i, m, i)
}

/** Swap count values starting at a with count starting at b, one pair at a time. */
swap_ranges :: fn[T](items : mut T[], a : usize, b : usize, count : usize) {
    for i in 0..<count {
        exchange(items, a + i, b + i)
    }
}
