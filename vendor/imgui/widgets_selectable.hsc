package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Selectable
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_SELECTABLE_PORTED :: false

// [SECTION] Widgets: Selectable

/*
 * Tip: pass a non-visible label (e.g. "##hello") then you can use the space to draw other text or an image.
 * But you need to make sure the ID is unique, e.g. enclose calls in PushID/PopID or use ##unique_id.
 * With this scheme, ImGuiSelectableFlags_SpanAllColumns and ImGuiSelectableFlags_AllowOverlap are also frequently used
 * flags. FIXME: Selectable() with (size.x == 0.0f) and (SelectableTextAlign.x > 0.0f) followed by SameLine() is
 * currently not supported.
 */
selectable :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    selected : bool,
    flags : ImGuiSelectableFlags,
    size_arg : ImVec2
) -> bool {
    not_ported("Selectable isn't ported")
}

selectable_bool_ptr :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    p_selected : ptr[mut bool],
    flags : ImGuiSelectableFlags,
    size_arg : ImVec2
) -> bool {
    not_ported("Selectable isn't ported")
}
