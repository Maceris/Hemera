package binary

import compiler from "base:compiler"

/**
 * Read a number from bytes at an offset.
 *
 * @tparam T The number's type, which says its size and byte order: u32be for four bytes big-endian, f64le for eight
 *     little-endian, u32 for the target's own order. An endian-specific value converts to its native type, so
 *     `length : u32 = read_at[u32be](header, 2) or_return 0` reads a big-endian length.
 * @param bytes The bytes to read from.
 * @param at Where the number starts, counted in bytes from the start of bytes.
 * @return The number in bytes[at..<at + size_of(T)], or null when that range isn't all within bytes.
 */
read_at :: fn[T : compiler.Numeric](bytes : u8[], at : usize) -> T? {
    end :: at + size_of(T)
    if end < at || end > bytes.count {
        return null
    }
    value : T = 0
    into :: view_of(cast[ptr[mut u8]](&value), size_of(T))
    for byte, index in bytes[at..<end] {
        if index < into.count {
            into[index] = byte
        }
    }
    return value
}

/**
 * Write a number into bytes at an offset.
 *
 * @tparam T The number's type, which says its size and byte order, as read_at takes it. A native value needs a cast
 *     to be written in another order: `write_at(header, 2, cast[u32be](length))`.
 * @param into The bytes to write into.
 * @param at Where the number starts, counted in bytes from the start of into.
 * @param value The number.
 * @return true when it was written to into[at..<at + size_of(T)]; false, writing nothing, when that range isn't all
 *     within into.
 */
write_at :: fn[T : compiler.Numeric](into : mut u8[], at : usize, value : T) -> bool {
    end :: at + size_of(T)
    if end < at || end > into.count {
        return false
    }
    copy :: value
    from :: view_of(cast[ptr[u8]](&copy), size_of(T))
    for &byte, index in into[at..<end] {
        if index < from.count {
            byte^ = from[index]
        }
    }
    return true
}

/**
 * Read a number from bytes at an offset, as 0 when it isn't all there: for a format parser that has already checked
 * the size of what it reads, or for which a field past the end means the same as a field of 0.
 *
 * @tparam T The number's type, which says its size and byte order, as read_at takes it.
 * @param bytes The bytes to read from.
 * @param at Where the number starts, counted in bytes from the start of bytes.
 * @return The number in bytes[at..<at + size_of(T)], or 0 when that range isn't all within bytes, even when part of it
 *     is.
 */
read_or_zero :: fn[T : compiler.Numeric](bytes : u8[], at : usize) -> T {
    return read_at[T](bytes, at) or_else 0
}

/**
 * Write a number into bytes at an offset when it fits, and drop it when it doesn't: for a format writer that has
 * already sized what it writes into.
 *
 * @tparam T The number's type, which says its size and byte order, as write_at takes it.
 * @param into The bytes to write into.
 * @param at Where the number starts, counted in bytes from the start of into.
 * @param value The number, written to into[at..<at + size_of(T)] when that range is all within into; when it isn't,
 *     nothing is written, not even the part that would fit. write_at says which happened.
 */
write_if_fits :: fn[T : compiler.Numeric](into : mut u8[], at : usize, value : T) {
    _ = write_at(into, at, value)
}

/**
 * A place in bytes being read in order: each take reads what's next and moves past it. It views the bytes, so it's
 * #scoped: it can live on the stack beside a stack buffer, and can't outlive them.
 */
Reader :: struct #scoped {
    /** All the bytes being read, from their start. */
    bytes : u8[],
    /** Where the next take reads from, counted in bytes from the start of bytes; at most bytes.count. */
    at : usize,
}

/**
 * Start reading bytes from their start.
 *
 * @param bytes The bytes to read, which the reader views and doesn't copy, so they must last as long as it's used.
 * @return A reader at the start of bytes.
 */
reader :: fn(bytes : u8[]) -> Reader {
    return Reader.{bytes = bytes}
}

/**
 * Read the next number, and move past it.
 *
 * @tparam T The number's type, which says its size and byte order, as read_at takes it.
 * @param reader The reader.
 * @return The number, or null when fewer than size_of(T) bytes are left, which leaves the reader where it was.
 */
reader_take :: fn[T : compiler.Numeric](reader : ptr[mut Reader]) -> T? {
    value :: read_at[T](reader.bytes, reader.at)?
    reader.at += size_of(T)
    return value
}

/**
 * Take the next bytes, and move past them.
 *
 * @param reader The reader.
 * @param count How many bytes; 0 gives an empty view.
 * @return A view of them within the reader's bytes, not a copy, or null when fewer than count are left, which leaves
 *     the reader where it was.
 */
reader_take_bytes :: fn(reader : ptr[mut Reader], count : usize) -> u8[]? {
    start :: reader.at
    end :: start + count
    if end < start || end > reader.bytes.count {
        return null
    }
    reader.at = end
    return reader.bytes[start..<end]
}

/**
 * Move past bytes without reading them, like padding or a field that isn't needed.
 *
 * @param reader The reader.
 * @param count How many bytes.
 * @return true when they were skipped; false when fewer than count are left, which leaves the reader where it was.
 */
reader_skip :: fn(reader : ptr[mut Reader], count : usize) -> bool {
    return reader_take_bytes(reader, count) is_some
}

/**
 * The bytes not yet read.
 *
 * @param reader The reader.
 * @return A view of the reader's bytes from where it is to their end; empty when everything was read.
 */
reader_left :: fn(reader : ptr[Reader]) -> u8[] {
    if reader.at > reader.bytes.count {
        return reader.bytes[0..<0]
    }
    return reader.bytes[reader.at..<reader.bytes.count]
}

/**
 * A place in bytes being written in order: each put writes the next value and moves past it. It views the bytes, so
 * it's #scoped, as Reader is.
 */
Writer :: struct #scoped {
    /** All the bytes being written, from their start. */
    bytes : mut u8[],
    /** Where the next put writes to, counted in bytes from the start of bytes; at most bytes.count. */
    at : usize,
}

/**
 * Start writing bytes from their start.
 *
 * @param into The bytes to write, which the writer views and doesn't copy, so they must last as long as it's used.
 * @return A writer at the start of into.
 */
writer :: fn(into : mut u8[]) -> Writer {
    return Writer.{bytes = into}
}

/**
 * Write a number next, and move past it.
 *
 * @tparam T The number's type, which says its size and byte order, as write_at takes it.
 * @param writer The writer.
 * @param value The number.
 * @return true when it was written; false when fewer than size_of(T) bytes are left, which writes nothing and leaves
 *     the writer where it was.
 */
writer_put :: fn[T : compiler.Numeric](writer : ptr[mut Writer], value : T) -> bool {
    if !write_at(writer.bytes, writer.at, value) {
        return false
    }
    writer.at += size_of(T)
    return true
}

/**
 * Write bytes next, and move past them.
 *
 * @param writer The writer.
 * @param from The bytes to copy in; they mustn't overlap the writer's own bytes.
 * @return true when they were written; false when fewer than from.count bytes are left, which writes nothing and leaves
 *     the writer where it was.
 */
writer_put_bytes :: fn(writer : ptr[mut Writer], from : u8[]) -> bool {
    start :: writer.at
    end :: start + from.count
    if end < start || end > writer.bytes.count {
        return false
    }
    for &byte, index in writer.bytes[start..<end] {
        if index < from.count {
            byte^ = from[index]
        }
    }
    writer.at = end
    return true
}

/**
 * The bytes written so far.
 *
 * @param writer The writer.
 * @return A view of the writer's bytes from their start to where it is, as a message ready to send.
 */
writer_written :: fn(writer : ptr[Writer]) -> u8[] {
    if writer.at > writer.bytes.count {
        return writer.bytes
    }
    return writer.bytes[0..<writer.at]
}

/**
 * How many bytes are left to write into.
 *
 * @param writer The writer.
 * @return The count of bytes from where it is to their end; 0 when they're full.
 */
writer_left :: fn(writer : ptr[Writer]) -> usize {
    if writer.at > writer.bytes.count {
        return 0
    }
    return writer.bytes.count - writer.at
}
