package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Text, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TEXT_PORTED :: false

// [SECTION] Widgets: Text, etc.

text_ex :: fn(g : ptr[mut ImGuiContext], text : string, flags : ImGuiTextFlags) {
    not_ported("TextEx isn't ported")
}

/*
 * Note that all functions taking format strings in the API may be passed ("%s", text) or ("%.*s", text_len, text),
 * which will automatically bypass the formatter.
 */
/**
 * TextUnformatted: a line of text, as is; text after "##" is shown, as upstream's shows it. Text, which formats its
 * values into it first, isn't ported yet.
 */
text_unformatted :: fn(g : ptr[mut ImGuiContext], line : string) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    bytes :: string_bytes(line)
    text_pos :: window.dc.cursor_pos + f32.[0, window.dc.curr_line_text_base_offset]
    size :: font_calc_text_size_a(g.atlas, g.font_size, bytes)
    text_size :: f32.[im_trunc(size.x + 0.99999), size.y]
    bb :: ImRect.{text_pos, text_pos + text_size}
    item_size(g, text_size, 0)
    if !item_add(g, bb, 0) {
        return void
    }
    draw_list_add_text_font(&window.draw_list, g.atlas, g.font_size, bb.min, get_color_u32(g, .Text), bytes)
}

text :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("Text isn't ported")
}

text_colored :: fn(g : ptr[mut ImGuiContext], col : ImVec4, format_string : string, args : any...) {
    not_ported("TextColored isn't ported")
}

text_disabled :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("TextDisabled isn't ported")
}

text_wrapped :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("TextWrapped isn't ported")
}

text_aligned :: fn(g : ptr[mut ImGuiContext], align_x : f32, width : f32, format_string : string, args : any...) {
    not_ported("TextAligned isn't ported")
}

label_text :: fn(g : ptr[mut ImGuiContext], label : string, format_string : string, args : any...) {
    not_ported("LabelText isn't ported")
}

bullet_text :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("BulletText isn't ported")
}
