package compile_time_defaults_lib

// Compile-time parameters whose defaults another package's calls take (compile_time_defaults, generic_value_default_unfit)

/** How many bytes a chunk has unless a call says. */
CHUNK :: 8

/** A chunk of zeroes, CHUNK bytes unless count is given: the default is worked out here, where CHUNK is. */
chunk :: fn[count](count : usize = CHUNK) -> u8[count] {
    made : u8[count]
    return made
}

/** As many zeroes as a T has bytes, unless count is given: a default worked out from another generic parameter. */
bytes_of :: fn[T, count](value : T, count : usize = size_of(T)) -> u8[count] {
    made : u8[count]
    return made
}

Mode :: enum {
    QUIET,
    LOUD,
}

/** Whether the mode is LOUD, which is QUIET unless given. */
is_loud :: fn[mode](mode : Mode = .QUIET) -> bool {
    #if mode == .LOUD {
        return true
    }
    #else {
        return false
    }
}
