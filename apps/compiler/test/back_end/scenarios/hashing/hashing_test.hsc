/*
 * std/hashing: FNV-1a against its published values, wyhash against its reference's test vectors,
 * hashing in parts, and hash_combine's order.
 */
package hashing_test

import hashing from "std:hashing"
import testing from "std:testing"

/**
 * One of wyhash's test vectors: the messages of the reference's test_vector.cpp, each with its index as the seed, and
 * the hashes the reference gives them.
 */
WyhashVector :: struct {
    /** The message. */
    name : string,
    /** The seed. */
    seed : u64,
    /** Its hash. */
    hash : u64,
}

WYHASH_VECTORS :: WyhashVector.[
    WyhashVector.{name = "", seed = 0, hash = 0x93228a4de0eec5a2},
    WyhashVector.{name = "a", seed = 1, hash = 0xc5bac3db178713c4},
    WyhashVector.{name = "abc", seed = 2, hash = 0xa97f2f7b1d9b3314},
    WyhashVector.{name = "message digest", seed = 3, hash = 0x786d1f1df3801df4},
    WyhashVector.{name = "abcdefghijklmnopqrstuvwxyz", seed = 4, hash = 0xdca5a8138ad37c87},
    WyhashVector.{name = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789", seed = 5, hash = 0xb9e734f117cfaf70},
    WyhashVector.{name = "12345678901234567890123456789012345678901234567890123456789012345678901234567890", seed = 6, hash = 0x6cc5eab49a92d617},
]

matches_fnv1a_published_values #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, hashing.fnv1a_32(string_bytes("")), 0x811c9dc5, "32-bit, nothing")
    testing.expect_eq(t, hashing.fnv1a_32(string_bytes("a")), 0xe40c292c, "32-bit, a")
    testing.expect_eq(t, hashing.fnv1a_32(string_bytes("foobar")), 0xbf9cf968, "32-bit, foobar")
    testing.expect_eq(t, hashing.fnv1a_64(string_bytes("")), 0xcbf29ce484222325, "64-bit, nothing")
    testing.expect_eq(t, hashing.fnv1a_64(string_bytes("a")), 0xaf63dc4c8601ec8c, "64-bit, a")
    testing.expect_eq(t, hashing.fnv1a_64(string_bytes("foobar")), 0x85944171f73967e8, "64-bit, foobar")
    // In parts, the same as all at once
    part :: hashing.fnv1a_64_from(hashing.FNV1A_64_OFFSET, string_bytes("foo"))
    testing.expect_eq(t, hashing.fnv1a_64_from(part, string_bytes("bar")), 0x85944171f73967e8, "foo, then bar")
    return .Ok
}

matches_wyhash_test_vectors #test(WYHASH_VECTORS) :: fn(t: ptr[mut testing.T], item: WyhashVector) -> testing.Outcome {
    testing.expect_eq(t, hashing.wyhash(string_bytes(item.name), item.seed), item.hash, "the reference's hash")
    testing.expect_eq(t, hashing.hash_string(item.name, item.seed), item.hash, "and hash_string's")
    return .Ok
}

matches_wyhash_at_each_branch_edge #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // The bytes 0, 1, 2 ... with seed 0, from the reference: lengths either side of 16 and 48, and past two rounds of 48
    bytes : u8[100]
    for &byte, index in bytes {
        byte^ = cast[u8](index)
    }
    testing.expect_eq(t, hashing.wyhash(bytes[0..<16]), 0x305fdea0ed4a2619, "16 bytes")
    testing.expect_eq(t, hashing.wyhash(bytes[0..<17]), 0xd29ffdd201a46f9a, "17 bytes")
    testing.expect_eq(t, hashing.wyhash(bytes[0..<47]), 0xe2cb58f6ab8e4419, "47 bytes")
    testing.expect_eq(t, hashing.wyhash(bytes[0..<48]), 0xecbfb7ff9e3d9a97, "48 bytes")
    testing.expect_eq(t, hashing.wyhash(bytes[0..<49]), 0x0691f11bac523a91, "49 bytes")
    testing.expect_eq(t, hashing.wyhash(bytes[0..<96]), 0x948137d69794b570, "96 bytes")
    testing.expect_eq(t, hashing.wyhash(bytes), 0x77ed9a7dfb9ac9b7, "100 bytes")
    return .Ok
}

spreads_every_length #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // Each length through the branches, 0 to 100: a byte changed anywhere changes the hash
    bytes : u8[100]
    for count in 0..<bytes.count {
        before :: hashing.wyhash(bytes[0..<count])
        for at in 0..<count {
            bytes[at] = 1
            testing.require(t, hashing.wyhash(bytes[0..<count]) != before, "a changed byte changes the hash")?
            bytes[at] = 0
        }
    }
    testing.expect(t, hashing.wyhash(bytes, 1) != hashing.wyhash(bytes, 2), "another seed, another hash")
    return .Ok
}

combines_in_order #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, hashing.hash_combine(1, 2) != hashing.hash_combine(2, 1), "the order matters")
    testing.expect(t, hashing.hash_combine(0, 0) != 0, "even zeros spread")
    return .Ok
}

/** The published check values, those of "123456789", and in parts. */
matches_published_checksums #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, hashing.crc32(string_bytes("")), 0, "CRC-32, nothing")
    testing.expect_eq(t, hashing.crc32(string_bytes("123456789")), 0xcbf43926, "CRC-32")
    testing.expect_eq(
        t,
        hashing.crc32(string_bytes("6789"), hashing.crc32(string_bytes("12345"))),
        0xcbf43926,
        "CRC-32, in parts"
    )
    testing.expect_eq(t, hashing.adler32(string_bytes("")), 1, "Adler-32, nothing")
    testing.expect_eq(t, hashing.adler32(string_bytes("Wikipedia")), 0x11e60398, "Adler-32")
    testing.expect_eq(
        t,
        hashing.adler32(string_bytes("pedia"), hashing.adler32(string_bytes("Wiki"))),
        0x11e60398,
        "Adler-32, in parts"
    )
    return .Ok
}
