package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiTextBuffer, ImGuiTextIndex
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_TEXT_BUFFER_PORTED :: false

// [SECTION] ImGuiTextBuffer, ImGuiTextIndex

// Upstream's static: char ImGuiTextBuffer::EmptyString[1] = { 0 }

text_buffer_append :: fn(text_buffer : ptr[mut ImGuiTextBuffer], str : string) {
    not_ported("ImGuiTextBuffer::append isn't ported")
}

text_buffer_appendf :: fn(text_buffer : ptr[mut ImGuiTextBuffer], format_string : string, args : any...) {
    not_ported("ImGuiTextBuffer::appendf isn't ported")
}

text_index_append :: fn(text_index : ptr[mut ImGuiTextIndex], base : string, old_size : i32, new_size : i32) {
    not_ported("ImGuiTextIndex::append isn't ported")
}
