package bounds_pointer_writes_scalar

Holder :: struct {
    items : int[8],
    used : usize,
}

// Writes a usize wherever it's given one, which may be any usize field
set :: fn(value: ptr[mut usize]) {
    value^ = 100
}

// What set wrote may be holder.used, so it's no longer known in bounds
read :: fn(holder: ptr[mut Holder]) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    set(&holder.used)
    return holder.items[holder.used]
}
