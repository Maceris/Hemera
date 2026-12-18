package bounds_left_returns_differ

import runtime from "base:runtime"

Buffers :: struct {
    normals : f32[..],
    lengths : f32[..],
}

grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    if count > array.capacity {
        array_reserve(array, max(count, array.capacity * 2))
    }
    array_resize(array, count)
}

// One return leaves n, the other 1: neither is known after
size_either :: fn(array : ptr[mut f32[..]], n : usize, wide : bool) {
    if wide {
        grow_to(array, n)
        return void
    }
    grow_to(array, 1)
}

read :: fn(buffers : ptr[mut Buffers], n : usize, wide : bool) -> f32 {
    if n == 0 {
        return 0
    }
    size_either(&buffers.normals, n, wide)
    return buffers.normals[n - 1]
}
