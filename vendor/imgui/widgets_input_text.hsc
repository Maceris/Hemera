package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: InputText, InputTextMultiline, InputTextWithHint.
 *
 * A text's positions are byte offsets into it, as stb_textedit's are, and where upstream hands a pointer into a text
 * along, the port gives the text and an offset (README, Writing the Code). ImGuiInputTextState.text_src is a view of
 * text_a, which a read-only field's text is copied into while it's active (input_text_ex says why).
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_INPUT_TEXT_PORTED :: true

// [SECTION] Widgets: InputText, InputTextMultiline, InputTextWithHint

/*
 * - imstb_textedit.h include
 * - InputText()
 * - InputTextWithHint()
 * - InputTextMultiline()
 * - InputTextEx() [Internal]
 * - DebugNodeInputTextState() [Internal]
 */

/*
 * If you want to use InputText() with std::string or any custom dynamic string type, use the wrapper in
 * misc/cpp/imgui_stdlib.h/.cpp!
 */
/**
 * InputText: a single-line text field editing buf.
 *
 * @param buf The text, zero-terminated, edited in place; its count is upstream's buf_size, the terminator included.
 * @param callback Called for the ImGuiInputTextFlags_Callback* flags set; null for none.
 * @param user_data Handed to callback as ImGuiInputTextCallbackData.user_data.
 * @return Whether the text was changed (or, with ImGuiInputTextFlags_EnterReturnsTrue, validated) this frame.
 */
input_text :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    buf : mut u8[],
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    assert((flags & ImGuiInputTextFlags_Multiline) == 0, "InputText: call input_text_multiline()")
    return input_text_ex(g, label, null, buf, f32.[0, 0], flags, callback, user_data)
}

/**
 * InputTextMultiline: a text field of several lines editing buf, in a child window.
 *
 * @param buf As input_text's.
 * @param size The frame's size, as calc_item_size reads it: 0 for the default (8 lines high).
 * @return As input_text's.
 */
input_text_multiline :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    buf : mut u8[],
    size : ImVec2 = f32.[0, 0],
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    return input_text_ex(g, label, null, buf, size, flags | ImGuiInputTextFlags_Multiline, callback, user_data)
}

/**
 * InputTextWithHint: input_text, showing hint in its place while the text is empty.
 *
 * @param hint Shown greyed while buf is empty.
 * @return As input_text's.
 */
input_text_with_hint :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    hint : string,
    buf : mut u8[],
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    // call InputTextMultiline() or  InputTextEx() manually if you need multi-line + hint.
    assert((flags & ImGuiInputTextFlags_Multiline) == 0, "InputTextWithHint: call input_text_multiline()")
    return input_text_ex(g, label, hint, buf, f32.[0, 0], flags, callback, user_data)
}

/**
 * InputTextCalcTextSize: how big text is in the current font, wrapped at the input text state's wrap width.
 *
 * @param text The text from upstream's text_begin to its text_end, which wrapping looks ahead in.
 * @param text_end_display The offset in text to measure up to, at most text.count.
 * @param out_remaining Set to the offset in text measuring stopped at; null for none.
 * @param out_offset Set to where text after it would start, from text's top left; null for none.
 * @return The width of the widest line and the height of the lines, in pixels.
 */
input_text_calc_text_size :: fn(
    g : ptr[mut ImGuiContext],
    text : string,
    text_end_display : usize,
    out_remaining : ptr[mut usize]?,
    out_offset : ptr[mut ImVec2]?,
    flags : ImDrawTextFlags
) -> ImVec2 {
    obj :: &g.input_text_state
    assert(text_end_display <= text.count, "InputTextCalcTextSize: the end shown is past the text")
    return im_font_calc_text_size_ex(
        input_text_font(g),
        g.font_size,
        FLT_MAX,
        obj.wrap_width,
        text,
        text_end_display,
        out_remaining,
        out_offset,
        flags
    )
}

/** g.font, which upstream trusts is set inside a frame: its being null is a fault in the caller. The port's own. */
input_text_font :: fn(g : ptr[ImGuiContext]) -> ptr[mut ImFont] {
    return g.font or_else compute[ptr[mut ImFont]] {
            assert(false, "InputText: no current font, outside a frame")
            intrinsics.trap()
        }
}

/** g.font_baked, as input_text_font reads g.font. The port's own. */
input_text_font_baked :: fn(g : ptr[ImGuiContext]) -> ptr[mut ImFontBaked] {
    return g.font_baked or_else compute[ptr[mut ImFontBaked]] {
            assert(false, "InputText: no baked font, outside a frame")
            intrinsics.trap()
        }
}

/**
 * The state's text: text_src's first text_len bytes, upstream's TextSrc to TextSrc + TextLen. The port's own.
 *
 * @return A view of text_src, good until text_a is resized.
 */
input_text_state_text :: fn(obj : ptr[ImGuiInputTextState]) -> string {
    return obj.text_src[0..<min(cast[usize](max(obj.text_len, 0)), obj.text_src.count)]
}

/**
 * ImStrlen on a buffer the user edits: the bytes before its first zero, all of them when it has none. The port's own.
 */
input_text_buf_strlen :: fn(buf : u8[]) -> i32 {
    for c, i in buf {
        if c == 0 {
            return cast[i32](i)
        }
    }
    return cast[i32](buf.count)
}

/**
 * A text up to its first zero byte, as C reads a zero-terminated string; all of it when it has none. The port's own.
 */
input_text_cstr :: fn(text : string) -> string {
    n :: input_text_buf_strlen(string_bytes(text))
    return text[0..<min(cast[usize](n), text.count)]
}

/**
 * The bytes of text from begin to end, both clamped to it: upstream's pair of pointers into one text. The port's own.
 */
input_text_range :: fn(text : string, begin : usize, end : usize) -> string {
    e :: min(end, text.count)
    b :: min(begin, e)
    return text[b..<e]
}

/**
 * Copies src into dst from the offset at, as upstream's memcpy into a buffer does. The port's own.
 *
 * @param at The offset in dst; src has to fit from there, which is checked.
 */
input_text_copy_bytes :: fn(dst : mut u8[], at : i32, src : u8[]) {
    // Bounds: upstream's memcpy trusts the buffer is big enough; callers size it first
    assert(at >= 0 && cast[usize](at) <= dst.count, "InputText: a copy starts outside its buffer")
    tail :: dst[cast[usize](at)..]
    // Bounds: as above
    assert(src.count <= tail.count, "InputText: a copy goes past its buffer")
    for c, i in src {
        tail[i] = c
    }
}

/*
 * Wrapper for stb_textedit.h to edit text (our wrapper is for: statically sized buffer, single-line, wchar characters.
 * InputText converts between UTF-8 and wchar)
 * With our UTF-8 use of stb_textedit:
 * - STB_TEXTEDIT_GETCHAR is nothing more than a "GETBYTE". It's only used to compare to ascii or to copy blocks of
 *   text so we are fine.
 * - One exception is the STB_TEXTEDIT_IS_SPACE feature which would expect a full char in order to handle full-width
 *   space such as 0x3000 (see ImCharIsBlankW).
 * - ...but we don't use that feature.
 */

stb_textedit_stringlen :: fn(obj : ptr[ImGuiInputTextState]) -> i32 {
    return obj.text_len
}

stb_textedit_getchar :: fn(obj : ptr[ImGuiInputTextState], idx : i32) -> u8 {
    assert(idx >= 0 && idx <= obj.text_len, "STB_TEXTEDIT_GETCHAR: past the text")
    return str_char_at(obj.text_src, cast[usize](idx))
}

stb_textedit_getwidth :: fn(obj : ptr[mut ImGuiInputTextState], line_start_idx : i32, char_idx : i32) -> f32 {
    c : u32 = 0
    _ = im_text_char_from_utf8(&c, string_rest(input_text_state_text(obj), line_start_idx + char_idx))
    if c == cast[u32]('\n') {
        return IMSTB_TEXTEDIT_GETWIDTH_NEWLINE
    }
    g :: obj.ctx
    return font_baked_get_char_advance(input_text_font_baked(g), c) * g.font_baked_scale
}

/** STB_TEXTEDIT_NEWLINE: the character stb_textedit's line movement looks for. */
STB_TEXTEDIT_NEWLINE : u8 : '\n'

stb_textedit_layoutrow :: fn(r : ptr[mut StbTexteditRow], obj : ptr[mut ImGuiInputTextState], line_start_idx : i32) {
    text :: string_rest(input_text_state_text(obj), line_start_idx)
    text_remaining : usize = 0
    size :: input_text_calc_text_size(
        obj.ctx,
        text,
        text.count,
        &text_remaining,
        null,
        ImDrawTextFlags_StopOnNewLine | ImDrawTextFlags_WrapKeepBlanks
    )
    r.x0 = 0.0
    r.x1 = size.x
    r.baseline_y_delta = size.y
    r.ymin = 0.0
    r.ymax = size.y
    r.num_chars = cast[i32](text_remaining)
}

imstb_textedit_getnextcharindex :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    if idx >= obj.text_len {
        return obj.text_len + 1
    }
    c : u32 = 0
    return idx + im_text_char_from_utf8(&c, string_rest(input_text_state_text(obj), idx))
}

imstb_textedit_getprevcharindex :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    if idx <= 0 {
        return -1
    }
    text :: input_text_state_text(obj)
    p :: im_text_find_previous_utf8_codepoint(text, string_rest(text, idx))
    return cast[i32](text.count - p.count)
}

im_char_is_separator_w :: fn(c : u32) -> bool {
    separator_list :: u32.[
        cast[u32](','), 0x3001, cast[u32]('.'), 0x3002, cast[u32](';'), 0xFF1B, cast[u32]('('), 0xFF08,
        cast[u32](')'), 0xFF09, cast[u32]('{'), 0xFF5B, cast[u32]('}'), 0xFF5D, cast[u32]('['), 0x300C,
        cast[u32](']'), 0x300D, cast[u32]('|'), 0xFF5C, cast[u32]('!'), 0xFF01, cast[u32]('\\'), 0xFFE5,
        cast[u32]('/'), 0x30FB, 0xFF0F, cast[u32]('\n'), cast[u32]('\r')
    ]
    for separator in separator_list {
        if c == separator {
            return true
        }
    }
    return false
}

is_word_boundary_from_right :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    /*
     * When ImGuiInputTextFlags_Password is set, we don't want actions such as Ctrl+Arrow to leak the fact that
     * underlying data are blanks or separators.
     */
    if (obj.flags & ImGuiInputTextFlags_Password) != 0 || idx <= 0 {
        return 0
    }

    text :: input_text_state_text(obj)
    curr_p :: string_rest(text, idx)
    prev_p :: im_text_find_previous_utf8_codepoint(text, curr_p)
    curr_c : u32 = 0
    _ = im_text_char_from_utf8(&curr_c, curr_p)
    prev_c : u32 = 0
    _ = im_text_char_from_utf8(&prev_c, prev_p)

    prev_white :: im_char_is_blank_w(prev_c)
    prev_separ :: im_char_is_separator_w(prev_c)
    curr_white :: im_char_is_blank_w(curr_c)
    curr_separ :: im_char_is_separator_w(curr_c)
    boundary :: ((prev_white || prev_separ) && !(curr_separ || curr_white)) || (curr_separ && !prev_separ)
    return if boundary { 1 } else { 0 }
}

is_word_boundary_from_left :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    if (obj.flags & ImGuiInputTextFlags_Password) != 0 || idx <= 0 {
        return 0
    }

    text :: input_text_state_text(obj)
    curr_p :: string_rest(text, idx)
    prev_p :: im_text_find_previous_utf8_codepoint(text, curr_p)
    prev_c : u32 = 0
    _ = im_text_char_from_utf8(&prev_c, curr_p)
    curr_c : u32 = 0
    _ = im_text_char_from_utf8(&curr_c, prev_p)

    prev_white :: im_char_is_blank_w(prev_c)
    prev_separ :: im_char_is_separator_w(prev_c)
    curr_white :: im_char_is_blank_w(curr_c)
    curr_separ :: im_char_is_separator_w(curr_c)
    boundary :: ((prev_white) && !(curr_separ || curr_white)) || (curr_separ && !prev_separ)
    return if boundary { 1 } else { 0 }
}

stb_textedit_movewordleft :: fn(obj : ptr[mut ImGuiInputTextState], idx_in : i32) -> i32 {
    idx := imstb_textedit_getprevcharindex(obj, idx_in)
    loop {
        idx = imstb_textedit_getprevcharindex(obj, idx)
    }
    while idx >= 0 && is_word_boundary_from_right(obj, idx) == 0
    return if idx < 0 { 0 } else { idx }
}

stb_textedit_movewordright_mac :: fn(obj : ptr[mut ImGuiInputTextState], idx_in : i32) -> i32 {
    len :: obj.text_len
    idx := imstb_textedit_getnextcharindex(obj, idx_in)
    loop {
        idx = imstb_textedit_getnextcharindex(obj, idx)
    }
    while idx < len && is_word_boundary_from_left(obj, idx) == 0
    return if idx > len { len } else { idx }
}

stb_textedit_movewordright_win :: fn(obj : ptr[mut ImGuiInputTextState], idx_in : i32) -> i32 {
    idx := imstb_textedit_getnextcharindex(obj, idx_in)
    len :: obj.text_len
    loop {
        idx = imstb_textedit_getnextcharindex(obj, idx)
    }
    while idx < len && is_word_boundary_from_right(obj, idx) == 0
    return if idx > len { len } else { idx }
}

stb_textedit_movewordright :: fn(obj : ptr[mut ImGuiInputTextState], idx : i32) -> i32 {
    g :: obj.ctx
    if g.io.config_mac_osx_behaviors {
        return stb_textedit_movewordright_mac(obj, idx)
    }
    else {
        return stb_textedit_movewordright_win(obj, idx)
    }
}

// Reimplementation of stb_textedit_move_line_start()/stb_textedit_move_line_end() which supports word-wrapping.
stb_textedit_movelinestart :: fn(
    obj : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    cursor_in : i32
) -> i32 {
    if state.single_line != 0 {
        return 0
    }

    if obj.wrap_width > 0.0 {
        g :: obj.ctx
        text :: input_text_state_text(obj) // End of line would be enough
        p_cursor :: text.count - string_rest(text, cursor_in).count
        p_bol :: text.count - im_strbol(string_rest(text, cursor_in), text).count
        p := p_bol
        loop {
            p_eol :: p
                + im_font_calc_word_wrap_position_ex(
                    input_text_font(g),
                    g.font_size,
                    text[min(p, text.count)..],
                    obj.wrap_width,
                    ImDrawTextFlags_WrapKeepBlanks
                )
            /*
             * If we are already on a visible beginning-of-line, return real beginning-of-line (would be same as regular
             * handler below)
             */
            if p == p_cursor {
                return cast[i32](p_bol)
            }
            if p_eol == p_cursor
                && str_char_at(obj.text_src, cast[usize](max(cursor_in, 0))) != '\n'
                && obj.last_move_direction_lr == cast[i8](ImGuiDir.Left) {
                return cast[i32](p_bol)
            }
            if p_eol >= p_cursor {
                return cast[i32](p)
            }
            p = if str_char_at(text, p_eol) == '\n' { p_eol + 1 } else { p_eol }
        }
        while p >= p_bol
    }

    // Regular handler, same as stb_textedit_move_line_start()
    cursor := cursor_in
    loop {
        prev_cursor :: imstb_textedit_getprevcharindex(obj, cursor)
        if stb_textedit_getchar(obj, prev_cursor) == STB_TEXTEDIT_NEWLINE {
            break
        }
        cursor = prev_cursor
    }
    while cursor > 0
    return cursor
}

stb_textedit_movelineend :: fn(
    obj : ptr[mut ImGuiInputTextState],
    state : ptr[mut STB_TexteditState],
    cursor_in : i32
) -> i32 {
    n :: stb_textedit_stringlen(obj)
    if state.single_line != 0 {
        return n
    }

    cursor := cursor_in
    if obj.wrap_width > 0.0 {
        g :: obj.ctx
        text :: input_text_state_text(obj) // End of line would be enough
        p_cursor :: text.count - string_rest(text, cursor_in).count
        p := text.count - im_strbol(string_rest(text, cursor_in), text).count
        loop {
            p_eol :: p
                + im_font_calc_word_wrap_position_ex(
                    input_text_font(g),
                    g.font_size,
                    text[min(p, text.count)..],
                    obj.wrap_width,
                    ImDrawTextFlags_WrapKeepBlanks
                )
            cursor = cast[i32](p_eol)
            // If we are already on a visible end-of-line, switch to regular handle
            if p_eol == p_cursor && obj.last_move_direction_lr != cast[i8](ImGuiDir.Left) {
                break
            }
            if p_eol > p_cursor {
                return cursor
            }
            p = if str_char_at(text, p_eol) == '\n' { p_eol + 1 } else { p_eol }
        }
        while p < text.count
    }
    // Regular handler, same as stb_textedit_move_line_end()
    loop {
        cursor = imstb_textedit_getnextcharindex(obj, cursor)
    }
    while cursor < n && stb_textedit_getchar(obj, cursor) != STB_TEXTEDIT_NEWLINE
    return cursor
}

stb_textedit_deletechars :: fn(obj : ptr[mut ImGuiInputTextState], pos : i32, n : i32) {
    /*
     * Offset remaining text (+ copy zero terminator)
     * Upstream asserts text_src is text_a's data: a view of it here, which nothing else is
     */
    imstb_textedit_memmove(obj.text_a[..], pos, pos + n, obj.text_len - n - pos + 1)
    obj.edited_before = true
    obj.edited_this_frame = true
    obj.text_len -= n
}

stb_textedit_insertchars :: fn(obj : ptr[mut ImGuiInputTextState], pos : i32, new_text : u8[]) -> i32 {
    is_resizable :: (obj.flags & ImGuiInputTextFlags_CallbackResize) != 0
    text_len :: obj.text_len
    assert(pos <= text_len, "STB_TEXTEDIT_INSERTCHARS: past the text")

    // We support partial insertion (with a mod in stb_textedit.h)
    new_text_len := cast[i32](new_text.count)
    avail :: obj.buf_capacity - 1 - obj.text_len
    if !is_resizable && new_text_len > avail {
        // Truncate to closest UTF-8 codepoint. Alternative: return 0 to cancel insertion.
        whole :: string_of_bytes(new_text)
        valid_end :: im_text_find_valid_utf8_codepoint_end(whole, string_rest(whole, avail))
        new_text_len = cast[i32](whole.count - valid_end.count)
    }
    if new_text_len == 0 {
        return 0
    }

    // Grow internal buffer if needed
    if text_len + new_text_len + 1 > cast[i32](obj.text_a.count) && is_resizable {
        array_resize(
            &obj.text_a,
            cast[usize](text_len + clamp(new_text_len, cast[i32](32), max(cast[i32](256), new_text_len)) + 1)
        )
        obj.text_src = string_of_bytes(obj.text_a[..])
    }

    text :: obj.text_a[..]
    if pos != text_len {
        imstb_textedit_memmove(text, pos + new_text_len, pos, text_len - pos)
    }
    input_text_copy_bytes(text, pos, new_text[0..<min(cast[usize](new_text_len), new_text.count)])

    obj.edited_before = true
    obj.edited_this_frame = true
    obj.text_len += new_text_len
    end :: cast[usize](obj.text_len)
    // Bounds: text_a has room for the text and its terminator, as sized above or by input_text_ex
    assert(end < obj.text_a.count, "STB_TEXTEDIT_INSERTCHARS: no room for the terminator")
    obj.text_a[end] = 0

    return new_text_len
}

/*
 * We don't use an enum so we can build even with conflicting symbols (if another user of stb_textedit.h leak their
 * STB_TEXTEDIT_K_* symbols)
 */
/** keyboard input to move cursor left */
STB_TEXTEDIT_K_LEFT : i32 : 0x200000
/** keyboard input to move cursor right */
STB_TEXTEDIT_K_RIGHT : i32 : 0x200001
/** keyboard input to move cursor up */
STB_TEXTEDIT_K_UP : i32 : 0x200002
/** keyboard input to move cursor down */
STB_TEXTEDIT_K_DOWN : i32 : 0x200003
/** keyboard input to move cursor to start of line */
STB_TEXTEDIT_K_LINESTART : i32 : 0x200004
/** keyboard input to move cursor to end of line */
STB_TEXTEDIT_K_LINEEND : i32 : 0x200005
/** keyboard input to move cursor to start of text */
STB_TEXTEDIT_K_TEXTSTART : i32 : 0x200006
/** keyboard input to move cursor to end of text */
STB_TEXTEDIT_K_TEXTEND : i32 : 0x200007
/** keyboard input to delete selection or character under cursor */
STB_TEXTEDIT_K_DELETE : i32 : 0x200008
/** keyboard input to delete selection or character left of cursor */
STB_TEXTEDIT_K_BACKSPACE : i32 : 0x200009
/** keyboard input to perform undo */
STB_TEXTEDIT_K_UNDO : i32 : 0x20000A
/** keyboard input to perform redo */
STB_TEXTEDIT_K_REDO : i32 : 0x20000B
/** keyboard input to move cursor left one word */
STB_TEXTEDIT_K_WORDLEFT : i32 : 0x20000C
/** keyboard input to move cursor right one word */
STB_TEXTEDIT_K_WORDRIGHT : i32 : 0x20000D
/** keyboard input to move cursor up a page */
STB_TEXTEDIT_K_PGUP : i32 : 0x20000E
/** keyboard input to move cursor down a page */
STB_TEXTEDIT_K_PGDOWN : i32 : 0x20000F
STB_TEXTEDIT_K_SHIFT : i32 : 0x400000

/*
 * stb_textedit internally allows for a single undo record to do addition and deletion, but somehow, calling
 * the stb_textedit_paste() function creates two separate records, so we perform it manually. (FIXME: Report to
 * nothings/stb?)
 */
/**
 * stb_textedit_replace: the whole text replaced by text, as one undo record.
 *
 * @param text The new text, which mustn't be the state's own.
 */
stb_textedit_replace :: fn(str : ptr[mut ImGuiInputTextState], state : ptr[mut STB_TexteditState], text : u8[]) {
    text_len :: cast[i32](text.count)
    stb_text_makeundo_replace(str, state, 0, str.text_len, text_len)
    stb_textedit_deletechars(str, 0, str.text_len)
    state.cursor = 0
    state.select_start = 0
    state.select_end = 0
    if text_len <= 0 {
        return void
    }
    text_len_inserted :: stb_textedit_insertchars(str, 0, text)
    if text_len_inserted > 0 {
        state.cursor = text_len
        state.select_start = text_len
        state.select_end = text_len
        state.has_preferred_x = 0
        return void
    }
    // Failed to insert character, normally shouldn't happen because of how we currently use stb_textedit_replace()
    assert(false, "stb_textedit_replace: the text wasn't inserted")
}

/*
 * We added an extra indirection where 'Stb' is heap-allocated, in order facilitate the work of bindings generators.
 * Upstream's constructor zeroes the state and allocates Stb: the port's fields default to zero, and create_context
 * allocates stb; its destructor is destroy_context's free.
 */

/** Cannot be inline because we call in code in stb_textedit.h implementation */
input_text_state_on_key_pressed :: fn(
    g : ptr[mut ImGuiContext],
    input_text_state : ptr[mut ImGuiInputTextState],
    key : i32
) {
    stb_textedit_key(input_text_state, input_text_state.stb, key)
    input_text_state.cursor_follow = true
    input_text_state_cursor_anim_reset(input_text_state)
    key_u :: key & ~STB_TEXTEDIT_K_SHIFT
    if key_u == STB_TEXTEDIT_K_LEFT
        || key_u == STB_TEXTEDIT_K_LINESTART
        || key_u == STB_TEXTEDIT_K_TEXTSTART
        || key_u == STB_TEXTEDIT_K_BACKSPACE
        || key_u == STB_TEXTEDIT_K_WORDLEFT {
        input_text_state.last_move_direction_lr = cast[i8](ImGuiDir.Left)
    }
    else if key_u == STB_TEXTEDIT_K_RIGHT
        || key_u == STB_TEXTEDIT_K_LINEEND
        || key_u == STB_TEXTEDIT_K_TEXTEND
        || key_u == STB_TEXTEDIT_K_DELETE
        || key_u == STB_TEXTEDIT_K_WORDRIGHT {
        input_text_state.last_move_direction_lr = cast[i8](ImGuiDir.Right)
    }
}

input_text_state_on_char_pressed :: fn(input_text_state : ptr[mut ImGuiInputTextState], c : u32) {
    /*
     * Convert the key to a UTF8 byte sequence.
     * The changes we had to make to stb_textedit_key made it very much UTF-8 specific which is not too great.
     */
    utf8 : u8[5]
    _ = im_text_char_to_utf8(&utf8, c)
    utf8_len :: min(cast[usize](input_text_buf_strlen(utf8)), utf8.count)
    stb :: input_text_state.stb
    stb_textedit_text(input_text_state, stb, utf8[0..<utf8_len])
    input_text_state.cursor_follow = true
    input_text_state_cursor_anim_reset(input_text_state)
}

// Those functions are not inlined in imgui_internal.h, allowing us to hide ImStbTexteditState from that header.
input_text_state_cursor_anim_reset :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.cursor_anim = -0.30 // After a user-input the cursor stays on for a while without blinking
}

input_text_state_cursor_clamp :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    stb :: input_text_state.stb
    stb.cursor = min(stb.cursor, input_text_state.text_len)
    stb.select_start = min(stb.select_start, input_text_state.text_len)
    stb.select_end = min(stb.select_end, input_text_state.text_len)
}

input_text_state_has_selection :: fn(input_text_state : ptr[ImGuiInputTextState]) -> bool {
    return input_text_state.stb.select_start != input_text_state.stb.select_end
}

input_text_state_clear_selection :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.stb.select_start = input_text_state.stb.cursor
    input_text_state.stb.select_end = input_text_state.stb.cursor
}

input_text_state_get_cursor_pos :: fn(input_text_state : ptr[ImGuiInputTextState]) -> i32 {
    return input_text_state.stb.cursor
}

input_text_state_get_selection_start :: fn(input_text_state : ptr[ImGuiInputTextState]) -> i32 {
    return input_text_state.stb.select_start
}

input_text_state_get_selection_end :: fn(input_text_state : ptr[ImGuiInputTextState]) -> i32 {
    return input_text_state.stb.select_end
}

input_text_state_set_selection :: fn(input_text_state : ptr[mut ImGuiInputTextState], start : i32, end : i32) {
    input_text_state.stb.select_start = start
    input_text_state.stb.cursor = end
    input_text_state.stb.select_end = end
}

input_text_state_get_preferred_offset_x :: fn(input_text_state : ptr[ImGuiInputTextState]) -> f32 {
    return if input_text_state.stb.has_preferred_x != 0 { input_text_state.stb.preferred_x } else { -1 }
}

input_text_state_select_all :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.stb.select_start = 0
    input_text_state.stb.cursor = input_text_state.text_len
    input_text_state.stb.select_end = input_text_state.text_len
    input_text_state.stb.has_preferred_x = 0
}

input_text_state_reload_user_buf_and_select_all :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.want_reload_user_buf = true
    input_text_state.reload_selection_start = 0
    input_text_state.reload_selection_end = INT_MAX
}

input_text_state_reload_user_buf_and_keep_selection :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.want_reload_user_buf = true
    input_text_state.reload_selection_start = input_text_state.stb.select_start
    input_text_state.reload_selection_end = input_text_state.stb.select_end
}

input_text_state_reload_user_buf_and_move_to_end :: fn(input_text_state : ptr[mut ImGuiInputTextState]) {
    input_text_state.want_reload_user_buf = true
    input_text_state.reload_selection_start = INT_MAX
    input_text_state.reload_selection_end = INT_MAX
}

// Upstream's ImGuiInputTextCallbackData() zeroes it: the port's fields default to zero.

/*
 * Public API to manipulate UTF-8 text from within a callback.
 * FIXME: The existence of this rarely exercised code path is a bit of a nuisance.
 * Historically they existed because STB_TEXTEDIT_INSERTCHARS() etc. worked on our ImWchar
 * buffer, but nowadays they both work on UTF-8 data. Should aim to merge both.
 */
/**
 * ImGuiInputTextCallbackData::DeleteChars: bytes_count bytes of the text removed from pos.
 *
 * @param pos A byte offset in the text, at most buf_text_len less bytes_count.
 */
input_text_callback_data_delete_chars :: fn(
    input_text_callback_data : ptr[mut ImGuiInputTextCallbackData],
    pos : i32,
    bytes_count : i32
) {
    data :: input_text_callback_data
    assert(pos + bytes_count <= data.buf_text_len, "ImGuiInputTextCallbackData::DeleteChars: past the text")
    imstb_textedit_memmove(data.buf, pos, pos + bytes_count, data.buf_text_len - bytes_count - pos + 1)

    if data.cursor_pos >= pos + bytes_count {
        data.cursor_pos -= bytes_count
    }
    else if data.cursor_pos >= pos {
        data.cursor_pos = pos
    }
    data.selection_start = data.cursor_pos
    data.selection_end = data.cursor_pos
    data.buf_dirty = true
    data.buf_text_len -= bytes_count
}

/**
 * ImGuiInputTextCallbackData::InsertChars: text inserted at pos, as much of it as fits unless the buffer is resizable.
 *
 * @param pos A byte offset in the text, at most buf_text_len.
 * @param text The bytes to insert; upstream's text_end of NULL, to its terminator, is the whole string.
 */
input_text_callback_data_insert_chars :: fn(
    input_text_callback_data : ptr[mut ImGuiInputTextCallbackData],
    pos : i32,
    text : string
) {
    data :: input_text_callback_data
    // Accept null ranges
    if text.count == 0 {
        return void
    }

    g :: data.ctx or_else compute[ptr[mut ImGuiContext]] {
            assert(false, "ImGuiInputTextCallbackData::InsertChars: no context, outside a callback")
            intrinsics.trap()
        }
    obj :: &g.input_text_state
    assert(obj.id != 0 && g.active_id == obj.id, "ImGuiInputTextCallbackData::InsertChars: no active input text")
    is_resizable :: (data.flags & ImGuiInputTextFlags_CallbackResize) != 0
    is_readonly :: (data.flags & ImGuiInputTextFlags_ReadOnly) != 0
    new_text_len := cast[i32](text.count)

    // We support partial insertion (with a mod in stb_textedit.h)
    avail :: data.buf_size - 1 - data.buf_text_len
    if !is_resizable && new_text_len > avail {
        // Truncate to closest UTF-8 codepoint. Alternative: return 0 to cancel insertion.
        new_text_len = cast[i32](text.count
            - im_text_find_valid_utf8_codepoint_end(text, string_rest(text, avail)).count)
    }
    if new_text_len == 0 {
        return void
    }

    // Grow internal buffer if needed
    if new_text_len + data.buf_text_len + 1 > cast[i32](obj.text_a.count) && is_resizable && !is_readonly {
        // Upstream asserts buf is text_a's data: it's what input_text_ex hands a callback that isn't read-only
        new_buf_size :: data.buf_text_len + clamp(new_text_len, cast[i32](32), max(cast[i32](256), new_text_len)) + 1
        array_resize(&obj.text_a, cast[usize](new_buf_size + 1))
        obj.text_src = string_of_bytes(obj.text_a[..])
        data.buf = obj.text_a[..]
        data.buf_size = new_buf_size
        obj.buf_capacity = new_buf_size
    }

    if data.buf_text_len != pos {
        imstb_textedit_memmove(data.buf, pos + new_text_len, pos, data.buf_text_len - pos)
    }
    input_text_copy_bytes(data.buf, pos, string_bytes(text[0..<min(cast[usize](new_text_len), text.count)]))
    end :: cast[usize](data.buf_text_len + new_text_len)
    // Bounds: the buffer has room for the text and its terminator, which upstream trusts
    assert(end < data.buf.count, "ImGuiInputTextCallbackData::InsertChars: no room for the terminator")
    data.buf[end] = 0

    data.buf_dirty = true
    data.buf_text_len += new_text_len
    if data.cursor_pos >= pos {
        data.cursor_pos += new_text_len
    }
    data.cursor_pos = clamp(data.cursor_pos, 0, data.buf_text_len)
    data.selection_start = data.cursor_pos
    data.selection_end = data.cursor_pos
}

/** PushPasswordFont: the current baked font made to draw every character as '*', until pop_password_font. */
push_password_font :: fn(g : ptr[mut ImGuiContext]) {
    backup :: &g.input_text_password_font_backup_baked
    assert(
        backup.index_advance_x.count == 0 && backup.index_lookup.count == 0,
        "PushPasswordFont: the password font is pushed already"
    )
    font :: input_text_font(g)
    font_baked :: input_text_font_baked(g)
    glyph :: font_baked_find_glyph(font_baked, cast[u32]('*'))
    g.input_text_password_font_backup_flags = font.flags
    backup.fallback_glyph_index = font_baked.fallback_glyph_index
    backup.fallback_advance_x = font_baked.fallback_advance_x
    index_lookup :: backup.index_lookup
    backup.index_lookup = font_baked.index_lookup
    font_baked.index_lookup = index_lookup
    index_advance_x :: backup.index_advance_x
    backup.index_advance_x = font_baked.index_advance_x
    font_baked.index_advance_x = index_advance_x
    font.flags |= ImFontFlags_NoLoadGlyphs
    font_baked.fallback_glyph_index = font_baked_glyph_index(font_baked, glyph)
    font_baked.fallback_advance_x = glyph.advance_x
}

/** PopPasswordFont: the current baked font as push_password_font found it. */
pop_password_font :: fn(g : ptr[mut ImGuiContext]) {
    backup :: &g.input_text_password_font_backup_baked
    font :: input_text_font(g)
    font_baked :: input_text_font_baked(g)
    font.flags = g.input_text_password_font_backup_flags
    font_baked.fallback_glyph_index = backup.fallback_glyph_index
    font_baked.fallback_advance_x = backup.fallback_advance_x
    index_lookup :: font_baked.index_lookup
    font_baked.index_lookup = backup.index_lookup
    backup.index_lookup = index_lookup
    index_advance_x :: font_baked.index_advance_x
    font_baked.index_advance_x = backup.index_advance_x
    backup.index_advance_x = index_advance_x
    assert(
        backup.index_advance_x.count == 0 && backup.index_lookup.count == 0,
        "PopPasswordFont: the password font wasn't pushed"
    )
}

// Return false to discard a character.
/**
 * InputTextFilterCharacter: whether a character typed or pasted goes in, by the state's flags and its callback.
 *
 * @param p_char The character; set to what it's turned into (a decimal point, an uppercase letter, the callback's).
 * @param callback Called with ImGuiInputTextFlags_CallbackCharFilter; null when the flag isn't set.
 */
input_text_filter_character :: fn(
    g : ptr[mut ImGuiContext],
    state : ptr[mut ImGuiInputTextState],
    p_char : ptr[mut u32],
    callback : ImGuiInputTextCallback?,
    user_data : rawptr,
    input_source_is_clipboard : bool = false
) -> bool {
    c := p_char^
    flags :: state.flags

    // Filter non-printable (NB: isprint is unreliable! see #2467)
    apply_named_filters := true
    if c < 0x20 {
        pass := false
        // Note that an Enter KEY will emit \r and be ignored (we poll for KEY in InputText() code)
        pass |= (c == cast[u32]('\n')) && (flags & ImGuiInputTextFlags_Multiline) != 0
        if c == cast[u32]('\n') && input_source_is_clipboard && (flags & ImGuiInputTextFlags_Multiline) == 0 {
            // In single line mode, replace \n with a space
            c = cast[u32](' ')
            p_char^ = c
            pass = true
        }
        pass |= (c == cast[u32]('\n')) && (flags & ImGuiInputTextFlags_Multiline) != 0
        pass |= (c == cast[u32]('\t')) && (flags & ImGuiInputTextFlags_AllowTabInput) != 0
        if !pass {
            return false
        }
        apply_named_filters = false // Override named filters below so newline and tabs can still be inserted.
    }

    if input_source_is_clipboard == false {
        // We ignore Ascii representation of delete (emitted from Backspace on OSX, see #2578, #2817)
        if c == 127 {
            return false
        }

        /*
         * Filter private Unicode range. GLFW on OSX seems to send private characters for special keys like arrow keys
         * (FIXME)
         */
        if c >= 0xE000 && c <= 0xF8FF {
            return false
        }
    }

    // Filter Unicode ranges we are not handling in this build
    if c > IM_UNICODE_CODEPOINT_MAX {
        return false
    }

    // Generic named filters
    named_filters :: ImGuiInputTextFlags_CharsDecimal
        | ImGuiInputTextFlags_CharsHexadecimal
        | ImGuiInputTextFlags_CharsUppercase
        | ImGuiInputTextFlags_CharsNoBlank
        | ImGuiInputTextFlags_CharsScientific
        | ImGuiInputTextFlags_LocalizeDecimalPoint
    if apply_named_filters && (flags & named_filters) != 0 {
        /*
         * The libc allows overriding locale, with e.g. 'setlocale(LC_NUMERIC, "de_DE.UTF-8");' which affects the
         * output/input of printf/scanf to use e.g. ',' instead of '.'.
         * The standard mandates that programs start in the "C" locale where the decimal point is '.'.
         * We don't really intend to provide widespread support for it, but out of empathy for people stuck with
         * using odd APIs, we support the bare minimum aka overriding the decimal point.
         * Change the default decimal_point with:
         *   ImGui::GetPlatformIO()->Platform_LocaleDecimalPoint = *localeconv()->decimal_point;
         * Users of non-default decimal point (in particular ',') may be affected by word-selection logic
         * (is_word_boundary_from_right/is_word_boundary_from_left) functions.
         */
        c_decimal_point :: g.platform_io.platform_locale_decimal_point
        if (flags
            & (ImGuiInputTextFlags_CharsDecimal
                | ImGuiInputTextFlags_CharsScientific
                | ImGuiInputTextFlags_LocalizeDecimalPoint))
            != 0 {
            if c == cast[u32]('.') || c == cast[u32](',') {
                c = c_decimal_point
            }
        }

        /*
         * Full-width -> half-width conversion for numeric fields:
         * https://en.wikipedia.org/wiki/Halfwidth_and_Fullwidth_Forms_(Unicode_block)
         * While this is mostly convenient, this has the side-effect for uninformed users accidentally inputting
         * full-width characters that they may scratch their head as to why it works in numerical fields vs in
         * generic text fields it would require support in the font.
         */
        if (flags
            & (ImGuiInputTextFlags_CharsDecimal
                | ImGuiInputTextFlags_CharsScientific
                | ImGuiInputTextFlags_CharsHexadecimal))
            != 0 {
            if c >= 0xFF01 && c <= 0xFF5E {
                c = c - 0xFF01 + 0x21
            }
        }

        is_digit :: c >= cast[u32]('0') && c <= cast[u32]('9')
        is_arithmetic :: c == cast[u32]('-') || c == cast[u32]('+') || c == cast[u32]('*') || c == cast[u32]('/')

        // Allow 0-9 . - + * /
        if (flags & ImGuiInputTextFlags_CharsDecimal) != 0 {
            if !is_digit && (c != c_decimal_point) && !is_arithmetic {
                return false
            }
        }

        // Allow 0-9 . - + * / e E
        if (flags & ImGuiInputTextFlags_CharsScientific) != 0 {
            if !is_digit && (c != c_decimal_point) && !is_arithmetic && (c != cast[u32]('e')) && (c != cast[u32]('E')) {
                return false
            }
        }

        // Allow 0-9 a-F A-F
        if (flags & ImGuiInputTextFlags_CharsHexadecimal) != 0 {
            if !is_digit
                && !(c >= cast[u32]('a') && c <= cast[u32]('f'))
                && !(c >= cast[u32]('A') && c <= cast[u32]('F')) {
                return false
            }
        }

        // Turn a-z into A-Z
        if (flags & ImGuiInputTextFlags_CharsUppercase) != 0 {
            if c >= cast[u32]('a') && c <= cast[u32]('z') {
                c -= cast[u32]('a') - cast[u32]('A')
            }
        }

        if (flags & ImGuiInputTextFlags_CharsNoBlank) != 0 {
            if im_char_is_blank_w(c) {
                return false
            }
        }

        p_char^ = c
    }

    // Custom callback filter
    if (flags & ImGuiInputTextFlags_CallbackCharFilter) != 0 {
        callback_fn :: callback or_else compute[ImGuiInputTextCallback] {
                assert(false, "InputText: ImGuiInputTextFlags_CallbackCharFilter without a callback")
                intrinsics.trap()
            }
        callback_data : ImGuiInputTextCallbackData
        callback_data.ctx = g.io.ctx
        callback_data.id = state.id
        callback_data.flags = flags
        callback_data.event_flag = ImGuiInputTextFlags_CallbackCharFilter
        callback_data.event_char = c
        callback_data.event_activated = (g.active_id == state.id && g.active_id_is_just_activated)
        callback_data.cursor_pos = state.stb.cursor
        callback_data.selection_start = state.stb.select_start
        callback_data.selection_end = state.stb.select_end
        callback_data.user_data = user_data
        if callback_fn(&callback_data) != 0 {
            return false
        }
        p_char^ = callback_data.event_char
        if callback_data.event_char == 0 {
            return false
        }
    }

    return true
}

/*
 * Find the shortest single replacement we can make to get from old_buf to new_buf
 * Note that this doesn't directly alter state->TextA, state->TextLen. They are expected to be made valid separately.
 * FIXME: Ideally we should transition toward (1) making InsertChars()/DeleteChars() update undo-stack (2) discourage
 * (and keep reconcile) or obsolete (and remove reconcile) accessing buffer directly.
 */
/**
 * InputTextReconcileUndoState: an undo record taking new_buf back to old_buf.
 *
 * @param old_buf The text before, its count upstream's old_length.
 * @param new_buf The text after, its count upstream's new_length.
 */
input_text_reconcile_undo_state :: fn(state : ptr[mut ImGuiInputTextState], old_buf : string, new_buf : string) {
    old_length :: cast[i32](old_buf.count)
    new_length :: cast[i32](new_buf.count)
    shorter_length :: min(old_length, new_length)
    first_diff : i32 = 0
    loop {
        if str_char_at(old_buf, cast[usize](first_diff)) != str_char_at(new_buf, cast[usize](first_diff)) {
            break
        }
        first_diff += 1
    }
    while first_diff < shorter_length
    if first_diff == old_length && first_diff == new_length {
        return void
    }

    old_last_diff := old_length - 1
    new_last_diff := new_length - 1
    loop {
        if str_char_at(old_buf, cast[usize](old_last_diff)) != str_char_at(new_buf, cast[usize](new_last_diff)) {
            break
        }
        old_last_diff -= 1
        new_last_diff -= 1
    }
    while old_last_diff >= first_diff && new_last_diff >= first_diff

    insert_len :: new_last_diff - first_diff + 1
    delete_len :: old_last_diff - first_diff + 1
    if insert_len > 0 || delete_len > 0 {
        match stb_text_createundo(&state.stb.undostate, first_diff, delete_len, insert_len) {
            case Some(p) => {
                for &c, i in p {
                    c^ = str_char_at(old_buf, cast[usize](first_diff) + i)
                }
            }
            case None => {}
        }
    }
}

/*
 * As InputText() retains textual data and we currently provide a path for users to not retain it (via local variables)
 * we need some form of hook to reapply data back to user buffer on deactivation frame. (#4714)
 * It would be more desirable that we discourage users from taking advantage of the "user not retaining data" trick,
 * but that is more likely to be attractive when we do have _NoLiveEdit flag available.
 */
input_text_deactivate_hook :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    state :: &g.input_text_state
    if id == 0 || state.id != id || g.active_id != id {
        return void
    }
    if !state.edited_before {
        return void
    }
    // IMGUI_DEBUG_LOG_ACTIVEID("InputTextDeactivateHook() id = 0x%08X\n", id);
    state.edited_before = false
    g.input_text_deactivated_state.id = state.id
    g.input_text_deactivated_state.elapse_frame = g.frame_count + 1
    if (state.flags & ImGuiInputTextFlags_ReadOnly) != 0 {
        // In theory this data won't be used, but clear to be neat.
        array_resize(&g.input_text_deactivated_state.text_a, 0)
    }
    else {
        assert(state.text_a.count != 0, "InputTextDeactivateHook: no text")
        assert(
            str_char_at(string_of_bytes(state.text_a[..]), cast[usize](state.text_len)) == 0,
            "InputTextDeactivateHook: the text isn't zero-terminated"
        )
        n :: cast[usize](state.text_len) + 1
        array_resize(&g.input_text_deactivated_state.text_a, n)
        input_text_copy_bytes(
            g.input_text_deactivated_state.text_a[..],
            0,
            state.text_a[0..<min(n, state.text_a.count)]
        )
    }
}

/**
 * ImLowerBound(int*): where v would go in values, sorted: the first that isn't less than it.
 *
 * @param values Sorted, smallest first; upstream's in_begin to in_end.
 * @return An index in values, values.count when every one is less than v; upstream's pointer as an index.
 */
im_lower_bound_int :: fn(values : i32[], v : i32) -> usize {
    in_p : usize = 0
    count := values.count
    loop {
        count2 :: count >> 1
        mid :: in_p + count2
        // Bounds: in_p + count stays at most values.count, which the checks can't follow
        if mid < values.count && values[mid] < v {
            in_p = mid + 1
            count -= count2 + 1
        }
        else {
            count = count2
        }
    }
    while count > 0
    return in_p
}

/*
 * FIXME-WORDWRAP: Bundle some of this into ImGuiTextIndex and/or extract as a different tool?
 * 'max_output_buffer_size' happens to be a meaningful optimization to avoid writing the full line_index when not
 * necessarily needed (e.g. very large buffer, scrolled up, inactive)
 */
/**
 * InputTextLineIndexBuild: the offsets each line of buf starts at, added to line_index.
 *
 * @param buf The text from its start; with no buf_end, the memory it may run through until its terminator.
 * @param buf_end_in The offset the text ends at; null to find it, at buf's first zero (or its end).
 * @param max_output_buffer_size Lines past this many aren't added, but are counted.
 * @param out_buf_end Set to the offset the text ends at; null for none.
 * @return The lines counted.
 */
input_text_line_index_build :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiInputTextFlags,
    line_index : ptr[mut ImGuiTextIndex],
    buf : string,
    buf_end_in : usize?,
    wrap_width : f32,
    max_output_buffer_size : i32,
    out_buf_end : ptr[mut usize]?
) -> i32 {
    size : i32 = 0
    s : usize = 0
    trailing_line_already_counted := false
    buf_end := buf_end_in
    if (flags & ImGuiInputTextFlags_WordWrap) != 0 {
        end :: min(buf_end or_else buf.count, buf.count)
        text :: buf[0..<end]
        loop {
            if size <= max_output_buffer_size {
                array_add(&line_index.offsets, cast[i32](s))
            }
            size += 1
            s += im_font_calc_word_wrap_position_ex(
                input_text_font(g),
                g.font_size,
                text[min(s, text.count)..],
                wrap_width,
                ImDrawTextFlags_WrapKeepBlanks
            )
            s = if str_char_at(text, s) == '\n' { s + 1 } else { s }
        }
        while s < end
    }
    else if buf_end is_some {
        end :: min(buf_end or_else buf.count, buf.count)
        text :: buf[0..<end]
        loop {
            if size <= max_output_buffer_size {
                array_add(&line_index.offsets, cast[i32](s))
            }
            size += 1
            match im_strchr_range(text[min(s, text.count)..], '\n') {
                case Some(rest) => s = text.count - rest.count + 1
                case None => s = end
            }
        }
        while s < end
    }
    else {
        // Inactive path: we don't know buf_end ahead of time.
        loop {
            if size <= max_output_buffer_size {
                array_add(&line_index.offsets, cast[i32](s))
            }
            size += 1
            line :: input_text_cstr(buf[min(s, buf.count)..])
            match im_strchr_range(line, '\n') {
                case Some(rest) => {
                    s += line.count - rest.count + 1
                    continue
                }
                case None => {}
            }
            s += line.count
            trailing_line_already_counted = true
            break
        }
    }
    match out_buf_end {
        case Some(p) => {
            p^ = s
            buf_end = s
        }
        case None => {}
    }
    if size == 0 {
        array_add(&line_index.offsets, 0)
        size += 1
    }
    end :: buf_end or_else 0
    if end > 0 && str_char_at(buf, end - 1) == '\n' && !trailing_line_already_counted {
        counted :: size <= max_output_buffer_size
        size += 1
        if counted {
            array_add(&line_index.offsets, cast[i32](end))
        }
    }
    return size
}

/**
 * InputTextLineIndexGetPosOffset: where a cursor is drawn, from the text's top left, its y at the line's bottom.
 *
 * @param buf The text indexed, from buf_display to buf_display_end.
 * @param cursor_n A byte offset in buf.
 */
input_text_line_index_get_pos_offset :: fn(
    g : ptr[mut ImGuiContext],
    state : ptr[mut ImGuiInputTextState],
    line_index : ptr[mut ImGuiTextIndex],
    buf : string,
    cursor_n : i32
) -> ImVec2 {
    cursor_ptr :: cast[usize](max(cursor_n, 0))
    it_end :: line_index.offsets.count
    it := im_lower_bound_int(line_index.offsets[..], cursor_n)
    // Upstream checks state for null: its one caller passes one
    if it > 0 {
        if it == it_end
            || line_index.offsets[min(it, it_end - 1)] != cursor_n
            || (state.wrap_width > 0.0
                && state.last_move_direction_lr == cast[i8](ImGuiDir.Right)
                && str_char_at(buf, cursor_ptr - 1) != '\n'
                && str_char_at(buf, cursor_ptr - 1) != 0) {
            it -= 1
        }
    }

    line_no :: if it == 0 { 0 } else { cast[i32](it) }
    line_start :: text_index_get_line_begin(line_index, buf, line_no)
    line_start_off :: buf.count - line_start.count
    offset : ImVec2
    offset.x = input_text_calc_text_size(
        g,
        line_start,
        min(cursor_ptr - min(line_start_off, cursor_ptr), line_start.count),
        null,
        null,
        ImDrawTextFlags_WrapKeepBlanks
    ).x
    offset.y = cast[f32](line_no + 1) * g.font_size
    return offset
}

/*
 * Edit a string of text
 * - buf_size accounts for the zero-terminator, so a buf_size of 6 can hold "Hello" but not "Hello!".
 * This is so we can easily call InputText() on static arrays using ARRAYSIZE().
 * Note that in std::string world, capacity() would omit 1 byte used by the zero-terminator.
 * - When active, hold on a privately held copy of the text (and apply back to 'buf'). So changing 'buf' while the
 *   InputText is active has no effect.
 * - If you want to use InputText() with std::string or any custom dynamic string type, use the wrapper in
 *   misc/cpp/imgui_stdlib.h/.cpp!
 */
/**
 * InputTextEx: the text field input_text, input_text_multiline and input_text_with_hint draw.
 *
 * @param hint Shown greyed while the text is empty; null for none (an empty hint still greys an empty field's frame).
 * @param buf_in The text, zero-terminated, edited in place; its count is upstream's buf_size. A
 *     ImGuiInputTextFlags_CallbackResize callback may hand back another buffer, which the text is written to.
 * @param size_arg The frame's size, as calc_item_size reads it.
 * @param callback Called for the ImGuiInputTextFlags_Callback* flags set; null for none.
 * @param callback_user_data Handed to callback as ImGuiInputTextCallbackData.user_data.
 * @return Whether the text was changed this frame, or validated with ImGuiInputTextFlags_EnterReturnsTrue.
 */
input_text_ex :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    hint : string?,
    buf_in : mut u8[],
    size_arg : ImVec2,
    flags_in : ImGuiInputTextFlags,
    callback : ImGuiInputTextCallback? = null,
    callback_user_data : rawptr = null
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    flags := flags_in
    buf := buf_in
    buf_size := cast[i32](buf.count)
    // Can't use both together (they both use up/down keys)
    assert(
        !((flags & ImGuiInputTextFlags_CallbackHistory) != 0 && (flags & ImGuiInputTextFlags_Multiline) != 0),
        "InputText: ImGuiInputTextFlags_CallbackHistory and multi-line can't be used together"
    )
    // Can't use both together (they both use tab key)
    assert(
        !((flags & ImGuiInputTextFlags_CallbackCompletion) != 0 && (flags & ImGuiInputTextFlags_AllowTabInput) != 0),
        "InputText: ImGuiInputTextFlags_CallbackCompletion and ImGuiInputTextFlags_AllowTabInput can't be used together"
    )
    // Multiline does not work with left-trimming
    assert(
        !((flags & ImGuiInputTextFlags_ElideLeft) != 0 && (flags & ImGuiInputTextFlags_Multiline) != 0),
        "InputText: ImGuiInputTextFlags_ElideLeft doesn't work multi-line"
    )
    // WordWrap does not work with Password mode.
    assert(
        (flags & ImGuiInputTextFlags_WordWrap) == 0 || (flags & ImGuiInputTextFlags_Password) == 0,
        "InputText: ImGuiInputTextFlags_WordWrap doesn't work with ImGuiInputTextFlags_Password"
    )
    // WordWrap does not work in single-line mode.
    assert(
        (flags & ImGuiInputTextFlags_WordWrap) == 0 || (flags & ImGuiInputTextFlags_Multiline) != 0,
        "InputText: ImGuiInputTextFlags_WordWrap doesn't work single-line"
    )

    io :: &g.io
    style :: &g.style

    RENDER_SELECTION_WHEN_INACTIVE :: false
    is_multiline :: (flags & ImGuiInputTextFlags_Multiline) != 0

    // Open group before calling GetID() because groups tracks id created within their scope (including the scrollbar)
    if is_multiline {
        begin_group(g)
    }
    id :: window_get_id(g, window, label)
    label_end :: find_rendered_text_end(string_bytes(label))
    label_shown :: label[0..<min(label_end, label.count)]
    label_size :: calc_text_size(g, label_shown, false)
    // Arbitrary default of 8 lines high for multi-line
    frame_size :: calc_item_size(
        g,
        size_arg,
        calc_item_width(g),
        (if is_multiline { g.font_size * 8.0 } else { label_size.y }) + style.frame_padding.y * 2.0
    )
    total_size :: f32.[
        frame_size.x + (if label_size.x > 0.0 { style.item_inner_spacing.x + label_size.x } else { 0.0 }),
        frame_size.y
    ]

    frame_bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + frame_size}
    total_bb :: ImRect.{frame_bb.min, frame_bb.min + total_size}

    draw_window := window
    inner_size := frame_size
    item_data_backup : ImGuiLastItemData
    if is_multiline {
        backup_pos :: window.dc.cursor_pos
        item_size_rect(g, total_bb, style.frame_padding.y)
        // Mimic some of ItemAdd() logic + add InputTextDeactivatedState.ID check.
        no_clip :: (g.input_text_deactivated_state.id == id) || (g.active_id == id) || (id == g.nav_activate_id)
        if !item_add(g, total_bb, id, &frame_bb, ImGuiItemFlags_Inputable) && !no_clip {
            end_group(g)
            return false
        }
        item_data_backup = g.last_item_data
        window.dc.cursor_pos = backup_pos

        /*
         * Prevent NavActivation from explicit Tabbing when our widget accepts Tab inputs: this allows cycling through
         * widgets without stopping.
         */
        if g.nav_activate_id == id
            && (g.nav_activate_flags & ImGuiActivateFlags_FromTabbing) != 0
            && (g.nav_activate_flags & ImGuiActivateFlags_FromFocusApi) == 0
            && (flags & ImGuiInputTextFlags_AllowTabInput) != 0 {
            g.nav_activate_id = 0
        }

        // Prevent NavActivate reactivating in BeginChild() when we are already active.
        backup_activate_id :: g.nav_activate_id
        if g.active_id == id {
            // Prevent reactivation
            g.nav_activate_id = 0
        }

        /*
         * We reproduce the contents of BeginChildFrame() in order to provide 'label' so our window internal data are
         * easier to read/debug.
         */
        push_style_color(g, .ChildBg, style.colors[cast[usize](ImGuiCol.FrameBg)])
        push_style_var_float(g, .ChildRounding, style.frame_rounding)
        push_style_var_float(g, .ChildBorderSize, style.frame_border_size)
        push_style_var(g, .WindowPadding, f32.[0, 0]) // Ensure no clip rect so mouse hover can reach FramePadding edges
        child_visible :: begin_child_ex(
            g,
            label,
            id,
            rect_get_size(&frame_bb),
            ImGuiChildFlags_Borders,
            ImGuiWindowFlags_NoMove
        )
        g.nav_activate_id = backup_activate_id
        pop_style_var(g, 3)
        pop_style_color(g)
        if !child_visible && !no_clip {
            end_child(g)
            end_group(g)
            return false
        }
        draw_window = current_window_must(g) // Child window
        // This is to ensure that EndChild() will display a navigation highlight so we can "enter" into it.
        draw_window.dc.nav_layers_active_mask_next |= cast[i16](1 << cast[u32](draw_window.dc.nav_layer_current))
        draw_window.dc.cursor_pos += style.frame_padding
        inner_size.x -= draw_window.scrollbar_sizes.x

        // FIXME: Could this be a ImGuiChildFlags to affect the SetLastItemDataForWindow() call?
        g.last_item_data.id = id
        g.last_item_data.item_flags = item_data_backup.item_flags
        g.last_item_data.status_flags = item_data_backup.status_flags
    }
    else {
        /*
         * Support for internal ImGuiInputTextFlags_MergedItem flag, which could be redesigned as an ItemFlags if needed
         * (with test performed in ItemAdd)
         */
        item_size_rect(g, total_bb, style.frame_padding.y)
        if (flags & ImGuiInputTextFlags_TempInput) == 0 {
            if !item_add(g, total_bb, id, &frame_bb, ImGuiItemFlags_Inputable) {
                return false
            }
        }
    }

    // Ensure mouse cursor is set even after switching to keyboard/gamepad mode. May generalize further? (#6417)
    hovered := item_hoverable(g, frame_bb, id, g.last_item_data.item_flags | ImGuiItemFlags_NoNavDisableMouseHover)
    if hovered {
        set_mouse_cursor(g, .TextInput)
    }
    if hovered && g.nav_highlight_item_under_nav {
        hovered = false
    }

    /*
     * We are only allowed to access the state if we are already the active widget.
     * Upstream's state is NULL or &g.InputTextState: here state is always the latter, and has_state is whether
     * upstream's isn't NULL.
     */
    has_state := get_input_text_state(g, id) is_some
    state :: &g.input_text_state

    if (g.last_item_data.item_flags & ImGuiItemFlags_ReadOnly) != 0 {
        flags |= ImGuiInputTextFlags_ReadOnly
    }
    is_readonly :: (flags & ImGuiInputTextFlags_ReadOnly) != 0
    is_password :: (flags & ImGuiInputTextFlags_Password) != 0
    is_undoable :: (flags & ImGuiInputTextFlags_NoUndoRedo) == 0
    is_resizable :: (flags & ImGuiInputTextFlags_CallbackResize) != 0
    is_mixed :: (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0
    if is_resizable {
        // Must provide a callback if you set the ImGuiInputTextFlags_CallbackResize flag!
        assert(callback is_some, "InputText: ImGuiInputTextFlags_CallbackResize needs a callback")
    }

    /*
     * Word-wrapping: enforcing a fixed width not altered by vertical scrollbar makes things easier, notably to track
     * cursor reliably and avoid one-frame glitches.
     * Instead of using ImGuiWindowFlags_AlwaysVerticalScrollbar we account for that space if the scrollbar is not
     * visible.
     */
    is_wordwrap :: (flags & ImGuiInputTextFlags_WordWrap) != 0
    wrap_width := cast[f32](0.0)
    if is_wordwrap {
        wrap_width = max(
            cast[f32](1.0),
            get_content_region_avail(g).x + (if draw_window.scrollbar_y { 0.0 } else { -g.style.scrollbar_size })
        )
    }

    user_clicked :: hovered && io.mouse_clicked[0]
    input_requested_by_nav :: (g.active_id != id) && (g.nav_activate_id == id)
    input_requested_by_reactivate :: (g.input_text_reactivate_id == id) // for io.ConfigInputTextEnterKeepActive
    input_requested_by_user :: (user_clicked)
        || (g.active_id == 0 && (flags & ImGuiInputTextFlags_TempInput) != 0 && g.input_text_deactivated_state.id != id)
    scrollbar_id :: if is_multiline && has_state { get_window_scrollbar_id(g, draw_window, .Y) } else { 0 }
    user_scroll_finish :: is_multiline && has_state && g.active_id == 0 && g.active_id_previous_frame == scrollbar_id
    user_scroll_active :: is_multiline && has_state && g.active_id == scrollbar_id
    do_clear_active_id := false
    select_all := false

    scroll_y := if is_multiline { draw_window.scroll.y } else { FLT_MAX }

    init_reload_from_user_buf :: (has_state && state.want_reload_user_buf)
    // state != NULL means its our state.
    init_changed_specs_multiline :: (has_state && ((state.stb.single_line != 0) != !is_multiline))
    // state != NULL means its our state.
    init_changed_specs_readonly :: (has_state && ((state.flags ~ flags) & ImGuiInputTextFlags_ReadOnly) != 0)
    init_make_active :: (input_requested_by_user
        || input_requested_by_nav
        || input_requested_by_reactivate
        || user_scroll_finish)
    if init_reload_from_user_buf {
        new_len :: input_text_buf_strlen(buf)
        assert(new_len + 1 <= buf_size, "InputText: Is your input buffer properly zero-terminated?")
        state.want_reload_user_buf = false
        input_text_reconcile_undo_state(
            state,
            input_text_state_text(state),
            string_of_bytes(buf[0..<min(cast[usize](new_len), buf.count)])
        )
        // we use +1 to make sure that .Data is always pointing to at least an empty string.
        array_resize(&state.text_a, cast[usize](buf_size + 1))
        state.text_len = new_len
        input_text_copy_bytes(state.text_a[..], 0, buf[0..<min(cast[usize](new_len), buf.count)])
        state.text_a[min(cast[usize](new_len), state.text_a.count - 1)] = 0
        state.stb.select_start = state.reload_selection_start
        state.stb.cursor = state.reload_selection_end // will be clamped to bounds below
        state.stb.select_end = state.reload_selection_end
    }
    else if (init_make_active && g.active_id != id) || init_changed_specs_multiline || init_changed_specs_readonly {
        // Access state even if we don't own it yet.
        has_state = true
        input_text_state_cursor_anim_reset(state)

        /*
         * Backup state of deactivating item so they'll have a chance to do a write to output buffer on the same frame
         * they report IsItemDeactivatedAfterEdit (#4714)
         */
        if state.id != id && state.id == g.active_id && (init_make_active && g.active_id != id) {
            // <-- this is essentially an earlier call to what SetActiveID() would do below.
            input_text_deactivate_hook(g, state.id)
        }

        /*
         * Take a copy of the initial buffer value.
         * From the moment we focused we are normally ignoring the content of 'buf' (unless we are in read-only mode)
         */
        buf_len :: input_text_buf_strlen(buf)
        assert(
            (buf_len + 1 <= buf_size) || (buf_len == 0 && buf_size == 0),
            "InputText: Is your input buffer properly zero-terminated?"
        )
        buf_text :: buf[0..<min(cast[usize](buf_len), buf.count)]
        if !user_scroll_finish {
            // UTF-8. we use +1 to make sure that .Data is always pointing to at least an empty string.
            array_resize(&state.text_to_revert_to, cast[usize](buf_len + 1))
            input_text_copy_bytes(state.text_to_revert_to[..], 0, buf_text)
            state.text_to_revert_to[min(cast[usize](buf_len), state.text_to_revert_to.count - 1)] = 0
        }

        /*
         * Preserve cursor position and undo/redo stack if we come back to same widget
         * FIXME: Since we reworked this on 2022/06, may want to differentiate recycle_cursor vs recycle_undostate?
         */
        recycle_state := (state.id == id && !init_changed_specs_multiline)
        if recycle_state
            && !init_changed_specs_readonly
            && (state.text_len != buf_len
                || (state.text_a.count == 0
                    || string_of_bytes(state.text_a[0..<min(cast[usize](buf_len), state.text_a.count)])
                        != string_of_bytes(buf_text))) {
            recycle_state = false
        }

        // Start edition
        state.id = id
        state.text_len = buf_len
        state.edited_before = false
        if !is_readonly {
            // we use +1 to make sure that .Data is always pointing to at least an empty string.
            array_resize(&state.text_a, cast[usize](buf_size + 1))
            input_text_copy_bytes(state.text_a[..], 0, buf_text)
            state.text_a[min(cast[usize](buf_len), state.text_a.count - 1)] = 0
        }

        // Find initial scroll position for right alignment
        state.scroll = f32.[0.0, 0.0]
        if (flags & ImGuiInputTextFlags_ElideLeft) != 0 {
            state.scroll.x += max(
                0.0,
                calc_text_size(g, string_of_bytes(buf_text)).x - frame_size.x + style.frame_padding.x * 2.0
            )
        }

        /*
         * Recycle existing cursor/selection/undo stack but clamp position
         * Note a single mouse click will override the cursor/position immediately by calling stb_textedit_click
         * handler.
         */
        if !recycle_state {
            stb_textedit_initialize_state(state.stb, if !is_multiline { 1 } else { 0 })
        }

        if !is_multiline {
            if (flags & ImGuiInputTextFlags_AutoSelectAll) != 0 || is_mixed {
                select_all = true
            }
            if input_requested_by_nav
                && (!recycle_state || (g.nav_activate_flags & ImGuiActivateFlags_TryToPreserveState) == 0) {
                select_all = true
            }
            if user_clicked && io.key_ctrl {
                select_all = true
            }
        }

        if (flags & ImGuiInputTextFlags_AlwaysOverwrite) != 0 {
            state.stb.insert_mode = 1 // stb field name is indeed incorrect (see #2863)
        }
    }

    is_osx :: io.config_mac_osx_behaviors
    if init_make_active && g.active_id != id {
        assert(has_state && state.id == id, "InputText: activated without its state")
        set_active_id(g, id, window)
        // Until KEYBOARD/GAMEPAD NAVIGATION is ported
        if IMGUI_NAVIGATION_PORTED {
            set_focus_id(g, id, window)
        }
        focus_window(g, window)
        if input_requested_by_nav {
            // Until KEYBOARD/GAMEPAD NAVIGATION is ported
            if IMGUI_NAVIGATION_PORTED {
                set_nav_cursor_visible_after_move(g)
            }
        }
    }
    if g.active_id == id {
        /*
         * Declare some inputs, the other are registered and polled via Shortcut() routing system.
         * FIXME: The reason we don't use Shortcut() is we would need a routing flag to specify multiple mods, or to
         * all mods combination into individual shortcuts.
         */
        always_owned_keys :: ImGuiKey.[.LeftArrow, .RightArrow, .Delete, .Backspace, .Home, .End]
        for key in always_owned_keys {
            set_key_owner(g, key, id)
        }
        if user_clicked {
            set_key_owner(g, .MouseLeft, id)
        }
        g.active_id_using_nav_dir_mask |= (1 << cast[u32](ImGuiDir.Left)) | (1 << cast[u32](ImGuiDir.Right))
        if is_multiline || (flags & ImGuiInputTextFlags_CallbackHistory) != 0 {
            g.active_id_using_nav_dir_mask |= (1 << cast[u32](ImGuiDir.Up)) | (1 << cast[u32](ImGuiDir.Down))
            set_key_owner(g, .UpArrow, id)
            set_key_owner(g, .DownArrow, id)
        }
        if is_multiline {
            set_key_owner(g, .PageUp, id)
            set_key_owner(g, .PageDown, id)
        }
        /*
         * FIXME: May be a problem to always steal Alt on OSX, would ideally still allow an uninterrupted Alt down-up to
         * toggle menu
         */
        if is_osx {
            set_key_owner(g, cast[ImGuiKey](ImGuiMod_Alt), id)
        }

        // Expose scroll in a manner that is agnostic to us using a child window
        if is_multiline && has_state {
            state.scroll.y = draw_window.scroll.y
        }

        // Read-only mode always ever read from source buffer. Refresh TextLen when active.
        if is_readonly && has_state {
            state.text_len = input_text_buf_strlen(buf)
        }
        if has_state {
            input_text_state_cursor_clamp(state)
        }
        /*
         * if (is_readonly && state != NULL)
         *     state->TextA.clear(); // Uncomment to facilitate debugging, but we otherwise prefer to keep/amortize th allocation.
         */
    }
    if has_state {
        if is_readonly {
            input_text_state_load_read_only_text(state, buf)
        }
        state.text_src = string_of_bytes(state.text_a[..])
    }

    /*
     * We have an edge case if ActiveId was set through another widget (e.g. widget being swapped), clear id immediately
     * (don't wait until the end of the function)
     */
    if g.active_id == id && !has_state {
        clear_active_id(g)
    }

    // Release focus when we click outside
    if g.active_id == id && io.mouse_clicked[0] && !init_make_active {
        do_clear_active_id = true
    }

    // Lock the decision of whether we are going to take the path displaying the cursor or selection
    render_cursor := (g.active_id == id) || (has_state && user_scroll_active)
    render_selection := has_state
        && (input_text_state_has_selection(state) || select_all)
        && (RENDER_SELECTION_WHEN_INACTIVE || render_cursor)
    value_changed := false
    validated := false

    // Select the buffer to render.
    buf_display_from_state :: (render_cursor || render_selection || g.active_id == id) && !is_readonly && has_state
    is_displaying_hint := (hint is_some
        && (if buf_display_from_state { str_char_at(state.text_src, 0) } else { str_char_at(string_of_bytes(buf), 0) })
            == 0)
        && !is_mixed

    // Password pushes a temporary font with only a fallback glyph
    if is_password && !is_displaying_hint {
        push_password_font(g)
    }

    if has_state && state.id == id {
        state.flags = flags
        state.edited_this_frame = false
        state.validated_this_frame = false
        // state->LastFrameActive = g.FrameCount;

        /*
         * Word-wrapping: attempt to keep cursor in view while resizing frame/parent (FIXME-WORDWRAP: would be better to
         * preserve same relative offset)
         */
        if is_wordwrap && state.wrap_width != wrap_width {
            state.cursor_center_y = true
            state.wrap_width = wrap_width
            render_cursor = true
        }
    }

    // Process mouse inputs and character inputs
    if g.active_id == id {
        assert(has_state, "InputText: active without its state")
        state.buf_capacity = buf_size
        state.wrap_width = wrap_width

        /*
         * Although we are active we don't prevent mouse from hovering other elements unless we are interacting right
         * now with the widget.
         * Down the line we should have a cleaner library-wide concept of Selected vs Active.
         */
        g.active_id_allow_overlap = !io.mouse_down[0]

        // Edit in progress
        mouse_x :: (io.mouse_pos.x - frame_bb.min.x - style.frame_padding.x) + state.scroll.x
        mouse_y :: if is_multiline { io.mouse_pos.y - draw_window.dc.cursor_pos.y } else { g.font_size * 0.5 }

        if select_all {
            input_text_state_select_all(state)
            state.selected_all_mouse_lock = true
        }
        else if hovered && io.mouse_clicked_count[0] >= 2 && !io.key_shift {
            stb_textedit_click(state, state.stb, mouse_x, mouse_y)
            multiclick_count :: cast[i32](io.mouse_clicked_count[0]) - 2
            if (multiclick_count % 2) == 0 {
                /*
                 * Double-click: Select word
                 * We always use the "Mac" word advance for double-click select vs Ctrl+Right which use the platform
                 * dependent variant:
                 * FIXME: There are likely many ways to improve this behavior, but there's no "right" behavior (depends
                 * on use-case, software, OS)
                 */
                is_bol :: (state.stb.cursor == 0) || stb_textedit_getchar(state, state.stb.cursor - 1) == '\n'
                if stb_text_has_selection(state.stb) || !is_bol {
                    input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_WORDLEFT)
                }
                // state->OnKeyPressed(STB_TEXTEDIT_K_WORDRIGHT | STB_TEXTEDIT_K_SHIFT);
                if !stb_text_has_selection(state.stb) {
                    stb_textedit_prep_selection_at_cursor(state.stb)
                }
                state.stb.cursor = stb_textedit_movewordright_mac(state, state.stb.cursor)
                state.stb.select_end = state.stb.cursor
                stb_textedit_clamp(state, state.stb)
            }
            else {
                // Triple-click: Select line
                is_eol :: stb_textedit_getchar(state, state.stb.cursor) == '\n'
                state.wrap_width = 0.0 // Temporarily disable wrapping so we use real line start.
                input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_LINESTART)
                input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_LINEEND | STB_TEXTEDIT_K_SHIFT)
                input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_RIGHT | STB_TEXTEDIT_K_SHIFT)
                state.wrap_width = wrap_width
                if !is_eol && is_multiline {
                    select_start :: state.stb.select_start
                    state.stb.select_start = state.stb.select_end
                    state.stb.select_end = select_start
                    state.stb.cursor = state.stb.select_end
                }
                state.cursor_follow = false
            }
            input_text_state_cursor_anim_reset(state)
        }
        else if io.mouse_clicked[0] && !state.selected_all_mouse_lock {
            if hovered {
                if io.key_shift {
                    stb_textedit_drag(state, state.stb, mouse_x, mouse_y)
                }
                else {
                    stb_textedit_click(state, state.stb, mouse_x, mouse_y)
                }
                input_text_state_cursor_anim_reset(state)
            }
        }
        else if io.mouse_down[0]
            && !state.selected_all_mouse_lock
            && (io.mouse_delta.x != 0.0 || io.mouse_delta.y != 0.0) {
            stb_textedit_drag(state, state.stb, mouse_x, mouse_y)
            input_text_state_cursor_anim_reset(state)
            state.cursor_follow = true
        }
        if state.selected_all_mouse_lock && !io.mouse_down[0] {
            state.selected_all_mouse_lock = false
        }

        /*
         * We expect backends to emit a Tab key but some also emit a Tab character which we ignore (#2467, #1336)
         * (For Tab and Enter: Win32/SFML/Allegro are sending both keys and chars, GLFW and SDL are only sending keys.
         * For Space they all send all threes)
         */
        if (flags & ImGuiInputTextFlags_AllowTabInput) != 0 && !is_readonly {
            if shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.Tab), ImGuiInputFlags_Repeat, id) {
                c : u32 = cast[u32]('\t') // Insert TAB
                if input_text_filter_character(g, state, &c, callback, callback_user_data) {
                    input_text_state_on_char_pressed(state, c)
                }
            }
            /*
             * FIXME: Implement Shift+Tab
             * if (Shortcut(ImGuiKey_Tab | ImGuiMod_Shift, ImGuiInputFlags_Repeat, id))
             * {
             * }
             */
        }

        /*
         * Process regular text input (before we check for Return because using some IME will effectively send a
         * Return?)
         * We ignore Ctrl inputs, but need to allow Alt+Ctrl as some keyboards (e.g. German) use AltGR (which _is_
         * Alt+Ctrl) to input certain characters.
         */
        ignore_char_inputs :: (io.key_ctrl && !io.key_alt) || (is_osx && io.key_ctrl)
        if io.input_queue_characters.count > 0 {
            if !ignore_char_inputs && !is_readonly && !input_requested_by_nav {
                n : usize = 0
                loop {
                    // Insert character if they pass filtering
                    c := io.input_queue_characters[n]
                    n += 1
                    if c == cast[u32]('\t') {
                        // Skip Tab, see above.
                        continue
                    }
                    if input_text_filter_character(g, state, &c, callback, callback_user_data) {
                        input_text_state_on_char_pressed(state, c)
                    }
                }
                while n < io.input_queue_characters.count
            }

            // Consume characters
            array_resize(&io.input_queue_characters, 0)
        }
    }

    // Process other shortcuts/key-presses
    revert_edit := false
    if g.active_id == id && !g.active_id_is_just_activated && !do_clear_active_id {
        assert(has_state, "InputText: active without its state")

        row_count_per_page :: max(cast[i32]((inner_size.y - style.frame_padding.y) / g.font_size), 1)
        state.stb.row_count_per_page = row_count_per_page

        k_mask :: if io.key_shift { STB_TEXTEDIT_K_SHIFT } else { 0 }
        // OS X style: Text editing cursor movement using Alt instead of Ctrl
        is_wordmove_key_down :: if is_osx { io.key_alt } else { io.key_ctrl }
        // OS X style: Line/Text Start and End using Cmd+Arrows instead of Home/End
        is_startend_key_down :: is_osx && io.key_ctrl && !io.key_super && !io.key_alt

        /*
         * Using Shortcut() with ImGuiInputFlags_RouteFocused (default policy) to allow routing operations for other
         * code (e.g. calling window trying to use Ctrl+A and Ctrl+B: former would be handled by InputText)
         * Otherwise we could simply assume that we own the keys as we are active.
         */
        f_repeat :: ImGuiInputFlags_Repeat
        is_cut :: (shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.X), f_repeat, id)
            || shortcut_id(g, ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.Delete), f_repeat, id))
            && !is_readonly
            && !is_password
            && (!is_multiline || input_text_state_has_selection(state))
        is_copy :: (shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.C), 0, id)
            || shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.Insert), 0, id))
            && !is_password
            && (!is_multiline || input_text_state_has_selection(state))
        is_paste :: (shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.V), f_repeat, id)
            || shortcut_id(g, ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.Insert), f_repeat, id))
            && !is_readonly
        is_undo :: (shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.Z), f_repeat, id))
            && !is_readonly
            && is_undoable
        is_redo :: (shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.Y), f_repeat, id)
            || shortcut_id(g, ImGuiMod_Ctrl | ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.Z), f_repeat, id))
            && !is_readonly
            && is_undoable
        is_select_all :: shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.A), 0, id)

        /*
         * We allow validate/cancel with Nav source (gamepad) to makes it easier to undo an accidental NavInput press
         * with no keyboard wired, but otherwise it isn't very useful.
         */
        nav_gamepad_active :: (io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
            && (io.backend_flags & ImGuiBackendFlags_HasGamepad) != 0
        is_enter :: shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.Enter), f_repeat, id)
            || shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.KeypadEnter), f_repeat, id)
        is_ctrl_enter :: shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.Enter), f_repeat, id)
            || shortcut_id(g, ImGuiMod_Ctrl | cast[ImGuiKeyChord](ImGuiKey.KeypadEnter), f_repeat, id)
        is_shift_enter :: shortcut_id(g, ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.Enter), f_repeat, id)
            || shortcut_id(g, ImGuiMod_Shift | cast[ImGuiKeyChord](ImGuiKey.KeypadEnter), f_repeat, id)
        is_gamepad_validate :: nav_gamepad_active && is_key_pressed(g, imgui_key_nav_gamepad_activate(g), false)
        is_cancel :: shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.Escape), f_repeat, id)
            || (nav_gamepad_active
                && shortcut_id(g, cast[ImGuiKeyChord](imgui_key_nav_gamepad_cancel(g)), f_repeat, id))

        /*
         * FIXME: Should use more Shortcut() and reduce IsKeyPressed()+SetKeyOwner(), but requires modifiers
         * combination to be taken account of.
         * FIXME-OSX: Missing support for Alt(option)+Right/Left = go to end of line, or next line if already in end of
         * line.
         */
        if is_key_pressed(g, .LeftArrow) {
            key :: if is_startend_key_down {
                STB_TEXTEDIT_K_LINESTART
            }
            else if is_wordmove_key_down {
                STB_TEXTEDIT_K_WORDLEFT
            }
            else {
                STB_TEXTEDIT_K_LEFT
            }
            input_text_state_on_key_pressed(g, state, key | k_mask)
        }
        else if is_key_pressed(g, .RightArrow) {
            key :: if is_startend_key_down {
                STB_TEXTEDIT_K_LINEEND
            }
            else if is_wordmove_key_down {
                STB_TEXTEDIT_K_WORDRIGHT
            }
            else {
                STB_TEXTEDIT_K_RIGHT
            }
            input_text_state_on_key_pressed(g, state, key | k_mask)
        }
        else if is_key_pressed(g, .UpArrow) && is_multiline {
            if io.key_ctrl {
                set_scroll_y_window(draw_window, max(draw_window.scroll.y - g.font_size, 0.0))
            }
            else {
                key :: if is_startend_key_down { STB_TEXTEDIT_K_TEXTSTART } else { STB_TEXTEDIT_K_UP }
                input_text_state_on_key_pressed(g, state, key | k_mask)
            }
        }
        else if is_key_pressed(g, .DownArrow) && is_multiline {
            if io.key_ctrl {
                set_scroll_y_window(draw_window, min(draw_window.scroll.y + g.font_size, get_scroll_max_y(g)))
            }
            else {
                key :: if is_startend_key_down { STB_TEXTEDIT_K_TEXTEND } else { STB_TEXTEDIT_K_DOWN }
                input_text_state_on_key_pressed(g, state, key | k_mask)
            }
        }
        else if is_key_pressed(g, .PageUp) && is_multiline {
            input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_PGUP | k_mask)
            scroll_y -= cast[f32](row_count_per_page) * g.font_size
        }
        else if is_key_pressed(g, .PageDown) && is_multiline {
            input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_PGDOWN | k_mask)
            scroll_y += cast[f32](row_count_per_page) * g.font_size
        }
        else if is_key_pressed(g, .Home) {
            input_text_state_on_key_pressed(
                g,
                state,
                if io.key_ctrl { STB_TEXTEDIT_K_TEXTSTART | k_mask } else { STB_TEXTEDIT_K_LINESTART | k_mask }
            )
        }
        else if is_key_pressed(g, .End) {
            input_text_state_on_key_pressed(
                g,
                state,
                if io.key_ctrl { STB_TEXTEDIT_K_TEXTEND | k_mask } else { STB_TEXTEDIT_K_LINEEND | k_mask }
            )
        }
        else if is_key_pressed(g, .Delete) && !is_readonly && !is_cut {
            if !input_text_state_has_selection(state) {
                /*
                 * OSX doesn't seem to have Super+Delete to delete until end-of-line, so we don't emulate that (as
                 * opposed to Super+Backspace)
                 */
                if is_wordmove_key_down {
                    input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_WORDRIGHT | STB_TEXTEDIT_K_SHIFT)
                }
            }
            input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_DELETE | k_mask)
        }
        else if is_key_pressed(g, .Backspace) && !is_readonly {
            if !input_text_state_has_selection(state) {
                if is_wordmove_key_down {
                    input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_WORDLEFT | STB_TEXTEDIT_K_SHIFT)
                }
                else if is_osx && io.key_ctrl && !io.key_alt && !io.key_super {
                    input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_LINESTART | STB_TEXTEDIT_K_SHIFT)
                }
            }
            input_text_state_on_key_pressed(g, state, STB_TEXTEDIT_K_BACKSPACE | k_mask)
        }
        else if is_enter || is_ctrl_enter || is_shift_enter || is_gamepad_validate {
            // Determine if we turn Enter into a \n character
            ctrl_enter_for_new_line :: (flags & ImGuiInputTextFlags_CtrlEnterForNewLine) != 0
            is_new_line :: is_multiline
                && !is_gamepad_validate
                && (is_shift_enter
                    || (is_enter && !ctrl_enter_for_new_line)
                    || (is_ctrl_enter && ctrl_enter_for_new_line))
            if !is_new_line {
                validated = true
                do_clear_active_id = true
                if io.config_input_text_enter_keep_active && !is_multiline && !is_ctrl_enter && !is_shift_enter {
                    // Queue reactivation, so that e.g. IsItemDeactivatedAfterEdit() will work. (#9001)
                    input_text_state_select_all(state) // No need to scroll
                    g.input_text_reactivate_id = id // Mark for reactivation on next frame
                }
            }
            else if !is_readonly {
                // Insert new line
                c : u32 = cast[u32]('\n')
                if input_text_filter_character(g, state, &c, callback, callback_user_data) {
                    input_text_state_on_char_pressed(state, c)
                }
            }
        }
        else if is_cancel {
            if (flags & ImGuiInputTextFlags_EscapeClearsAll) != 0 {
                if str_char_at(state.text_src, 0) != 0 {
                    revert_edit = true
                }
                else {
                    render_cursor = false
                    render_selection = false
                    do_clear_active_id = true
                }
            }
            else {
                do_clear_active_id = true
                revert_edit = true
                render_cursor = false
                render_selection = false
            }
        }
        else if is_undo || is_redo {
            input_text_state_on_key_pressed(g, state, if is_undo { STB_TEXTEDIT_K_UNDO } else { STB_TEXTEDIT_K_REDO })
            input_text_state_clear_selection(state)
        }
        else if is_select_all {
            input_text_state_select_all(state)
            state.cursor_follow = true
        }
        else if is_cut || is_copy {
            // Cut, Copy
            if g.platform_io.platform_set_clipboard_text_fn is_some {
                /*
                 * SetClipboardText() only takes null terminated strings + state->TextSrc may point to read-only user
                 * buffer, so we need to make a copy.
                 * Upstream copies the selection into g.TempBuffer to end it with a zero: a string has its count.
                 */
                ib :: if input_text_state_has_selection(state) {
                    min(state.stb.select_start, state.stb.select_end)
                }
                else {
                    0
                }
                ie :: if input_text_state_has_selection(state) {
                    max(state.stb.select_start, state.stb.select_end)
                }
                else {
                    state.text_len
                }
                set_clipboard_text(
                    g,
                    input_text_range(state.text_src, cast[usize](max(ib, 0)), cast[usize](max(ie, 0)))
                )
            }
            if is_cut {
                if !input_text_state_has_selection(state) {
                    input_text_state_select_all(state)
                }
                state.cursor_follow = true
                _ = stb_textedit_cut(state, state.stb)
            }
        }
        else if is_paste {
            clipboard :: input_text_cstr(get_clipboard_text(g))
            // Filter pasted buffer
            clipboard_filtered : u8[..]
            array_reserve(&clipboard_filtered, clipboard.count + 1)
            s : usize = 0
            loop {
                c : u32 = 0
                in_len :: im_text_char_from_utf8(&c, clipboard[min(s, clipboard.count)..])
                s += cast[usize](in_len)
                if !input_text_filter_character(g, state, &c, callback, callback_user_data, true) {
                    continue
                }
                c_utf8 : u8[5]
                _ = im_text_char_to_utf8(&c_utf8, c)
                out_len :: input_text_buf_strlen(c_utf8)
                for i in 0..<min(cast[usize](out_len), c_utf8.count) {
                    array_add(&clipboard_filtered, c_utf8[i])
                }
            }
            while s < clipboard.count
            if clipboard_filtered.count > 0 {
                // If everything was filtered, ignore the pasting operation
                _ = stb_textedit_paste(state, state.stb, clipboard_filtered[..])
                state.cursor_follow = true
            }
            array_free(&clipboard_filtered)
        }

        /*
         * Update render selection flag after events have been handled, so selection highlight can be displayed during
         * the same frame.
         */
        render_selection |= input_text_state_has_selection(state) && (RENDER_SELECTION_WHEN_INACTIVE || render_cursor)
    }

    // Process revert and user callbacks
    apply_new_text : string? = null
    apply_new_text_length : i32 = 0
    if g.active_id == id {
        assert(has_state, "InputText: active without its state")
        if revert_edit && !is_readonly {
            if (flags & ImGuiInputTextFlags_EscapeClearsAll) != 0 {
                // Clear input
                assert(str_char_at(state.text_src, 0) != 0, "InputText: clearing an empty text")
                apply_new_text = ""
                apply_new_text_length = 0
                value_changed = true
                stb_textedit_replace(state, state.stb, string_bytes(""))
            }
            else if input_text_state_text(state) != input_text_cstr(string_of_bytes(state.text_to_revert_to[..])) {
                revert_text :: string_of_bytes(
                    state.text_to_revert_to[0..<state.text_to_revert_to.count
                        - min(cast[usize](1), state.text_to_revert_to.count)]
                )
                apply_new_text = revert_text
                apply_new_text_length = cast[i32](revert_text.count)

                /*
                 * Restore initial value. Only return true if restoring to the initial value changes the current buffer
                 * contents.
                 * Push records into the undo stack so we can Ctrl+Z the revert operation itself
                 */
                value_changed = true
                stb_textedit_replace(state, state.stb, string_bytes(revert_text))
            }
        }

        // User callback
        if (flags
            & (ImGuiInputTextFlags_CallbackCompletion
                | ImGuiInputTextFlags_CallbackHistory
                | ImGuiInputTextFlags_CallbackEdit
                | ImGuiInputTextFlags_CallbackAlways))
            != 0 {
            callback_fn :: callback or_else compute[ImGuiInputTextCallback] {
                    assert(false, "InputText: a callback flag is set without a callback")
                    intrinsics.trap()
                }

            /*
             * The reason we specify the usage semantic (Completion/History) is that Completion needs to disable
             * keyboard TABBING at the moment.
             */
            event_flag : ImGuiInputTextFlags = 0
            event_key := ImGuiKey.None
            if (flags & ImGuiInputTextFlags_CallbackCompletion) != 0
                && shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.Tab), 0, id) {
                event_flag = ImGuiInputTextFlags_CallbackCompletion
                event_key = ImGuiKey.Tab
            }
            else if (flags & ImGuiInputTextFlags_CallbackHistory) != 0 && is_key_pressed(g, .UpArrow) {
                event_flag = ImGuiInputTextFlags_CallbackHistory
                event_key = ImGuiKey.UpArrow
            }
            else if (flags & ImGuiInputTextFlags_CallbackHistory) != 0 && is_key_pressed(g, .DownArrow) {
                event_flag = ImGuiInputTextFlags_CallbackHistory
                event_key = ImGuiKey.DownArrow
            }
            else if (flags & ImGuiInputTextFlags_CallbackEdit) != 0 && state.edited_this_frame {
                event_flag = ImGuiInputTextFlags_CallbackEdit
            }
            else if (flags & ImGuiInputTextFlags_CallbackAlways) != 0 {
                event_flag = ImGuiInputTextFlags_CallbackAlways
            }

            if event_flag != 0 {
                callback_data : ImGuiInputTextCallbackData
                callback_data.ctx = g.io.ctx
                callback_data.id = id
                callback_data.flags = flags
                callback_data.event_flag = event_flag
                callback_data.event_activated = (g.active_id == state.id && g.active_id_is_just_activated)
                callback_data.user_data = callback_user_data

                // FIXME-OPT: Undo stack reconcile needs a backup of the data until we rework API, see #7925
                callback_buf : mut u8[] = if is_readonly { buf } else { state.text_a[..] }
                // Upstream asserts callback_buf is text_src: a read-only field's text_src is a copy here
                text_end :: min(cast[usize](max(state.text_len, 0)) + 1, callback_buf.count)
                array_resize(&state.callback_text_backup, text_end)
                input_text_copy_bytes(state.callback_text_backup[..], 0, callback_buf[0..<text_end])

                callback_data.event_key = event_key
                callback_data.buf = callback_buf
                callback_data.buf_text_len = state.text_len
                callback_data.buf_size = state.buf_capacity
                callback_data.buf_dirty = false
                callback_data.cursor_pos = state.stb.cursor
                callback_data.selection_start = state.stb.select_start
                callback_data.selection_end = state.stb.select_end

                // Call user code
                _ = callback_fn(&callback_data)

                /*
                 * Read back what user may have modified
                 * Pointer may have been invalidated by a resize callback
                 */
                callback_buf = if is_readonly { buf } else { state.text_a[..] }
                // Invalid to modify those fields
                assert(
                    callback_data.buf.data == callback_buf.data,
                    "InputText: a callback replaced buf (only a resize callback may)"
                )
                assert(callback_data.buf_size == state.buf_capacity, "InputText: a callback changed buf_size")
                assert(callback_data.flags == flags, "InputText: a callback changed flags")
                if callback_data.buf_dirty || callback_data.cursor_pos != state.stb.cursor {
                    state.cursor_follow = true
                }
                state.stb.cursor = clamp(callback_data.cursor_pos, 0, callback_data.buf_text_len)
                state.stb.select_start = clamp(callback_data.selection_start, 0, callback_data.buf_text_len)
                state.stb.select_end = clamp(callback_data.selection_end, 0, callback_data.buf_text_len)
                if callback_data.buf_dirty {
                    /*
                     * Callback may update buffer and thus set buf_dirty even in read-only mode.
                     * You need to maintain BufTextLen if you change the text!
                     */
                    assert(
                        callback_data.buf_text_len == input_text_buf_strlen(callback_data.buf),
                        "InputText: a callback changed the text without setting buf_text_len"
                    )
                    backup :: state.callback_text_backup
                    input_text_reconcile_undo_state(
                        state,
                        string_of_bytes(backup[0..<backup.count - min(cast[usize](1), backup.count)]),
                        string_of_bytes(
                            callback_data.buf[0..<min(
                                cast[usize](max(callback_data.buf_text_len, 0)),
                                callback_data.buf.count
                            )]
                        )
                    )
                    // Assume correct length and valid UTF-8 from user, saves us an extra strlen()
                    state.text_len = callback_data.buf_text_len
                    state.edited_before = true
                    state.edited_this_frame = true
                    input_text_state_cursor_anim_reset(state)
                    if is_readonly {
                        // Upstream's text_src is buf itself here, so it reads the callback's text
                        input_text_state_load_read_only_text(state, buf)
                    }
                }
                state.text_src = string_of_bytes(state.text_a[..])
            }
        }

        /*
         * Write back result string if modified.
         * FIXME-OPT: Could mark dirty state from the stb_textedit callbacks
         */
        if !is_readonly {
            text :: input_text_state_text(state)
            if (g.last_item_data.item_flags & ImGuiItemFlags_LiveEditOnInputText) != 0 {
                // Apply when modified
                if text != input_text_cstr(string_of_bytes(buf))
                    || (is_mixed && (state.edited_this_frame || validated)) {
                    apply_new_text = text
                    apply_new_text_length = state.text_len
                    value_changed = true
                }
            }
            else {
                // Apply on validation/deactivation, otherwise cancel out previous apply attempts (e.g. revert)
                value_changed = (validated || do_clear_active_id || revert_edit)
                    && (text != input_text_cstr(string_of_bytes(buf)) || (is_mixed && validated))
                apply_new_text = if value_changed { text } else { null }
                apply_new_text_length = if value_changed { state.text_len } else { 0 }
            }
        }
    }

    /*
     * Handle reapplying final data on deactivation (see InputTextDeactivateHook() for details)
     * This is used when e.g. losing focus or tabbing out into another InputText() which may already be using the temp
     * buffer.
     */
    if g.input_text_deactivated_state.id == id {
        /*
         * The state only exists after an Edit. IsItemDeactivatedAfterEdit() is not valid in every code path (see
         * "widgets_inputtext_status_noliveedit" test).
         */
        if (g.active_id != id && is_item_deactivated(g))
            || (g.active_id == id && (flags & ImGuiInputTextFlags_TempInput) != 0) {
            deactivated_text :: input_text_cstr(string_of_bytes(g.input_text_deactivated_state.text_a[..]))
            if !is_readonly && deactivated_text != input_text_cstr(string_of_bytes(buf)) {
                deactivated_a :: g.input_text_deactivated_state.text_a
                apply_new_text = string_of_bytes(
                    deactivated_a[0..<deactivated_a.count - min(cast[usize](1), deactivated_a.count)]
                )
                apply_new_text_length = cast[i32](deactivated_a.count) - 1
                value_changed = true
                /*
                 * IMGUI_DEBUG_LOG("InputText(): apply Deactivated data for 0x%08X: \"%.*s\".\n", id,
                 * apply_new_text_length, apply_new_text);
                 */
            }
        }
        g.input_text_deactivated_state.id = 0
    }

    /*
     * Write back result to user buffer. This can currently only happen when (g.ActiveId == id) or when just
     * deactivated.
     * - As soon as the InputText() is active, our stored in-widget value gets priority over any underlying
     *   modification of the user buffer.
     * - Make sure we always reapply the live buffer back to the input/user buffer before clearing ActiveId, even
     *   though strictly speaking
     *   it was not modified on this frame. This allows the user to use InputText() without maintaining any user-side
     *   storage.
     *   (PS: if you use this property together with ImGuiInputTextFlags_CallbackResize, you are at the risk of
     *   recreating a temporary
     *    allocated/string object every frame. Which in the grand scheme of things is nothing, but isn't Dear ImGui's
     *   vibe).
     */
    match apply_new_text {
        case Some(new_text) => {
            assert(apply_new_text_length >= 0, "InputText: a negative length to apply")
            if is_resizable {
                callback_fn :: callback or_else compute[ImGuiInputTextCallback] {
                        assert(false, "InputText: ImGuiInputTextFlags_CallbackResize without a callback")
                        intrinsics.trap()
                    }
                callback_data : ImGuiInputTextCallbackData
                callback_data.ctx = g.io.ctx
                callback_data.id = id
                callback_data.flags = flags
                callback_data.event_flag = ImGuiInputTextFlags_CallbackResize
                callback_data.event_activated = (has_state && g.active_id == state.id && g.active_id_is_just_activated)
                callback_data.buf = buf
                callback_data.buf_text_len = apply_new_text_length
                callback_data.buf_size = max(buf_size, apply_new_text_length + 1)
                callback_data.user_data = callback_user_data
                _ = callback_fn(&callback_data)
                buf = callback_data.buf
                buf_size = callback_data.buf_size
                apply_new_text_length = min(callback_data.buf_text_len, buf_size - 1)
                assert(apply_new_text_length <= buf_size, "InputText: the resize callback's text is past its buffer")
            }
            // IMGUI_DEBUG_PRINT("InputText(\"%s\"): apply_new_text length %d\n", label, apply_new_text_length);

            /*
             * If the underlying buffer resize was denied or not carried to the next frame, apply_new_text_length+1 may
             * be >= buf_size.
             */
            im_strncpy(buf, new_text, cast[usize](max(min(apply_new_text_length + 1, buf_size), 0)))
        }
        case None => {}
    }

    /*
     * Release active ID at the end of the function (so e.g. pressing Return still does a final application of the
     * value)
     * Otherwise request text input ahead for next frame.
     */
    if g.active_id == id && do_clear_active_id {
        /*
         * Data already applied: avoid InputTextDeactivateHook() taking a record now or later if same id is activated
         * again without editing.
         */
        state.edited_before = false
        clear_active_id(g)
    }

    // Render frame
    if !is_multiline {
        render_nav_cursor(g, frame_bb, id)
        render_frame(g, frame_bb.min, frame_bb.max, get_color_u32(g, .FrameBg), true, style.frame_rounding)
    }

    draw_pos := if is_multiline { draw_window.dc.cursor_pos } else { frame_bb.min + style.frame_padding }
    // Not using frame_bb.Max because we have adjusted size
    clip_rect := ImRect.{frame_bb.min, f32.[frame_bb.min.x + inner_size.x, frame_bb.min.y + inner_size.y]}
    if is_multiline {
        clip_rect = rect_clip_with(clip_rect, draw_window.clip_rect)
    }

    /*
     * Set upper limit of single-line InputTextEx() at 2 million characters strings. The current pathological worst
     * case is a long line
     * without any carriage return, which would makes ImFont::RenderText() reserve too many vertices and probably
     * crash. Avoid it altogether.
     * Note that we only use this limit on single-line InputText(), so a pathologically large line on a
     * InputTextMultiline() would still crash.
     */
    buf_display_max_length :: 2 * 1024 * 1024
    buf_display := if buf_display_from_state { string_of_bytes(state.text_a[..]) } else { string_of_bytes(buf) }
    buf_display_end : usize? = null // We have specialized paths below for setting the length

    /*
     * Display hint when contents is empty
     * At this point we need to handle the possibility that a callback could have modified the underlying buffer
     * (#8368)
     */
    new_is_displaying_hint :: (hint is_some
        && (if buf_display_from_state {
            str_char_at(string_of_bytes(state.text_a[..]), 0)
        }
        else {
            str_char_at(string_of_bytes(buf), 0)
        })
            == 0)
        && !is_mixed
    if new_is_displaying_hint != is_displaying_hint {
        if is_password && !is_displaying_hint {
            pop_password_font(g)
        }
        is_displaying_hint = new_is_displaying_hint
        if is_password && !is_displaying_hint {
            push_password_font(g)
        }
    }
    is_displaying_mixed :: is_mixed && g.active_id != id && apply_new_text is_none
    if is_displaying_mixed && g.mixed_value_label is_some {
        mixed_value_label :: g.mixed_value_label or_else ""
        buf_display = mixed_value_label
        buf_display_end = mixed_value_label.count
        render_cursor = false
        render_selection = false
    }
    else if is_displaying_hint {
        hint_text :: hint or_else ""
        buf_display = hint_text
        buf_display_end = hint_text.count
    }
    else {
        if render_cursor || render_selection || g.active_id == id {
            buf_display_end = cast[usize](max(state.text_len, 0))
        }
        else if is_multiline && !is_wordwrap {
            // Inactive multi-line: end of buffer will be output by InputTextLineIndexBuild() special strchr() path.
            buf_display_end = null
        }
        else {
            buf_display_end = input_text_cstr(buf_display).count
        }
    }

    // Calculate visibility
    line_visible_n0 : i32 = 0
    line_visible_n1 : i32 = 1
    if is_multiline {
        calc_clip_rect_visible_items_y(clip_rect, draw_pos, g.font_size, &line_visible_n0, &line_visible_n1)
    }

    // Build line index for easy data access (makes code below simpler and faster)
    line_index :: &g.input_text_line_index
    array_resize(&line_index.offsets, 0)
    line_count : i32 = 1
    if is_multiline {
        /*
         * If scrolling is expected to change build full index.
         * FIXME-OPT: Could append to index when new value of line_visible_n1 becomes bigger, see second call to
         * CalcClipRectVisibleItemsY() below.
         */
        will_scroll_y :: has_state
            && ((state.cursor_follow && render_cursor)
                || (state.cursor_center_y && (render_cursor || render_selection)))
        built_end : usize = 0
        line_count = input_text_line_index_build(
            g,
            flags,
            line_index,
            buf_display,
            buf_display_end,
            wrap_width,
            if will_scroll_y { INT_MAX } else { line_visible_n1 + 1 },
            if buf_display_end is_some { null } else { &built_end }
        )
        if buf_display_end is_none {
            buf_display_end = built_end
        }
    }
    display :: buf_display[0..<min(buf_display_end or_else 0, buf_display.count)]
    line_index.end_offset = cast[i32](display.count)
    line_visible_n1 = min(line_visible_n1, line_count)

    // Store text height (we don't need width)
    text_size_y :: cast[f32](line_count) * g.font_size
    /*
     * GetForegroundDrawList()->AddRect(draw_pos + ImVec2(0, line_visible_n0 * g.FontSize), draw_pos +
     * ImVec2(frame_size.x, line_visible_n1 * g.FontSize), IM_COL32(255, 0, 0, 255));
     */

    // Calculate blinking cursor position
    cursor_offset :: if render_cursor && has_state {
        input_text_line_index_get_pos_offset(g, state, line_index, display, state.stb.cursor)
    }
    else {
        f32.[0.0, 0.0]
    }
    draw_scroll : ImVec2 = f32.[0.0, 0.0]

    // Render text. We currently only render selection when the widget is active or while scrolling.
    text_col :: get_color_u32(
        g,
        if is_displaying_mixed {
            ImGuiCol_TextMixedValue
        }
        else if is_displaying_hint {
            ImGuiCol.TextDisabled
        }
        else {
            ImGuiCol.Text
        }
    )
    if render_cursor || render_selection {
        /*
         * Render text (with cursor and selection)
         * This is going to be messy. We need to:
         * - Display the text (this alone can be more easily clipped)
         * - Handle scrolling, highlight selection, display cursor (those all require some form of 1d->2d cursor
         *   position calculation)
         * - Measure text height (for scrollbar)
         * We are attempting to do most of that in **one main pass** to minimize the computation cost (non-negligible
         * for a large amount of text) + 2nd pass for selection rendering (we could merge them by an extra refactoring
         * effort)
         * FIXME: This should occur on buf_display but we'd need to maintain cursor/select_start/select_end for UTF-8.
         */
        assert(has_state, "InputText: rendering a cursor without its state")
        state.line_count = line_count

        // Scroll
        new_scroll_y := scroll_y
        if render_cursor && state.cursor_follow {
            // Horizontal scroll in chunks of quarter width
            if (flags & ImGuiInputTextFlags_NoHorizontalScroll) == 0 {
                scroll_increment_x :: inner_size.x * 0.25
                visible_width :: inner_size.x - style.frame_padding.x
                if cursor_offset.x < state.scroll.x {
                    state.scroll.x = im_trunc(max(cast[f32](0.0), cursor_offset.x - scroll_increment_x))
                }
                else if cursor_offset.x - visible_width >= state.scroll.x {
                    state.scroll.x = im_trunc(cursor_offset.x - visible_width + scroll_increment_x)
                }
            }
            else {
                state.scroll.x = 0.0
            }

            // Vertical scroll
            if is_multiline {
                // Test if cursor is vertically visible
                if cursor_offset.y - g.font_size < scroll_y {
                    new_scroll_y = max(cast[f32](0.0), cursor_offset.y - g.font_size)
                }
                else if cursor_offset.y - (inner_size.y - style.frame_padding.y * 2.0) >= scroll_y {
                    new_scroll_y = cursor_offset.y - inner_size.y + style.frame_padding.y * 2.0
                }
            }
            state.cursor_follow = false
        }
        if state.cursor_center_y {
            if is_multiline {
                new_scroll_y = cursor_offset.y - g.font_size - (inner_size.y * 0.5 - style.frame_padding.y)
            }
            state.cursor_center_y = false
            render_cursor = false
        }
        if new_scroll_y != scroll_y {
            scroll_max_y :: max((text_size_y + style.frame_padding.y * 2.0) - inner_size.y, 0.0)
            scroll_y = clamp(new_scroll_y, 0.0, scroll_max_y)
            draw_pos.y += (draw_window.scroll.y - scroll_y) // Manipulate cursor pos immediately avoid a frame of lag
            draw_window.scroll.y = scroll_y
            calc_clip_rect_visible_items_y(clip_rect, draw_pos, g.font_size, &line_visible_n0, &line_visible_n1)
            line_visible_n1 = min(line_visible_n1, line_count)
        }

        // Draw selection
        draw_scroll.x = state.scroll.x
        if render_selection {
            /*
             * FIXME: current code flow mandate that render_cursor is always true here, we are leaving the transparent
             * one for tests.
             */
            bg_color :: get_color_u32(g, .TextSelectedBg, if render_cursor { 1.0 } else { 0.6 })
            // FIXME-DPI: those offsets should be part of the style? they don't play so well with multi-line selection.
            bg_offy_up :: if is_multiline { cast[f32](0.0) } else { -1.0 }
            bg_offy_dn :: if is_multiline { cast[f32](0.0) } else { 2.0 }
            // So we can see selected empty lines
            bg_eol_width :: im_trunc(font_baked_get_char_advance(input_text_font_baked(g), cast[u32](' ')) * 0.50)

            text_selected_begin :: cast[usize](max(min(state.stb.select_start, state.stb.select_end), 0))
            text_selected_end :: cast[usize](max(max(state.stb.select_start, state.stb.select_end), 0))
            for line_n in line_visible_n0..<line_visible_n1 {
                p :: display.count - text_index_get_line_begin(line_index, display, line_n).count
                p_eol := display.count - text_index_get_line_end(line_index, display, line_n).count
                p_eol_is_wrap :: (p_eol < display.count && str_char_at(display, p_eol) != '\n')
                if p_eol_is_wrap {
                    p_eol += 1
                }
                line_selected_begin :: if text_selected_begin > p { text_selected_begin } else { p }
                line_selected_end :: if text_selected_end < p_eol { text_selected_end } else { p_eol }

                rect_width := cast[f32](0.0)
                if line_selected_begin < line_selected_end {
                    rect_width += calc_text_size(g, input_text_range(display, line_selected_begin, line_selected_end)).x
                }
                if text_selected_begin <= p_eol && text_selected_end > p_eol && !p_eol_is_wrap {
                    rect_width += bg_eol_width // So we can see selected empty lines
                }
                if rect_width == 0.0 {
                    continue
                }

                rect : ImRect
                rect.min.x = draw_pos.x
                    - draw_scroll.x
                    + calc_text_size(g, input_text_range(display, p, line_selected_begin)).x
                rect.min.y = draw_pos.y - draw_scroll.y + cast[f32](line_n) * g.font_size
                rect.max.x = rect.min.x + rect_width
                rect.max.y = rect.min.y + bg_offy_dn + g.font_size
                rect.min.y += bg_offy_up
                rect = rect_clip_with(rect, clip_rect)
                draw_list_add_rect_filled(draw_window.draw_list, rect.min, rect.max, bg_color)
            }
        }
    }

    // Find render position for right alignment (single-line only)
    if g.active_id != id && (flags & ImGuiInputTextFlags_ElideLeft) != 0 && !render_cursor && !render_selection {
        draw_pos.x = min(
            draw_pos.x,
            frame_bb.max.x - calc_text_size(g, input_text_cstr(buf_display)).x - style.frame_padding.x
        )
    }
    // draw_scroll.x = state->Scroll.x; // Preserve scroll when inactive?

    // Render text
    if (is_multiline || display.count < buf_display_max_length)
        && (text_col & IM_COL32_A_MASK) != 0
        && (line_visible_n0 < line_visible_n1) {
        text_begin :: display.count - text_index_get_line_begin(line_index, display, line_visible_n0).count
        text_end :: display.count - text_index_get_line_end(line_index, display, line_visible_n1 - 1).count
        font_render_text(
            input_text_font(g),
            draw_window.draw_list,
            g.font_size,
            draw_pos - draw_scroll + f32.[0.0, cast[f32](line_visible_n0) * g.font_size],
            text_col,
            rect_as_vec4(&clip_rect),
            input_text_range(display, text_begin, text_end),
            wrap_width,
            ImDrawTextFlags_WrapKeepBlanks | ImDrawTextFlags_CpuFineClip
        )
    }

    // Render blinking cursor
    if render_cursor {
        state.cursor_anim += io.delta_time
        cursor_is_visible :: (!g.io.config_input_text_cursor_blink)
            || (state.cursor_anim <= 0.0)
            || im_mod(state.cursor_anim, 1.20) <= 0.80
        cursor_screen_pos :: im_trunc_vec2(draw_pos + cursor_offset - draw_scroll)
        cursor_screen_rect :: ImRect.{
            f32.[cursor_screen_pos.x, cursor_screen_pos.y - g.font_size + 1.0],
            f32.[cursor_screen_pos.x + 1.0, cursor_screen_pos.y - 1.0]
        }
        if cursor_is_visible && rect_overlaps(cursor_screen_rect, clip_rect) {
            draw_list_add_line_v(
                draw_window.draw_list,
                cursor_screen_rect.min.x,
                cursor_screen_rect.min.y,
                cursor_screen_rect.max.y,
                get_color_u32(g, .InputTextCursor),
                style.input_text_cursor_size,
                ImDrawFlags_StrokeInside
            )
        }

        /*
         * Notify OS of text input position for advanced IME (-1 x offset so that Windows IME can cover our cursor. Bit
         * of an extra nicety.)
         * This is required for some backends (SDL3) to start emitting character/text inputs.
         * As per #6341, make sure we don't set that on the deactivating frame.
         */
        if !is_readonly && g.active_id == id {
            ime_data :: &g.platform_ime_data // (this is a public struct, passed to io.Platform_SetImeDataFn() handler)
            ime_data.want_visible = true
            ime_data.want_text_input = true
            ime_data.input_pos = f32.[cursor_screen_pos.x - 1.0, cursor_screen_pos.y - g.font_size]
            ime_data.input_line_height = g.font_size
            ime_data.viewport_id = window_must_viewport(window).id
        }
    }

    if is_password && !is_displaying_hint {
        pop_password_font(g)
    }

    if is_multiline {
        /*
         * For focus requests to work on our multiline we need to ensure our child ItemAdd() call specifies the
         * ImGuiItemFlags_Inputable (see #4761, #7870)...
         */
        dummy(g, f32.[0.0, text_size_y + style.frame_padding.y])
        g.next_item_data.item_flags_set |= ImGuiItemFlags_Inputable | ImGuiItemFlags_NoTabStop
        end_child(g)
        item_data_backup.status_flags |= (g.last_item_data.status_flags & ImGuiItemStatusFlags_HoveredWindow)

        /*
         * ...and then we need to undo the group overriding last item data, which gets a bit messy as EndGroup() tries
         * to forward scrollbar being active...
         * FIXME: This quite messy/tricky, should attempt to get rid of the child window.
         */
        end_group(g)
        if g.last_item_data.id == 0 || g.last_item_data.id != get_window_scrollbar_id(g, draw_window, .Y) {
            g.last_item_data.id = id
            g.last_item_data.item_flags = item_data_backup.item_flags
            g.last_item_data.status_flags = item_data_backup.status_flags
        }
    }
    if has_state && is_readonly {
        state.text_src = ""
    }

    // Log as text
    if g.log_enabled && (!is_password || is_displaying_hint) {
        log_set_next_text_decoration(g, "{", "}")
        log_rendered_text(g, &draw_pos, display)
    }

    if label_size.x > 0 {
        render_text(
            g,
            f32.[frame_bb.max.x + style.item_inner_spacing.x, frame_bb.min.y + style.frame_padding.y],
            label_shown,
            false
        )
    }

    if has_state && validated {
        state.validated_this_frame = true
    }
    if value_changed {
        mark_item_edited(g, id)
    }

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags | ImGuiItemStatusFlags_Inputable)
    if (flags & ImGuiInputTextFlags_EnterReturnsTrue) != 0 {
        return validated
    }
    else {
        return value_changed
    }
}

/**
 * A read-only field's text copied into text_a, which text_src views, with a zero after it. The port's own.
 *
 * Upstream points a read-only field's TextSrc at the user's buf for the call. The port's text_src is a field of the
 * context, which can't hold a view of a caller's buffer (it may be on the caller's stack), so the text is copied
 * while the field has its state; the user's buf stays what's displayed and handed to callbacks, as upstream's.
 */
input_text_state_load_read_only_text :: fn(state : ptr[mut ImGuiInputTextState], buf : u8[]) {
    n :: input_text_buf_strlen(buf)
    if cast[usize](n) + 1 > state.text_a.count {
        array_resize(&state.text_a, cast[usize](n) + 1)
    }
    input_text_copy_bytes(state.text_a[..], 0, buf[0..<min(cast[usize](n), buf.count)])
    state.text_a[min(cast[usize](n), state.text_a.count - 1)] = 0
}

debug_node_input_text_state :: fn(g : ptr[mut ImGuiContext], state : ptr[mut ImGuiInputTextState]) {
    stb_state :: state.stb
    undo_state :: &stb_state.undostate
    text(g, "ID: 0x%{08X}, ActiveID: 0x%{08X}", state.id, g.active_id)
    debug_locate_item_on_hover(g, state.id)
    side :: if (state.flags & ImGuiInputTextFlags_WordWrap) != 0 {
        if state.last_move_direction_lr == cast[i8](ImGuiDir.Left) {
            " (L)"
        }
        else {
            " (R)"
        }
    }
    else {
        ""
    }
    text(
        g,
        "TextLen: %1, Cursor: %2%3, Selection: %4..%5",
        state.text_len,
        stb_state.cursor,
        side,
        stb_state.select_start,
        stb_state.select_end
    )
    text(g, "BufCapacity: %, LineCount: %", state.buf_capacity, state.line_count)
    text(g, "(Internal Buffer: TextA Size: %, Capacity: %)", state.text_a.count, state.text_a.capacity)
    text(g, "has_preferred_x: % (%{.2})", stb_state.has_preferred_x, stb_state.preferred_x)
    text(
        g,
        "undo_point: %, redo_point: %, undo_char_point: %, redo_char_point: %",
        undo_state.undo_point,
        undo_state.redo_point,
        undo_state.undo_char_point,
        undo_state.redo_char_point
    )
    // Visualize undo state
    if begin_child(
        g,
        "undopoints",
        f32.[0.0, get_text_line_height(g) * 10],
        ImGuiChildFlags_Borders | ImGuiChildFlags_ResizeY
    ) {
        push_style_var(g, .ItemSpacing, f32.[0, 0])
        for n in 0..<IMSTB_TEXTEDIT_UNDOSTATECOUNT {
            undo_rec :: &undo_state.undo_rec[n]
            undo_rec_type :: if n < cast[i32](undo_state.undo_point) {
                "u"
            }
            else if n >= cast[i32](undo_state.redo_point) {
                "r"
            }
            else {
                " "
            }
            if undo_rec_type == " " {
                begin_disabled(g)
            }
            buf_preview_len :: if undo_rec_type != " " && undo_rec.char_storage != -1 {
                undo_rec.insert_length
            }
            else {
                0
            }
            buf_preview_str :: string_rest(string_of_bytes(undo_state.undo_char[..]), undo_rec.char_storage)
            text(
                g,
                "%1 [%2{02}] where %3{03}, insert %4{03}, delete %5{03}, char_storage %6{03} \"%7\"",
                undo_rec_type,
                n,
                undo_rec.where,
                undo_rec.insert_length,
                undo_rec.delete_length,
                undo_rec.char_storage,
                buf_preview_str[0..<min(cast[usize](max(buf_preview_len, 0)), buf_preview_str.count)]
            )
            if undo_rec_type == " " {
                end_disabled(g)
            }
        }
        pop_style_var(g)
    }
    end_child(g)
}
