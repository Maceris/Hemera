package zlib

import runtime from "base:runtime"
import hashing from "std:hashing"

/** Why bytes couldn't be decompressed. */
DecodeError :: enum {
    /** They end too soon. */
    Truncated,
    /** They aren't zlib's format, or say what can't be. */
    Invalid,
    /** They need a dictionary that isn't with them, which decompress takes none of. */
    NeedsDictionary,
    /** There's more in them than was allowed. */
    TooLong,
    /** What came out isn't what went in: its checksum's another. */
    BadChecksum,
}

/** The most bits a Huffman code has, and the most symbols a code of DEFLATE's has. */
MAX_BITS :: 15
MAX_SYMBOLS :: 288

/** Bits read after each other, the lowest first. */
BitReader :: struct #scoped {
    bytes : u8[],
    /** The next byte to take. */
    at : usize,
    /** Those taken and not yet read. */
    held : u32,
    count : u32,
    /** Whether more were asked for than there are; those are 0. */
    ended : bool,
}

/** Read count bits, at most 16. */
take_bits :: fn(reader : ptr[mut BitReader], count : u32) -> u32 {
    loop {
        if reader.count >= count {
            break
        }
        byte : u32 = 0
        at :: reader.at
        if at < reader.bytes.count {
            byte = cast[u32](reader.bytes[at])
        }
        else {
            reader.ended = true
        }
        reader.at += 1
        reader.held = reader.held | byte << reader.count
        reader.count += 8
    }
    value :: reader.held & ((cast[u32](1) << count) - 1)
    reader.held = reader.held >> count
    reader.count -= count
    return value
}

/** A Huffman code: its symbols in the order of their codes, and how many codes there are of each length. */
Code :: struct {
    counts : u16[16],
    symbols : u16[288],
}

/** Make the code whose symbols have codes this long, 0 for those with none; whether there can be such a code. */
make_code :: fn(code : ptr[mut Code], lengths : u8[]) -> bool {
    code^ = Code.{}
    for length in lengths {
        if length > MAX_BITS {
            return false
        }
        code.counts[length] += 1
    }
    code.counts[0] = 0
    left : i32 = 1
    starts : u16[16]
    next : u16 = 0
    for count, length in code.counts {
        starts[length] = next
        next += count
        if length > 0 {
            left = left * 2 - cast[i32](count)
            if left < 0 {
                return false
            }
        }
    }
    for length, symbol in lengths {
        if length > 0 && length <= MAX_BITS {
            place :: cast[usize](starts[length])
            if place < code.symbols.count {
                code.symbols[place] = cast[u16](symbol)
            }
            starts[length] += 1
        }
    }
    // One with codes to spare is only right with a single code, of one bit; reading any other missing one fails
    return true
}

/** Read a symbol; null if no symbol has the code that's there. */
take_symbol :: fn(reader : ptr[mut BitReader], code : ptr[Code]) -> u32? {
    value : i32 = 0
    first : i32 = 0
    index : i32 = 0
    for count, length in code.counts {
        if length == 0 {
            continue
        }
        value = value | cast[i32](take_bits(reader, 1))
        have :: cast[i32](count)
        if value - first < have {
            place :: index + value - first
            if place >= 0 && place < 288 {
                return cast[u32](code.symbols[place])
            }
            return null
        }
        index += have
        first = (first + have) << 1
        value = value << 1
    }
    return null
}

/** The order the lengths of a block's code of code lengths are in. */
LENGTH_ORDER :: u8.[16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

/** Read the codes a block starts with. */
take_codes :: fn(reader : ptr[mut BitReader], literals : ptr[mut Code], distances : ptr[mut Code]) -> DecodeError? {
    literal_count :: cast[usize](take_bits(reader, 5)) + 257
    distance_count :: cast[usize](take_bits(reader, 5)) + 1
    length_count :: cast[usize](take_bits(reader, 4)) + 4
    if literal_count > 286 || distance_count > 30 {
        return DecodeError.Invalid
    }
    order_lengths : u8[19]
    for symbol, i in LENGTH_ORDER {
        if i < length_count && symbol < 19 {
            order_lengths[symbol] = cast[u8](take_bits(reader, 3))
        }
    }
    code_code : Code
    if !make_code(&code_code, order_lengths) {
        return DecodeError.Invalid
    }
    lengths : u8[320]
    total :: literal_count + distance_count
    at : usize = 0
    loop {
        if at >= total {
            break
        }
        symbol :: take_symbol(reader, &code_code) or_return DecodeError.Invalid
        repeat : usize = 1
        length : u8 = 0
        if symbol < 16 {
            length = cast[u8](symbol)
        }
        else if symbol == 16 {
            if at == 0 || at > lengths.count {
                return DecodeError.Invalid
            }
            length = lengths[at - 1]
            repeat = 3 + cast[usize](take_bits(reader, 2))
        }
        else if symbol == 17 {
            repeat = 3 + cast[usize](take_bits(reader, 3))
        }
        else {
            repeat = 11 + cast[usize](take_bits(reader, 7))
        }
        if at + repeat > total {
            return DecodeError.Invalid
        }
        for each in 0..<repeat {
            if at < lengths.count {
                lengths[at] = length
            }
            at += 1
        }
    }
    // Without a way to end, a block can't be right
    if lengths[END_OF_BLOCK] == 0 {
        return DecodeError.Invalid
    }
    if literal_count > lengths.count || total > lengths.count || literal_count > total {
        return DecodeError.Invalid
    }
    if !make_code(literals, lengths[0..<literal_count]) || !make_code(distances, lengths[literal_count..<total]) {
        return DecodeError.Invalid
    }
    return null
}

/** Make DEFLATE's fixed codes. */
make_fixed_codes :: fn(literals : ptr[mut Code], distances : ptr[mut Code]) {
    lengths : u8[288]
    for &length, symbol in lengths {
        length^ = if symbol < 144 { 8 } else if symbol < 256 { 9 } else if symbol < 280 { 7 } else { 8 }
    }
    _ = make_code(literals, lengths)
    fives : u8[30]
    for &length in fives {
        length^ = 5
    }
    _ = make_code(distances, fives)
}

/** Read a block's symbols up to its end, adding what they stand for. */
take_block :: fn(
    reader : ptr[mut BitReader],
    literals : ptr[Code],
    distances : ptr[Code],
    into : ptr[mut u8[..]],
    start : usize,
    limit : usize
) -> DecodeError? {
    loop {
        symbol :: take_symbol(reader, literals) or_return DecodeError.Invalid
        if reader.ended {
            return DecodeError.Truncated
        }
        if symbol == END_OF_BLOCK {
            return null
        }
        if symbol < END_OF_BLOCK {
            if into.count - start >= limit {
                return DecodeError.TooLong
            }
            runtime.array_add(into, cast[u8](symbol))
            continue
        }
        which :: cast[usize](symbol) - 257
        if which >= LENGTH_BASES.count {
            return DecodeError.Invalid
        }
        length :: cast[usize](LENGTH_BASES[which]) + cast[usize](take_bits(reader, cast[u32](LENGTH_EXTRA[which])))
        back :: cast[usize](take_symbol(reader, distances) or_return DecodeError.Invalid)
        if back >= DISTANCE_BASES.count {
            return DecodeError.Invalid
        }
        distance :: cast[usize](DISTANCE_BASES[back]) + cast[usize](take_bits(reader, cast[u32](DISTANCE_EXTRA[back])))
        if distance > into.count - start {
            return DecodeError.Invalid
        }
        if into.count - start + length > limit {
            return DecodeError.TooLong
        }
        for each in 0..<length {
            // A byte at a time: a repeat may be of what it's adding
            from :: into.count - distance
            if from < into.count {
                byte :: into[from]
                runtime.array_add(into, byte)
            }
        }
    }
}

/**
 * Decompress what's in zlib's format.
 *
 * @param data The compressed bytes. Any after the end of what's compressed are left.
 * @param into Where what they stand for is added, after what's there. After an error, some of it may be there.
 * @param limit The most bytes to add: a few compressed ones can stand for a great many, so for data from elsewhere it
 *     should be what's expected.
 * @return Null once it's all there, or why it can't be read.
 */
decompress :: fn(data : u8[], into : ptr[mut u8[..]], limit : usize) -> DecodeError? {
    if data.count < 2 {
        return DecodeError.Truncated
    }
    method :: cast[u32](data[0])
    flags :: cast[u32](data[1])
    if method & 0x0f != 8 || method >> 4 > 7 || (method << 8 | flags) % 31 != 0 {
        return DecodeError.Invalid
    }
    if flags & 0x20 != 0 {
        return DecodeError.NeedsDictionary
    }
    start :: into.count
    reader := BitReader.{bytes = data, at = 2}
    literals : Code
    distances : Code
    loop {
        last :: take_bits(&reader, 1) == 1
        kind :: take_bits(&reader, 2)
        if kind == 0 {
            // As it is, from the next whole byte
            reader.held = 0
            reader.count = 0
            length :: take_bits(&reader, 16)
            opposite :: take_bits(&reader, 16)
            if reader.ended {
                return DecodeError.Truncated
            }
            if length != opposite ~ 0xffff {
                return DecodeError.Invalid
            }
            end :: reader.at + cast[usize](length)
            if end > data.count {
                return DecodeError.Truncated
            }
            if into.count - start + cast[usize](length) > limit {
                return DecodeError.TooLong
            }
            for at in reader.at..<end {
                if at < data.count {
                    runtime.array_add(into, data[at])
                }
            }
            reader.at = end
        }
        else if kind == 3 {
            return DecodeError.Invalid
        }
        else {
            if kind == 1 {
                make_fixed_codes(&literals, &distances)
            }
            else {
                match take_codes(&reader, &literals, &distances) {
                    case Some(error) => return if reader.ended { DecodeError.Truncated } else { error }
                    case None => {}
                }
            }
            match take_block(&reader, &literals, &distances, into, start, limit) {
                case Some(error) => return if reader.ended { DecodeError.Truncated } else { error }
                case None => {}
            }
        }
        if last {
            break
        }
    }
    // The checksum's from the next whole byte, its highest first
    reader.held = 0
    reader.count = 0
    checksum : u32 = 0
    for each in 0..<4 {
        checksum = checksum << 8 | take_bits(&reader, 8)
    }
    if reader.ended {
        return DecodeError.Truncated
    }
    whole :: into^
    if start > whole.count || hashing.adler32(whole[start..<whole.count]) != checksum {
        return DecodeError.BadChecksum
    }
    return null
}
