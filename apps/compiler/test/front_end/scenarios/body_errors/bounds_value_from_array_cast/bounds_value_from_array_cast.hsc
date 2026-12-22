package bounds_value_from_array_cast

import runtime from "base:runtime"

Pane :: struct { used : u16, items : int[8], }
Forged :: struct { list : int[..], }

read :: fn(p : ptr[mut Pane], list : ptr[mut int[..]]) -> int {
    if p.used < 8 {
        runtime.array_add(list, 1)
        return p.items[p.used]
    }
    return 0
}

main :: fn() -> int {
    pane : Pane
    // Its allocator is made of numbers, so adding to it may call anything
    forged := bit_cast[Forged](u64.[0, 0, 0, 5, 5])
    return read(&pane, &forged.list)
}
