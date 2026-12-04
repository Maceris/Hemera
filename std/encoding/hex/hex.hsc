package hex

/** The digits for 0 to 15, lowercase. */
LOWER_DIGITS :: "0123456789abcdef"

/** The digits for 0 to 15, uppercase. */
UPPER_DIGITS :: "0123456789ABCDEF"

/**
 * Say what a hexadecimal digit stands for.
 *
 * @param c The character.
 * @return Its value, 0 to 15, for 0 to 9, a to f or A to F; null for anything else.
 */
digit_value :: fn(c : u8) -> u8? {
    if c >= cast[u8]('0') && c <= cast[u8]('9') {
        return c - cast[u8]('0')
    }
    if c >= cast[u8]('a') && c <= cast[u8]('f') {
        return c - cast[u8]('a') + 10
    }
    if c >= cast[u8]('A') && c <= cast[u8]('F') {
        return c - cast[u8]('A') + 10
    }
    return null
}

/**
 * Encode bytes as hexadecimal, two digits each, the high one first.
 *
 *     text : u8[64]
 *     count :: hex.encode(digest[0..<32], text[0..<64]) or_return null
 *
 * @param data The bytes, of any number; only read.
 * @param output Where the digits go, from its start: two for each byte, so data.count * 2.
 * @param uppercase Whether to write A to F rather than a to f; false by default.
 * @return How many characters were written, data.count * 2; or null when output is too small, with nothing written.
 */
encode :: fn(data : u8[], output : mut u8[], uppercase := false) -> usize? {
    if data.count > output.count / 2 {
        return null
    }
    for byte, i in data {
        at :: i * 2
        if at < output.count && at + 1 < output.count {
            output[at] = digit_of(byte >> 4, uppercase)
            output[at + 1] = digit_of(byte, uppercase)
        }
    }
    return data.count * 2
}

/**
 * Give the digit for a value.
 *
 * @param value The value; only its low 4 bits are used, 0 to 15.
 * @param uppercase Whether to give A to F rather than a to f.
 * @return Its digit, from LOWER_DIGITS or UPPER_DIGITS.
 */
digit_of :: fn(value : u8, uppercase : bool) -> u8 {
    if uppercase {
        return cast[u8](UPPER_DIGITS[value & 15])
    }
    return cast[u8](LOWER_DIGITS[value & 15])
}

/**
 * Decode hexadecimal text, two digits to a byte, the high one first.
 *
 * @param text The digits, only read: an even number of them, a to f and A to F alike, with nothing between them.
 *     Empty decodes to nothing.
 * @param output Where the bytes go, from its start: text.count / 2 of them.
 * @return How many bytes were written, text.count / 2; or null when the text has an odd number of characters or one
 *     that isn't a digit, or output is too small, with what was written so far left there.
 */
decode :: fn(text : u8[], output : mut u8[]) -> usize? {
    if text.count % 2 != 0 || text.count / 2 > output.count {
        return null
    }
    for i in 0..<text.count / 2 {
        at :: i * 2
        if at >= text.count || at + 1 >= text.count || i >= output.count {
            return null
        }
        high :: digit_value(text[at]) or_return null
        low :: digit_value(text[at + 1]) or_return null
        output[i] = (high << 4) | low
    }
    return text.count / 2
}
