package bounds_left_deferred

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

// The defer empties it after what's known at the end
sized_then_emptied :: fn(array : ptr[mut f32[..]], n : usize) {
    defer array_resize(array, 0)
    grow_to(array, n)
}

read :: fn(buffers : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 {
        return 0
    }
    sized_then_emptied(&buffers.normals, n)
    return buffers.normals[n - 1]
}
