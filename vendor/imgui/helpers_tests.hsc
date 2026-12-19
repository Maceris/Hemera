package imgui

import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of the misc helpers (geometry, strings, formats, ImText*, colors, files), ImGuiStorage, ImGuiTextFilter,
 * ImGuiTextBuffer and ImGuiTextIndex, localization, and internal.hsc's inline helpers and containers. What's expected
 * is upstream's behavior, worked out from its code.
 */

/** A context with only what the helpers use: a temp buffer of temp_size bytes. Free it with free_helpers_context. */
new_helpers_context :: fn(temp_size : usize = 3 * 1024 + 1) -> ptr[mut ImGuiContext] {
    g :: new(ImGuiContext)
    array_resize(&g.temp_buffer, temp_size)
    return g
}

free_helpers_context :: fn(g : ptr[mut ImGuiContext]) {
    array_free(&g.temp_buffer)
    free(g)
}

/** Whether a float is within 0.0001 of what's expected. */
expect_near :: fn(t : ptr[mut testing.T], actual : f32, expected : f32, message : string) -> bool {
    return testing.expect_within(t, actual, expected - 0.0001, expected + 0.0001, message)
}

/** A byte of a view, or -1 past its end. */
byte_at :: fn(bytes : u8[], at : usize) -> i32 {
    return if at < bytes.count { cast[i32](bytes[at]) } else { -1 }
}

/** A view's first count bytes as text, or "<short>" when it has fewer. */
bytes_text :: fn(bytes : u8[], count : usize) -> string {
    return if count <= bytes.count { string_of_bytes(bytes[0..<count]) } else { "<short>" }
}

/** A storage's key at an index, or 0 past its end. */
key_at :: fn(storage : ptr[ImGuiStorage], at : usize) -> ImGuiID {
    return if at < storage.data.count { storage.data[at].key } else { 0 }
}

/** A string or "<null>", to compare an optional with expect_eq. */
or_null :: fn(text : string?) -> string {
    return text or_else "<null>"
}

// Strings

compares_strings_without_case #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, im_stricmp("Hello", "hELLO"), 0, "the same but for case")
    testing.expect_eq(t, im_stricmp("abc", "abd"), 1, "str2's byte less str1's, upper-cased")
    testing.expect_eq(t, im_stricmp("abc", "ab"), -67, "a shorter str2 compares its end, 0, with 'C'")
    testing.expect_eq(t, im_stricmp("", ""), 0, "two empty texts")
    testing.expect_eq(t, im_strnicmp("abcX", "ABCy", 3), 0, "the first 3 the same")
    testing.expect_eq(t, im_strnicmp("abcX", "ABCy", 4), 1, "the 4th, 'Y' less 'X'")
    testing.expect_eq(t, im_strnicmp("a", "b", 0), 0, "nothing compared")
    return .Ok
}

copies_strings_zero_terminated #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    buf : u8[5]
    im_strncpy(buf, "hello world", 5)
    testing.expect_eq(t, string_of_bytes(buf[0..<4]), "hell", "cut to count - 1")
    testing.expect_eq(t, buf[4], 0, "and terminated")
    buf2 : u8[5] = u8.[9, 9, 9, 9, 9]
    im_strncpy(buf2, "hi", 5)
    testing.expect(t, buf2[0] == 'h' && buf2[1] == 'i' && buf2[2] == 0 && buf2[4] == 0, "zeros after the text")
    buf3 : u8[3] = u8.[9, 9, 9]
    im_strncpy(buf3, "abc", 0)
    testing.expect_eq(t, buf3[0], 9, "a count of 0 writes nothing")

    g :: new_helpers_context()
    defer free_helpers_context(g)
    dup :: im_strdup(g, "abc")
    testing.expect_eq(t, dup.count, 4, "the text and its zero")
    testing.expect_eq(t, bytes_text(dup, 3), "abc", "a copy")
    testing.expect_eq(t, byte_at(dup, 3), 0, "terminated")

    size : usize = dup.count
    same :: im_strdupcpy(g, dup, &size, "ab")
    testing.expect(t, same.data == dup.data, "a text that fits goes in the same buffer")
    testing.expect_eq(t, size, 4, "whose size stays")
    testing.expect(t, bytes_text(same, 2) == "ab" && byte_at(same, 2) == 0, "the text and its zero")
    grown :: im_strdupcpy(g, same, &size, "abcdef")
    testing.expect_eq(t, size, 7, "a longer text, a new buffer of its size")
    testing.expect_eq(t, bytes_text(grown, 6), "abcdef", "holding it")
    testing.expect_eq(t, byte_at(grown, 6), 0, "terminated")
    no_size :: im_strdupcpy(g, grown, null, "xyz")
    testing.expect(t, no_size.data == grown.data, "without a size, the buffer's count is the size")
    free_array(no_size)

    data :: u32.[1, 2, 3]
    copy :: im_memdup(g, cast[rawptr](&data[0]), size_of(u32) * 3)
    testing.expect(t, copy != null, "a copy")
    testing.expect_eq(t, view_of(cast[ptr[u32]](copy), 3)[2], 3, "of the bytes")
    free_array(view_of(cast[ptr[mut u8]](copy), size_of(u32) * 3))
    return .Ok
}

finds_in_strings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, or_null(im_strchr_range("a,b", ',')), ",b", "the rest from the byte")
    testing.expect_eq(t, or_null(im_strchr_range("abc", 'z')), "<null>", "null for none")
    testing.expect_eq(t, im_streol_range("ab\ncd"), "\ncd", "the rest from the line's end")
    testing.expect_eq(t, im_streol_range("abc"), "", "the end without one")

    text :: "ab\ncd"
    testing.expect_eq(t, im_strbol(text[4..], text), "cd", "the line's start")
    testing.expect_eq(t, im_strbol(text[3..], text), "cd", "at a line's start already")
    testing.expect_eq(t, im_strbol(text[1..], text), text, "the first line starts the text")
    testing.expect_eq(t, im_strbol(text[0..], text), text, "at the text's start")

    testing.expect_eq(t, or_null(im_stristr("Hello World", "WORLD")), "World", "found without case")
    testing.expect_eq(t, or_null(im_stristr("aab", "ab")), "ab", "after a false start")
    testing.expect_eq(t, or_null(im_stristr("abc", "abcd")), "<null>", "a needle past the end")
    testing.expect_eq(t, or_null(im_stristr("abc", "")), "<null>", "an empty needle, as upstream's")
    testing.expect_eq(t, or_null(im_stristr("", "a")), "<null>", "an empty haystack")

    testing.expect_eq(t, im_str_skip_blank(" \t x "), "x ", "spaces and tabs skipped")
    testing.expect_eq(t, im_str_skip_blank("  "), "", "all blank")

    trimmed : u8[16]
    im_strncpy(trimmed, "  hi there \t", trimmed.count)
    im_str_trim_blanks(trimmed)
    testing.expect_eq(t, string_of_bytes(trimmed[0..<8]), "hi there", "blanks gone from both ends")
    testing.expect_eq(t, trimmed[8], 0, "terminated")
    blank : u8[4] = u8.[' ', ' ', 0, 0]
    im_str_trim_blanks(blank)
    testing.expect_eq(t, blank[0], 0, "all blank, nothing left")

    testing.expect_eq(t, im_strlen_w(u32.[65, 66, 0, 67]), 2, "up to the first 0")
    testing.expect_eq(t, im_strlen_w(u32.[65, 66]), 2, "or the end")

    testing.expect_eq(t, im_hash_skip_uncontributing_prefix("Label###id"), "id", "after ###")
    testing.expect_eq(t, im_hash_skip_uncontributing_prefix("a###b###c"), "c", "after the last one")
    testing.expect_eq(t, im_hash_skip_uncontributing_prefix("##x"), "##x", "## isn't ###")
    testing.expect_eq(t, im_hash_skip_uncontributing_prefix("plain"), "plain", "none")
    return .Ok
}

formats_into_the_temp_buffer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    testing.expect_eq(t, im_format_string_to_temp_buffer(g, "% items", 3), "3 items", "formatted")
    testing.expect_eq(t, im_format_string_to_temp_buffer(g, "%{.2}", 1.5), "1.50", "with options")
    label :: "not copied"
    shown :: im_format_string_to_temp_buffer(g, "%", label)
    testing.expect(t, shown.data == label.data, "\"%\" with a string gives the string back, as upstream's \"%s\"")

    small :: new_helpers_context(4)
    defer free_helpers_context(small)
    testing.expect_eq(t, im_format_string_to_temp_buffer(small, "abcdef%", 1), "abcd", "cut where it's full")
    return .Ok
}

// ImText*

/** Decode bytes with im_text_char_from_utf8, checking the character and the bytes taken. */
expect_decodes :: fn(t : ptr[mut testing.T], bytes : u8[], point : u32, taken : i32, message : string) {
    c : u32 = 0
    n :: im_text_char_from_utf8(&c, string_of_bytes(bytes))
    testing.expect_eq(t, c, point, message)
    testing.expect_eq(t, n, taken, message)
}

decodes_utf8_as_upstream_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    expect_decodes(t, u8.[0x41], 0x41, 1, "ASCII")
    expect_decodes(t, u8.[0xC3, 0xA9], 0xE9, 2, "two bytes")
    expect_decodes(t, u8.[0xE2, 0x82, 0xAC], 0x20AC, 3, "three bytes")
    expect_decodes(t, u8.[0xF0, 0x9F, 0x98, 0x80], 0x1F600, 4, "four bytes")
    expect_decodes(t, u8.[0x41, 0x42], 0x41, 1, "one character of several")
    expect_decodes(t, u8.[0x80, 0x41], IM_UNICODE_CODEPOINT_INVALID, 1, "a stray continuation byte takes 1")
    expect_decodes(t, u8.[0xC3], IM_UNICODE_CODEPOINT_INVALID, 1, "cut short: the bytes there")
    expect_decodes(t, u8.[0xE2, 0x82], IM_UNICODE_CODEPOINT_INVALID, 2, "cut short after 2")
    expect_decodes(t, u8.[0xC3, 0x41], IM_UNICODE_CODEPOINT_INVALID, 2, "a bad continuation")
    expect_decodes(t, u8.[0xC0, 0x80], IM_UNICODE_CODEPOINT_INVALID, 2, "overlong")
    expect_decodes(t, u8.[0xED, 0xA0, 0x80], IM_UNICODE_CODEPOINT_INVALID, 3, "a surrogate")
    expect_decodes(t, u8.[0xF4, 0x90, 0x80, 0x80], IM_UNICODE_CODEPOINT_INVALID, 4, "past U+10FFFF")
    expect_decodes(t, u8.[0xFF, 0x41], IM_UNICODE_CODEPOINT_INVALID, 1, "a byte that never starts one")
    expect_decodes(t, u8.[], 0, 1, "an empty text decodes a 0, taking 1")

    testing.expect_eq(t, im_text_count_utf8_bytes_from_char_str("é"), 2, "a character's bytes")
    testing.expect_eq(t, im_text_count_chars_from_utf8("héllo"), 5, "characters, not bytes")
    testing.expect_eq(t, im_text_count_chars_from_utf8(""), 0, "none")
    testing.expect_eq(t, im_text_count_chars_from_utf8(string_of_bytes(u8.[0x61, 0x80, 0x62])), 3, "an invalid one")
    testing.expect_eq(t, im_text_count_chars_from_utf8(string_of_bytes(u8.[0x61, 0, 0x62])), 1, "to a zero byte")

    out : u32[8]
    taken : usize = 0
    testing.expect_eq(t, im_text_str_from_utf8(out, "héllo", &taken), 5, "decoded")
    testing.expect(t, out[0] == 0x68 && out[1] == 0xE9 && out[4] == 0x6F && out[5] == 0, "into the buffer, terminated")
    testing.expect_eq(t, taken, 6, "every byte taken")
    small : u32[3]
    testing.expect_eq(t, im_text_str_from_utf8(small, "abcdef", &taken), 2, "as many as fit before the 0")
    testing.expect_eq(t, small[2], 0, "terminated")
    testing.expect_eq(t, taken, 2, "the bytes decoded")
    testing.expect_eq(t, im_text_str_from_utf8(out, ""), 0, "nothing")
    testing.expect_eq(t, out[0], 0, "but the 0")
    return .Ok
}

encodes_utf8_as_upstream_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    buf : u8[5]
    testing.expect_eq(t, im_text_char_to_utf8(&buf, 0xE9), 2, "two bytes")
    testing.expect(t, buf[0] == 0xC3 && buf[1] == 0xA9 && buf[2] == 0, "terminated")
    testing.expect_eq(t, im_text_char_to_utf8(&buf, 0x1F600), 4, "four bytes")
    testing.expect(t, buf[0] == 0xF0 && buf[3] == 0x80 && buf[4] == 0, "terminated")
    testing.expect_eq(t, im_text_char_to_utf8(&buf, 0xD800), 3, "a surrogate is encoded")
    testing.expect_eq(t, im_text_char_to_utf8(&buf, 0x110000), 0, "past U+10FFFF isn't")
    testing.expect_eq(t, buf[0], 0, "leaving only the 0")

    testing.expect_eq(t, im_text_count_utf8_bytes_from_char(0x7F), 1, "ASCII")
    testing.expect_eq(t, im_text_count_utf8_bytes_from_char(0x80), 2, "from U+80")
    testing.expect_eq(t, im_text_count_utf8_bytes_from_char(0x800), 3, "from U+800")
    testing.expect_eq(t, im_text_count_utf8_bytes_from_char(0x10000), 4, "from U+10000")
    testing.expect_eq(t, im_text_count_utf8_bytes_from_char(0x110000), 3, "past U+10FFFF, upstream's 3")

    chars :: u32.[0x68, 0xE9, 0x20AC, 0, 0x41]
    out : u8[16]
    testing.expect_eq(t, im_text_str_to_utf8(out, chars), 6, "to the 0")
    testing.expect_eq(t, string_of_bytes(out[0..<6]), "hé€", "encoded")
    testing.expect_eq(t, out[6], 0, "terminated")
    tight : u8[4]
    testing.expect_eq(t, im_text_str_to_utf8(tight, u32.[0x68, 0x20AC, 0x69]), 2, "what fits, skipping what doesn't")
    testing.expect(t, tight[0] == 'h' && tight[1] == 'i' && tight[2] == 0, "as upstream's")
    testing.expect_eq(t, im_text_count_utf8_bytes_from_str(chars), 6, "bytes to the 0")
    return .Ok
}

steps_through_utf8 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text :: "aé"
    testing.expect_eq(t, im_text_find_previous_utf8_codepoint(text, text[3..]), "é", "back over a character")
    testing.expect_eq(t, im_text_find_previous_utf8_codepoint(text, text[1..]), text, "back to the start")
    testing.expect_eq(t, im_text_find_previous_utf8_codepoint(text, text), text, "at the start")
    testing.expect_eq(t, im_text_find_valid_utf8_codepoint_end(text, text[2..]).count, 2, "inside é, back to it")
    testing.expect_eq(t, im_text_find_valid_utf8_codepoint_end(text, text[3..]).count, 0, "after é, as it is")
    testing.expect_eq(t, im_text_find_valid_utf8_codepoint_end(text, text).count, 3, "at the start")

    testing.expect_eq(t, im_text_count_lines("a\nb"), 2, "two lines")
    testing.expect_eq(t, im_text_count_lines("a\nb\n"), 2, "a trailing newline isn't another")
    testing.expect_eq(t, im_text_count_lines("\n"), 1, "one empty line")
    testing.expect_eq(t, im_text_count_lines(""), 0, "none")
    return .Ok
}

// Geometry

finds_closest_points #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    o :: f32.[0, 0]
    x :: f32.[10, 0]
    y :: f32.[0, 10]
    testing.expect_eq(t, im_line_closest_point(o, x, f32.[5, 5]), f32.[5, 0], "projected onto the segment")
    testing.expect_eq(t, im_line_closest_point(o, x, f32.[-3, 2]), o, "before its start")
    testing.expect_eq(t, im_line_closest_point(o, x, f32.[15, 1]), x, "past its end")

    testing.expect(t, im_triangle_contains_point(o, x, y, f32.[2, 2]), "inside")
    testing.expect(t, im_triangle_contains_point(o, y, x, f32.[2, 2]), "inside, wound the other way")
    testing.expect(t, !im_triangle_contains_point(o, x, y, f32.[8, 8]), "outside")

    u, v, w : f32
    im_triangle_barycentric_coords(o, x, y, f32.[2, 3], &u, &v, &w)
    expect_near(t, u, 0.5, "u")
    expect_near(t, v, 0.2, "v")
    expect_near(t, w, 0.3, "w")

    testing.expect_eq(t, im_triangle_closest_point(o, x, y, f32.[20, -5]), x, "the nearest corner")
    testing.expect_eq(t, im_triangle_closest_point(o, x, y, f32.[-4, 5]), f32.[0, 5], "the nearest edge")

    closest :: im_bezier_cubic_closest_point_casteljau(o, x, f32.[20, 0], f32.[30, 0], f32.[15, 5], 1.0)
    expect_near(t, closest.x, 15.0, "a straight curve's nearest point, x")
    expect_near(t, closest.y, 0.0, "and y")
    return .Ok
}

// Colors

converts_colors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    black :: im_col32(0, 0, 0, 255)
    testing.expect_eq(t, im_alpha_blend_colors(black, im_col32(255, 255, 255, 255)), 0xFFFFFFFF, "opaque over")
    testing.expect_eq(
        t,
        im_alpha_blend_colors(im_col32(10, 20, 30, 40), im_col32(255, 255, 255, 0)),
        im_col32(10, 20, 30, 255),
        "clear over, opaque"
    )
    testing.expect_eq(
        t,
        im_alpha_blend_colors(black, im_col32(200, 100, 0, 128)),
        im_col32(100, 50, 0, 255),
        "half over, truncated"
    )

    c :: color_convert_u32_to_float4(im_col32(255, 0, 51, 128))
    expect_near(t, c.r, 1.0, "red")
    expect_near(t, c.g, 0.0, "green")
    expect_near(t, c.b, 0.2, "blue")
    expect_near(t, c.a, 128.0 / 255.0, "alpha")
    testing.expect_eq(t, color_convert_float4_to_u32(c), im_col32(255, 0, 51, 128), "and back")

    h, s, v : f32
    color_convert_rgb_to_hsv(1, 0, 0, &h, &s, &v)
    expect_near(t, h, 0.0, "red's hue")
    expect_near(t, s, 1.0, "saturated")
    expect_near(t, v, 1.0, "bright")
    color_convert_rgb_to_hsv(0, 1, 0, &h, &s, &v)
    expect_near(t, h, 1.0 / 3.0, "green's hue")
    color_convert_rgb_to_hsv(0.5, 0.5, 0.5, &h, &s, &v)
    expect_near(t, s, 0.0, "gray isn't saturated")
    expect_near(t, v, 0.5, "its value")

    r, g, b : f32
    color_convert_hsv_to_rgb(0.5, 1, 1, &r, &g, &b)
    testing.expect(t, r == 0 && g == 1 && b == 1, "cyan")
    color_convert_hsv_to_rgb(1.0 / 6.0 * 5.5, 1, 1, &r, &g, &b)
    expect_near(t, r, 1.0, "a hue in the last sixth, red")
    expect_near(t, b, 0.5, "half blue")
    color_convert_hsv_to_rgb(1.25, 1, 1, &r, &g, &b)
    expect_near(t, g, 1.0, "a hue past 1 wraps: 0.25 is yellow-green")
    color_convert_hsv_to_rgb(0.7, 0, 0.25, &r, &g, &b)
    testing.expect(t, r == 0.25 && g == 0.25 && b == 0.25, "no saturation, gray")

    red :: color_hsv(0, 1, 1)
    testing.expect_eq(t, red.value, f32.[1, 0, 0, 1], "ImColor::HSV")
    set : ImColor
    color_set_hsv(&set, 0.5, 1, 1, 0.5)
    testing.expect_eq(t, set.value, f32.[0, 1, 1, 0.5], "ImColor::SetHSV")
    return .Ok
}

// Files

reads_and_writes_files #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    made_or_error :: os.make_temporary_file("imgui_helpers")
    made : os.TemporaryFile
    match made_or_error {
        case Ok(file) => made = file
        case Error(_) => return testing.skip(t, "no temporary file")
    }
    os.close(made.file)
    defer {
        os.delete_file(made.path)
        strings.free_string(made.path)
    }

    out :: testing.require_some(t, im_file_open(made.path, "wb"), "opened for writing")?
    bytes :: u8.[1, 2, 3, 4, 5, 6]
    testing.expect_eq(t, im_file_write(cast[rawptr](&bytes[0]), 2, 3, out), 3, "three items of two bytes")
    testing.expect(t, im_file_close(out), "closed")

    file :: testing.require_some(t, im_file_open(made.path, "rb"), "opened for reading")?
    testing.expect_eq(t, im_file_get_size(file), 6, "its size")
    back : u8[8]
    testing.expect_eq(t, im_file_read(cast[mut rawptr](&back[0]), 4, 2, file), 1, "one whole item of 4 of the 6 bytes")
    testing.expect(t, back[0] == 1 && back[5] == 6, "read")
    im_file_close(file)

    size : usize = 99
    data :: im_file_load_to_memory(g, made.path, "rb", &size, 2)
    testing.expect(t, data != null, "loaded")
    testing.expect_eq(t, size, 6, "its size, without the padding")
    loaded :: view_of(cast[ptr[mut u8]](data), size + 2)
    testing.expect(
        t,
        byte_at(loaded, 0) == 1 && byte_at(loaded, 5) == 6 && byte_at(loaded, 6) == 0 && byte_at(loaded, 7) == 0,
        "the bytes, then zeros"
    )
    free_array(loaded)

    testing.expect(t, im_file_open(made.path, "q") == null, "an unknown mode")
    missing :: im_file_load_to_memory(g, "no/such/file.bin", "rb", &size)
    testing.expect(t, missing == null, "a missing file")
    testing.expect_eq(t, size, 0, "has no size")
    return .Ok
}

// ImGuiStorage

stores_values_by_key #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    storage : ImGuiStorage
    storage_set_int(&storage, 5, 50)
    storage_set_int(&storage, 1, 10)
    storage_set_int(&storage, 3, 30)
    testing.expect_eq(t, storage.data.count, 3, "three pairs")
    testing.expect(t, key_at(&storage, 0) == 1 && key_at(&storage, 1) == 3 && key_at(&storage, 2) == 5, "sorted")
    testing.expect_eq(t, storage_get_int(&storage, 3), 30, "found")
    testing.expect_eq(t, storage_get_int(&storage, 4, -7), -7, "the default for a missing key")
    storage_set_int(&storage, 3, 31)
    testing.expect_eq(t, storage_get_int(&storage, 3), 31, "replaced")
    testing.expect_eq(t, storage.data.count, 3, "not added again")

    testing.expect_eq(t, im_lower_bound(storage.data, 0), 0, "before every key")
    testing.expect_eq(t, im_lower_bound(storage.data, 3), 1, "at its key")
    testing.expect_eq(t, im_lower_bound(storage.data, 4), 2, "between keys")
    testing.expect_eq(t, im_lower_bound(storage.data, 6), 3, "past every key")

    storage_set_float(&storage, 8, 2.5)
    testing.expect_eq(t, storage_get_float(&storage, 8), 2.5, "a float")
    testing.expect_eq(t, storage_get_float(&storage, 9, 1.5), 1.5, "its default")
    storage_set_bool(&storage, 9, true)
    testing.expect(t, storage_get_bool(&storage, 9), "a bool")
    testing.expect(t, storage_get_bool(&storage, 10, true), "its default")
    value :: new(i32)
    defer free(value)
    storage_set_void_ptr(&storage, 11, cast[rawptr](value))
    testing.expect(t, storage_get_void_ptr(&storage, 11) == cast[rawptr](value), "a pointer")
    testing.expect(t, storage_get_void_ptr(&storage, 12) == null, "null for none")

    ref :: storage_get_int_ref(&storage, 20, 200)
    testing.expect_eq(t, ref^, 200, "added with the default")
    ref^ = 201
    testing.expect_eq(t, storage_get_int(&storage, 20), 201, "written through")
    float_ref :: storage_get_float_ref(&storage, 8)
    testing.expect_eq(t, float_ref^, 2.5, "a float that's there")
    bool_ref :: storage_get_bool_ref(&storage, 21, true)
    testing.expect(t, bool_ref^, "a bool, added")
    pointer_ref :: storage_get_void_ptr_ref(&storage, 22)
    testing.expect(t, pointer_ref^ == null, "a pointer, added")

    storage_set_all_int(&storage, 0)
    testing.expect_eq(t, storage_get_int(&storage, 1, 9), 0, "every value set")
    storage_clear(g, &storage)
    testing.expect_eq(t, storage.data.count, 0, "cleared")

    array_add(&storage.data, ImGuiStoragePair.{key = 9, union_ = ImGuiStoragePairUnion.{val_i = 90}})
    array_add(&storage.data, ImGuiStoragePair.{key = 2, union_ = ImGuiStoragePairUnion.{val_i = 20}})
    array_add(&storage.data, ImGuiStoragePair.{key = 0xFFFFFFFF, union_ = ImGuiStoragePairUnion.{val_i = 1}})
    array_add(&storage.data, ImGuiStoragePair.{key = 4, union_ = ImGuiStoragePairUnion.{val_i = 40}})
    storage_build_sort_by_key(&storage)
    testing.expect(
        t,
        key_at(&storage, 0) == 2 && key_at(&storage, 1) == 4 && key_at(&storage, 3) == 0xFFFFFFFF,
        "sorted unsigned"
    )
    testing.expect_eq(t, storage_get_int(&storage, 9), 90, "found after sorting")
    storage_clear(g, &storage)
    return .Ok
}

// ImGuiTextFilter

filters_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)

    filter := make_text_filter("aaa bbb -ccc")
    defer array_free(&filter.items)
    testing.expect(t, text_filter_is_active(&filter), "active")
    testing.expect_eq(t, filter.items.count, 3, "three words")
    testing.expect_eq(t, filter.count_exclude, 1, "one excluding")
    testing.expect(t, filter.items.count == 3 && filter.items[1].count_include == 2, "a sequence of two")
    testing.expect(t, text_filter_pass_filter(&filter, "xx aaa yy bbb"), "both words")
    testing.expect(t, text_filter_pass_filter(&filter, "AAA BBB"), "without case")
    testing.expect(t, !text_filter_pass_filter(&filter, "aaa"), "only one of them")
    testing.expect(t, !text_filter_pass_filter(&filter, "aaa bbb ccc"), "an excluded word")
    testing.expect(t, !text_filter_pass_filter(&filter, ""), "nothing")

    either := make_text_filter("aaa,bbb")
    defer array_free(&either.items)
    testing.expect(t, text_filter_pass_filter(&either, "bbb"), "a comma is or")
    testing.expect(t, text_filter_pass_filter(&either, "aaa"), "either")
    testing.expect(t, !text_filter_pass_filter(&either, "xxx"), "neither")

    excluding := make_text_filter("-ccc")
    defer array_free(&excluding.items)
    testing.expect(t, text_filter_pass_filter(&excluding, "xxx"), "only excluding, the rest pass")
    testing.expect(t, !text_filter_pass_filter(&excluding, "a ccc"), "but not what's excluded")

    quoted := make_text_filter("\"hello world\",foo")
    defer array_free(&quoted.items)
    testing.expect_eq(t, quoted.items.count, 2, "a quoted word keeps its space")
    testing.expect(t, text_filter_pass_filter(&quoted, "say hello world"), "the quoted words together")
    testing.expect(t, !text_filter_pass_filter(&quoted, "hello"), "not one of them")
    testing.expect(t, text_filter_pass_filter(&quoted, "foo"), "or the other")

    mixed := make_text_filter("  aaa -bbb ccc ,, ddd")
    defer array_free(&mixed.items)
    testing.expect_eq(t, mixed.items.count, 4, "blank and empty words dropped")
    testing.expect(t, text_filter_pass_filter(&mixed, "aaa ccc"), "the first sequence, after the exclusion moved it")
    testing.expect(t, text_filter_pass_filter(&mixed, "ddd"), "the second")
    testing.expect(t, !text_filter_pass_filter(&mixed, "aaa ccc bbb"), "excluded")

    empty := make_text_filter()
    testing.expect(t, !text_filter_is_active(&empty), "no words")
    testing.expect(t, text_filter_pass_filter(&empty, "anything"), "everything passes")

    text_filter_clear(g, &filter)
    testing.expect(t, !text_filter_is_active(&filter), "cleared")
    testing.expect(t, text_filter_pass_filter(&filter, "ccc"), "so everything passes")

    long : u8[300]
    for &c in long {
        c^ = 'x'
    }
    cut := make_text_filter(string_of_bytes(long))
    defer array_free(&cut.items)
    testing.expect(t, cut.items.count == 1 && cut.items[0].len == 255, "a filter is cut to its buffer")
    return .Ok
}

// ImGuiTextBuffer and ImGuiTextIndex

/** A text buffer's byte, its terminator included; -1 past its end. */
buffer_byte :: fn(buf : ptr[ImGuiTextBuffer], at : usize) -> i32 {
    return if at < buf.buf.count { cast[i32](buf.buf[at]) } else { -1 }
}

buffers_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    buf : ImGuiTextBuffer
    testing.expect_eq(t, text_buffer_begin(&buf), "", "empty at first")
    testing.expect(t, text_buffer_empty(&buf), "empty")
    testing.expect_eq(t, text_buffer_size(&buf), 0, "size 0")

    text_buffer_append(&buf, "abc")
    text_buffer_append(&buf, "def")
    testing.expect_eq(t, text_buffer_begin(&buf), "abcdef", "appended")
    testing.expect_eq(t, text_buffer_c_str(&buf), "abcdef", "c_str")
    testing.expect_eq(t, text_buffer_size(&buf), 6, "its size")
    testing.expect_eq(t, buf.buf.count, 7, "and a terminator")
    testing.expect_eq(t, buffer_byte(&buf, 6), 0, "zero")
    testing.expect_eq(t, text_buffer_end(&buf).count, 0, "end is the empty rest")
    testing.expect(t, !text_buffer_empty(&buf), "not empty")

    text_buffer_appendf(&buf, " % + %", 1, 2)
    testing.expect_eq(t, text_buffer_begin(&buf), "abcdef 1 + 2", "formatted")
    testing.expect_eq(t, buffer_byte(&buf, buf.buf.count - 1), 0, "terminated")
    long :: "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789"
    text_buffer_appendf(&buf, "[%]", long)
    testing.expect_eq(t, text_buffer_size(&buf), 12 + 102, "grown to fit")
    testing.expect(t, strings.starts_with(text_buffer_begin(&buf), "abcdef 1 + 2[012"), "with the text")
    text_buffer_appendf(&buf, "")
    testing.expect_eq(t, text_buffer_size(&buf), 114, "nothing appended")

    fresh : ImGuiTextBuffer
    text_buffer_appendf(&fresh, "%", 42)
    testing.expect_eq(t, text_buffer_begin(&fresh), "42", "formatted into an empty one")
    text_buffer_clear(g, &fresh)

    text_buffer_resize(g, &buf, 3)
    testing.expect_eq(t, text_buffer_begin(&buf), "abc", "cut")
    text_buffer_resize(g, &buf, 5)
    testing.expect_eq(t, text_buffer_size(&buf), 5, "grown")
    testing.expect(t, buffer_byte(&buf, 3) == 0 && buffer_byte(&buf, 5) == 0, "with zeros")
    text_buffer_resize(g, &buf, 0)
    testing.expect(t, text_buffer_empty(&buf), "emptied")
    testing.expect_eq(t, buf.buf.count, 0, "without a terminator")
    text_buffer_reserve(g, &buf, 100)
    text_buffer_append(&buf, "x")
    testing.expect_eq(t, text_buffer_begin(&buf), "x", "after reserving")
    text_buffer_clear(g, &buf)
    testing.expect(t, text_buffer_empty(&buf), "cleared")
    return .Ok
}

indexes_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    index : ImGuiTextIndex
    base :: "ab\ncd\nef"
    text_index_append(&index, base, 0, 6)
    testing.expect_eq(t, text_index_size(&index), 2, "two lines")
    testing.expect_eq(t, index.end_offset, 6, "to the end")
    testing.expect_eq(t, text_index_get_line_begin(&index, base, 1), "cd\nef", "the second line's start")
    testing.expect_eq(t, text_index_get_line_end(&index, base, 0), "\ncd\nef", "the first line's end")
    text_index_append(&index, base, 6, 8)
    testing.expect_eq(t, text_index_size(&index), 3, "a third, after the trailing newline")
    testing.expect_eq(t, text_index_get_line_begin(&index, base, 2), "ef", "its start")
    testing.expect_eq(t, text_index_get_line_end(&index, base, 2), "", "its end, the text's")
    text_index_append(&index, base, 8, 8)
    testing.expect_eq(t, text_index_size(&index), 3, "nothing new")
    text_index_clear(g, &index)
    testing.expect_eq(t, text_index_size(&index), 0, "cleared")
    testing.expect_eq(t, text_index_get_line_begin(&index, base, 0), base, "an empty index starts at 0")
    return .Ok
}

// Localization

/** Entries to register, a key given twice. */
TEST_LOCALIZATION_ENTRIES :: ImGuiLocEntry.[
    ImGuiLocEntry.{key = .TableReset, text = "Reset"},
    ImGuiLocEntry.{key = .CopyLink, text = "Copy"},
    ImGuiLocEntry.{key = .TableReset, text = "Reset all"}
]

localizes_messages #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    testing.expect_eq(t, localize_get_msg(g, .TableReset), "*Missing Text*", "none registered")
    localize_register_entries(g, TEST_LOCALIZATION_ENTRIES)
    testing.expect_eq(t, localize_get_msg(g, .TableReset), "Reset all", "the last given")
    testing.expect_eq(t, localize_get_msg(g, .CopyLink), "Copy", "another")
    testing.expect_eq(t, localize_get_msg(g, .VersionStr), "*Missing Text*", "still none")
    return .Ok
}

// Formats

parses_hemera_formats #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, im_parse_format_find_start("value: %{.3} units"), "%{.3} units", "the placeholder")
    testing.expect_eq(t, im_parse_format_find_start("100%% done"), "", "%% isn't one")
    testing.expect_eq(t, im_parse_format_find_start("%% then %"), "%", "after %%")
    testing.expect_eq(t, im_parse_format_find_start("no format"), "", "none")

    testing.expect_eq(t, im_parse_format_find_end("%{.3} units"), " units", "past the options")
    testing.expect_eq(t, im_parse_format_find_end("%2 x"), " x", "past a value's number")
    testing.expect_eq(t, im_parse_format_find_end("%2{x}y"), "y", "past both")
    testing.expect_eq(t, im_parse_format_find_end("% x"), " x", "a plain one")
    testing.expect_eq(t, im_parse_format_find_end("%"), "", "at the end")
    testing.expect_eq(t, im_parse_format_find_end("abc"), "abc", "not a placeholder")
    testing.expect_eq(t, im_parse_format_find_end("%{.3"), "", "unclosed options run to the end")

    buf : u8[32]
    testing.expect_eq(t, im_parse_format_trim_decorations("hello %{.3}", buf), "%{.3}", "leading text dropped")
    testing.expect_eq(t, buf[0], 0, "without copying")
    trimmed :: im_parse_format_trim_decorations("%{.3} hello", buf)
    testing.expect_eq(t, trimmed, "%{.3}", "trailing text dropped")
    testing.expect(t, trimmed.data == cast[ptr[u8]](&buf[0]), "into the buffer")
    testing.expect_eq(t, buf[5], 0, "terminated")
    testing.expect_eq(t, im_parse_format_trim_decorations("blah blah", buf), "", "no placeholder")
    tiny : u8[3]
    testing.expect_eq(t, im_parse_format_trim_decorations("%{.3} x", tiny), "%{", "cut to the buffer")

    testing.expect_eq(t, im_parse_format_sanitize_for_printing("%{08.3x} x", buf), "%{08.3x}", "the placeholder alone")
    testing.expect_eq(t, im_parse_format_sanitize_for_scanning("%{+08.3x}", buf), "%{x}", "only the kind kept")
    testing.expect_eq(t, buf[4], 0, "terminated")
    testing.expect_eq(t, im_parse_format_sanitize_for_scanning("%{.3}", buf), "%", "no kind")
    testing.expect_eq(t, im_parse_format_sanitize_for_scanning("%", buf), "%", "plain")
    testing.expect_eq(t, im_parse_format_sanitize_for_scanning("%2{X}", buf), "%{X}", "the number dropped")

    testing.expect_eq(t, im_parse_format_precision("%{.3}", 6), 3, "a precision")
    testing.expect_eq(t, im_parse_format_precision("%", 6), 6, "none, the default")
    testing.expect_eq(t, im_parse_format_precision("%.3", 6), 6, "\".3\" after a plain one is text")
    testing.expect_eq(t, im_parse_format_precision("x %{>8.2} y", 6), 2, "after an alignment and width")
    testing.expect_eq(t, im_parse_format_precision("%{0>8.4}", 1), 4, "after a fill")
    testing.expect_eq(t, im_parse_format_precision("%{.>8}", 7), 7, "a '.' fill isn't a precision")
    testing.expect_eq(t, im_parse_format_precision("%{+#08.5x}", 0), 5, "after the flags")
    testing.expect_eq(t, im_parse_format_precision("%{.100}", 3), 3, "out of range, the default")
    testing.expect_eq(t, im_parse_format_precision("none", 5), 5, "no placeholder, the default")
    testing.expect_eq(t, im_parse_format_precision("%2{.1}", 5), 1, "after a value's number")

    i : i32 = 0
    testing.expect_eq(t, im_atoi(("-42abc"), &i), "abc", "the rest")
    testing.expect_eq(t, i, -42, "negative")
    testing.expect_eq(t, im_atoi(("+7"), &i), "", "all of it")
    testing.expect_eq(t, i, 7, "a plus")
    testing.expect_eq(t, im_atoi(("x1"), &i), "x1", "no digits")
    testing.expect_eq(t, i, 0, "0")
    small : u8 = 0
    im_atoi(("300"), &small)
    testing.expect_eq(t, small, 44, "wrapping, as upstream's")
    big : i64 = 0
    im_atoi(("-9000000000"), &big)
    testing.expect_eq(t, big, -9000000000, "64 bits")
    return .Ok
}

// internal.hsc's inline helpers

computes_as_upstream_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, im_trunc(-1.5), -1.0, "toward zero")
    testing.expect_eq(t, im_floor(-1.5), -2.0, "down")
    testing.expect_eq(t, im_mod(5.5, 2.0), 1.5, "a float remainder")
    testing.expect_eq(t, im_mod(-7, 3), -1, "an integer one, C's")
    testing.expect_eq(t, im_sign(-3.0), -1.0, "a sign")
    testing.expect_eq(t, im_sign(0), 0, "none")
    testing.expect(t, im_is_power_of_two(64), "64")
    testing.expect(t, !im_is_power_of_two(0), "not 0")
    testing.expect(t, im_is_power_of_two(cast[u64](1) << 40), "64 bits")
    testing.expect_eq(t, im_upper_power_of_two(33), 64, "the next power")
    testing.expect_eq(t, im_upper_power_of_two(64), 64, "already one")
    testing.expect_eq(t, im_count_set_bits(0xF0F0), 8, "bits")
    testing.expect_eq(t, im_add_clamp_overflow(cast[i8](120), 10, -128, 127), 127, "clamped up")
    testing.expect_eq(t, im_sub_clamp_overflow(cast[i8](-120), 10, -128, 127), -128, "clamped down")
    testing.expect_eq(t, im_linear_remap_clamp(0, 10, 0, 100, 5), 50.0, "remapped")
    testing.expect_eq(t, im_linear_remap_clamp(0, 10, 0, 100, 20), 100.0, "clamped")
    testing.expect_eq(t, im_memalign(5, 4), 8, "aligned up")
    testing.expect_eq(t, im_memalign(8, 4), 8, "already aligned")
    testing.expect(t, im_char_is_xdigit_a('f') && im_char_is_xdigit_a('F') && im_char_is_xdigit_a('9'), "hex digits")
    testing.expect(t, !im_char_is_xdigit_a('g'), "not g")
    testing.expect_eq(t, im_to_upper('a'), 'A', "upper-cased")
    testing.expect(t, im_char_is_blank_w(0x3000), "an ideographic space is blank")
    testing.expect(t, !im_char_is_blank_w(0x78), "x isn't")

    r := ImRect.{min = f32.[0, 0], max = f32.[10, 20]}
    testing.expect_eq(t, rect_get_center(&r), f32.[5, 10], "the center")
    testing.expect_eq(t, rect_get_area(&r), 200.0, "the area")
    rect_expand(&r, 1)
    testing.expect_eq(t, r.min, f32.[-1, -1], "expanded")
    rect_add(&r, f32.[30, -5])
    testing.expect(t, r.max.x == 30 && r.min.y == -5, "grown to a point")
    testing.expect(t, rect_contains(r, f32.[0, 0]), "contains")
    return .Ok
}

/** Ascending i32s, for im_qsort. */
compare_i32 :: fn(a : rawptr, b : rawptr) -> i32 {
    x :: cast[ptr[i32]](a)^
    y :: cast[ptr[i32]](b)^
    return if x < y { -1 } else if x > y { 1 } else { 0 }
}

sorts_with_qsort #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    values : i32[9] = i32.[5, -2, 9, 0, 5, 7, -8, 1, 3]
    im_qsort(cast[mut rawptr](&values[0]), values.count, size_of(i32), compare_i32)
    testing.expect_eq(t, values, i32.[-8, -2, 0, 1, 3, 5, 5, 7, 9], "sorted")
    one : i32[1] = i32.[4]
    im_qsort(cast[mut rawptr](&one[0]), 1, size_of(i32), compare_i32)
    testing.expect_eq(t, one[0], 4, "one element")
    return .Ok
}

/*
 * Hemera: a generic struct whose arguments are all values can't be named with a literal first, `ImBitArray[70, 0]`
 * (E3012, read as an array of 70); a named constant first works.
 */
TEST_BIT_COUNT :: 70
TEST_SMALL_BIT_COUNT :: 10

keeps_bits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, im_bit_array_get_storage_size_in_bytes(33), 8, "whole words")
    bits : ImBitArray[TEST_BIT_COUNT, 0]
    bit_array_set_bit(&bits, 0)
    bit_array_set_bit(&bits, 69)
    testing.expect(t, bit_array_test_bit(&bits, 0) && bit_array_test_bit(&bits, 69), "set")
    testing.expect(t, !bit_array_test_bit(&bits, 1), "not set")
    bit_array_clear_bit(&bits, 69)
    testing.expect(t, !bit_array_test_bit(&bits, 69), "cleared")
    bit_array_set_bit_range(&bits, 3, 40)
    testing.expect(
        t,
        bit_array_test_bit(&bits, 3) && bit_array_test_bit(&bits, 31) && bit_array_test_bit(&bits, 39),
        "a range across words"
    )
    testing.expect(t, !bit_array_test_bit(&bits, 2) && !bit_array_test_bit(&bits, 40), "and not past it")
    bit_array_clear_all_bits(&bits)
    testing.expect(t, !bit_array_test_bit(&bits, 0) && !bit_array_test_bit(&bits, 3), "all cleared")
    bit_array_set_all_bits(&bits)
    testing.expect(t, bit_array_test_bit(&bits, 50), "all set")

    offset : ImBitArray[TEST_SMALL_BIT_COUNT, 5]
    bit_array_set_bit(&offset, -5)
    testing.expect(t, im_bit_array_test_bit(offset.data, 0), "an offset moves the bits")

    words : u32[2]
    im_bit_array_set_bit_range(words, 30, 34)
    testing.expect_eq(t, words[0], 0xC0000000, "the first word's top bits")
    testing.expect_eq(t, words[1], 0x3, "the second's bottom ones")

    g :: new_helpers_context()
    defer free_helpers_context(g)
    vector : ImBitVector
    bit_vector_create(&vector, 100)
    testing.expect_eq(t, vector.storage.count, 4, "words for 100 bits")
    bit_vector_set_bit(&vector, 99)
    testing.expect(t, bit_vector_test_bit(&vector, 99), "set")
    bit_vector_clear_bit(&vector, 99)
    testing.expect(t, !bit_vector_test_bit(&vector, 99), "cleared")
    bit_vector_clear(g, &vector)
    testing.expect_eq(t, vector.storage.count, 0, "freed")
    return .Ok
}

PoolItem :: struct {
    value : i32,
    other : i32 = 7,
}

pools_items_by_key #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    pool : ImPool[PoolItem]
    a :: pool_get_or_add_by_key(&pool, 10)
    a.value = 100
    testing.expect_eq(t, a.other, 7, "a new item has its defaults")
    again :: pool_get_or_add_by_key(&pool, 10)
    testing.expect_eq(t, again.value, 100, "the same item again")
    found :: testing.require_some(t, pool_get_by_key(&pool, 10), "found by key")?
    testing.expect_eq(t, found.value, 100, "found by key")
    testing.expect(t, pool_get_by_key(&pool, 11) == null, "not another key")
    b :: pool_get_or_add_by_key(&pool, 20)
    b.value = 200
    testing.expect_eq(t, pool_get_alive_count(&pool), 2, "two alive")
    testing.expect_eq(t, pool_get_index(&pool, pool_get_by_index(&pool, 1)), 1, "an item's index")

    pool_remove(&pool, 10, pool_get_by_index(&pool, 0))
    testing.expect_eq(t, pool_get_alive_count(&pool), 1, "one removed")
    testing.expect(t, pool_get_by_key(&pool, 10) == null, "not found")
    c :: pool_get_or_add_by_key(&pool, 30)
    testing.expect_eq(t, pool_get_index(&pool, c), 0, "a removed item's slot reused")
    testing.expect_eq(t, pool_get_buf_size(&pool), 2, "without growing")
    testing.expect_eq(t, c.value, 0, "given its defaults")

    alive : i32 = 0
    for n in 0..<pool_get_map_size(&pool) {
        if pool_try_get_map_data(&pool, n) != null {
            alive += 1
        }
    }
    testing.expect_eq(t, alive, 2, "iterated by the map, skipping the removed key")
    pool_reserve(&pool, 16)
    pool_clear(g, &pool)
    testing.expect_eq(t, pool_get_buf_size(&pool), 0, "cleared")
    return .Ok
}

ChunkItem :: struct {
    id : u32,
    size : u8,
}

streams_chunks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    stream : ImChunkStream[ChunkItem]
    testing.expect(t, chunk_stream_begin(&stream) == null, "nothing to begin with")
    testing.expect(t, chunk_stream_empty(&stream), "empty")
    for i in 0..<3 {
        item :: chunk_stream_alloc_chunk(&stream, size_of(ChunkItem) + cast[usize](i))
        item.id = cast[u32](i + 1)
    }
    testing.expect_eq(t, chunk_stream_size(&stream), 12 + 16 + 16, "sizes aligned to 4 with their headers")
    first :: testing.require_some(t, chunk_stream_begin(&stream), "a first chunk")?
    testing.expect_eq(t, chunk_stream_offset_from_ptr(&stream, first), 4, "after its header")
    testing.expect_eq(t, chunk_stream_chunk_size(&stream, first), 12, "its size")
    seen : u32 = 0
    at := chunk_stream_begin(&stream)
    loop {
        match at {
            case Some(item) => {
                seen = seen * 10 + item.id
                at = chunk_stream_next_chunk(&stream, item)
            }
            case None => break
        }
    }
    while true
    testing.expect_eq(t, seen, 123, "in order")
    other : ImChunkStream[ChunkItem]
    chunk_stream_swap(&stream, &other)
    testing.expect(t, chunk_stream_empty(&stream) && !chunk_stream_empty(&other), "swapped")
    chunk_stream_clear(g, &other)
    return .Ok
}

keeps_stable_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    items : ImStableVector[i32, 4]
    zero : i32 = 0
    first :: stable_vector_push_back(&items, &zero)
    for i in 1..<10 {
        value : i32 = cast[i32](i) * 10
        stable_vector_push_back(&items, &value)
    }
    testing.expect_eq(t, items.size, 10, "ten")
    testing.expect_eq(t, items.capacity, 12, "in blocks of 4")
    testing.expect(t, stable_vector_at(&items, 0) == first, "the first item never moved")
    testing.expect_eq(t, stable_vector_at(&items, 9)^, 90, "the last")
    stable_vector_resize(&items, 13)
    testing.expect_eq(t, items.capacity, 16, "resized up a block")
    stable_vector_clear(g, &items)
    testing.expect(t, items.size == 0 && items.blocks.count == 0, "freed")
    return .Ok
}

allocates_spans #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    spans : ImSpanAllocator[3]
    span_allocator_reserve(&spans, 0, 10, 4)
    span_allocator_reserve(&spans, 1, 8, 8)
    span_allocator_reserve(&spans, 2, 3, 1)
    testing.expect_eq(t, span_allocator_get_arena_size_in_bytes(&spans), 27, "each aligned")
    arena, error :: new_array(u64, 4)
    testing.require(t, error == null && arena.count == 4, "an arena")?
    defer free_array(arena)
    span_allocator_set_arena_base_ptr(&spans, cast[mut rawptr](&arena[0]))
    testing.expect_eq(
        t,
        cast[usize](span_allocator_get_span_ptr_begin(&spans, 1)) - cast[usize](&arena[0]),
        16,
        "the second at 16"
    )
    words : mut i32[]
    span_allocator_get_span[3, i32](&spans, 1, &words)
    testing.expect_eq(t, words.count, 2, "two i32s in 8 bytes")
    for &word in words {
        word^ = 5
    }
    testing.expect_eq(t, view_of(cast[ptr[i32]](cast[rawptr](&arena[2])), 2)[1], 5, "in the arena")
    return .Ok
}

packs_dates #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    date := make_packed_date(20240315)
    testing.expect(t, packed_date_is_valid(&date), "valid")
    testing.expect_eq(t, packed_date_unpack(&date), 20240315, "unpacked")
    packed_date_subtract_months(&date, 3)
    testing.expect_eq(t, packed_date_unpack(&date), 20231215, "across a year")
    packed_date_subtract_months(&date, 0)
    testing.expect_eq(t, packed_date_unpack(&date), 20231215, "none")
    zero : ImGuiPackedDate
    testing.expect(t, !packed_date_is_valid(&zero), "zero isn't valid")
    testing.expect_eq(t, packed_date_unpack(&zero), 0, "and unpacks to 0")
    return .Ok
}
