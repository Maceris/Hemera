package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section LOCALIZATION
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_LOCALIZATION_PORTED :: false

// [SECTION] LOCALIZATION

localize_register_entries :: fn(g : ptr[mut ImGuiContext], entries : ptr[ImGuiLocEntry], count : i32) {
    not_ported("LocalizeRegisterEntries isn't ported")
}
