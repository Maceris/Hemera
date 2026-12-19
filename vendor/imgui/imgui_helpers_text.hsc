package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (ImText* functions).
 *
 * Upstream's decoder and encoder are kept rather than std:unicode's, as they differ on purpose: invalid input decodes
 * to IM_UNICODE_CODEPOINT_INVALID, consuming as many bytes as upstream's, and surrogates encode. A text is a string,
 * read to its end or a zero byte before it, as upstream reads to its end pointer or terminator; a position in it, as
 * in imgui_helpers_string.hsc, is the rest of the text from there.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_TEXT_PORTED :: true

// [SECTION] MISC HELPERS/UTILITIES (ImText* functions)

/** ImTextCharFromUtf8's static tables, upstream's. */
UTF8_LENGTHS :: u8.[1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 2, 2, 2, 2, 3, 3, 4, 0]
UTF8_MASKS   :: u32.[0x00, 0x7f, 0x1f, 0x0f, 0x07]
UTF8_MINS    :: u32.[0x400000, 0, 0x80, 0x800, 0x10000]
UTF8_SHIFTC  :: u32.[0, 18, 12, 6, 0]
UTF8_SHIFTE  :: u32.[0, 6, 4, 2, 0]

/*
 * Convert UTF-8 to 32-bit character, process single character input.
 * A nearly-branchless UTF-8 decoder, based on work of Christopher Wellons (https://github.com/skeeto/branchless-utf8).
 * We handle UTF-8 decoding error by skipping forward.
 */
/**
 * read one character. return input UTF-8 bytes count
 *
 * @param out_char Set to the character, or IM_UNICODE_CODEPOINT_INVALID where in_text doesn't start with one: an
 *     invalid first byte, an incomplete or invalid sequence, an overlong one, a surrogate or past U+10FFFF.
 * @param in_text The text, from the character; bytes past its end read as 0, as upstream's in_text_end makes them.
 * @return The bytes it took, 1 to 4: on an error, as many as were there of the sequence, and 1 for an invalid first
 *     byte; and 1 for an empty text, whose character is 0.
 */
im_text_char_from_utf8 :: fn(out_char : ptr[mut u32], in_text : string) -> i32 {
    first :: str_char_at(in_text, 0)
    // Bounds: the table's lengths are at most 4, which the checks don't see
    len :: min(cast[usize](UTF8_LENGTHS[first >> 3]), 4)
    wanted := cast[i32](len) + (if len != 0 { 0 } else { 1 })

    /*
     * Copy at most 'len' bytes, stop copying at 0 or past in_text_end. Branch predictor does a good job here,
     * so it is fast even with excessive branching.
     */
    s :: u32.[
        cast[u32](str_char_at(in_text, 0)),
        cast[u32](str_char_at(in_text, 1)),
        cast[u32](str_char_at(in_text, 2)),
        cast[u32](str_char_at(in_text, 3))
    ]

    // Assume a four-byte character and load four bytes. Unused bits are shifted out.
    c := (s[0] & UTF8_MASKS[len]) << 18
    c |= (s[1] & 0x3f) << 12
    c |= (s[2] & 0x3f) << 6
    c |= (s[3] & 0x3f) << 0
    c >>= UTF8_SHIFTC[len]

    // Accumulate the various error conditions.
    e : u32 = 0
    // non-canonical encoding
    e = (if c < UTF8_MINS[len] { cast[u32](1) } else { 0 }) << 6
    // surrogate half?
    e |= (if (c >> 11) == 0x1b { cast[u32](1) } else { 0 }) << 7
    // out of range we can store in ImWchar (FIXME: May evolve)
    e |= (if c > IM_UNICODE_CODEPOINT_MAX { cast[u32](1) } else { 0 }) << 8
    e |= (s[1] & 0xc0) >> 2
    e |= (s[2] & 0xc0) >> 4
    e |= (s[3]) >> 6
    // top two bits of each tail byte correct?
    e ~= 0x2a
    e >>= UTF8_SHIFTE[len]

    if e != 0 {
        /*
         * No bytes are consumed when *in_text == 0 || in_text == in_text_end.
         * One byte is consumed in case of invalid first byte of in_text.
         * All available bytes (at most `len` bytes) are consumed on incomplete/invalid second to last bytes.
         * Invalid or incomplete input may consume less bytes than wanted, therefore every byte has to be inspected in
         * s.
         */
        present :: (if s[0] != 0 { 1 } else { 0 })
            + (if s[1] != 0 { 1 } else { 0 })
            + (if s[2] != 0 { 1 } else { 0 })
            + (if s[3] != 0 { 1 } else { 0 })
        wanted = min(wanted, cast[i32](present))
        c = IM_UNICODE_CODEPOINT_INVALID
    }
    out_char^ = c
    return wanted
}

/**
 * return input UTF-8 bytes count
 *
 * @param out_buf Where the characters go, then a 0; upstream's buffer and size, a view here. At most
 *     out_buf.count - 1 characters are written; nothing for an empty one.
 * @param in_text The text, decoded up to its end or a zero byte.
 * @param in_remaining Set to how many bytes of in_text were decoded, when it's given: upstream's pointer to the rest,
 *     an offset here.
 * @return How many characters were written, not counting the 0.
 */
im_text_str_from_utf8 :: fn(out_buf : mut u32[], in_text : string, in_remaining : ptr[mut usize]? = null) -> i32 {
    out : usize = 0
    at : usize = 0
    if out_buf.count == 0 {
        // Upstream writes the terminator past an empty buffer
        match in_remaining {
            case Some(p) => p^ = 0
            case None => {}
        }
        return 0
    }
    loop {
        c : u32 = 0
        at += cast[usize](im_text_char_from_utf8(&c, string_rest(in_text, cast[i32](at))))
        out_buf[out] = c
        out += 1
    }
    while out + 1 < out_buf.count && at < in_text.count && str_char_at(in_text, at) != 0
    out_buf[min(out, out_buf.count - 1)] = 0
    match in_remaining {
        case Some(p) => p^ = min(at, in_text.count)
        case None => {}
    }
    return cast[i32](out)
}

/** return number of UTF-8 code-points (NOT bytes count) */
im_text_count_chars_from_utf8 :: fn(in_text : string) -> i32 {
    char_count : i32 = 0
    at : usize = 0
    loop {
        c : u32 = 0
        at += cast[usize](im_text_char_from_utf8(&c, in_text[at..]))
        char_count += 1
    }
    while at < in_text.count && str_char_at(in_text, at) != 0
    return char_count
}

/**
 * Based on stb_to_utf8() from github.com/nothings/stb/
 *
 * @param buf Where the bytes go; upstream's buffer and size, a view here.
 * @param c The character; up to 0x10FFFF, surrogates included.
 * @return The bytes written, 1 to 4; 0 for a character past 0x10FFFF, or one that doesn't fit, with nothing
 *     written.
 */
im_text_char_to_utf8_inline :: fn(buf : mut u8[], c : u32) -> i32 {
    if c < 0x80 {
        // Bounds: upstream writes a byte whatever the size
        if buf.count < 1 {
            return 0
        }
        buf[0] = cast[u8](c)
        return 1
    }
    if c < 0x800 {
        if buf.count < 2 {
            return 0
        }
        buf[0] = cast[u8](0xc0 + (c >> 6))
        buf[1] = cast[u8](0x80 + (c & 0x3f))
        return 2
    }
    if c < 0x10000 {
        if buf.count < 3 {
            return 0
        }
        buf[0] = cast[u8](0xe0 + (c >> 12))
        buf[1] = cast[u8](0x80 + ((c >> 6) & 0x3f))
        buf[2] = cast[u8](0x80 + ((c) & 0x3f))
        return 3
    }
    if c <= 0x10FFFF {
        if buf.count < 4 {
            return 0
        }
        buf[0] = cast[u8](0xf0 + (c >> 18))
        buf[1] = cast[u8](0x80 + ((c >> 12) & 0x3f))
        buf[2] = cast[u8](0x80 + ((c >> 6) & 0x3f))
        buf[3] = cast[u8](0x80 + ((c) & 0x3f))
        return 4
    }
    // Invalid code point, the max unicode is 0x10FFFF
    return 0
}

/**
 * return output UTF-8 bytes count
 *
 * @param out_buf Set to the character's bytes and a 0 after them.
 * @param c The character.
 * @return The bytes, 0 to 4, not counting the 0: 0 for a character past 0x10FFFF.
 */
im_text_char_to_utf8 :: fn(out_buf : ptr[mut u8[5]], c : u32) -> i32 {
    count :: im_text_char_to_utf8_inline(out_buf^, c)
    out_buf[min(cast[usize](count), 4)] = 0
    return count
}

// Not optimal but we very rarely use this function.
/** return number of bytes to express one char in UTF-8 */
im_text_count_utf8_bytes_from_char_str :: fn(in_text : string) -> i32 {
    unused : u32 = 0
    return im_text_char_from_utf8(&unused, in_text)
}

/** The bytes a character takes in UTF-8; 3 for one past 0x10FFFF, as upstream's, the size of its replacement. */
im_text_count_utf8_bytes_from_char :: fn(c : u32) -> i32 {
    if c < 0x80 {
        return 1
    }
    if c < 0x800 {
        return 2
    }
    if c < 0x10000 {
        return 3
    }
    if c <= 0x10FFFF {
        return 4
    }
    return 3
}

/**
 * return output UTF-8 bytes count
 *
 * @param out_buf Where the bytes go, then a 0; upstream's buffer and size, a view here. A character that doesn't fit
 *     before the 0 is left out, as are those after it.
 * @param in_text The characters, encoded up to the view's end or a 0.
 * @return The bytes written, not counting the 0.
 */
im_text_str_to_utf8 :: fn(out_buf : mut u8[], in_text : u32[]) -> i32 {
    // Bounds: upstream writes the terminator past an empty buffer
    if out_buf.count == 0 {
        return 0
    }
    buf_p : usize = 0
    last :: out_buf.count - 1
    for c in in_text {
        if buf_p >= last || c == 0 {
            break
        }
        if c < 0x80 {
            out_buf[buf_p] = cast[u8](c)
            buf_p += 1
        }
        else {
            buf_p += cast[usize](im_text_char_to_utf8_inline(out_buf[buf_p..<last], c))
        }
    }
    out_buf[min(buf_p, out_buf.count - 1)] = 0
    return cast[i32](buf_p)
}

/**
 * return number of bytes to express string in UTF-8
 *
 * @param in_text The characters, counted up to the view's end or a 0.
 */
im_text_count_utf8_bytes_from_str :: fn(in_text : u32[]) -> i32 {
    bytes_count : i32 = 0
    for c in in_text {
        if c == 0 {
            break
        }
        if c < 0x80 {
            bytes_count += 1
        }
        else {
            bytes_count += im_text_count_utf8_bytes_from_char(c)
        }
    }
    return bytes_count
}

/**
 * return previous UTF-8 code-point.
 *
 * @param in_text_start The text, from its start.
 * @param in_p The rest of in_text_start from a position in it: its last in_p.count bytes.
 * @return The rest of in_text_start from the first byte before in_p that isn't a continuation byte; all of it when
 *     there's none.
 */
im_text_find_previous_utf8_codepoint :: fn(in_text_start : string, in_p : string) -> string {
    at := in_text_start.count - min(in_p.count, in_text_start.count)
    loop {
        at -= 1
        if (str_char_at(in_text_start, at) & 0xC0) != 0x80 {
            return in_text_start[min(at, in_text_start.count)..]
        }
    }
    while at > 0
    return in_text_start
}

/**
 * return previous UTF-8 code-point if 'in_p' is not the end of a valid one.
 *
 * @param in_text_start The text, from its start to its end; upstream's in_text_end is its end.
 * @param in_p The rest of in_text_start from a position in it.
 * @return in_p where the character before it is valid and ends there, or there's none; otherwise the rest from that
 *     character's start.
 */
im_text_find_valid_utf8_codepoint_end :: fn(in_text_start : string, in_p : string) -> string {
    if in_p.count >= in_text_start.count {
        return in_text_start
    }
    prev :: im_text_find_previous_utf8_codepoint(in_text_start, in_p)
    prev_c : u32 = 0
    prev_c_len :: im_text_char_from_utf8(&prev_c, prev)
    if prev_c != IM_UNICODE_CODEPOINT_INVALID && cast[usize](prev_c_len) <= prev.count - min(in_p.count, prev.count) {
        return in_p
    }
    return prev
}

/** return number of lines taken by text. trailing carriage return doesn't count as an extra line. */
im_text_count_lines :: fn(in_text : string) -> i32 {
    count : i32 = 0
    rest := in_text
    loop {
        line_end :: im_strchr_range(rest, '\n')
        match line_end {
            case Some(end) => rest = end[min(cast[usize](1), end.count)..]
            case None => rest = rest[rest.count..]
        }
        count += 1
    }
    while rest.count > 0
    return count
}
