/*
 * std/encoding/binary: numbers read and written at offsets in either byte order, nothing past a buffer's end (or 0 and
 * dropped, for parsers), and Reader and Writer going through a buffer in order.
 */
package binary_test

import binary from "std:encoding/binary"
import testing from "std:testing"

reads_in_each_order #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    data :: u8.[0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0, 0x01]
    big : u32 = testing.require_some(t, binary.read_at[u32be](data, 1), "four bytes big-endian")?
    testing.expect_eq(t, big, 0x3456789a, "big-endian")
    little : u32 = testing.require_some(t, binary.read_at[u32le](data, 1), "four bytes little-endian")?
    testing.expect_eq(t, little, 0x9a785634, "little-endian")
    wide : u64 = testing.require_some(t, binary.read_at[u64be](data, 0), "eight bytes")?
    testing.expect_eq(t, wide, 0x123456789abcdef0, "eight bytes big-endian")
    short : u16 = testing.require_some(t, binary.read_at[u16le](data, 7), "the last two bytes")?
    testing.expect_eq(t, short, 0x01f0, "up to the end")
    signed : i16 = testing.require_some(t, binary.read_at[i16be](data, 4), "a signed number")?
    testing.expect_eq(t, signed, cast[i16](-25924), "0x9abc as an i16")
    testing.expect_eq(t, binary.read_at[u8](data, 8), 0x01, "one byte")
    return .Ok
}

reads_nothing_past_the_end #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    data :: u8.[1, 2, 3, 4]
    testing.expect_none(t, binary.read_at[u32be](data, 1), "one byte short")
    testing.expect_none(t, binary.read_at[u16le](data, 4), "at the end")
    testing.expect_none(t, binary.read_at[u8](data, 100), "far past it")
    testing.expect_none(t, binary.read_at[u64le](data, 0xffff_ffff_ffff_fffe), "an offset whose end wraps")
    empty : u8[]
    testing.expect_none(t, binary.read_at[u8](empty, 0), "from nothing")
    return .Ok
}

writes_in_each_order #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[8]
    testing.expect(t, binary.write_at(buffer, 0, cast[u32be](0x01020304)), "fits at the start")
    testing.expect(t, binary.write_at(buffer, 4, cast[u32le](0x01020304)), "fits at the end")
    testing.expect_eq(t, buffer, u8.[1, 2, 3, 4, 4, 3, 2, 1], "each in its order")
    // A float and back, its bits exactly
    testing.expect(t, binary.write_at(buffer, 0, cast[f64be](1.5)), "a float")
    back : f64 = testing.require_some(t, binary.read_at[f64be](buffer, 0), "read back")?
    testing.expect_eq(t, back, 1.5, "the same float")
    testing.expect_eq(t, buffer[0], 0x3f, "its sign and exponent first")
    return .Ok
}

writes_nothing_past_the_end #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[4]
    testing.expect(t, !binary.write_at(buffer, 1, cast[u32be](0xffffffff)), "one byte short")
    testing.expect(t, !binary.write_at(buffer, 0xffff_ffff_ffff_fffe, cast[u64le](1)), "an offset whose end wraps")
    testing.expect_eq(t, buffer, u8.[0, 0, 0, 0], "and nothing written")
    return .Ok
}

zero_past_the_end #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    data :: u8.[0x12, 0x34, 0x56, 0x78]
    big : u32 = binary.read_or_zero[u32be](data, 0)
    testing.expect_eq(t, big, 0x12345678, "a whole number reads as read_at reads it")
    testing.expect_eq(t, binary.read_or_zero[u8](data, 3), 0x78, "up to the end")
    short : u32 = binary.read_or_zero[u32le](data, 1)
    testing.expect_eq(t, short, 0, "one byte short is 0, not its first three bytes")
    testing.expect_eq(t, binary.read_or_zero[u8](data, 4), 0, "at the end")
    wrapped : u64 = binary.read_or_zero[u64le](data, 0xffff_ffff_ffff_fffe)
    testing.expect_eq(t, wrapped, 0, "an offset whose end wraps")
    float : f64 = binary.read_or_zero[f64be](data, 0)
    testing.expect_eq(t, float, 0.0, "a float too")
    return .Ok
}

drops_what_doesnt_fit #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[4]
    binary.write_if_fits(buffer, 0, cast[u16be](0x0102))
    binary.write_if_fits(buffer, 2, cast[u16le](0x0304))
    testing.expect_eq(t, buffer, u8.[1, 2, 4, 3], "what fits is written")
    binary.write_if_fits(buffer, 1, cast[u32be](0xffffffff))
    binary.write_if_fits(buffer, 4, cast[u8](0xff))
    binary.write_if_fits(buffer, 0xffff_ffff_ffff_fffe, cast[u64le](0xffff))
    testing.expect_eq(t, buffer, u8.[1, 2, 4, 3], "and nothing of what doesn't")
    return .Ok
}

reads_in_order #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    // A small message: a big-endian kind, a little-endian length, that many bytes of text, then a byte
    message :: u8.[0x00, 0x07, 0x03, 0x00, 0x61, 0x62, 0x63, 0xff]
    reader := binary.reader(message)
    kind : u16 = testing.require_some(t, binary.reader_take[u16be](&reader), "the kind")?
    testing.expect_eq(t, kind, 7, "its kind")
    length : u16 = testing.require_some(t, binary.reader_take[u16le](&reader), "the length")?
    text :: testing.require_some(t, binary.reader_take_bytes(&reader, cast[usize](length)), "the text")?
    testing.expect_eq(t, string_of_bytes(text), "abc", "its text")
    // Too much leaves the reader where it was
    testing.expect_none(t, binary.reader_take[u16le](&reader), "two bytes when one is left")
    testing.expect_none(t, binary.reader_take_bytes(&reader, 2), "or two as bytes")
    testing.expect(t, !binary.reader_skip(&reader, 2), "or skipped")
    testing.expect_eq(t, binary.reader_left(&reader).count, 1, "one byte still left")
    testing.expect_eq(t, binary.reader_take[u8](&reader), 0xff, "the last byte")
    testing.expect_eq(t, binary.reader_left(&reader).count, 0, "and nothing after it")
    testing.expect_eq(t, binary.reader_take_bytes(&reader, 0) is_some, true, "no bytes from the end is fine")
    return .Ok
}

writes_in_order #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    buffer : u8[8]
    writer := binary.writer(buffer)
    testing.expect(t, binary.writer_put(&writer, cast[u16be](7)), "the kind")
    testing.expect(t, binary.writer_put(&writer, cast[u16le](3)), "the length")
    testing.expect(t, binary.writer_put_bytes(&writer, string_bytes("abc")), "the text")
    testing.expect_eq(t, binary.writer_left(&writer), 1, "one byte left")
    // Too much writes nothing
    testing.expect(t, !binary.writer_put(&writer, cast[u16le](0xffff)), "two bytes when one is left")
    testing.expect(t, !binary.writer_put_bytes(&writer, string_bytes("de")), "or two as bytes")
    testing.expect(t, binary.writer_put(&writer, cast[u8](0xff)), "the last byte")
    testing.expect_eq(t, binary.writer_left(&writer), 0, "and it's full")
    written :: binary.writer_written(&writer)
    testing.expect_eq(t, written.count, 8, "all of it written")
    expected :: u8.[0x00, 0x07, 0x03, 0x00, 0x61, 0x62, 0x63, 0xff]
    testing.expect_eq(t, buffer, expected, "the same message reads_in_order reads")
    return .Ok
}

round_trips #test :: fn(t: ptr[mut testing.T], source: ptr[mut testing.Source]) -> testing.Outcome {
    value :: testing.draw[u64](source)
    at :: testing.draw_between(source, 0, 8)
    buffer : u8[16]
    testing.require(t, binary.write_at(buffer, cast[usize](at), cast[u64be](value)), "fits")?
    back : u64 = testing.require_some(t, binary.read_at[u64be](buffer, cast[usize](at)), "reads back")?
    testing.expect_eq(t, back, value, "the same number big-endian")
    testing.require(t, binary.write_at(buffer, cast[usize](at), cast[u64le](value)), "fits")?
    other : u64 = testing.require_some(t, binary.read_at[u64le](buffer, cast[usize](at)), "reads back")?
    testing.expect_eq(t, other, value, "and little-endian")
    return .Ok
}
