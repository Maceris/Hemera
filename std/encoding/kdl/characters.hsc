package kdl

/**
 * Tell whether a code point is KDL's whitespace, which separates what's on a line; newlines aren't.
 *
 * @param point The code point.
 * @return Whether it's a tab, a space, or one of Unicode's other White_Space characters that don't end a line.
 */
is_space :: fn(point : u32) -> bool {
    if point == 0x20 || point == 0x09 {
        return true
    }
    if point < 0xa0 {
        return false
    }
    return point == 0xa0
        || point == 0x1680
        || (point >= 0x2000 && point <= 0x200a)
        || point == 0x202f
        || point == 0x205f
        || point == 0x3000
}

/**
 * Tell whether a code point is a KDL newline, or starts or ends one, CR LF being a single one.
 *
 * @param point The code point.
 * @return Whether it's U+000A to U+000D (LF, VT, FF, CR), U+0085 (NEL), U+2028 (LS) or U+2029 (PS).
 */
is_newline :: fn(point : u32) -> bool {
    return (point >= 0x0a && point <= 0x0d) || point == 0x85 || point == 0x2028 || point == 0x2029
}

/**
 * Tell whether KDL refuses a code point written as itself anywhere in a document, even in a comment.
 *
 * @param point The code point, not a surrogate, which UTF-8 can't hold.
 * @return Whether it's a control character other than a tab or newline, U+007F, a direction control (U+200E, U+200F,
 *     U+202A to U+202E, U+2066 to U+2069), or U+FEFF, which only the first code point of a document may be.
 */
is_disallowed :: fn(point : u32) -> bool {
    if point < 0x20 {
        return point < 0x09 || point > 0x0d
    }
    return point == 0x7f
        || point == 0x200e
        || point == 0x200f
        || (point >= 0x202a && point <= 0x202e)
        || (point >= 0x2066 && point <= 0x2069)
        || point == 0xfeff
}

/**
 * Tell whether a code point may be in a string written without quotes, past its start, which has more rules.
 *
 * @param point The code point.
 * @return Whether it isn't one of (){}[]/\"#;=, whitespace, a newline or disallowed.
 */
is_identifier_point :: fn(point : u32) -> bool {
    if point < 0x80 {
        character :: cast[u8](point)
        if character == cast[u8]('(')
            || character == cast[u8](')')
            || character == cast[u8]('{')
            || character == cast[u8]('}')
            || character == cast[u8]('[')
            || character == cast[u8](']')
            || character == cast[u8]('/')
            || character == cast[u8]('\\')
            || character == cast[u8]('"')
            || character == cast[u8]('#')
            || character == cast[u8](';')
            || character == cast[u8]('=') {
            return false
        }
    }
    return !is_space(point) && !is_newline(point) && !is_disallowed(point)
}

/**
 * Tell whether a byte is an ASCII digit.
 *
 * @param byte The byte.
 * @return Whether it's 0 to 9.
 */
is_digit :: fn(byte : u8) -> bool {
    return byte >= cast[u8]('0') && byte <= cast[u8]('9')
}

/**
 * Give a byte of text, or something no KDL document has where there isn't one.
 *
 * @param bytes The text.
 * @param at Which byte, from 0; any number.
 * @return The byte; 0, which is disallowed in a document, when at is the count or past it.
 */
byte_at :: fn(bytes : u8[], at : usize) -> u8 {
    if at >= bytes.count {
        return 0
    }
    return bytes[at]
}

/**
 * Tell whether text starts as a number does, which a string without quotes can't: a digit, or a digit after a sign, a
 * point, or a sign and a point.
 *
 * @param bytes The text.
 * @param at Where to look, from 0; any number.
 * @return number Whether it's a digit or a sign and a digit, so a number has to be there.
 * @return pointed Whether it's a point and a digit, after a sign or not, which is neither a number nor a string.
 */
starts_number :: fn(bytes : u8[], at : usize) -> (number : bool, pointed : bool) {
    first :: byte_at(bytes, at)
    signed :: first == cast[u8]('+') || first == cast[u8]('-')
    after :: if signed { at + 1 } else { at }
    lead :: byte_at(bytes, after)
    return is_digit(lead), lead == cast[u8]('.') && is_digit(byte_at(bytes, after + 1))
}
