package array_zero_with_values

f :: fn() -> bool {
    flags : bool[4]
    // .{} is all zeros for an array; its elements are given as an array literal
    flags = .{true}
    return flags[0]
}
