package bounds_variant_payload

// A variant's value is checked like any other expression
read :: fn(items: int[], i: usize) -> Result[int, int] {
    return .Ok(items[i])
}
