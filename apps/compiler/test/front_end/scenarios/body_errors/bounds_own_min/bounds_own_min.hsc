package bounds_own_min

// A package's own min isn't base's, so what it gives isn't known to be at most anything
min :: fn(a : usize, b : usize) -> usize {
    return a
}

main :: fn(buffer : u8[8], n : usize) -> u8 {
    return buffer[min(n, buffer.count - 1)]
}
