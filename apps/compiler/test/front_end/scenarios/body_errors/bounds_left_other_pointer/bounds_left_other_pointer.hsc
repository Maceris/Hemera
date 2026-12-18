package bounds_left_other_pointer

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

// b may be a, so resizing b's normals may resize a's
read :: fn(a : ptr[mut Buffers], b : ptr[mut Buffers], n : usize) -> f32 {
    if n == 0 {
        return 0
    }
    grow_to(&a.normals, n)
    grow_to(&b.normals, 1)
    return a.normals[n - 1]
}
