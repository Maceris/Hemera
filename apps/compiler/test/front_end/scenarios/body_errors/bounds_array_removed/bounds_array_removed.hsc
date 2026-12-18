package bounds_array_removed

// array_remove leaves one fewer, so what was the last index is past the end
read :: fn(items: ptr[mut int[..]]) -> int {
    if items.count == 0 {
        return 0
    }
    last :: items.count - 1
    array_remove(items, 0)
    return items[last]
}
