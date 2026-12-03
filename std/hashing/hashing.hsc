package hashing

import binary from "std:encoding/binary"

/*
 * FNV-1a (Fowler, Noll and Vo): a byte at a time, so slow on long input, but tiny and the same
 * everywhere, which file formats and protocols rely on. wyhash (Wang Yi, final version 4): eight and
 * sixteen bytes at a time, for hash tables and anything else that only needs a good spread fast. Both
 * give the same hash for the same bytes on every target.
 */

/** FNV-1a's 32-bit offset basis: the hash of no bytes, where fnv1a_32_from starts. */
FNV1A_32_OFFSET : u32 : 0x811c9dc5
/** FNV-1a's 32-bit prime. */
FNV1A_32_PRIME : u32 : 0x01000193
/** FNV-1a's 64-bit offset basis: the hash of no bytes, where fnv1a_64_from starts. */
FNV1A_64_OFFSET : u64 : 0xcbf29ce484222325
/** FNV-1a's 64-bit prime. */
FNV1A_64_PRIME : u64 : 0x100000001b3

/**
 * Hash bytes with 32-bit FNV-1a.
 *
 * @param bytes The bytes; an empty view gives FNV1A_32_OFFSET.
 * @return Their hash.
 */
fnv1a_32 :: fn(bytes : u8[]) -> u32 {
    return fnv1a_32_from(FNV1A_32_OFFSET, bytes)
}

/**
 * Go on hashing with 32-bit FNV-1a from a hash so far, for input that comes in parts: hashing a, then b from a's hash,
 * gives the hash of a and b together.
 *
 * @param hash The hash of what came before; FNV1A_32_OFFSET for nothing.
 * @param bytes The bytes that follow.
 * @return The hash of everything so far.
 */
fnv1a_32_from :: fn(hash : u32, bytes : u8[]) -> u32 {
    result := hash
    for byte in bytes {
        result = (result ~ cast[u32](byte)) * FNV1A_32_PRIME
    }
    return result
}

/**
 * Hash bytes with 64-bit FNV-1a.
 *
 * @param bytes The bytes; an empty view gives FNV1A_64_OFFSET.
 * @return Their hash.
 */
fnv1a_64 :: fn(bytes : u8[]) -> u64 {
    return fnv1a_64_from(FNV1A_64_OFFSET, bytes)
}

/**
 * Go on hashing with 64-bit FNV-1a from a hash so far, for input that comes in parts: hashing a, then b from a's hash,
 * gives the hash of a and b together.
 *
 * @param hash The hash of what came before; FNV1A_64_OFFSET for nothing.
 * @param bytes The bytes that follow.
 * @return The hash of everything so far.
 */
fnv1a_64_from :: fn(hash : u64, bytes : u8[]) -> u64 {
    result := hash
    for byte in bytes {
        result = (result ~ cast[u64](byte)) * FNV1A_64_PRIME
    }
    return result
}

/** wyhash's default secret, as its reference implementation has it. */
WYHASH_SECRET :: u64.[0x2d358dccaa6c78a5, 0x8bb84b93962eacc9, 0x4b33a62ed433d4a3, 0x4d5a2da51de1aa47]

/**
 * Hash bytes with wyhash.
 *
 * @param bytes The bytes, any count.
 * @param seed Any number; a table can choose its own, so its hashes differ from another table's. 0 by default.
 * @return Their hash, the reference implementation's (final version 4) with its default secret.
 */
wyhash :: fn(bytes : u8[], seed : u64 = 0) -> u64 {
    secret :: WYHASH_SECRET
    count :: cast[u64](bytes.count)
    state := seed ~ mix(seed ~ secret[0], secret[1])
    a : u64 = 0
    b : u64 = 0
    if bytes.count <= 16 {
        if bytes.count >= 4 {
            // The first and last four bytes, and the four at a quarter in from each end
            quarter :: (bytes.count >> 3) << 2
            a = (read_u32(bytes, 0) << 32) | read_u32(bytes, quarter)
            b = (read_u32(bytes, bytes.count - 4) << 32) | read_u32(bytes, bytes.count - 4 - quarter)
        }
        else if bytes.count > 0 {
            a = read_up_to_3(bytes)
        }
    }
    else {
        at : usize = 0
        left := bytes.count
        if left >= 48 {
            second := state
            third := state
            loop {
                state = mix(read_u64(bytes, at) ~ secret[1], read_u64(bytes, at + 8) ~ state)
                second = mix(read_u64(bytes, at + 16) ~ secret[2], read_u64(bytes, at + 24) ~ second)
                third = mix(read_u64(bytes, at + 32) ~ secret[3], read_u64(bytes, at + 40) ~ third)
                at += 48
                left -= 48
            }
            while left >= 48
            state ~= second ~ third
        }
        loop {
            if left <= 16 {
                break
            }
            state = mix(read_u64(bytes, at) ~ secret[1], read_u64(bytes, at + 8) ~ state)
            at += 16
            left -= 16
        }
        // The last sixteen bytes, which may overlap ones already read
        a = read_u64(bytes, at + left - 16)
        b = read_u64(bytes, at + left - 8)
    }
    a ~= secret[1]
    b ~= state
    product :: cast[u128](a) * cast[u128](b)
    a = cast[u64](product)
    b = cast[u64](product >> 64)
    return mix(a ~ secret[0] ~ count, b ~ secret[1])
}

/**
 * Hash a string with wyhash, for a table keyed by strings.
 *
 * @param text The string's bytes, hashed as they are: no Unicode normalization or case folding.
 * @param seed Any number, as wyhash takes it.
 * @return wyhash of its bytes.
 */
hash_string :: fn(text : string, seed : u64 = 0) -> u64 {
    return wyhash(string_bytes(text), seed)
}

/**
 * Hash two values together, for a key of several parts: hash the first, then combine each next part's hash into it.
 *
 * @param hash The hash so far.
 * @param value The next part's hash, or the part itself if it's a number.
 * @return A hash of both, well spread; the order matters, so combine(a, b) isn't combine(b, a).
 */
hash_combine :: fn(hash : u64, value : u64) -> u64 {
    return mix(hash ~ WYHASH_SECRET[0], value ~ WYHASH_SECRET[1])
}

/** wyhash's mix: the 128-bit product of a and b, its halves xored. */
mix :: fn(a : u64, b : u64) -> u64 {
    product :: cast[u128](a) * cast[u128](b)
    return cast[u64](product) ~ cast[u64](product >> 64)
}

/** The little-endian u64 at bytes[at..<at + 8]; 0 if that's past their end, which wyhash never reads. */
read_u64 :: fn(bytes : u8[], at : usize) -> u64 {
    return binary.read_at[u64le](bytes, at) or_else 0
}

/** The little-endian u32 at bytes[at..<at + 4], widened; 0 if that's past their end, which wyhash never reads. */
read_u32 :: fn(bytes : u8[], at : usize) -> u64 {
    return binary.read_at[u32le](bytes, at) or_else 0
}

/** wyhash's read of 1 to 3 bytes: the first, the middle and the last, which may be the same. */
read_up_to_3 :: fn(bytes : u8[]) -> u64 {
    count :: bytes.count
    if count == 0 || count > 3 {
        return 0
    }
    middle :: count >> 1
    if middle >= count {
        return 0
    }
    return (cast[u64](bytes[0]) << 16) | (cast[u64](bytes[middle]) << 8) | cast[u64](bytes[count - 1])
}
