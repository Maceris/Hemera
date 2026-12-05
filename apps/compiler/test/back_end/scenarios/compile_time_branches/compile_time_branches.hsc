package compile_time_branches

/*
 * #if on a compile-time value in a generic body, compared with == and !=: each instance takes its own branch. main
 * gives 42 when each does, 1 if a default worked out from another generic parameter is wrong, and 2 if a
 * branch is wrong
 */

Mode :: enum {
    QUIET,
    LOUD,
}

listed :: fn[count : usize]() -> int {
    #if count == 2 {
        return 1
    }
    #else_if count != 3 {
        return 2
    }
    #else {
        return 3
    }
}

given :: fn[mode](mode : Mode) -> int {
    #if mode == .LOUD {
        return 10
    }
    #else {
        return 20
    }
}

// A compile-time parameter left to its default, which names the other generic parameter: a T's size unless given
sized :: fn[T, count](value : T, count : usize = size_of(T)) -> usize {
    return count
}

main :: fn() -> int {
    if sized(cast[u64](0)) != 8 || sized(cast[u16](0)) != 2 || sized(cast[u16](0), 5) != 5 {
        return 1
    }
    if listed[2]() != 1 || listed[5]() != 2 || listed[3]() != 3 || given(.LOUD) != 10 || given(.QUIET) != 20 {
        return 2
    }
    return 42
}
