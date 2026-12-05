package compile_time_branches

/*
 * #if on a compile-time value in a generic body, compared with == and !=: each instance takes its own branch. main
 * gives 42 when each does, 1 if a default worked out from another generic parameter is wrong, 2 if a
 * branch is wrong, and 3 if a default calling a function of another one is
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

// The other mode: what echoed's default works out from its mode
opposite :: fn(mode : Mode) -> Mode {
    return if mode == .QUIET { .LOUD } else { .QUIET }
}

// A default that calls a function of another compile-time value: the opposite of its mode unless given
echoed :: fn[mode, echo](mode : Mode, echo : Mode = opposite(mode)) -> int {
    #if echo == .LOUD {
        return 100
    }
    #else {
        return 200
    }
}

main :: fn() -> int {
    if sized(cast[u64](0)) != 8 || sized(cast[u16](0)) != 2 || sized(cast[u16](0), 5) != 5 {
        return 1
    }
    if echoed(.QUIET) != 100 || echoed(.LOUD) != 200 || echoed(.QUIET, .QUIET) != 200 {
        return 3
    }
    if listed[2]() != 1 || listed[5]() != 2 || listed[3]() != 3 || given(.LOUD) != 10 || given(.QUIET) != 20 {
        return 2
    }
    return 42
}
