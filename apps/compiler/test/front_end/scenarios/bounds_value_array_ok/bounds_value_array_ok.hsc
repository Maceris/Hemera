package bounds_value_array_ok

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
    forged := Forged.{}
    return read(&pane, &forged.list)
}
