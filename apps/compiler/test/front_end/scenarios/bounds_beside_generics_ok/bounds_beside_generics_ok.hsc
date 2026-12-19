/*
 * What a call through Allocator.function writes, which array_reserve makes, isn't made "anything" by code that never
 * runs or by an allocator that counts in a field of its own (docs/types.md, What a Call Keeps): the counts grow_to
 * leaves are still known after it.
 */
package bounds_beside_generics_ok

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

Shared :: struct {
    normals : f32[..],
    lengths : f32[..],
}

grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    if count > array.capacity {
        array_reserve(array, max(count, array.capacity * 2))
    }
    array_resize(array, count)
}

temp_buffers :: fn(data : ptr[mut Shared], n : usize) {
    grow_to(&data.normals, n)
    grow_to(&data.lengths, n)
}

sum :: fn(data : ptr[mut Shared], n : usize) -> f32 {
    temp_buffers(data, n)
    normals :: data.normals[0..<n]
    lengths :: data.lengths[0..<n]
    total : f32 = 0
    for i in 0..<n {
        total += normals[i] + lengths[i]
    }
    return total
}

// A constrained generic no one instantiates: its body's free_array[K] is never called, so opens no function type
Keyed :: struct[K : compiler.Equatable] {
    keys : mut K[],
}

keyed_free :: fn[K : compiler.Equatable](keyed : ptr[mut Keyed[K]]) {
    runtime.free_array(keyed.keys)
}

// An allocator of its own that counts its calls atomically, in a field: that's all of memory the count writes
Counting :: struct {
    inner : runtime.Allocator,
    calls : u64,
}

counting_function : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counting :: cast[ptr[mut Counting]](allocator_data)
    _ = intrinsics.interlocked_exchange_add_u64(&counting.calls, 1)
    return counting.inner.function(counting.inner.data, size, alignment, old_memory, old_size, location)
}

counting_allocator :: fn(counting #escaping : ptr[mut Counting]) -> runtime.Allocator {
    return runtime.Allocator.{counting_function, cast[rawptr](counting)}
}

main :: fn() {
    data := Shared.{}
    _ = sum(&data, 4)
}
