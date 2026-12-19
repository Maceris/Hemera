package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: ColorEdit, ColorPicker, ColorButton, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_COLOR_PORTED :: false

// [SECTION] Widgets: ColorEdit, ColorPicker, ColorButton, etc.

color_edit3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[3]],
    flags : ImGuiColorEditFlags
) -> bool {
    not_ported("ColorEdit3 isn't ported")
}

color_edit_restore_h :: fn(g : ptr[mut ImGuiContext], col : ptr[f32], h : ptr[mut f32]) {
    not_ported("ColorEditRestoreH isn't ported")
}

/*
 * ColorEdit supports RGB and HSV inputs. In case of RGB input resulting color may have undefined hue and/or saturation.
 * Since widget displays both RGB and HSV values we must preserve hue and saturation to prevent these values resetting.
 */
color_edit_restore_hs :: fn(
    g : ptr[mut ImGuiContext],
    col : ptr[f32],
    h : ptr[mut f32],
    s : ptr[mut f32],
    v : ptr[mut f32]
) {
    not_ported("ColorEditRestoreHS isn't ported")
}

/*
 * Edit colors components (each component in 0.0f..1.0f range).
 * See enum ImGuiColorEditFlags_ for available options. e.g. Only access 3 floats if ImGuiColorEditFlags_NoAlpha flag is
 * set. With typical options: Left-click on color square to open color picker. Right-click to open option menu.
 * Ctrl+Click over input fields to edit them and TAB to go to next item.
 */
color_edit4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[4]],
    flags : ImGuiColorEditFlags
) -> bool {
    not_ported("ColorEdit4 isn't ported")
}

color_picker3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[3]],
    flags : ImGuiColorEditFlags
) -> bool {
    not_ported("ColorPicker3 isn't ported")
}

/*
 * Helper for RenderArrowsForVerticalBar(). 'pos' is position of the arrow tip. half_sz.x is length from base to tip.
 * half_sz.y is length on each side.
 */
render_arrow_pointing_at :: fn(
    draw_list : ptr[mut ImDrawList],
    p : ImVec2,
    half_sz : ImVec2,
    direction : ImGuiDir,
    col : u32
) {
    not_ported("RenderArrowPointingAt isn't ported")
}

// Helper for ColorPicker4()
render_arrows_for_vertical_bar :: fn(
    draw_list : ptr[mut ImDrawList],
    p : ImVec2,
    half_sz : ImVec2,
    bar_w : f32,
    alpha : f32
) {
    not_ported("RenderArrowsForVerticalBar isn't ported")
}

/*
 * Note: ColorPicker4() only accesses 3 floats if ImGuiColorEditFlags_NoAlpha flag is set.
 * (In C++ the 'float col[4]' notation for a function argument is equivalent to 'float* col', we only specify a size to
 * facilitate understanding of the code.) FIXME: we adjust the big color square height based on item width, which may
 * cause a flickering feedback loop (if automatic height makes a vertical scrollbar appear, affecting automatic width..)
 * FIXME: this is trying to be aware of style.Alpha but not fully correct. Also, the color wheel will have overlapping
 * glitches with (style.Alpha < 1.0)
 */
color_picker4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[4]],
    flags : ImGuiColorEditFlags,
    ref_col : ptr[f32]
) -> bool {
    not_ported("ColorPicker4 isn't ported")
}

/*
 * A little color square. Return true when clicked.
 * FIXME: May want to display/ignore the alpha component in the color display? Yet show it in the tooltip.
 * 'desc_id' is not called 'label' because we don't display it next to the button, but only in the tooltip.
 * Note that 'col' may be encoded in HSV if ImGuiColorEditFlags_InputHSV is set.
 */
color_button :: fn(
    g : ptr[mut ImGuiContext],
    desc_id : string,
    col : ImVec4,
    flags : ImGuiColorEditFlags,
    size_arg : ImVec2
) -> bool {
    not_ported("ColorButton isn't ported")
}

// Note: only access 3 floats if ImGuiColorEditFlags_NoAlpha flag is set.
color_tooltip :: fn(g : ptr[mut ImGuiContext], text : string, col : ptr[f32], flags : ImGuiColorEditFlags) {
    not_ported("ColorTooltip isn't ported")
}

color_edit_options_popup :: fn(g : ptr[mut ImGuiContext], col : ptr[f32], flags : ImGuiColorEditFlags) {
    not_ported("ColorEditOptionsPopup isn't ported")
}

color_picker_options_popup :: fn(g : ptr[mut ImGuiContext], ref_col : ptr[f32], flags : ImGuiColorEditFlags) {
    not_ported("ColorPickerOptionsPopup isn't ported")
}
