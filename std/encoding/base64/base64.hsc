package base64

/** Which two characters stand for 62 and 63; the other 62 are A to Z, a to z and 0 to 9 in every alphabet. */
Alphabet :: enum {
    /** RFC 4648, section 4: + and /, as PEM, MIME and most formats have it. */
    Standard,
    /** RFC 4648, section 5: - and _, which URLs and file names can hold as they are. */
    Url,
}

/** The standard alphabet's 64 characters, in order: A to Z, a to z, 0 to 9, + and /. */
STANDARD_CHARACTERS :: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

/** The URL and file name safe alphabet's 64 characters, in order: A to Z, a to z, 0 to 9, - and _. */
URL_CHARACTERS :: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"

/** What value_of gives for =, the padding character. */
PADDING_VALUE :: cast[u8](64)

/** What value_of gives for whitespace: a space, tab, carriage return or line feed. */
SPACE_VALUE :: cast[u8](65)

/** What value_of gives for any character that isn't the alphabet's, padding or whitespace. */
INVALID_VALUE :: cast[u8](66)

/**
 * Say how many characters encode gives for a number of bytes.
 *
 * @param byte_count How many bytes, less than three quarters of usize's largest value, or the count overflows.
 * @param padded Whether the text is padded with = to a whole group of four, as encode's padded is.
 * @return The text's length in characters: 4 for every 3 bytes, and for the 1 or 2 left over, 4 when padded or 2 or
 *     3 when not; 0 for none.
 */
encoded_count :: fn(byte_count : usize, padded := true) -> usize {
    whole :: byte_count / 3 * 4
    left :: byte_count % 3
    if left == 0 {
        return whole
    }
    if padded {
        return whole + 4
    }
    return whole + left + 1
}

/**
 * Say how many bytes decode could give for a text's length, at most: enough room for its output.
 *
 * @param text_count The text's length in characters, whitespace and padding among them.
 * @return The most bytes it can decode to, 3 for every 4 characters and 1 or 2 for 2 or 3 left over; padding and
 *     whitespace make the real count less.
 */
decoded_most :: fn(text_count : usize) -> usize {
    left :: text_count % 4
    if left < 2 {
        return text_count / 4 * 3
    }
    return text_count / 4 * 3 + left - 1
}

/**
 * Say what a character stands for in an alphabet.
 *
 * @param c The character.
 * @param alphabet Which alphabet: the other's 62 and 63 characters are INVALID_VALUE in it.
 * @return Its value, 0 to 63; PADDING_VALUE for =; SPACE_VALUE for a space, tab, carriage return or line feed;
 *     INVALID_VALUE for anything else.
 */
value_of :: fn(c : u8, alphabet := Alphabet.Standard) -> u8 {
    if c >= cast[u8]('A') && c <= cast[u8]('Z') {
        return c - cast[u8]('A')
    }
    if c >= cast[u8]('a') && c <= cast[u8]('z') {
        return c - cast[u8]('a') + 26
    }
    if c >= cast[u8]('0') && c <= cast[u8]('9') {
        return c - cast[u8]('0') + 52
    }
    sixty_two := cast[u8]('+')
    sixty_three := cast[u8]('/')
    if alphabet == .Url {
        sixty_two = cast[u8]('-')
        sixty_three = cast[u8]('_')
    }
    if c == sixty_two {
        return 62
    }
    if c == sixty_three {
        return 63
    }
    if c == cast[u8]('=') {
        return PADDING_VALUE
    }
    if c == cast[u8](' ') || c == cast[u8]('\t') || c == cast[u8]('\r') || c == cast[u8]('\n') {
        return SPACE_VALUE
    }
    return INVALID_VALUE
}

/**
 * Give the character for a value in an alphabet.
 *
 * @param value The value; only its low 6 bits are used, 0 to 63.
 * @param alphabet Which alphabet.
 * @return Its character, from STANDARD_CHARACTERS or URL_CHARACTERS.
 */
character_of :: fn(value : u32, alphabet : Alphabet) -> u8 {
    if alphabet == .Url {
        return cast[u8](URL_CHARACTERS[value & 63])
    }
    return cast[u8](STANDARD_CHARACTERS[value & 63])
}

/**
 * Encode bytes as base64, on one line.
 *
 *     text : u8[64]
 *     count :: base64.encode(data, text[0..<64]) or_return null
 *     use(text[0..<count])
 *
 * @param data The bytes, of any number; only read.
 * @param output Where the text goes, from its start: encoded_count(data.count, padded) characters.
 * @param alphabet Which alphabet, Standard by default.
 * @param padded Whether to pad the last group of four with =, as RFC 4648 asks unless a format says otherwise; true
 *     by default.
 * @return How many characters were written, encoded_count(data.count, padded); or null when output is too small,
 *     with nothing written.
 */
encode :: fn(data : u8[], output : mut u8[], alphabet := Alphabet.Standard, padded := true) -> usize? {
    if encoded_count(data.count, padded) > output.count {
        return null
    }
    written : usize = 0
    for at in 0..<(data.count + 2) / 3 {
        start :: at * 3
        group : u32 = 0
        present : usize = 0
        for i in 0..<cast[usize](3) {
            group = group << 8
            if start + i < data.count {
                group = group | cast[u32](data[start + i])
                present += 1
            }
        }
        for i in 0..<cast[usize](4) {
            if i <= present {
                if written < output.count {
                    output[written] = character_of(group >> (18 - 6 * cast[u32](i)), alphabet)
                    written += 1
                }
            }
            else if padded && written < output.count {
                output[written] = cast[u8]('=')
                written += 1
            }
        }
    }
    return written
}

/**
 * Write a whole group's bytes, checking that the bits padding leaves over are 0.
 *
 * @param group The group's four 6-bit values, the first in bits 18 to 23, those past its end 0.
 * @param padding How many of its four places weren't given, 0 to 2: it holds 3 - padding bytes.
 * @param output Where the bytes go.
 * @param written How many bytes output already holds, where these go.
 * @return written with the group's bytes added; null when output hasn't room, or the bits left over aren't 0.
 */
put_group :: fn(group : u32, padding : usize, output : mut u8[], written : usize) -> usize? {
    if (padding == 1 && (group & 0xff) != 0) || (padding == 2 && (group & 0xffff) != 0) {
        return null
    }
    bytes :: 3 - padding
    if written > output.count || bytes > output.count - written {
        return null
    }
    for i in 0..<bytes {
        if written + i < output.count {
            output[written + i] = cast[u8](group >> (16 - 8 * cast[u32](i)))
        }
    }
    return written + bytes
}

/**
 * Decode base64 text, strictly, so each value has one encoding.
 *
 * @param text The text, only read: characters of the alphabet, in groups of four. Padded, the last group is filled
 *     out to four with one or two =; unpadded, it may be 2 or 3 characters and = isn't allowed. A space, tab, carriage
 *     return or line feed anywhere is skipped, as wrapped lines have them. Empty, or only whitespace, decodes to
 *     nothing.
 * @param output Where the bytes go, from its start: 3 for each group of four, less one for each character short of
 *     four in the last; decoded_most(text.count) is always enough.
 * @param alphabet Which alphabet, Standard by default; the other's 62 and 63 characters are errors.
 * @param padded Whether the text is padded, true by default.
 * @return How many bytes were written; or null when the text isn't base64 of this alphabet and padding (another
 *     character, a group cut short, padding before the end or more than two of it, or left-over bits that aren't 0),
 *     or output is too small, with what was written so far left there.
 */
decode :: fn(text : u8[], output : mut u8[], alphabet := Alphabet.Standard, padded := true) -> usize? {
    written : usize = 0
    group : u32 = 0
    filled : usize = 0
    padding : usize = 0
    finished := false
    for c in text {
        value := value_of(c, alphabet)
        if value == SPACE_VALUE {
            continue
        }
        if value == INVALID_VALUE || finished || (padding > 0 && value != PADDING_VALUE) {
            return null
        }
        if value == PADDING_VALUE {
            // Padding only where it's expected, and only in a group's last two places
            if !padded || filled < 2 {
                return null
            }
            padding += 1
            value = 0
        }
        group = (group << 6) | cast[u32](value)
        filled += 1
        if filled == 4 {
            written = put_group(group, padding, output, written) or_return null
            // Nothing but whitespace after a padded group
            finished = padding > 0
            group = 0
            filled = 0
            padding = 0
        }
    }
    if filled == 0 {
        return written
    }
    // Only an unpadded text's last group is short, and never of a single character, which can't hold a byte
    if padded || filled == 1 {
        return null
    }
    missing :: 4 - filled
    return put_group(group << (6 * cast[u32](missing)), missing, output, written)
}
