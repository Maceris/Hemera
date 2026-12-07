package maps

import compiler from "base:compiler"
import runtime from "base:runtime"

/**
 * A set of keys of K, each held once, found by hash: a HashMap with nothing for values.
 *
 *     seen : HashSet[string, hash_string]
 *     defer set_free(&seen)
 *     if set_add(&seen, name) {
 *         // the first time name came
 *     }
 *
 * It grows, probes and allocates as HashMap does: a zeroed HashSet is empty and allocates nothing until a key is
 * added; its slots come from context.allocator, which has to be the same whenever it grows and when it's freed; keys
 * are kept by value, so what they point to has to outlive the set; and threads sharing one need a lock.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function, such as hash_string or hash_integer.
 */
HashSet :: struct[K : compiler.Equatable, hash : (fn(key : K) -> u64)] {
    /** The keys, each mapped to true. Its count is how many keys the set holds. */
    map : HashMap[K, bool, hash],
}

/**
 * Add a key, if the set doesn't have it already.
 *
 * The set grows first when adding would make it more than three quarters full. If the memory for that can't be had,
 * the assertion fails ("a hash map couldn't grow: out of memory"); set_try_add gives the error instead.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set A set, zeroed or from earlier calls here.
 * @param key The key, kept by value when it's new; what it points to has to outlive the set. One equal to it already
 *     there is kept, and this one isn't.
 * @param location Where the call is, for the report if growing fails.
 * @return True if key was new, and is in the set now; false if the set had it already, leaving the set as it was.
 */
set_add :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](
    set : ptr[mut HashSet[K, hash]],
    key #escaping : K,
    location := #caller_location
) -> bool {
    if map_has(&set.map, key) {
        return false
    }
    map_put(&set.map, key, true, location)
    return true
}

/**
 * Add a key, as set_add does, but give an error rather than stopping when growing needs memory the allocator doesn't
 * have.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set A set, zeroed or from earlier calls here.
 * @param key The key, kept by value when it's new; what it points to has to outlive the set.
 * @param location Where the call is, the caller's by default; it's passed on, but an error is returned rather than
 *     reported.
 * @return Null once the set has key, new or not; OutOfMemory if it was new and the set needed to grow without the
 *     memory, leaving the set as it was, without it.
 */
set_try_add :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](
    set : ptr[mut HashSet[K, hash]],
    key #escaping : K,
    location := #caller_location
) -> runtime.AllocatorError? {
    if map_has(&set.map, key) {
        return null
    }
    return map_try_put(&set.map, key, true, location)
}

/**
 * Tell whether the set has a key.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set A set to look in, only read.
 * @param key The key to look for, found by its hash and compared with ==.
 * @return True if the set has it.
 */
set_has :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](set : ptr[HashSet[K, hash]], key : K) -> bool {
    return map_has(&set.map, key)
}

/**
 * Take a key out, if the set has it. The set never shrinks.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set A set to take the key out of; other keys may move to other slots.
 * @param key The key to take out, found by its hash and compared with ==.
 * @return True if the set had it; false if it didn't, leaving the set unchanged.
 */
set_remove :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](
    set : ptr[mut HashSet[K, hash]],
    key : K
) -> bool {
    return map_remove(&set.map, key)
}

/**
 * Tell how many keys the set holds.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set A set, only read.
 * @return Its keys' count; 0 for a zeroed or cleared set.
 */
set_count :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](set : ptr[HashSet[K, hash]]) -> usize {
    return set.map.count
}

/**
 * Give a set's keys one at a time, in no particular order, going on from a cursor, as map_next does for a map:
 *
 *     at : usize = 0
 *     loop {
 *         name :: maps.set_next(&seen, &at) or_break
 *         use(name)
 *     }
 *
 * Adding or removing keys on the way isn't allowed, since they move others between slots, so some would be given
 * twice or not at all.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set The set to go through, only read.
 * @param at The cursor: 0 to start, then left for the next call, which moves it past the key given.
 * @return A copy of the next key; null once every key has been given, and from then on.
 */
set_next :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](
    set : ptr[HashSet[K, hash]],
    at : ptr[mut usize]
) -> K? {
    used :: set.map.used
    keys :: set.map.keys
    for slot in at^..<used.count {
        if used[slot] && slot < keys.count {
            at^ = slot + 1
            return keys[slot]
        }
    }
    at^ = used.count
    return null
}

/**
 * Empty the set, keeping its slots for what's added next. Keys aren't released, only forgotten.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set A set to empty: its count becomes 0, but the slots stay allocated.
 */
set_clear :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](set : ptr[mut HashSet[K, hash]]) {
    map_clear(&set.map)
}

/**
 * Give back the set's slots to context.allocator, leaving it empty and zeroed, ready to use again.
 *
 * Keys aren't released, only forgotten: what they point to is the caller's to free.
 *
 * @tparam K The keys' type, compared with ==.
 * @tparam hash The set's hash function.
 * @param set The set, whose slots came from the same context.allocator.
 */
set_free :: fn[K : compiler.Equatable, hash : (fn(key : K) -> u64)](set : ptr[mut HashSet[K, hash]]) {
    map_free(&set.map)
}
