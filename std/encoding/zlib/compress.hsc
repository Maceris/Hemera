package zlib

import runtime from "base:runtime"
import binary from "std:encoding/binary"
import hashing from "std:hashing"

/** How many places in the hash table, and how many earlier places with the same hash are tried. */
HASHES :: 32768
MAX_TRIES :: 32

/** Bits put after each other, the lowest first. */
BitWriter :: struct #scoped {
    into : ptr[mut u8[..]],
    /** Those not yet a byte. */
    held : u64,
    count : u32,
}

/** Put the low count bits of a value, at most 32. */
put_bits :: fn(writer : ptr[mut BitWriter], value : u32, count : u32) {
    writer.held = writer.held | cast[u64](value) << writer.count
    writer.count += count
    loop {
        if writer.count < 8 {
            break
        }
        runtime.array_add(writer.into, cast[u8](writer.held & 0xff))
        writer.held = writer.held >> 8
        writer.count -= 8
    }
}

/** Put a Huffman code, whose highest bit goes first. */
put_code :: fn(writer : ptr[mut BitWriter], code : u32, count : u32) {
    reversed : u32 = 0
    for bit in 0..<count {
        reversed = reversed << 1 | ((code >> bit) & 1)
    }
    put_bits(writer, reversed, count)
}

/** Put a literal or length symbol, 0 to 287, in DEFLATE's fixed code. */
put_symbol :: fn(writer : ptr[mut BitWriter], symbol : u32) {
    if symbol < 144 {
        put_code(writer, 0x30 + symbol, 8)
    }
    else if symbol < 256 {
        put_code(writer, 0x190 + symbol - 144, 9)
    }
    else if symbol < 280 {
        put_code(writer, symbol - 256, 7)
    }
    else {
        put_code(writer, 0xc0 + symbol - 280, 8)
    }
}

/** Which symbol of a table stands for a value: the last whose base isn't past it. */
symbol_for :: fn(bases : u16[], value : u32) -> usize {
    found : usize = 0
    for base, i in bases {
        if cast[u32](base) <= value {
            found = i
        }
    }
    return found
}

/** Put a repeat of length bytes, 3 to 258, from distance back, 1 to 32768. */
put_match :: fn(writer : ptr[mut BitWriter], length : u32, distance : u32) {
    symbol :: symbol_for(LENGTH_BASES, length)
    put_symbol(writer, 257 + cast[u32](symbol))
    if symbol < LENGTH_BASES.count {
        put_bits(writer, length - cast[u32](LENGTH_BASES[symbol]), cast[u32](LENGTH_EXTRA[symbol]))
    }
    back :: symbol_for(DISTANCE_BASES, distance)
    put_code(writer, cast[u32](back), 5)
    if back < DISTANCE_BASES.count {
        put_bits(writer, distance - cast[u32](DISTANCE_BASES[back]), cast[u32](DISTANCE_EXTRA[back]))
    }
}

/** The hash of the three bytes from a place, which are to be there. */
hash_at :: fn(data : u8[], at : usize) -> usize {
    three : u32 = 0
    for i in at..<at + MIN_MATCH {
        byte : u32 = if i < data.count { cast[u32](data[i]) } else { 0 }
        three = three << 8 | byte
    }
    return cast[usize]((three * 0x9e37_79b1) >> 17)
}

/** How many bytes from two places are the same, up to MAX_MATCH; a before b. */
match_length :: fn(data : u8[], a : usize, b : usize) -> usize {
    length : usize = 0
    loop {
        first :: a + length
        second :: b + length
        if length >= MAX_MATCH || first >= data.count || second >= data.count || data[first] != data[second] {
            return length
        }
        length += 1
    }
}

/**
 * Compress bytes, for decompress or any other reader of zlib's format.
 *
 * It repeats what came up to 32768 bytes before, with DEFLATE's fixed codes: quick and small to do, and good for what
 * repeats, like a drawn picture. zlib's own gets smaller, by working out codes for each block.
 *
 * @param data The bytes; none are fine.
 * @param into Where the compressed bytes are added, after what's there.
 */
compress :: fn(data : u8[], into : ptr[mut u8[..]]) {
    // DEFLATE with a window of 32768, and no dictionary; the two are a multiple of 31
    runtime.array_add(into, 0x78)
    runtime.array_add(into, 0x01)
    writer := BitWriter.{into = into}
    // One block, the last, of fixed codes
    put_bits(&writer, 1, 1)
    put_bits(&writer, 1, 2)
    // The last place with each hash, and for each place, the one before with its hash; each 1 more, 0 for none
    last : usize[..]
    defer runtime.array_free(&last)
    runtime.array_resize(&last, HASHES)
    before : usize[..]
    defer runtime.array_free(&before)
    runtime.array_resize(&before, WINDOW)
    at : usize = 0
    loop {
        if at >= data.count {
            break
        }
        best : usize = 0
        distance : usize = 0
        hash :: hash_at(data, at)
        if at + MIN_MATCH <= data.count && hash < last.count {
            candidate := last[hash]
            for each in 0..<MAX_TRIES {
                if candidate == 0 || at + 1 - candidate > WINDOW {
                    break
                }
                length :: match_length(data, candidate - 1, at)
                if length > best {
                    best = length
                    distance = at + 1 - candidate
                }
                place :: (candidate - 1) % WINDOW
                candidate = if best < MAX_MATCH && place < before.count { before[place] } else { 0 }
            }
        }
        taken : usize = 1
        if best >= MIN_MATCH {
            put_match(&writer, cast[u32](best), cast[u32](distance))
            taken = best
        }
        else {
            put_symbol(&writer, cast[u32](data[at]))
        }
        for each in at..<at + taken {
            if each + MIN_MATCH <= data.count {
                place :: each % WINDOW
                of :: hash_at(data, each)
                if place < before.count && of < last.count {
                    before[place] = last[of]
                    last[of] = each + 1
                }
            }
        }
        at += taken
    }
    put_symbol(&writer, END_OF_BLOCK)
    // Up to a whole byte
    put_bits(&writer, 0, 7)
    checksum :: hashing.adler32(data)
    for shift in u32.[24, 16, 8, 0] {
        runtime.array_add(into, cast[u8]((checksum >> shift) & 0xff))
    }
}
