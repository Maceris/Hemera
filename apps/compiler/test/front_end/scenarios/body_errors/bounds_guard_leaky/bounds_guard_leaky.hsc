package bounds_guard_leaky

// Ok when other is true, whatever held is, so a call's success says nothing of held
leaky :: fn(held: bool, other: bool) -> Result[void, int] {
    if other {
        return .Ok
    }
    if held {
        return .Ok
    }
    return .Error(1)
}

read :: fn(items: int[], i: usize, other: bool) -> Result[int, int] {
    leaky(i < items.count, other)?
    return .Ok(items[i])
}
