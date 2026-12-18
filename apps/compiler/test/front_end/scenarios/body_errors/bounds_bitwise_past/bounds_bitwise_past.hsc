package bounds_bitwise_past

Tables :: struct {
    small : u8[16],
}

// From 0 to 15, with 16's bit set: up to 31
read :: fn(t: ptr[Tables], k: usize) -> u8 {
    return t.small[(k & 15) | 16]
}
