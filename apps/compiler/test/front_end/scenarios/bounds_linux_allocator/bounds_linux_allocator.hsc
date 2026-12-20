package bounds_linux_allocator

/*
 * Checked for Linux, where base's heap maps its pages with a system call, which may write anything: its map_pages and
 * unmap_pages are trusted with #writes_nothing, so growing an array through the allocator keeps what's known of
 * another's count, as it does on Windows (docs/types.md, What a Call Keeps).
 */

Scope :: struct {
    id : u32,
    window : u32,
}

Focus :: struct {
    stack : Scope[..],
    route : Scope[..],
}

// array_add on one array, in a loop over the other's count
route_from :: fn(focus : ptr[mut Focus], window : u32) {
    for n in 0..<focus.stack.count #reverse {
        if focus.stack[n].window != window {
            break
        }
        array_add(&focus.route, focus.stack[n])
    }
}

Buffers :: struct {
    normals : f32[..],
    lengths : f32[..],
}

grow_to :: fn[T](array : ptr[mut T[..]], count : usize) {
    capacity :: array.capacity
    if count > capacity {
        grown :: if capacity > 0 { capacity + capacity / 2 } else { 8 }
        array_reserve(array, max(grown, count))
    }
    array_resize(array, count)
}

// Growing the second array keeps the count the first was grown to
grown_beside :: fn(buffers : ptr[mut Buffers], n : usize) -> usize {
    grow_to(&buffers.normals, n)
    grow_to(&buffers.lengths, n)
    normals :: buffers.normals[0..<n]
    lengths :: buffers.lengths[0..<n]
    return normals.count + lengths.count
}
