/*
 * base/builtin's helpers (min, max, clamp, the roundings, the ASCII classes, string_of_bytes) and
 * runtime's everyday names (new, free, array_*, assert, log_*), all without an import: each check
 * that fails gives its own exit code, and 42 is all of them passing.
 */
package builtin_helpers

// At compile time too, since they have bodies to run
SMALLER :: min(12, 7)
#assert SMALLER == 7
#assert next_power_of_two(cast[u32](100)) == 128
#assert to_upper(cast[u8](0x71)) == 0x51

// A package's own declaration of a builtin's name wins
max :: fn(a : int, b : int) -> int {
    return -1
}

Point :: struct {
    x : int,
    y : int,
}

main :: fn() -> int {
    if min(3, 9) != 3 || min(9, 3) != 3 { return 1 }
    if max(3, 9) != -1 || base.max(3, 9) != 9 { return 2 }
    if min(2.5, -1.0) != -1.0 || base.max(2.5, -1.0) != 2.5 { return 3 }
    small : u32 = 7
    if min(small, 4) != 4 || min('b', 'a') != 'a' { return 4 }
    // An untyped constant first takes the typed value's type, as it does second: f32 here, not f64
    half : f32 = 0.5
    wide : f32 = base.max(1.0, half)
    narrow : u32 = min(4, small)
    if wide != 1.0 || narrow != 4 { return 4 }
    if clamp(15, 0, 10) != 10 || clamp(-3, 0, 10) != 0 || clamp(4, 0, 10) != 4 { return 5 }

    page : u64 = 4096
    if align_up(cast[u64](4097), page) != 8192 || align_up(page, page) != page || align_down(cast[u64](8191), page) != 4096 { return 6 }
    if align_up(cast[u8](255), cast[u8](4)) != 0 { return 7 }
    if !is_power_of_two(cast[u32](64)) || is_power_of_two(cast[u32](0)) || is_power_of_two(cast[u32](6)) { return 8 }
    if next_power_of_two(cast[u32](0)) != 1 || next_power_of_two(cast[u32](64)) != 64 || next_power_of_two(cast[u32](65)) != 128 { return 9 }
    if next_power_of_two(cast[u8](129)) != 0 || next_power_of_two(cast[u64](0x8000_0000_0000_0001)) != 0 { return 10 }

    byte : u8 = 0x37
    if !is_digit(byte) || is_digit('a') || !is_alpha('z') || !is_alpha('A') || is_alpha('[') || is_alpha('@') { return 11 }
    if !is_hex_digit('F') || !is_hex_digit('a') || is_hex_digit('g') || !is_alphanumeric('7') || is_alphanumeric('_') { return 12 }
    if !is_space('\t') || !is_space(' ') || is_space('a') || is_space(cast[u8](0x85)) { return 13 }
    if to_lower('Q') != 'q' || to_lower('q') != 'q' || to_upper(cast[u8](0x61)) != 0x41 || to_upper(cast[u8](0xE9)) != 0xE9 { return 14 }

    empty : u8[]
    if string_of_bytes(empty) != "" { return 15 }
    if string_of_bytes(string_bytes("hello")) != "hello" { return 16 }

    point := new(Point)
    defer free(point)
    point.x = 5
    numbers : int[..]
    defer array_free(&numbers)
    array_add(&numbers, SMALLER)
    array_add(&numbers, point.x)
    assert(numbers.count == 2, "two numbers")
    if numbers.count != 2 || numbers[0] + numbers[1] != 12 { return 17 }
    log_info("point at %, %", point.x, point.y)
    return 42
}
