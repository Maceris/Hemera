package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section PLATFORM DEPENDENT HELPERS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_PLATFORM_HELPERS_PORTED :: false

// [SECTION] PLATFORM DEPENDENT HELPERS

// Local Dear ImGui-only clipboard implementation, if user hasn't defined better clipboard handlers.
platform_get_clipboard_text_fn_default_impl :: fn(g : ptr[mut ImGuiContext]) -> string {
    not_ported("Platform_GetClipboardTextFn_DefaultImpl isn't ported")
}

platform_set_clipboard_text_fn_default_impl :: fn(g : ptr[mut ImGuiContext], text : string) {
    not_ported("Platform_SetClipboardTextFn_DefaultImpl isn't ported")
}

platform_open_in_shell_fn_default_impl :: fn(g : ptr[mut ImGuiContext], a1 : string) -> bool {
    not_ported("Platform_OpenInShellFn_DefaultImpl isn't ported")
}

platform_set_ime_data_fn_default_impl :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiViewport],
    a2 : ptr[mut ImGuiPlatformImeData]
) {
    not_ported("Platform_SetImeDataFn_DefaultImpl isn't ported")
}

// Setup default ImGuiPlatformIO clipboard/IME handlers
initialize_default_platform_handlers :: fn(platform_io : ptr[mut ImGuiPlatformIO]) {
    not_ported("InitializeDefaultPlatformHandlers isn't ported")
}
