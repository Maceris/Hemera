package slices

import compiler from "base:compiler"

/*
 * Sorting in place. The unstable sorts are pattern-defeating quicksort (Peters, 2021), as Go's
 * sort package has it: quicksort with a median of three, or of three medians past 50 values;
 * insertion sort for 12 or fewer; values that are already in order, or in reverse, sorted in
 * O(n); a run of values equal to the one before the range set aside in one pass; and after
 * log2(count) lopsided partitions, heapsort, so O(n log n) at worst.
 *
 * The stable sorts are insertion sort on blocks of 20, merged in place by SymMerge (Kim and
 * Kutzner, 2004) as Go's sort.Stable does: O(n log² n) comparisons and swaps, and no memory. The
 * buffered ones are a merge sort that merges through scratch memory the caller gives: O(n log n)
 * when it holds half the values, and SymMerge for any merge it can't hold.
 *
 * All take what they compare through a context and a function of it, so sort, sort_by and
 * sort_by_key share one algorithm without closures. sort_with and sort_stable_with offer that to
 * callers whose comparison needs more than the two values.
 */

/** At or below this many, the quicksort sorts by insertion. */
INSERTION_LIMIT :: 12
/** From this many on, the quicksort's pivot is the median of three medians of three. */
NINTHER_LIMIT :: 50
/** Below this many, a range the samples saw in order isn't shifted into order, only checked. */
SHIFTING_LIMIT :: 50
/** How many values out of order a range the samples saw in order may have and still be sorted by insertion. */
NEARLY_SORTED_STEPS :: 5
/** The blocks the stable sorts sort by insertion before merging. */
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
    // The lopsided partitions allowed, past which the rest is heapsorted: the bits in count
    limit : usize = 0
    remaining := items.count
    loop {
        remaining >>= 1
        limit += 1
    }
    while remaining > 0
    pattern_defeating(items, context, less, 0, items.count, limit)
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
 * Sort values into ascending order, equal ones staying in the order they were, merging through scratch memory: as
 * sort_stable does, in O(n log n) rather than O(n log² n) when the scratch holds half the values.
 *
 * @tparam T The values' type, bound by the arguments: an integer, float or char.
 * @param items The values, sorted where they are.
 * @param scratch Memory the sort may overwrite, any length: items.count / 2 values, rounded down, is all it uses, and
 *     less is still a correct sort, merging what doesn't fit in place. Left holding copies of some values.
 */
sort_stable_buffered :: fn[T : compiler.Ordered](items : mut T[], scratch : mut T[]) {
    sort_stable_buffered_with(items, scratch, cast[u8](0), ordered_less[T])
}

/**
 * Sort values into the order a comparison gives, equal ones staying in the order they were, merging through scratch
 * memory as sort_stable_buffered does.
 *
 * @tparam T The values' type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param scratch Memory the sort may overwrite, as sort_stable_buffered takes it.
 * @param less Whether its first argument goes before its second: a strict weak order, false for equal values, or
 *     equal ones aren't kept in order.
 */
sort_stable_buffered_by :: fn[T](items : mut T[], scratch : mut T[], less : (fn(a : T, b : T) -> bool)) {
    sort_stable_buffered_with(items, scratch, less, call_less[T])
}

/**
 * Sort values into ascending order of a key worked out from each, values with equal keys staying in the order they
 * were, merging through scratch memory as sort_stable_buffered does.
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam K The keys' type: an integer, float or char.
 * @param items The values, sorted where they are.
 * @param scratch Memory the sort may overwrite, as sort_stable_buffered takes it.
 * @param key The key of a value, called about twice per comparison, so it should be cheap.
 */
sort_stable_buffered_by_key :: fn[T, K : compiler.Ordered](
    items : mut T[],
    scratch : mut T[],
    key : (fn(item : T) -> K)
) {
    sort_stable_buffered_with(items, scratch, key, key_less[T, K])
}

/**
 * Sort values into the order a comparison gives that needs more than the two values, equal ones staying in the order
 * they were, merging through scratch memory: halves sorted in turn, blocks of 20 by insertion, then merged by copying
 * the first half to the scratch and taking from it and the second half in order. A merge whose first half the scratch
 * can't hold is done in place, as sort_stable_with does, and one whose halves are already in order is skipped.
 *
 * @tparam T The values' type, bound by the arguments.
 * @tparam C The context's type, bound by the arguments.
 * @param items The values, sorted where they are.
 * @param scratch Memory the sort may overwrite, as sort_stable_buffered takes it.
 * @param context What less is given with each two values, as sort_with takes it.
 * @param less Whether a goes before b given the context: a strict weak order, false for equal values, or equal ones
 *     aren't kept in order.
 */
sort_stable_buffered_with :: fn[T, C](
    items : mut T[],
    scratch : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool)
) {
    merge_sort(items, scratch, context, less, 0, items.count)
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

/** The order choose_pivot saw its samples in, which pattern_defeating takes as a hint. */
SampleOrder :: enum {
    /** Some in order and some not. */
    Mixed,
    /** All in order: the range may already be sorted. */
    Increasing,
    /** All in reverse order: the range may be sorted the other way. */
    Decreasing,
}

/**
 * Sort items[start..<end] by pattern-defeating quicksort, the values before start being no greater than any in the
 * range.
 *
 * @param limit How many more lopsided partitions are allowed before the range is heapsorted.
 */
pattern_defeating :: fn[T, C](
    items : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    start : usize,
    end : usize,
    limit : usize
) {
    a := start
    b := end
    lopsided_left := limit
    was_balanced := true
    was_partitioned := true
    loop {
        if a > b || b > items.count {
            return void
        }
        count := b - a
        if count <= INSERTION_LIMIT {
            insertion_sort(items[a..<b], context, less)
            return void
        }
        if lopsided_left == 0 {
            heap_sort(items[a..<b], context, less)
            return void
        }
        if !was_balanced {
            break_patterns(items, a, b)
            lopsided_left -= 1
        }
        pivot, order := choose_pivot(items, context, less, a, b)
        if order == .Decreasing {
            reverse_range(items, a, b)
            pivot = (b - 1) - (pivot - a)
            order = .Increasing
        }
        // Likely sorted already, and if it's nearly, sorted now
        if was_balanced && was_partitioned && order == .Increasing && nearly_sorted(items, context, less, a, b) {
            return void
        }
        /*
         * The pivot no greater than the value before the range, so equal to it: there may be many equal values. Those
         * equal to the pivot go first, and are done, and the rest go round.
         */
        if a > 0 && !less_at(items, context, less, a - 1, pivot) {
            a = partition_equal(items, context, less, a, b, pivot)
            continue
        }
        middle, already_partitioned := partition(items, context, less, a, b, pivot)
        was_partitioned = already_partitioned
        // The smaller side by recursion, the larger by going round, so the stack is at most log2(count) deep
        threshold := count / 8
        if middle - a < b - middle {
            was_balanced = middle - a >= threshold
            pattern_defeating(items, context, less, a, middle, lopsided_left)
            a = middle + 1
        }
        else {
            was_balanced = b - middle >= threshold
            pattern_defeating(items, context, less, middle + 1, b, lopsided_left)
            b = middle
        }
    }
}

/**
 * Choose a pivot for items[a..<b], which has more than INSERTION_LIMIT values: the median of the values a quarter, half
 * and three quarters of the way, each the median of it and its neighbours from NINTHER_LIMIT values on.
 *
 * @return Where the pivot is, in a..<b.
 * @return The order the samples were in: Increasing when none was out of order, Decreasing when every one was.
 */
choose_pivot :: fn[T, C](
    items : T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize
) -> (usize, SampleOrder) {
    count := b - a
    quarter := count / 4
    first := a + quarter
    second := a + quarter * 2
    third := a + quarter * 3
    swaps : usize = 0
    if count >= 8 {
        if count >= NINTHER_LIMIT {
            first = median_of_three(items, context, less, first - 1, first, first + 1, &swaps)
            second = median_of_three(items, context, less, second - 1, second, second + 1, &swaps)
            third = median_of_three(items, context, less, third - 1, third, third + 1, &swaps)
        }
        second = median_of_three(items, context, less, first, second, third, &swaps)
    }
    if swaps == 0 {
        return second, .Increasing
    }
    // Three exchanges in each of the four medians: every pair was the wrong way round
    if swaps == 12 {
        return second, .Decreasing
    }
    return second, .Mixed
}

/**
 * The median of three values, by where they are.
 *
 * @param swaps Counts the pairs that were the wrong way round, up to 3, added to what it holds.
 * @return Whichever of a, b and c is where the median is.
 */
median_of_three :: fn[T, C](
    items : T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize,
    c : usize,
    swaps : ptr[mut usize]
) -> usize {
    low := a
    middle := b
    high := c
    if less_at(items, context, less, middle, low) {
        swaps^ += 1
        held := low
        low = middle
        middle = held
    }
    if less_at(items, context, less, high, middle) {
        swaps^ += 1
        held := middle
        middle = high
        high = held
    }
    if less_at(items, context, less, middle, low) {
        swaps^ += 1
        middle = low
    }
    return middle
}

/**
 * Partition items[a..<b] around the value at pivot: those before it go before it, and none after it does.
 *
 * @return Where the pivot ends up, in a..<b.
 * @return Whether nothing had to be exchanged: the range was partitioned already.
 */
partition :: fn[T, C](
    items : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize,
    pivot : usize
) -> (usize, bool) {
    exchange(items, a, pivot)
    // i and j are the first and last of those not yet placed
    i := a + 1
    j := b - 1
    i, j = skip_placed(items, context, less, a, i, j)
    if i > j {
        exchange(items, j, a)
        return j, true
    }
    exchange(items, i, j)
    i += 1
    j -= 1
    loop {
        i, j = skip_placed(items, context, less, a, i, j)
        if i > j {
            break
        }
        exchange(items, i, j)
        i += 1
        j -= 1
    }
    exchange(items, j, a)
    return j, false
}

/**
 * Move i past the values before the pivot at a, then j back past those not before it, both stopping where they cross.
 *
 * @return The new i, and the new j, at least a.
 */
skip_placed :: fn[T, C](
    items : T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    first : usize,
    last : usize
) -> (usize, usize) {
    i := first
    j := last
    loop {
        if i > j || !less_at(items, context, less, i, a) {
            break
        }
        i += 1
    }
    loop {
        if i > j || less_at(items, context, less, j, a) {
            break
        }
        j -= 1
    }
    return i, j
}

/**
 * Put the values of items[a..<b] equal to the one at pivot first, the range's values being no less than it.
 *
 * @return Where the values greater than the pivot start.
 */
partition_equal :: fn[T, C](
    items : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize,
    pivot : usize
) -> usize {
    exchange(items, a, pivot)
    i := a + 1
    j := b - 1
    loop {
        loop {
            if i > j || less_at(items, context, less, a, i) {
                break
            }
            i += 1
        }
        loop {
            if i > j || !less_at(items, context, less, a, j) {
                break
            }
            j -= 1
        }
        if i > j {
            break
        }
        exchange(items, i, j)
        i += 1
        j -= 1
    }
    return i
}

/**
 * Sort items[a..<b] by insertion if no more than NEARLY_SORTED_STEPS values are out of place, shifting each into place,
 * and only check it when it's shorter than SHIFTING_LIMIT.
 *
 * @return Whether the range is sorted now; when it isn't, some values have been moved.
 */
nearly_sorted :: fn[T, C](
    items : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize
) -> bool {
    i := a + 1
    steps : usize = 0
    loop {
        loop {
            if i >= b || less_at(items, context, less, i, i - 1) {
                break
            }
            i += 1
        }
        if i >= b {
            return true
        }
        if b - a < SHIFTING_LIMIT {
            return false
        }
        exchange(items, i, i - 1)
        // The smaller of the two down to where it goes, then the larger up
        j := i - 1
        loop {
            if j <= a || !less_at(items, context, less, j, j - 1) {
                break
            }
            exchange(items, j, j - 1)
            j -= 1
        }
        j = i + 1
        loop {
            if j >= b || !less_at(items, context, less, j, j - 1) {
                break
            }
            exchange(items, j, j - 1)
            j += 1
        }
        steps += 1
    }
    while steps < NEARLY_SORTED_STEPS
    return false
}

/**
 * Exchange three values near the middle of items[a..<b] with others chosen by a xorshift generator seeded with the
 * count, so a pattern that made the last partition lopsided doesn't make the next one so too. The same range is always
 * exchanged the same way.
 */
break_patterns :: fn[T](items : mut T[], a : usize, b : usize) {
    count := b - a
    if count < 8 {
        return void
    }
    random := cast[u64](count)
    // The smallest power of two above count, to draw an index from
    modulus : usize = 1
    loop {
        modulus <<= 1
    }
    while modulus <= count
    middle := a + (count / 4) * 2 - 1
    step : usize = 0
    loop {
        random ~= random << 13
        random ~= random >> 7
        random ~= random << 17
        other := cast[usize](random) & (modulus - 1)
        if other >= count {
            other -= count
        }
        exchange(items, middle - 1 + step, a + other)
        step += 1
    }
    while step < 3
}

/** Reverse items[a..<b]. */
reverse_range :: fn[T](items : mut T[], a : usize, b : usize) {
    if a >= b {
        return void
    }
    i := a
    j := b - 1
    loop {
        if i >= j {
            break
        }
        exchange(items, i, j)
        i += 1
        j -= 1
    }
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

/**
 * Merge sort items[a..<b] stably, merging through scratch where the first half fits in it and in place where it
 * doesn't.
 */
merge_sort :: fn[T, C](
    items : mut T[],
    scratch : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    b : usize
) {
    if a >= b || b > items.count {
        return void
    }
    if b - a <= STABLE_BLOCK {
        insertion_sort(items[a..<b], context, less)
        return void
    }
    middle := a + (b - a) / 2
    merge_sort(items, scratch, context, less, a, middle)
    merge_sort(items, scratch, context, less, middle, b)
    // In order already: the second half's first doesn't go before the first half's last
    if !less_at(items, context, less, middle, middle - 1) {
        return void
    }
    if middle - a <= scratch.count {
        merge_buffered(items, scratch, context, less, a, middle, b)
    }
    else {
        merge(items, context, less, a, middle, b)
    }
}

/**
 * Merge the sorted runs items[a..<m] and items[m..<b] stably through scratch, which holds at least m - a values: the
 * first run is copied there, and the two taken from in order, the first's on a tie. What's written never reaches what
 * of the second run is still to be taken.
 */
merge_buffered :: fn[T, C](
    items : mut T[],
    scratch : mut T[],
    context : C,
    less : (fn(context : C, a : T, b : T) -> bool),
    a : usize,
    m : usize,
    b : usize
) {
    if a >= m || m >= b || b > items.count {
        return void
    }
    first_count := m - a
    if first_count > scratch.count {
        return void
    }
    first := scratch[0..<first_count]
    for value, index in items[a..<m] {
        if index < first.count {
            first[index] = value
        }
    }
    i : usize = 0
    j := m
    k := a
    loop {
        if i >= first.count || j >= b || k >= items.count {
            break
        }
        if less(context, items[j], first[i]) {
            items[k] = items[j]
            j += 1
        }
        else {
            items[k] = first[i]
            i += 1
        }
        k += 1
    }
    // What's left of the first run goes last; what's left of the second is where it goes already
    loop {
        if i >= first.count || k >= items.count {
            break
        }
        items[k] = first[i]
        i += 1
        k += 1
    }
}
