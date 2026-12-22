package bounds_run_constant

// Worked out at compile time, C is known to be one too many
C : usize : #run (128 + 1)

main :: fn() -> u8 {
    bytes : u8[128]
    for i in 0..<C {
        bytes[0] = bytes[i]
    }
    return bytes[0]
}
