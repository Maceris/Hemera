package growable

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import containers from "std:containers"

/**
 * A set of bits by index, growing to hold the highest bit set: every bit past what it holds reads as clear.
 *
 *     seen : BitSet
 *     bit_set_set(&seen, 1000)          // grows to hold bit 1000
 *     bit_set_test(&seen, 1000)         // true; bit_set_test(&seen, 5_000_000) is false, and allocates nothing
 *     bit_set_free(&seen)
 *
 * Its zero value is empty and has no memory. Its memory comes from context.allocator the first time it needs some, and
 * goes back to that allocator. Nothing in it is locked, so threads sharing one need a lock. A fixed-size one with no
 * allocator is std/containers' Bitmap.
 */
BitSet :: struct {
    /** The bits, 64 to a word, bit i in word i / 64 at bit i % 64; past the last word they're all clear. */
    words : u64[..],
}

/**
 * Set a bit, growing the set to hold it.
 *
 * If the set has to grow and the memory can't be had, context.assertion_handler is called, which ends the program;
 * bit_set_try_set gives the error instead.
 *
 * @param set The set. Growing adds clear words up to the one index is in, so a high index takes memory for every bit
 *     below it: about index / 8 bytes.
 * @param index The bit's index, from 0.
 * @param location Where the call is, for the report if growing fails; the caller's by default.
 */
bit_set_set :: fn(set : ptr[mut BitSet], index : usize, location := #caller_location) {
    if bit_set_try_set(set, index, location) != null {
        context.assertion_handler(location, "a bit set couldn't grow: out of memory")
    }
}

/**
 * Set a bit, as bit_set_set does, but give the error rather than stopping without the memory.
 *
 * @param set The set.
 * @param index The bit's index, from 0.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 * @return Null once it's set; the allocator's error, OutOfMemory when there wasn't the memory, with the set as it was.
 */
bit_set_try_set :: fn(set : ptr[mut BitSet], index : usize, location := #caller_location) -> runtime.AllocatorError? {
    word :: index / 64
    if word >= set.words.count {
        // Grow to at least twice the words, so setting rising bits one by one takes amortized O(1)
        wanted := word + 1
        doubled :: set.words.count * 2
        if doubled > wanted {
            wanted = doubled
        }
        error :: runtime.array_try_resize(&set.words, wanted, location)
        if error != null {
            return error
        }
    }
    words :: set.words[0..<set.words.count]
    if word < words.count {
        words[word] |= cast[u64](1) << cast[u64](index % 64)
    }
    return null
}

/**
 * Clear a bit. It never allocates: a bit past what the set holds is clear already.
 *
 * @param set The set.
 * @param index The bit's index, from 0.
 */
bit_set_clear :: fn(set : ptr[mut BitSet], index : usize) {
    words :: set.words[0..<set.words.count]
    word :: index / 64
    if word < words.count {
        words[word] &= ~(cast[u64](1) << cast[u64](index % 64))
    }
}

/**
 * Tell whether a bit is set.
 *
 * @param set The set; only read.
 * @param index The bit's index, from 0; any index past what the set holds is clear.
 * @return Whether it's set.
 */
bit_set_test :: fn(set : ptr[BitSet], index : usize) -> bool {
    words :: set.words
    word :: index / 64
    if word >= words.count {
        return false
    }
    return (words[word] >> cast[u64](index % 64)) & 1 != 0
}

/**
 * Count the bits that are set.
 *
 * @param set The set; only read.
 * @return How many are set.
 */
bit_set_count :: fn(set : ptr[BitSet]) -> usize {
    total : usize = 0
    for word in set.words {
        total += cast[usize](intrinsics.count_ones(word))
    }
    return total
}

/**
 * Find the first set bit at or after an index.
 *
 * @param set The set; only read.
 * @param from The index to start at, from 0.
 * @return The bit's index; null when none is set from there on.
 */
bit_set_find_set :: fn(set : ptr[BitSet], from : usize) -> usize? {
    words :: set.words
    return containers.find_bit(words, words.count * 64, from, false)
}

/**
 * Find the first clear bit at or after an index. There's always one, since every bit past what the set holds is clear.
 *
 * @param set The set; only read.
 * @param from The index to start at, from 0.
 * @return The bit's index: one the set holds, or the first past them, or from itself when that's past them.
 */
bit_set_find_clear :: fn(set : ptr[BitSet], from : usize) -> usize {
    words :: set.words
    held :: words.count * 64
    if from >= held {
        return from
    }
    return containers.find_bit(words, held, from, true) or_else held
}

/**
 * Clear every bit, keeping the set's memory.
 *
 * @param set The set, every bit clear afterwards.
 */
bit_set_clear_all :: fn(set : ptr[mut BitSet]) {
    words :: set.words[0..<set.words.count]
    for index in 0..<words.count {
        words[index] = 0
    }
}

/**
 * Give a set's memory back to the allocator it came from.
 *
 * @param set The set, empty with no memory afterwards, and usable again.
 * @param location Where the call is, which the allocator may report; the caller's by default.
 */
bit_set_free :: fn(set : ptr[mut BitSet], location := #caller_location) {
    runtime.array_free(&set.words, location)
}
