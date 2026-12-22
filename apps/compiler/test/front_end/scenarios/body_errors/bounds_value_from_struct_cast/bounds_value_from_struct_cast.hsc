package bounds_value_from_struct_cast

Holder :: struct {
    items : int[8],
    used : usize,
}

Visitor :: struct {
    visit : fn(holder: ptr[mut Holder]),
}

// A Visitor made of a number has a function that may be anything, so a call of it may write anything
read :: fn(holder: ptr[mut Holder], address: u64) -> int {
    if holder.used >= holder.items.count {
        return 0
    }
    visitor :: bit_cast[Visitor](address)
    visitor.visit(holder)
    return holder.items[holder.used]
}

// The only one named, which writes nothing read's index depends on
noop :: fn(holder: ptr[mut Holder]) {
}

run :: fn(holder: ptr[mut Holder]) -> int {
    visitor :: Visitor.{visit = noop}
    visitor.visit(holder)
    return read(holder, 0)
}
