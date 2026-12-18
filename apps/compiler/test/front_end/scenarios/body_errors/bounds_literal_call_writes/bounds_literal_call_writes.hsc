package bounds_literal_call_writes

Counted :: struct {
    items : int[8],
    count : usize,
}

Pair :: struct {
    first : int,
    second : int,
}

// Writes through what it's given
grow :: fn(counted: ptr[mut Counted]) -> int {
    counted.count += 100
    return 0
}

// Its literal's field value calls what writes, so it writes too, though naming a field doesn't
paired :: fn(counted: ptr[mut Counted]) -> Pair {
    return Pair.{first = grow(counted), second = 1}
}

// The call may have changed counted.count, so it's no longer known in bounds
after :: fn(counted: ptr[mut Counted]) -> int {
    if counted.count >= counted.items.count {
        return 0
    }
    pair :: paired(counted)
    return counted.items[counted.count] + pair.second
}
