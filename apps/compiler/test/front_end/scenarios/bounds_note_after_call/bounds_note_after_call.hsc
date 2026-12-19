package bounds_note_after_call

Counted :: struct {
    items : int[8],
    count : usize,
}

// Writes the count it's given
grow :: fn(counted: ptr[mut Counted]) {
    counted.count += 100
}

// Writes nothing
nothing :: fn(counted: ptr[Counted]) -> usize {
    return counted.count
}

// The index was proven before grow, which forgets it: the error says so
after_grow :: fn(counted: ptr[mut Counted]) -> int {
    if counted.count >= counted.items.count {
        return 0
    }
    grow(counted)
    return counted.items[counted.count]
}

// Never proven, and no call forgot it: no note
never :: fn(counted: ptr[mut Counted]) -> int {
    _ = nothing(counted)
    return counted.items[counted.count]
}

// The slice's end, forgotten by grow on one path of two
slice_after :: fn(counted: ptr[mut Counted], more: bool) -> int[] {
    if counted.count > counted.items.count {
        return counted.items[0..<0]
    }
    if more {
        grow(counted)
    }
    return counted.items[0..<counted.count]
}
