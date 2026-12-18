package bounds_float_cast_past

Tables :: struct {
    table : u8[256],
}

// Clamped to 256.0, which converts to 256, one past the end
read :: fn(t: ptr[Tables], x: f32) -> u8 {
    return t.table[cast[usize](clamp(x, 0.0, 256.0))]
}
