package bounds_value_call_writes

Holder :: struct {
    items : int[8],
    used : usize,
}

Visit :: fn(holder: ptr[mut Holder])

// Named as a Visit, so a call through one may be it, which writes used
spoil :: fn(holder: ptr[mut Holder]) {
    holder.used = 100
}

read :: fn(holder: ptr[mut Holder], visit: Visit) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    visit(holder)
    return holder.items[holder.used]
}

run :: fn(holder: ptr[mut Holder]) -> int {
    return read(holder, spoil)
}
