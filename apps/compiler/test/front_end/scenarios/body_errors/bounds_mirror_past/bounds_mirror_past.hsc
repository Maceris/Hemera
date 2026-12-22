package bounds_mirror_past

// n - i - 1 wraps for an i of n, which 0..=n reaches
main :: fn(bytes : u8[], n : usize) -> u8 {
    last : u8 = 0
    if bytes.count == n {
        for i in 0..=n {
            last = bytes[n - i - 1]
        }
    }
    return last
}
