package bounds_count_not_equal

// Its count is n on one return and the view's on the other, so neither is known of a call
first_or_all :: fn(items: int[], n: usize) -> int[] {
    if n > items.count {
        return items
    }
    return items[0..<n]
}

read :: fn(items: int[]) -> int {
    if items.count < 1 {
        return 0
    }
    head :: first_or_all(items, 3)
    return head[2]
}
