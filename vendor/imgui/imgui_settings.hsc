package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section SETTINGS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_SETTINGS_PORTED :: false

// [SECTION] SETTINGS

// Called by NewFrame()
update_settings :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateSettings isn't ported")
}

mark_ini_settings_dirty_none :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("MarkIniSettingsDirty isn't ported")
}

mark_ini_settings_dirty :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("MarkIniSettingsDirty isn't ported")
}

add_settings_handler :: fn(g : ptr[mut ImGuiContext], handler : ptr[ImGuiSettingsHandler]) {
    not_ported("AddSettingsHandler isn't ported")
}

remove_settings_handler :: fn(g : ptr[mut ImGuiContext], type_name : string) {
    not_ported("RemoveSettingsHandler isn't ported")
}

find_settings_handler :: fn(g : ptr[mut ImGuiContext], type_name : string) -> ptr[mut ImGuiSettingsHandler]? {
    not_ported("FindSettingsHandler isn't ported")
}

// Clear all settings (windows, tables, docking etc.)
clear_ini_settings :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ClearIniSettings isn't ported")
}

cleanup_ini_settings :: fn(g : ptr[mut ImGuiContext], args : ptr[mut ImGuiSettingsCleanupArgs]) {
    not_ported("CleanupIniSettings isn't ported")
}

load_ini_settings_from_disk :: fn(g : ptr[mut ImGuiContext], ini_filename : string) {
    not_ported("LoadIniSettingsFromDisk isn't ported")
}

/*
 * Zero-tolerance, no error reporting, cheap .ini parsing
 * Set ini_size==0 to let us use strlen(ini_data). Do not call this function with a 0 if your buffer is actually empty!
 */
load_ini_settings_from_memory :: fn(g : ptr[mut ImGuiContext], ini_data : string, ini_size : usize) {
    not_ported("LoadIniSettingsFromMemory isn't ported")
}

save_ini_settings_to_disk :: fn(g : ptr[mut ImGuiContext], ini_filename : string) {
    not_ported("SaveIniSettingsToDisk isn't ported")
}

/*
 * Call registered handlers (e.g. SettingsHandlerWindow_WriteAll() + custom handlers) to write their stuff into a text
 * buffer
 */
save_ini_settings_to_memory :: fn(g : ptr[mut ImGuiContext], out_size : ptr[mut usize]) -> string {
    not_ported("SaveIniSettingsToMemory isn't ported")
}

create_new_window_settings :: fn(g : ptr[mut ImGuiContext], name : string) -> ptr[mut ImGuiWindowSettings]? {
    not_ported("CreateNewWindowSettings isn't ported")
}

/*
 * We don't provide a FindWindowSettingsByName() because Docking system doesn't always hold on names.
 * This is called once per window .ini entry + once per newly instantiated window.
 */
find_window_settings_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiWindowSettings]? {
    not_ported("FindWindowSettingsByID isn't ported")
}

// This is faster if you are holding on a Window already as we don't need to perform a search.
find_window_settings_by_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow]
) -> ptr[mut ImGuiWindowSettings]? {
    not_ported("FindWindowSettingsByWindow isn't ported")
}

/*
 * This will revert window to its initial state, including enabling the ImGuiCond_FirstUseEver/ImGuiCond_Once conditions
 * once more.
 */
clear_window_settings :: fn(g : ptr[mut ImGuiContext], name : string) {
    not_ported("ClearWindowSettings isn't ported")
}

window_settings_handler_clear_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    not_ported("WindowSettingsHandler_ClearAll isn't ported")
}

window_settings_handler_cleanup :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    args : ptr[mut ImGuiSettingsCleanupArgs]
) {
    not_ported("WindowSettingsHandler_Cleanup isn't ported")
}

window_settings_handler_read_open :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    name : string
) -> rawptr {
    not_ported("WindowSettingsHandler_ReadOpen isn't ported")
}

window_settings_handler_read_line :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    entry : rawptr,
    line : string
) {
    not_ported("WindowSettingsHandler_ReadLine isn't ported")
}

// Apply to existing windows (if any)
window_settings_handler_apply_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    not_ported("WindowSettingsHandler_ApplyAll isn't ported")
}

window_settings_handler_write_all :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    not_ported("WindowSettingsHandler_WriteAll isn't ported")
}
