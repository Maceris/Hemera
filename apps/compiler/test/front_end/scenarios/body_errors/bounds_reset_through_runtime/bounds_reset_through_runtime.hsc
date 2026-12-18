package bounds_reset_through_runtime

import runtime from "base:runtime"

List :: struct {
    items : int[..],
}

// Stores the count through runtime's ResizableArray, which is the same memory as a dynamic array's count
empty :: fn(items: ptr[mut int[..]]) {
    runtime.resizable(items).count = 0
}

read :: fn(list: ptr[mut List], i: usize) -> int {
    if i >= list.items.count {
        return 0
    }
    empty(&list.items)
    return list.items[i]
}
