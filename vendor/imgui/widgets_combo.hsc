package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: ComboBox
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_COMBO_PORTED :: false

// [SECTION] Widgets: ComboBox

calc_max_popup_height_from_item_count :: fn(g : ptr[mut ImGuiContext], items_count : i32) -> f32 {
    not_ported("CalcMaxPopupHeightFromItemCount isn't ported")
}

begin_combo :: fn(g : ptr[mut ImGuiContext], label : string, preview_value : string, flags : ImGuiComboFlags) -> bool {
    not_ported("BeginCombo isn't ported")
}

begin_combo_popup :: fn(g : ptr[mut ImGuiContext], popup_id : ImGuiID, bb : ImRect, flags : ImGuiComboFlags) -> bool {
    not_ported("BeginComboPopup isn't ported")
}

end_combo :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndCombo isn't ported")
}

/*
 * Submit preview contents for BeginCombo()/EndCombo(), to display contents that's more than just a text label.
 * - [BETA] See GitHub issues: #1658, #4168.
 * - Make sure you call this after EndCombo().
 * - The preview is designed to only host non-interactive elements.
 * - Not compatible with ImGuiComboFlags_WidthFitPreview.
 * - 2026-09-08 (1.93.0): removed ImGuiComboFlags_CustomPreview. You can use BeginComboPreview()/EndComboPreview()
 *   without an extra flag.
 */
begin_combo_preview :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginComboPreview isn't ported")
}

end_combo_preview :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndComboPreview isn't ported")
}

// Getter for the old Combo() API: const char*[]
items_array_getter :: fn(data : rawptr, idx : i32) -> string {
    not_ported("Items_ArrayGetter isn't ported")
}

// Getter for the old Combo() API: "item1\0item2\0item3\0"
items_single_string_getter :: fn(data : rawptr, idx : i32) -> string {
    not_ported("Items_SingleStringGetter isn't ported")
}

// Old API, prefer using BeginCombo() nowadays if you can.
combo_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    getter : (fn(a0 : rawptr, a1 : i32) -> string),
    user_data : rawptr,
    items_count : i32,
    popup_max_height_in_items : i32
) -> bool {
    not_ported("Combo isn't ported")
}

// Combo box helper allowing to pass an array of strings.
combo_str_array :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    items : string[],
    height_in_items : i32
) -> bool {
    not_ported("Combo isn't ported")
}

/*
 * Combo box helper allowing to pass all items in a single string literal holding multiple zero-terminated items
 * "item1\0item2\0"
 */
combo :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    items_separated_by_zeros : string,
    height_in_items : i32
) -> bool {
    not_ported("Combo isn't ported")
}
