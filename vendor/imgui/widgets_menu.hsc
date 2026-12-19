package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section MenuItem, BeginMenu, EndMenu, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MENU_PORTED :: false

// [SECTION] MenuItem, BeginMenu, EndMenu, etc.

// Helpers for internal use
/** ImGuiMenuColumns::Update: last frame's widths become this frame's offsets, at each Begin. */
menu_columns_update :: fn(menu_columns : ptr[mut ImGuiMenuColumns], spacing : f32, window_reappearing : bool) {
    if window_reappearing {
        menu_columns.widths = u16.[0, 0, 0, 0]
    }
    menu_columns.spacing = cast[u16](spacing)
    menu_columns_calc_next_total_width(menu_columns, true)
    menu_columns.widths = u16.[0, 0, 0, 0]
    menu_columns.total_width = menu_columns.next_total_width
    menu_columns.next_total_width = 0
}

/** ImGuiMenuColumns::CalcNextTotalWidth: the columns' widths summed, with spacing between those in use. */
menu_columns_calc_next_total_width :: fn(menu_columns : ptr[mut ImGuiMenuColumns], update_offsets : bool) {
    offset : u16 = 0
    want_spacing := false
    for i in 0..<menu_columns.widths.count {
        width :: menu_columns.widths[i]
        if want_spacing && width > 0 {
            offset += menu_columns.spacing
        }
        want_spacing |= width > 0
        if update_offsets {
            if i == 1 {
                menu_columns.offset_label = offset
            }
            if i == 2 {
                menu_columns.offset_shortcut = offset
            }
            if i == 3 {
                menu_columns.offset_mark = offset
            }
        }
        offset += width
    }
    menu_columns.next_total_width = offset
}

menu_columns_decl_columns :: fn(
    menu_columns : ptr[mut ImGuiMenuColumns],
    w_icon : f32,
    w_label : f32,
    w_shortcut : f32,
    w_mark : f32
) -> f32 {
    not_ported("ImGuiMenuColumns::DeclColumns isn't ported")
}

/*
 * FIXME: Provided a rectangle perhaps e.g. a BeginMenuBarEx() could be used anywhere..
 * Currently the main responsibility of this function is to set up clip-rect + horizontal layout + menu navigation
 * layer. Ideally we also want this to be responsible for claiming space out of the main window scrolling rectangle, in
 * which case ImGuiWindowFlags_MenuBar will become unnecessary. Then later the same system could be used for multiple
 * menu-bars, scrollbars, side-bars.
 */
begin_menu_bar :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginMenuBar isn't ported")
}

end_menu_bar :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndMenuBar isn't ported")
}

/*
 * Important: calling order matters!
 * FIXME: Somehow overlapping with docking tech.
 * FIXME: The "rect-cut" aspect of this could be formalized into a lower-level helper (rect-cut: https://halt.software/dead-simple-layouts)
 */
begin_viewport_side_bar :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    viewport_p : ptr[mut ImGuiViewport],
    dir : ImGuiDir,
    axis_size : f32,
    window_flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginViewportSideBar isn't ported")
}

begin_main_menu_bar :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginMainMenuBar isn't ported")
}

end_main_menu_bar :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndMainMenuBar isn't ported")
}

is_root_of_open_menu_set :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsRootOfOpenMenuSet isn't ported")
}

begin_menu_ex :: fn(g : ptr[mut ImGuiContext], label : string, icon : string, enabled : bool) -> bool {
    not_ported("BeginMenuEx isn't ported")
}

begin_menu :: fn(g : ptr[mut ImGuiContext], label : string, enabled : bool) -> bool {
    not_ported("BeginMenu isn't ported")
}

end_menu :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndMenu isn't ported")
}

menu_item_ex :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    icon : string,
    shortcut : string,
    selected : bool,
    enabled : bool
) -> bool {
    not_ported("MenuItemEx isn't ported")
}

menu_item :: fn(g : ptr[mut ImGuiContext], label : string, shortcut : string, selected : bool, enabled : bool) -> bool {
    not_ported("MenuItem isn't ported")
}

menu_item_bool_ptr :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    shortcut : string,
    p_selected : ptr[mut bool],
    enabled : bool
) -> bool {
    not_ported("MenuItem isn't ported")
}
