package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Value helpers
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_VALUE_PORTED :: false

// [SECTION] Widgets: Value helpers

value :: fn(g : ptr[mut ImGuiContext], prefix : string, b : bool) {
    not_ported("Value isn't ported")
}

value_int :: fn(g : ptr[mut ImGuiContext], prefix : string, v : i32) {
    not_ported("Value isn't ported")
}

value_float :: fn(g : ptr[mut ImGuiContext], prefix : string, v : f32, float_format : string) {
    not_ported("Value isn't ported")
}
