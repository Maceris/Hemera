package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiTextFilter
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_TEXT_FILTER_PORTED :: false

// [SECTION] ImGuiTextFilter

text_filter_draw :: fn(
    g : ptr[mut ImGuiContext],
    text_filter : ptr[mut ImGuiTextFilter],
    label : string = "Filter"
) -> bool {
    not_ported("ImGuiTextFilter::Draw isn't ported")
}

// Use ImGui::SetNextItemWidth() manually if you want to use this.
text_filter_draw_with_hint :: fn(
    g : ptr[mut ImGuiContext],
    text_filter : ptr[mut ImGuiTextFilter],
    label : string = "Filter",
    hint : string = "incl -excl"
) -> bool {
    not_ported("ImGuiTextFilter::DrawWithHint isn't ported")
}

// Parse filter and split into a format optimal for PassFilter()
/** Update internal data when filter changes */
text_filter_build :: fn(text_filter : ptr[mut ImGuiTextFilter]) {
    not_ported("ImGuiTextFilter::Build isn't ported")
}

// FIXME: Could use a specialized ImStristr() + pre-convert our filter to uppercase.
text_filter_pass_filter :: fn(text_filter : ptr[ImGuiTextFilter], text : string) -> bool {
    not_ported("ImGuiTextFilter::PassFilter isn't ported")
}
