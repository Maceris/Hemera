package mmio

import intrinsics from "base:intrinsics"

/*
 * Every function here takes the register block's base, the virtual address it's mapped at, and a register's offset
 * in bytes from it, and makes one volatile access per register: never merged, split, skipped, cached or reordered with
 * other volatile accesses, so a loop that reads a status register sees it change. They don't order ordinary memory
 * or other CPUs' accesses; a driver that hands a device memory it wrote needs the atomic fences too.
 *
 * Nothing is checked: base + offset has to be mapped, readable or writable as used, and aligned to the access's width,
 * or the access faults or does what the device makes of it. The plain forms are in the CPU's byte order; the _le and
 * _be forms are for devices whose registers are little-endian (PCI, virtio, NVMe, xHCI) or big-endian.
 */

/**
 * Read an 8-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes.
 * @return What the register reads as now.
 */
read_u8 :: fn(base : uintptr, offset : uintptr) -> u8 #no_context {
    return intrinsics.volatile_load_u8(cast[ptr[u8]](base + offset))
}

/**
 * Read a 16-bit register, in the CPU's byte order.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 2 from an aligned base.
 * @return What the register reads as now, in one load.
 */
read_u16 :: fn(base : uintptr, offset : uintptr) -> u16 #no_context {
    return intrinsics.volatile_load_u16(cast[ptr[u16]](base + offset))
}

/**
 * Read a 32-bit register, in the CPU's byte order.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @return What the register reads as now, in one load.
 */
read_u32 :: fn(base : uintptr, offset : uintptr) -> u32 #no_context {
    return intrinsics.volatile_load_u32(cast[ptr[u32]](base + offset))
}

/**
 * Read a 64-bit register in one access, in the CPU's byte order. For a device that takes 64-bit registers only as
 * two 32-bit accesses, use read_u64_halves.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 8 from an aligned base.
 * @return What the register reads as now, in one load.
 */
read_u64 :: fn(base : uintptr, offset : uintptr) -> u64 #no_context {
    return intrinsics.volatile_load_u64(cast[ptr[u64]](base + offset))
}

/**
 * Write an 8-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes.
 * @param value What's written.
 */
write_u8 :: fn(base : uintptr, offset : uintptr, value : u8) #no_context {
    intrinsics.volatile_store_u8(cast[ptr[mut u8]](base + offset), value)
}

/**
 * Write a 16-bit register, in the CPU's byte order.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 2 from an aligned base.
 * @param value What's written, in one store.
 */
write_u16 :: fn(base : uintptr, offset : uintptr, value : u16) #no_context {
    intrinsics.volatile_store_u16(cast[ptr[mut u16]](base + offset), value)
}

/**
 * Write a 32-bit register, in the CPU's byte order.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param value What's written, in one store.
 */
write_u32 :: fn(base : uintptr, offset : uintptr, value : u32) #no_context {
    intrinsics.volatile_store_u32(cast[ptr[mut u32]](base + offset), value)
}

/**
 * Write a 64-bit register in one access, in the CPU's byte order. For a device that takes 64-bit registers only as
 * two 32-bit accesses, use write_u64_halves.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 8 from an aligned base.
 * @param value What's written, in one store.
 */
write_u64 :: fn(base : uintptr, offset : uintptr, value : u64) #no_context {
    intrinsics.volatile_store_u64(cast[ptr[mut u64]](base + offset), value)
}

/**
 * Read a little-endian 16-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 2 from an aligned base.
 * @return Its value, in one load, turned into the CPU's byte order.
 */
read_u16_le :: fn(base : uintptr, offset : uintptr) -> u16 #no_context {
    return cast[u16](bit_cast[u16le](read_u16(base, offset)))
}

/**
 * Read a little-endian 32-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @return Its value, in one load, turned into the CPU's byte order.
 */
read_u32_le :: fn(base : uintptr, offset : uintptr) -> u32 #no_context {
    return cast[u32](bit_cast[u32le](read_u32(base, offset)))
}

/**
 * Read a little-endian 64-bit register in one access.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 8 from an aligned base.
 * @return Its value, in one load, turned into the CPU's byte order.
 */
read_u64_le :: fn(base : uintptr, offset : uintptr) -> u64 #no_context {
    return cast[u64](bit_cast[u64le](read_u64(base, offset)))
}

/**
 * Write a little-endian 16-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 2 from an aligned base.
 * @param value What's written, in the CPU's byte order; it's stored little-endian, in one store.
 */
write_u16_le :: fn(base : uintptr, offset : uintptr, value : u16) #no_context {
    write_u16(base, offset, bit_cast[u16](cast[u16le](value)))
}

/**
 * Write a little-endian 32-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param value What's written, in the CPU's byte order; it's stored little-endian, in one store.
 */
write_u32_le :: fn(base : uintptr, offset : uintptr, value : u32) #no_context {
    write_u32(base, offset, bit_cast[u32](cast[u32le](value)))
}

/**
 * Write a little-endian 64-bit register in one access.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 8 from an aligned base.
 * @param value What's written, in the CPU's byte order; it's stored little-endian, in one store.
 */
write_u64_le :: fn(base : uintptr, offset : uintptr, value : u64) #no_context {
    write_u64(base, offset, bit_cast[u64](cast[u64le](value)))
}

/**
 * Read a big-endian 16-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 2 from an aligned base.
 * @return Its value, in one load, turned into the CPU's byte order.
 */
read_u16_be :: fn(base : uintptr, offset : uintptr) -> u16 #no_context {
    return cast[u16](bit_cast[u16be](read_u16(base, offset)))
}

/**
 * Read a big-endian 32-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @return Its value, in one load, turned into the CPU's byte order.
 */
read_u32_be :: fn(base : uintptr, offset : uintptr) -> u32 #no_context {
    return cast[u32](bit_cast[u32be](read_u32(base, offset)))
}

/**
 * Read a big-endian 64-bit register in one access.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 8 from an aligned base.
 * @return Its value, in one load, turned into the CPU's byte order.
 */
read_u64_be :: fn(base : uintptr, offset : uintptr) -> u64 #no_context {
    return cast[u64](bit_cast[u64be](read_u64(base, offset)))
}

/**
 * Write a big-endian 16-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 2 from an aligned base.
 * @param value What's written, in the CPU's byte order; it's stored big-endian, in one store.
 */
write_u16_be :: fn(base : uintptr, offset : uintptr, value : u16) #no_context {
    write_u16(base, offset, bit_cast[u16](cast[u16be](value)))
}

/**
 * Write a big-endian 32-bit register.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param value What's written, in the CPU's byte order; it's stored big-endian, in one store.
 */
write_u32_be :: fn(base : uintptr, offset : uintptr, value : u32) #no_context {
    write_u32(base, offset, bit_cast[u32](cast[u32be](value)))
}

/**
 * Write a big-endian 64-bit register in one access.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 8 from an aligned base.
 * @param value What's written, in the CPU's byte order; it's stored big-endian, in one store.
 */
write_u64_be :: fn(base : uintptr, offset : uintptr, value : u64) #no_context {
    write_u64(base, offset, bit_cast[u64](cast[u64be](value)))
}

/**
 * Read a 64-bit register as two 32-bit reads, the low half at offset and then the high half at offset + 4, as
 * devices that only take 32-bit accesses (NVMe, xHCI, many on 32-bit buses) have it. The two reads aren't one: a
 * counter can carry between them, so the caller reads such a register again when it has to be exact.
 *
 * @param base The register block's address.
 * @param offset The low half's offset in bytes, a multiple of 4 from an aligned base (8 for most devices).
 * @return The two halves together, each in the CPU's byte order.
 */
read_u64_halves :: fn(base : uintptr, offset : uintptr) -> u64 #no_context {
    low :: read_u32(base, offset)
    high :: read_u32(base, offset + 4)
    return cast[u64](low) | (cast[u64](high) << 32)
}

/**
 * Write a 64-bit register as two 32-bit writes, the low half at offset and then the high half at offset + 4. A device
 * that acts on the high half's write, as many do for an address, sees the whole value then.
 *
 * @param base The register block's address.
 * @param offset The low half's offset in bytes, a multiple of 4 from an aligned base (8 for most devices).
 * @param value What's written, in the CPU's byte order.
 */
write_u64_halves :: fn(base : uintptr, offset : uintptr, value : u64) #no_context {
    write_u32(base, offset, cast[u32](value & 0xffff_ffff))
    write_u32(base, offset + 4, cast[u32](value >> 32))
}

/**
 * Read a little-endian 64-bit register as two little-endian 32-bit reads, the low half at offset and then the high
 * half at offset + 4, as read_u64_halves does: for devices like virtio, NVMe and xHCI on any CPU.
 *
 * @param base The register block's address.
 * @param offset The low half's offset in bytes, a multiple of 4 from an aligned base (8 for most devices).
 * @return The two halves together, turned into the CPU's byte order.
 */
read_u64_halves_le :: fn(base : uintptr, offset : uintptr) -> u64 #no_context {
    low :: read_u32_le(base, offset)
    high :: read_u32_le(base, offset + 4)
    return cast[u64](low) | (cast[u64](high) << 32)
}

/**
 * Write a little-endian 64-bit register as two little-endian 32-bit writes, the low half at offset and then the high
 * half at offset + 4, as write_u64_halves does.
 *
 * @param base The register block's address.
 * @param offset The low half's offset in bytes, a multiple of 4 from an aligned base (8 for most devices).
 * @param value What's written, in the CPU's byte order; each half is stored little-endian.
 */
write_u64_halves_le :: fn(base : uintptr, offset : uintptr, value : u64) #no_context {
    write_u32_le(base, offset, cast[u32](value & 0xffff_ffff))
    write_u32_le(base, offset + 4, cast[u32](value >> 32))
}

/**
 * Change some bits of a 32-bit register: read it, clear mask's bits, set value's within mask, and write it back. The
 * read and the write are two accesses, so the register mustn't change between them in a way that matters (another
 * CPU writing it, or bits that clear when read).
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param mask The bits to change; the others are written back as read.
 * @param value Their new values; bits outside mask are ignored.
 * @return What the register read as, before the write.
 */
update_u32 :: fn(base : uintptr, offset : uintptr, mask : u32, value : u32) -> u32 #no_context {
    was :: read_u32(base, offset)
    write_u32(base, offset, (was & ~mask) | (value & mask))
    return was
}

/**
 * Set bits of a 32-bit register, as update_u32 with bits for both mask and value.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param bits The bits to set.
 * @return What the register read as, before the write.
 */
set_bits_u32 :: fn(base : uintptr, offset : uintptr, bits : u32) -> u32 #no_context {
    return update_u32(base, offset, bits, bits)
}

/**
 * Clear bits of a 32-bit register, as update_u32 with bits for the mask and 0 for the value.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param bits The bits to clear.
 * @return What the register read as, before the write.
 */
clear_bits_u32 :: fn(base : uintptr, offset : uintptr, bits : u32) -> u32 #no_context {
    return update_u32(base, offset, bits, 0)
}

/**
 * Wait for a 32-bit register's bits to read as wanted, reading it at most tries times with a spin hint between reads.
 * It spins rather than sleeps and knows nothing of time, so a caller that waits long or needs a deadline loops on it
 * with its own clock, or reads the register itself.
 *
 * @param base The register block's address.
 * @param offset The register's offset in bytes, a multiple of 4 from an aligned base.
 * @param mask The bits looked at.
 * @param wanted What they're waited for to be; bits outside mask are ignored.
 * @param tries How many reads at most; 0 reads none and gives null.
 * @return The register as it read once its bits were as wanted; null when tries reads went by without.
 */
wait_u32 :: fn(base : uintptr, offset : uintptr, mask : u32, wanted : u32, tries : u64) -> u32? #no_context {
    for try in 0..<tries {
        now :: read_u32(base, offset)
        if (now & mask) == (wanted & mask) {
            return now
        }
        intrinsics.spin_hint()
    }
    return null
}
