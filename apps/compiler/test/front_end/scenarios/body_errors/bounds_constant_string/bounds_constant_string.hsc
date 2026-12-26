package bounds_constant_string

NAME :: ".library"

// A constant string's index is proven too, though the constant has no type written
main :: fn(index: usize) -> char {
    return NAME[index]
}
