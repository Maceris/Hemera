package bounds_constant_string_slice

// A slice of a local constant string, as long as another string is
main :: fn(name: string) -> usize {
    ending :: ".library"
    return ending[0..<name.count].count
}
