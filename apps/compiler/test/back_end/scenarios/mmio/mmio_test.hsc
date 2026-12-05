/*
 * std/memory/mmio over ordinary memory standing in for a register block: each width read and written, the byte
 * orders, 64-bit registers as halves, plain and little-endian, bits changed, and waiting for bits.
 */
package mmio_test

import mmio from "std:memory/mmio"
import testing from "std:testing"

/** Where a block of 4 64-bit words is, as a register block's base. */
base_of :: fn(block : ptr[mut u64[4]]) -> uintptr {
    return cast[uintptr](block)
}

reads_and_writes_each_width #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    block : u64[4]
    base :: base_of(&block)
    mmio.write_u64(base, 0, 0x0123_4567_89ab_cdef)
    testing.expect_eq(t, mmio.read_u64(base, 0), 0x0123_4567_89ab_cdef, "64 bits back")
    testing.expect_eq(t, block[0], 0x0123_4567_89ab_cdef, "in the memory itself")
    mmio.write_u32(base, 8, 0xdead_beef)
    testing.expect_eq(t, mmio.read_u32(base, 8), 0xdead_beef, "32 bits back")
    testing.expect_eq(t, mmio.read_u32(base, 12), 0, "the word's other half untouched")
    mmio.write_u16(base, 16, 0xbeef)
    testing.expect_eq(t, mmio.read_u16(base, 16), 0xbeef, "16 bits back")
    mmio.write_u8(base, 24, 0x5a)
    mmio.write_u8(base, 31, 0xa5)
    testing.expect_eq(t, mmio.read_u8(base, 24), 0x5a, "8 bits back")
    testing.expect_eq(t, mmio.read_u8(base, 31), 0xa5, "and at a word's last byte")
    testing.expect_eq(t, mmio.read_u8(base, 25), 0, "the bytes between untouched")
    return .Ok
}

keeps_byte_orders #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    block : u64[4]
    base :: base_of(&block)
    mmio.write_u32_le(base, 0, 0x1122_3344)
    testing.expect_eq(t, mmio.read_u8(base, 0), 0x44, "little-endian: the low byte first")
    testing.expect_eq(t, mmio.read_u8(base, 3), 0x11, "and the high one last")
    testing.expect_eq(t, mmio.read_u32_le(base, 0), 0x1122_3344, "read back little-endian")
    mmio.write_u32_be(base, 8, 0x1122_3344)
    testing.expect_eq(t, mmio.read_u8(base, 8), 0x11, "big-endian: the high byte first")
    testing.expect_eq(t, mmio.read_u8(base, 11), 0x44, "and the low one last")
    testing.expect_eq(t, mmio.read_u32_be(base, 8), 0x1122_3344, "read back big-endian")
    mmio.write_u16_be(base, 16, 0xa1b2)
    testing.expect_eq(t, mmio.read_u8(base, 16), 0xa1, "16 bits big-endian")
    testing.expect_eq(t, mmio.read_u16_be(base, 16), 0xa1b2, "read back")
    mmio.write_u16_le(base, 18, 0xa1b2)
    testing.expect_eq(t, mmio.read_u8(base, 18), 0xb2, "16 bits little-endian")
    testing.expect_eq(t, mmio.read_u16_le(base, 18), 0xa1b2, "read back")
    mmio.write_u64_be(base, 24, 0x0102_0304_0506_0708)
    testing.expect_eq(t, mmio.read_u8(base, 24), 0x01, "64 bits big-endian")
    testing.expect_eq(t, mmio.read_u8(base, 31), 0x08, "to its last byte")
    testing.expect_eq(t, mmio.read_u64_be(base, 24), 0x0102_0304_0506_0708, "read back")
    mmio.write_u64_le(base, 24, 0x0102_0304_0506_0708)
    testing.expect_eq(t, mmio.read_u8(base, 24), 0x08, "64 bits little-endian")
    testing.expect_eq(t, mmio.read_u64_le(base, 24), 0x0102_0304_0506_0708, "read back")
    return .Ok
}

splits_64_bits_into_halves #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    block : u64[4]
    base :: base_of(&block)
    mmio.write_u64_halves(base, 8, 0xcafe_f00d_1234_5678)
    testing.expect_eq(t, mmio.read_u32(base, 8), 0x1234_5678, "the low half at the offset")
    testing.expect_eq(t, mmio.read_u32(base, 12), 0xcafe_f00d, "the high half after it")
    testing.expect_eq(t, mmio.read_u64_halves(base, 8), 0xcafe_f00d_1234_5678, "read back as halves")
    mmio.write_u64_halves_le(base, 16, 0x0102_0304_0506_0708)
    testing.expect_eq(t, mmio.read_u8(base, 16), 0x08, "little-endian halves: the low half's low byte first")
    testing.expect_eq(t, mmio.read_u8(base, 19), 0x05, "and its high byte")
    testing.expect_eq(t, mmio.read_u8(base, 20), 0x04, "then the high half's low byte")
    testing.expect_eq(t, mmio.read_u8(base, 23), 0x01, "to its high byte")
    testing.expect_eq(t, mmio.read_u64_halves_le(base, 16), 0x0102_0304_0506_0708, "read back as halves")
    return .Ok
}

changes_bits #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    block : u64[4]
    base :: base_of(&block)
    mmio.write_u32(base, 0, 0xf0f0_0000)
    testing.expect_eq(t, mmio.set_bits_u32(base, 0, 0x0000_000f), 0xf0f0_0000, "set gives the value before")
    testing.expect_eq(t, mmio.read_u32(base, 0), 0xf0f0_000f, "the bits set, the rest kept")
    testing.expect_eq(t, mmio.clear_bits_u32(base, 0, 0xf000_0003), 0xf0f0_000f, "clear gives the value before")
    testing.expect_eq(t, mmio.read_u32(base, 0), 0x00f0_000c, "the bits cleared, the rest kept")
    _ = mmio.update_u32(base, 0, 0x00ff_0000, 0xff2a_ffff)
    testing.expect_eq(t, mmio.read_u32(base, 0), 0x002a_000c, "only the mask's bits changed")
    return .Ok
}

waits_for_bits #test :: fn(t: ptr[mut testing.T]) -> testing.Outcome {
    block : u64[4]
    base :: base_of(&block)
    mmio.write_u32(base, 0, 0x8000_0001)
    testing.expect_eq(t, mmio.wait_u32(base, 0, 0x1, 0x1, 1), 0x8000_0001, "bits already there: the register")
    testing.expect_eq(t, mmio.wait_u32(base, 0, 0x2, 0x2, 100), null, "bits that never come: null")
    testing.expect_eq(t, mmio.wait_u32(base, 0, 0x1, 0x1, 0), null, "no tries: no reads")
    testing.expect_eq(t, mmio.wait_u32(base, 0, 0x8000_0000, 0xffff_ffff, 1), 0x8000_0001, "wanted's bits outside the mask ignored")
    return .Ok
}
