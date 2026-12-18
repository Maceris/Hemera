package bounds_left_recursive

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

// A function that calls itself leaves nothing known
sized_deep :: fn(array : ptr[mut f32[..]], n : usize, depth : usize) {
    if depth == 0 {
        grow_to(array, n)
        return void
    }
    sized_deep(array, n, depth - 1)
}

read :: fn(buffers : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 {
        return 0
    }
    sized_deep(&buffers.normals, n, 3)
    return buffers.normals[n - 1]
}
