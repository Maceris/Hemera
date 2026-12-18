package bounds_left_through_pointer

import runtime from "base:runtime"

Node :: struct {
    next : ptr[mut Node],
    items : u8[..],
}

grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    if count > array.capacity {
        array_reserve(array, max(count, array.capacity * 2))
    }
    array_resize(array, count)
}

// next may be node itself, whose items are resized
read :: fn(node : ptr[mut Node]) -> u8 {
    if node.next.items.count < 4 {
        return 0
    }
    grow_to(&node.items, 1)
    return node.next.items[3]
}
