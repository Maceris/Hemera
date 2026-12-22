package bounds_uninitialized

// With ---, at isn't 0: it's whatever the stack held
main :: fn(bytes : u8[16]) -> u8 {
    at : usize = ---
    return bytes[at]
}
