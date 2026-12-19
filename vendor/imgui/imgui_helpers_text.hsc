package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (ImText* functions)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_TEXT_PORTED :: false

// [SECTION] MISC HELPERS/UTILITIES (ImText* functions)

/*
 * Convert UTF-8 to 32-bit character, process single character input.
 * A nearly-branchless UTF-8 decoder, based on work of Christopher Wellons (https://github.com/skeeto/branchless-utf8).
 * We handle UTF-8 decoding error by skipping forward.
 */
/** read one character. return input UTF-8 bytes count */
im_text_char_from_utf8 :: fn(out_char : ptr[mut u32], in_text : string) -> i32 {
    not_ported("ImTextCharFromUtf8 isn't ported")
}

/** return input UTF-8 bytes count */
// Upstream's default, not translated: in_remaining = NULL
im_text_str_from_utf8 :: fn(
    out_buf : ptr[mut u32],
    out_buf_size : i32,
    in_text : string,
    in_remaining : string[]
) -> i32 {
    not_ported("ImTextStrFromUtf8 isn't ported")
}

/** return number of UTF-8 code-points (NOT bytes count) */
im_text_count_chars_from_utf8 :: fn(in_text : string) -> i32 {
    not_ported("ImTextCountCharsFromUtf8 isn't ported")
}

// Based on stb_to_utf8() from github.com/nothings/stb/
im_text_char_to_utf8_inline :: fn(buf : u8[], c : u32) -> i32 {
    not_ported("ImTextCharToUtf8_inline isn't ported")
}

/** return output UTF-8 bytes count */
im_text_char_to_utf8 :: fn(out_buf : ptr[mut u8[5]], c : u32) -> i32 {
    not_ported("ImTextCharToUtf8 isn't ported")
}

// Not optimal but we very rarely use this function.
/** return number of bytes to express one char in UTF-8 */
im_text_count_utf8_bytes_from_char_str :: fn(in_text : string) -> i32 {
    not_ported("ImTextCountUtf8BytesFromChar isn't ported")
}

im_text_count_utf8_bytes_from_char :: fn(c : u32) -> i32 {
    not_ported("ImTextCountUtf8BytesFromChar isn't ported")
}

/** return output UTF-8 bytes count */
im_text_str_to_utf8 :: fn(out_buf : u8[], in_text : ptr[u32], in_text_end : ptr[u32]) -> i32 {
    not_ported("ImTextStrToUtf8 isn't ported")
}

/** return number of bytes to express string in UTF-8 */
im_text_count_utf8_bytes_from_str :: fn(in_text : ptr[u32], in_text_end : ptr[u32]) -> i32 {
    not_ported("ImTextCountUtf8BytesFromStr isn't ported")
}

/** return previous UTF-8 code-point. */
im_text_find_previous_utf8_codepoint :: fn(in_text_start : string, in_p : string) -> string {
    not_ported("ImTextFindPreviousUtf8Codepoint isn't ported")
}

/** return previous UTF-8 code-point if 'in_p' is not the end of a valid one. */
im_text_find_valid_utf8_codepoint_end :: fn(in_text_start : string, in_p : string) -> string {
    not_ported("ImTextFindValidUtf8CodepointEnd isn't ported")
}

/** return number of lines taken by text. trailing carriage return doesn't count as an extra line. */
im_text_count_lines :: fn(in_text : string) -> i32 {
    not_ported("ImTextCountLines isn't ported")
}
