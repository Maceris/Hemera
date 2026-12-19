package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section TOOLTIPS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_TOOLTIPS_PORTED :: false

// [SECTION] TOOLTIPS

begin_tooltip :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginTooltip isn't ported")
}

begin_item_tooltip :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginItemTooltip isn't ported")
}

begin_tooltip_ex :: fn(
    g : ptr[mut ImGuiContext],
    tooltip_flags : ImGuiTooltipFlags,
    extra_window_flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginTooltipEx isn't ported")
}

end_tooltip :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndTooltip isn't ported")
}

set_tooltip :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("SetTooltip isn't ported")
}

/*
 * Shortcut to use 'style.HoverFlagsForTooltipMouse' or 'style.HoverFlagsForTooltipNav'.
 * Defaults to == ImGuiHoveredFlags_Stationary | ImGuiHoveredFlags_DelayShort when using the mouse.
 */
set_item_tooltip :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    not_ported("SetItemTooltip isn't ported")
}
