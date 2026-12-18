package bounds_value_from_cast

Holder :: struct {
    items : int[8],
    used : usize,
}

Visit :: fn(holder: ptr[mut Holder])

// A Visit made by a cast may be anything, so a call through one may write anything
read :: fn(holder: ptr[mut Holder], raw: rawptr) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    visit :: cast[Visit](raw)
    visit(holder)
    return holder.items[holder.used]
}

// The only Visit named, which writes nothing read's index depends on
noop :: fn(holder: ptr[mut Holder]) {
}

run :: fn(holder: ptr[mut Holder], raw: rawptr) -> int {
    visit : Visit = noop
    visit(holder)
    return read(holder, raw)
}
