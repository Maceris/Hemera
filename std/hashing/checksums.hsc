package hashing

/*
 * CRC-32 (the one of PNG, gzip and Ethernet) and Adler-32 (zlib's): checksums file formats ask for, that catch damage
 * by accident.
 */

/** CRC-32's polynomial, its bits in reverse, as each byte's are. */
CRC32_POLYNOMIAL : u32 : 0xedb88320

/** What each byte adds to a CRC-32. */
CRC32_TABLE :: #run make_crc32_table()

/** Work out CRC32_TABLE. */
make_crc32_table :: fn() -> u32[256] {
    table : u32[256]
    for &entry, i in table {
        value := cast[u32](i)
        for bit in 0..<8 {
            value = if value & 1 != 0 { (value >> 1) ~ CRC32_POLYNOMIAL } else { value >> 1 }
        }
        entry^ = value
    }
    return table
}

/**
 * Work out bytes' CRC-32.
 *
 * @param bytes The bytes; none give 0.
 * @param before The CRC-32 of what comes before them, for input in parts; 0 for nothing.
 * @return The CRC-32 of what came before and the bytes together.
 */
crc32 :: fn(bytes : u8[], before : u32 = 0) -> u32 {
    result := before ~ 0xffff_ffff
    for byte in bytes {
        result = CRC32_TABLE[(result ~ cast[u32](byte)) & 0xff] ~ (result >> 8)
    }
    return result ~ 0xffff_ffff
}

/**
 * Work out bytes' Adler-32.
 *
 * @param bytes The bytes; none give 1.
 * @param before The Adler-32 of what comes before them, for input in parts; 1 for nothing.
 * @return The Adler-32 of what came before and the bytes together.
 */
adler32 :: fn(bytes : u8[], before : u32 = 1) -> u32 {
    low := before & 0xffff
    high := before >> 16
    for byte in bytes {
        low = (low + cast[u32](byte)) % 65521
        high = (high + low) % 65521
    }
    return high << 16 | low
}
