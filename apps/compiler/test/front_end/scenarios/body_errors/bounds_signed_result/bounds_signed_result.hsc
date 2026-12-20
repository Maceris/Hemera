package bounds_signed_result

// One return can be negative, so the i32 result, at most 255, isn't known to be at least 0
field :: fn(i: u32) -> i32 {
    if i > 100 {
        return -1
    }
    return cast[i32]((i >> 7) & 0xFF)
}

main :: fn(i: u32) -> u8 {
    registers : u8[256]
    return registers[field(i)]
}
