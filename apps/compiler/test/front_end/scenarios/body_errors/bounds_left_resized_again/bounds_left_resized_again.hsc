package bounds_left_resized_again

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

// Resized to n, then to 2: what it left first is gone
read :: fn(buffers : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 {
        return 0
    }
    grow_to(&buffers.normals, n)
    grow_to(&buffers.normals, 2)
    return buffers.normals[n - 1]
}
