package bounds_store_through_pointer

import runtime from "base:runtime"

Node :: struct {
    next : ptr[mut Node],
    used : usize,
}

// next may be node itself, so storing node's used may change next's
read :: fn(node : ptr[mut Node]) -> u8 {
    if node.next.used >= 4 {
        return 0
    }
    marks : u8[4]
    node.used = 10
    return marks[node.next.used]
}
