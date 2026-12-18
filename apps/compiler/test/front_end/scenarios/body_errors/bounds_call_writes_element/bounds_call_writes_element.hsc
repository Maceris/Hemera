package bounds_call_writes_element

Item :: struct {
    values : int[4],
    used : usize,
}

// Writes a field of each element it's given
spoil :: fn(items: mut Item[]) {
    for i in 0..<items.count {
        items[i].used = 9
    }
}

// spoil wrote items[i].used, so it's no longer known in bounds
read :: fn(items: mut Item[], i: usize) -> int {
    if i >= items.count || items[i].used >= items[i].values.count {
        return 0
    }
    spoil(items)
    return items[i].values[items[i].used]
}
