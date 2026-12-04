package builtin

/*
 * ASCII character classes, for a char or a u8 alike. They look at one byte, so a byte of a UTF-8
 * character past ASCII (0x80 and above) is never in a class, and is left as it is by to_lower
 * and to_upper. A package that declares one of these names uses its own (docs/packages.md,
 * Builtins).
 */

/**
 * Tell whether a byte is an ASCII decimal digit.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return True for '0' to '9'; false for anything else.
 */
is_digit #no_context :: fn[T](character : T) -> bool {
    #assert types_are_aliases(T, char) || types_are_aliases(T, u8)
    byte := cast[u8](character)
    return byte >= 0x30 && byte <= 0x39
}

/**
 * Tell whether a byte is an ASCII letter.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return True for 'a' to 'z' and 'A' to 'Z'; false for anything else.
 */
is_alpha #no_context :: fn[T](character : T) -> bool {
    #assert types_are_aliases(T, char) || types_are_aliases(T, u8)
    // Setting 0x20 makes an uppercase letter lowercase, and leaves a lowercase one as it is
    lower := cast[u8](character) | 0x20
    return lower >= 0x61 && lower <= 0x7A
}

/**
 * Tell whether a byte is an ASCII letter or decimal digit.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return True when is_alpha or is_digit is; false for anything else, '_' included.
 */
is_alphanumeric #no_context :: fn[T](character : T) -> bool {
    return is_alpha(character) || is_digit(character)
}

/**
 * Tell whether a byte is an ASCII hexadecimal digit.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return True for '0' to '9', 'a' to 'f' and 'A' to 'F'; false for anything else.
 */
is_hex_digit #no_context :: fn[T](character : T) -> bool {
    #assert types_are_aliases(T, char) || types_are_aliases(T, u8)
    byte := cast[u8](character)
    lower := byte | 0x20
    return (byte >= 0x30 && byte <= 0x39) || (lower >= 0x61 && lower <= 0x66)
}

/**
 * Tell whether a byte is ASCII white space.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return True for a space, tab, newline, vertical tab, form feed or carriage return, as C's isspace; false for
 *     anything else, other Unicode spaces included.
 */
is_space #no_context :: fn[T](character : T) -> bool {
    #assert types_are_aliases(T, char) || types_are_aliases(T, u8)
    byte := cast[u8](character)
    return byte == 0x20 || (byte >= 0x09 && byte <= 0x0D)
}

/**
 * Give a byte's ASCII lowercase.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return 'a' to 'z' for 'A' to 'Z'; any other byte as it is.
 */
to_lower #no_context :: fn[T](character : T) -> T {
    #assert types_are_aliases(T, char) || types_are_aliases(T, u8)
    byte := cast[u8](character)
    return if byte >= 0x41 && byte <= 0x5A { cast[T](byte | 0x20) } else { character }
}

/**
 * Give a byte's ASCII uppercase.
 *
 * @tparam T Its type, bound by the argument: char or u8, and nothing else.
 * @param character The byte.
 * @return 'A' to 'Z' for 'a' to 'z'; any other byte as it is.
 */
to_upper #no_context :: fn[T](character : T) -> T {
    #assert types_are_aliases(T, char) || types_are_aliases(T, u8)
    byte := cast[u8](character)
    return if byte >= 0x61 && byte <= 0x7A { cast[T](byte & 0xDF) } else { character }
}
