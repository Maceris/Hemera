package imgui_demo

import intrinsics from "base:intrinsics"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Style Editor / ShowStyleEditor().
 */

/** Whether all of this section is ported. */
DEMO_STYLE_EDITOR_PORTED :: true

/*
 * [SECTION] Style Editor / ShowStyleEditor()
 * - ShowStyleSelector()
 * - ShowStyleEditor()
 */

/** ShowStyleSelector's statics. */
ShowStyleSelectorState :: struct {
    /** The style last picked: 0 Dark, 1 Light, 2 Classic; -1 before one is. */
    style_idx : i32 = -1,
}

/**
 * Demo helper function to select among default colors. See show_style_editor() for more advanced options.
 *
 * @param state Its statics, kept by the caller from frame to frame.
 * @param label The combo's label.
 * @return Whether a style was picked this frame, and the current style's colors set to it.
 */
show_style_selector :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowStyleSelectorState],
    label : string
) -> bool {
    /*
     * FIXME: This is a bit tricky to get right as style are functions, they don't register a name nor the fact that
     * one is active.
     * So we keep track of last active one among our limited selection.
     */
    style_names :: string.["Dark", "Light", "Classic"]
    ret := false
    preview : string = if state.style_idx >= 0 && state.style_idx < cast[i32](style_names.count) {
        style_names[cast[usize](state.style_idx)]
    }
    else {
        ""
    }
    if imgui.begin_combo(g, label, preview) {
        for n in 0..<cast[i32](style_names.count) {
            if imgui.selectable(
                g,
                style_names[cast[usize](n)],
                state.style_idx == n,
                imgui.ImGuiSelectableFlags_SelectOnNav
            ) {
                state.style_idx = n
                ret = true
                // Upstream passes NULL, the current style
                switch state.style_idx {
                    case 0: imgui.style_colors_dark(imgui.get_style(g))
                    case 1: imgui.style_colors_light(imgui.get_style(g))
                    case 2: imgui.style_colors_classic(imgui.get_style(g))
                    case _: {}
                }
            }
            else if state.style_idx == n {
                imgui.set_item_default_focus(g)
            }
        }
        imgui.end_combo(g)
    }
    return ret
}

get_tree_lines_flags_name :: fn(flags : imgui.ImGuiTreeNodeFlags) -> string {
    if flags == imgui.ImGuiTreeNodeFlags_DrawLinesNone {
        return "DrawLinesNone"
    }
    if flags == imgui.ImGuiTreeNodeFlags_DrawLinesFull {
        return "DrawLinesFull"
    }
    if flags == imgui.ImGuiTreeNodeFlags_DrawLinesToNodes {
        return "DrawLinesToNodes"
    }
    return ""
}

/** ImGuiStyle(), what upstream's static ref_saved_style starts as. */
SHOW_STYLE_EDITOR_REF_SAVED_STYLE_DEFAULT :: #run imgui.make_style()

/** ShowStyleEditor's statics. */
ShowStyleEditorState :: struct {
    ref_saved_style : imgui.ImGuiStyle = SHOW_STYLE_EDITOR_REF_SAVED_STYLE_DEFAULT,
    // Default to using internal storage as reference
    init                 : bool = true,
    output_dest          : i32,
    output_only_modified : bool = true,
    alpha_flags          : imgui.ImGuiColorEditFlags,
    /** Its items are on the heap, freed with the state. */
    filter : imgui.ImGuiTextFilter,
    /**
     * Upstream: ShowStyleSelector's static, which every call of it shares; here the editor's own, since the selector
     * it shows is the only one the demo has.
     */
    show_style_selector : ShowStyleSelectorState,
}

/** Frees what the state holds on the heap. */
free_show_style_editor_state :: fn(state : ptr[mut ShowStyleEditorState]) {
    array_free(&state.filter.items)
}

/**
 * Add style editor block (not a window). You can pass in a reference ImGuiStyle structure to compare to, revert to and
 * save to (else it uses the default style).
 *
 * We omit the ImGui:: prefix in this function, as we don't expect user to be copy and pasting this code.
 *
 * @param state Its statics, kept by the caller from frame to frame.
 * @param ref_in The style to compare to, revert to and save to; null for one the state keeps, saved from the current
 * style on the first call.
 */
show_style_editor :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowStyleEditorState],
    ref_in : ptr[mut imgui.ImGuiStyle]? = null
) {
    imgui_demo_marker(g, 8799, "Tools/Style Editor")
    /*
     * You can pass in a reference ImGuiStyle structure to compare to, revert to and save to
     * (without a reference style pointer, we will use one compared locally as a reference)
     */
    style :: imgui.get_style(g)

    // Default to using internal storage as reference
    if state.init && ref_in == null {
        state.ref_saved_style = style^
    }
    state.init = false
    ref :: ref_in or_else &state.ref_saved_style

    /*
     * The logic behind dynamically changing 'max_border_size' is to not encourage people to increase border size too
     * much: it'll likely reveal lots of subtle rendering artifacts and this isn't a priority right now.
     * Note that _MainScale is currently internal PLEASE DO NOT USE IN YOUR CODE.
     */
    default_border_size :: cast[f32](cast[i32](style.main_scale))
    max_border_size :: max(default_border_size, 2.0)

    imgui.push_item_width(g, imgui.get_window_width(g) * 0.50)

    {
        // General
        imgui.separator_text(g, "General")
        if (imgui.get_io(g).backend_flags & imgui.ImGuiBackendFlags_RendererHasTextures) == 0 {
            imgui.bullet_text(
                g,
                "Warning: Font scaling will NOT be smooth, because\nImGuiBackendFlags_RendererHasTextures is not set!"
            )
            imgui.bullet_text(g, "For instructions, see:")
            imgui.same_line(g)
            _ = imgui.text_link_open_url(
                g,
                "docs/BACKENDS.md",
                "https://github.com/ocornut/imgui/blob/master/docs/BACKENDS.md"
            )
        }

        if show_style_selector(g, &state.show_style_selector, "Colors##Selector") {
            state.ref_saved_style = style^
        }
        // Until the debug tools are ported
        if imgui.IMGUI_DEBUG_TOOLS_PORTED {
            imgui.show_font_selector(g, "Fonts##Selector")
        }
        else {
            imgui.text_disabled(g, "(ShowFontSelector isn't ported yet)")
        }
        if imgui.drag_float(g, "FontSizeBase", &style.font_size_base, 0.20, 5.0, 100.0, "%{.0}") {
            // FIXME: Temporary hack until we finish remaining work.
            style.next_frame_font_size_base = style.font_size_base
        }
        imgui.same_line(g, 0.0, 0.0)
        imgui.text(g, " (out %{.2})", imgui.get_font_size(g))
        _ = imgui.drag_float(g, "FontScaleMain", &style.font_scale_main, 0.02, 0.5, 4.0)
        imgui.begin_disabled(g, imgui.get_io(g).config_dpi_scale_fonts)
        _ = imgui.drag_float(g, "FontScaleDpi", &style.font_scale_dpi, 0.02, 0.5, 4.0)
        imgui.set_item_tooltip(g, "When io.ConfigDpiScaleFonts is set, this value is automatically overwritten.")
        imgui.end_disabled(g)

        // Simplified Settings (expose floating-pointer border sizes as boolean representing 0.0f or 1.0f)
        if imgui.slider_float(g, "FrameRounding", &style.frame_rounding, 0.0, 12.0, "%{.0}") {
            // Make GrabRounding always the same value as FrameRounding
            style.grab_rounding = style.frame_rounding
        }
        {
            border := style.window_border_size > 0.0
            if imgui.checkbox(g, "WindowBorder", &border) {
                style.window_border_size = if border { default_border_size } else { 0.0 }
            }
        }
        imgui.same_line(g)
        {
            border := style.frame_border_size > 0.0
            if imgui.checkbox(g, "FrameBorder", &border) {
                style.frame_border_size = if border { default_border_size } else { 0.0 }
            }
        }
        imgui.same_line(g)
        {
            border := style.popup_border_size > 0.0
            if imgui.checkbox(g, "PopupBorder", &border) {
                style.popup_border_size = if border { default_border_size } else { 0.0 }
            }
        }
    }

    // Save/Revert button
    if imgui.button(g, "Save Ref") {
        state.ref_saved_style = style^
        ref^ = state.ref_saved_style
    }
    imgui.same_line(g)
    if imgui.button(g, "Revert Ref") {
        style^ = ref^
    }
    imgui.same_line(g)
    help_marker(
        g,
        "Save/Revert in local non-persistent storage. Default Colors definition are not affected. "
            + "Use \"Export\" below to save them somewhere."
    )

    imgui.separator_text(g, "Details")
    if imgui.begin_tab_bar(g, "##tabs", imgui.ImGuiTabBarFlags_None) {
        if imgui.begin_tab_item(g, "Sizes") {
            imgui.separator_text(g, "Main")
            _ = imgui.slider_float2(g, "WindowPadding", &style.window_padding, 0.0, 20.0, "%{.0}")
            _ = imgui.slider_float2(g, "FramePadding", &style.frame_padding, 0.0, 20.0, "%{.0}")
            _ = imgui.slider_float2(g, "ItemSpacing", &style.item_spacing, 0.0, 20.0, "%{.0}")
            _ = imgui.slider_float2(g, "ItemInnerSpacing", &style.item_inner_spacing, 0.0, 20.0, "%{.0}")
            _ = imgui.slider_float2(g, "TouchExtraPadding", &style.touch_extra_padding, 0.0, 10.0, "%{.0}")
            _ = imgui.slider_float(g, "IndentSpacing", &style.indent_spacing, 0.0, 30.0, "%{.0}")
            _ = imgui.slider_float(g, "GrabMinSize", &style.grab_min_size, 1.0, 20.0, "%{.0}")

            imgui.separator_text(g, "Borders")
            _ = imgui.slider_float(g, "WindowBorderSize", &style.window_border_size, 0.0, max_border_size, "%{.0}")
            _ = imgui.slider_float(g, "ChildBorderSize", &style.child_border_size, 0.0, max_border_size, "%{.0}")
            _ = imgui.slider_float(g, "PopupBorderSize", &style.popup_border_size, 0.0, max_border_size, "%{.0}")
            _ = imgui.slider_float(g, "FrameBorderSize", &style.frame_border_size, 0.0, max_border_size, "%{.0}")

            imgui.separator_text(g, "Rounding")
            _ = imgui.slider_float(g, "WindowRounding", &style.window_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "ChildRounding", &style.child_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "FrameRounding", &style.frame_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "PopupRounding", &style.popup_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "GrabRounding", &style.grab_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "MenuItemRounding", &style.menu_item_rounding, 0.0, 12.0, "%{.0}")
            /*
             * NB: SelectableRounding is intentionally NOT made visible here. We don't want to encourage people using
             * that.
             */

            imgui.separator_text(g, "Scrollbar")
            _ = imgui.slider_float(g, "ScrollbarSize", &style.scrollbar_size, 1.0, 20.0, "%{.0}")
            _ = imgui.slider_float(g, "ScrollbarRounding", &style.scrollbar_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "ScrollbarPadding", &style.scrollbar_padding, 0.0, 10.0, "%{.0}")

            imgui.separator_text(g, "Tabs")
            _ = imgui.slider_float(g, "TabBorderSize", &style.tab_border_size, 0.0, max_border_size, "%{.0}")
            _ = imgui.slider_float(g, "TabBarBorderSize", &style.tab_bar_border_size, 0.0, max_border_size, "%{.0}")
            _ = imgui.slider_float(
                g,
                "TabBarOverlineSize",
                &style.tab_bar_overline_size,
                0.0,
                max(3.0, max_border_size),
                "%{.0}"
            )
            imgui.same_line(g)
            help_marker(
                g,
                "Overline is only drawn over the selected tab when ImGuiTabBarFlags_DrawSelectedOverline is set."
            )
            _ = imgui.drag_float(g, "TabMinWidthBase", &style.tab_min_width_base, 0.5, 1.0, 500.0, "%{.0}")
            // Upstream's format is "%0.f", a precision of 0 as "%.0f" is
            _ = imgui.drag_float(g, "TabMinWidthShrink", &style.tab_min_width_shrink, 0.5, 1.0, 500.0, "%{.0}")
            _ = imgui.drag_float(
                g,
                "TabCloseButtonMinWidthSelected",
                &style.tab_close_button_min_width_selected,
                0.5,
                -1.0,
                100.0,
                if style.tab_close_button_min_width_selected < 0.0 { "%{.0} (Always)" } else { "%{.0}" }
            )
            _ = imgui.drag_float(
                g,
                "TabCloseButtonMinWidthUnselected",
                &style.tab_close_button_min_width_unselected,
                0.5,
                -1.0,
                100.0,
                if style.tab_close_button_min_width_unselected < 0.0 { "%{.0} (Always)" } else { "%{.0}" }
            )
            _ = imgui.slider_float(g, "TabRounding", &style.tab_rounding, 0.0, 12.0, "%{.0}")

            imgui.separator_text(g, "Tables")
            _ = imgui.slider_float2(g, "CellPadding", &style.cell_padding, 0.0, 20.0, "%{.0}")
            _ = imgui.slider_angle(g, "TableAngledHeadersAngle", &style.table_angled_headers_angle, -50.0, +50.0)
            _ = imgui.slider_float2(
                g,
                "TableAngledHeadersTextAlign",
                &style.table_angled_headers_text_align,
                0.0,
                1.0,
                "%{.2}"
            )

            imgui.separator_text(g, "Trees")
            combo_open :: imgui.begin_combo(g, "TreeLinesFlags", get_tree_lines_flags_name(style.tree_lines_flags))
            imgui.same_line(g)
            help_marker(
                g,
                "[Experimental] Tree lines may not work in all situations (e.g. using a clipper) and may incurs slight "
                    + "traversal overhead.\n\nImGuiTreeNodeFlags_DrawLinesFull is faster than "
                    + "ImGuiTreeNodeFlags_DrawLinesToNode."
            )
            if combo_open {
                options :: imgui.ImGuiTreeNodeFlags.[
                    imgui.ImGuiTreeNodeFlags_DrawLinesNone,
                    imgui.ImGuiTreeNodeFlags_DrawLinesFull,
                    imgui.ImGuiTreeNodeFlags_DrawLinesToNodes
                ]
                for option in options {
                    if imgui.selectable(g, get_tree_lines_flags_name(option), style.tree_lines_flags == option) {
                        style.tree_lines_flags = option
                    }
                }
                imgui.end_combo(g)
            }
            _ = imgui.slider_float(g, "TreeLinesSize", &style.tree_lines_size, 0.0, max_border_size, "%{.0}")
            _ = imgui.slider_float(g, "TreeLinesRounding", &style.tree_lines_rounding, 0.0, 12.0, "%{.0}")

            imgui.separator_text(g, "Windows")
            _ = imgui.slider_float2(g, "WindowTitleAlign", &style.window_title_align, 0.0, 1.0, "%{.2}")
            _ = imgui.slider_float(
                g,
                "WindowBorderHoverPadding",
                &style.window_border_hover_padding,
                1.0,
                20.0,
                "%{.0}"
            )
            // Upstream adds 1 to ImGuiDir_None's -1; the port's None is after the others
            window_menu_button_position : i32 = if style.window_menu_button_position == .None {
                0
            }
            else {
                cast[i32](style.window_menu_button_position) + 1
            }
            if imgui.combo(g, "WindowMenuButtonPosition", &window_menu_button_position, "None\0Left\0Right\0") {
                style.window_menu_button_position = if window_menu_button_position == 0 {
                    .None
                }
                else {
                    cast[imgui.ImGuiDir](cast[u32](window_menu_button_position - 1))
                }
            }

            imgui.separator_text(g, "Widgets")
            _ = imgui.slider_float(g, "ColorMarkerSize", &style.color_marker_size, 0.0, 8.0, "%{.0}")
            // Upstream edits the ImGuiDir through an int*: Left is 0 and Right 1 in both
            color_button_position := cast[i32](style.color_button_position)
            if imgui.combo(g, "ColorButtonPosition", &color_button_position, "Left\0Right\0") {
                style.color_button_position = cast[imgui.ImGuiDir](cast[u32](color_button_position))
            }
            _ = imgui.slider_float2(g, "ButtonTextAlign", &style.button_text_align, 0.0, 1.0, "%{.2}")
            imgui.same_line(g)
            help_marker(g, "Alignment applies when a button is larger than its text content.")
            _ = imgui.slider_float2(g, "SelectableTextAlign", &style.selectable_text_align, 0.0, 1.0, "%{.2}")
            imgui.same_line(g)
            help_marker(g, "Alignment applies when a selectable is larger than its text content.")
            _ = imgui.slider_float(g, "SeparatorSize", &style.separator_size, 0.0, 10.0, "%{.0}")
            _ = imgui.slider_float(g, "SeparatorTextBorderSize", &style.separator_text_border_size, 0.0, 10.0, "%{.0}")
            _ = imgui.slider_float2(g, "SeparatorTextAlign", &style.separator_text_align, 0.0, 1.0, "%{.2}")
            _ = imgui.slider_float2(g, "SeparatorTextPadding", &style.separator_text_padding, 0.0, 40.0, "%{.0}")
            _ = imgui.slider_float(g, "LogSliderDeadzone", &style.log_slider_deadzone, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "ImageRounding", &style.image_rounding, 0.0, 12.0, "%{.0}")
            _ = imgui.slider_float(g, "ImageBorderSize", &style.image_border_size, 0.0, max_border_size, "%{.0}")

            imgui.separator_text(g, "Symbols")
            _ = imgui.drag_float2(g, "SymbolArrowSizeFactor", &style.symbol_arrow_size_factor, 0.01, 0.0, 1.0)
            _ = imgui.drag_float(g, "SymbolArrowThicknessFactor", &style.symbol_arrow_thickness_factor, 0.01, 0.0, 0.5)

            imgui.separator_text(g, "Docking")
            // SetCursorPosX(GetCursorPosX() + CalcItemWidth() - GetFrameHeight());
            _ = imgui.checkbox(g, "DockingNodeHasCloseButton", &style.docking_node_has_close_button)
            _ = imgui.slider_float(g, "DockingSeparatorSize", &style.docking_separator_size, 0.0, 12.0, "%{.0}")

            imgui.separator_text(g, "Tooltips")
            for n in 0..<2 {
                if imgui.tree_node_ex(g, if n == 0 { "HoverFlagsForTooltipMouse" } else { "HoverFlagsForTooltipNav" }) {
                    p :: if n == 0 { &style.hover_flags_for_tooltip_mouse } else { &style.hover_flags_for_tooltip_nav }
                    _ = imgui.checkbox_flags(g, "ImGuiHoveredFlags_DelayNone", p, imgui.ImGuiHoveredFlags_DelayNone)
                    _ = imgui.checkbox_flags(g, "ImGuiHoveredFlags_DelayShort", p, imgui.ImGuiHoveredFlags_DelayShort)
                    _ = imgui.checkbox_flags(g, "ImGuiHoveredFlags_DelayNormal", p, imgui.ImGuiHoveredFlags_DelayNormal)
                    _ = imgui.checkbox_flags(g, "ImGuiHoveredFlags_Stationary", p, imgui.ImGuiHoveredFlags_Stationary)
                    _ = imgui.checkbox_flags(
                        g,
                        "ImGuiHoveredFlags_NoSharedDelay",
                        p,
                        imgui.ImGuiHoveredFlags_NoSharedDelay
                    )
                    imgui.tree_pop(g)
                }
            }

            imgui.separator_text(g, "Misc")
            _ = imgui.slider_float2(g, "DisplayWindowPadding", &style.display_window_padding, 0.0, 30.0, "%{.0}")
            imgui.same_line(g)
            help_marker(
                g,
                "Apply to regular windows: amount which we enforce to keep visible when moving near edges of your screen."
            )
            _ = imgui.slider_float2(g, "DisplaySafeAreaPadding", &style.display_safe_area_padding, 0.0, 30.0, "%{.0}")
            imgui.same_line(g)
            help_marker(
                g,
                "Apply to every windows, menus, popups, tooltips: amount where we avoid displaying contents. Adjust if "
                    + "you cannot see the edges of your screen (e.g. on a TV where scaling has not been configured)."
            )

            imgui.end_tab_item(g)
        }

        if imgui.begin_tab_item(g, "Colors") {
            if imgui.button(g, "Export") {
                if state.output_dest == 0 {
                    imgui.log_to_clipboard(g)
                }
                else {
                    imgui.log_to_tty(g)
                }
                imgui.log_text(g, "ImVec4* colors = GetStyle().Colors;" + imgui.IM_NEWLINE)
                for i in 0..<imgui.ImGuiCol_COUNT {
                    col :: style.colors[i]
                    name :: imgui.get_style_color_name(cast[imgui.ImGuiCol](i))
                    if !state.output_only_modified || !same_color(col, ref.colors[i]) {
                        // Upstream pads with "%*s" to a width of 23 - strlen(name), nothing when that's negative
                        padding :: COLOR_NAME_PADDING[0..<cast[usize](max(23 - cast[i64](name.count), 0))]
                        imgui.log_text(
                            g,
                            "colors[ImGuiCol_%1]%2= ImVec4(%3{.2}f, %4{.2}f, %5{.2}f, %6{.2}f);" + imgui.IM_NEWLINE,
                            name,
                            padding,
                            col.x,
                            col.y,
                            col.z,
                            col.w
                        )
                    }
                }
                imgui.log_finish(g)
            }
            imgui.same_line(g)
            imgui.set_next_item_width(g, imgui.get_font_size(g) * 10)
            _ = imgui.combo(g, "##output_type", &state.output_dest, "To Clipboard\0To TTY\0")
            imgui.same_line(g)
            _ = imgui.checkbox(g, "Only Modified Colors", &state.output_only_modified)

            if imgui.radio_button_bool(g, "Opaque", state.alpha_flags == imgui.ImGuiColorEditFlags_AlphaOpaque) {
                state.alpha_flags = imgui.ImGuiColorEditFlags_AlphaOpaque
            }
            imgui.same_line(g)
            if imgui.radio_button_bool(g, "Alpha", state.alpha_flags == imgui.ImGuiColorEditFlags_None) {
                state.alpha_flags = imgui.ImGuiColorEditFlags_None
            }
            imgui.same_line(g)
            if imgui.radio_button_bool(g, "Both", state.alpha_flags == imgui.ImGuiColorEditFlags_AlphaPreviewHalf) {
                state.alpha_flags = imgui.ImGuiColorEditFlags_AlphaPreviewHalf
            }
            imgui.same_line(g)
            help_marker(
                g,
                "In the color list:\n"
                    + "Left-click on color square to open color picker,\n"
                    + "Right-click to open edit options menu."
            )

            imgui.set_next_item_width(g, -imgui.FLT_MIN)
            _ = imgui.text_filter_draw_with_hint(g, &state.filter, "##FilterColors", "Filter Colors (incl -excl)")

            imgui.set_next_window_size_constraints(
                g,
                f32.[0.0, imgui.get_text_line_height_with_spacing(g) * 10],
                f32.[imgui.FLT_MAX, imgui.FLT_MAX]
            )
            _ = imgui.begin_child(
                g,
                "##colors",
                f32.[0, 0],
                imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_NavFlattened,
                imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar | imgui.ImGuiWindowFlags_AlwaysHorizontalScrollbar
            )
            imgui.push_item_width(g, imgui.get_font_size(g) * -12)
            for i in 0..<imgui.ImGuiCol_COUNT {
                name :: imgui.get_style_color_name(cast[imgui.ImGuiCol](i))
                if !imgui.text_filter_pass_filter(&state.filter, name) {
                    continue
                }
                imgui.push_id_int(g, cast[i32](i))
                // Upstream leaves this out with IMGUI_DISABLE_DEBUG_TOOLS, an imconfig.h option the port doesn't have
                if imgui.button(g, "?") {
                    imgui.debug_flash_style_color(g, cast[imgui.ImGuiCol](i))
                }
                imgui.set_item_tooltip(g, "Flash given color to identify places where it is used.")
                imgui.same_line(g)
                _ = imgui.color_edit4(
                    g,
                    "##color",
                    &style.colors[i],
                    imgui.ImGuiColorEditFlags_AlphaBar | state.alpha_flags
                )
                if !same_color(style.colors[i], ref.colors[i]) {
                    /*
                     * Tips: in a real user application, you may want to merge and use an icon font into the main font,
                     * so instead of "Save"/"Revert" you'd use icons!
                     * Read the FAQ and docs/FONTS.md about using icon fonts. It's really easy and super convenient!
                     */
                    imgui.same_line(g, 0.0, style.item_inner_spacing.x)
                    if imgui.button(g, "Save") {
                        ref.colors[i] = style.colors[i]
                    }
                    imgui.same_line(g, 0.0, style.item_inner_spacing.x)
                    if imgui.button(g, "Revert") {
                        style.colors[i] = ref.colors[i]
                    }
                }
                imgui.same_line(g, 0.0, style.item_inner_spacing.x)
                imgui.text_unformatted(g, name)
                imgui.pop_id(g)
            }
            imgui.pop_item_width(g)
            imgui.end_child(g)

            imgui.end_tab_item(g)
        }

        if imgui.begin_tab_item(g, "Fonts") {
            io :: imgui.get_io(g)
            // Until Metrics/Debugger is ported. Upstream reads io.Fonts without checking; the port's is optional
            if imgui.IMGUI_METRICS_PORTED {
                match io.fonts {
                    case Some(atlas) => imgui.show_font_atlas(g, atlas)
                    case None => {}
                }
            }
            else {
                imgui.text_disabled(g, "(ShowFontAtlas isn't ported yet)")
            }

            /*
             * Post-baking font scaling. Note that this is NOT the nice way of scaling fonts, read below.
             * (we enforce hard clamping manually as by default DragFloat/SliderFloat allows Ctrl+Click text to get out
             * of bounds).
             */
            /*
             * SeparatorText("Legacy Scaling");
             * const float MIN_SCALE = 0.3f;
             * const float MAX_SCALE = 2.0f;
             * HelpMarker(
             *  "Those are old settings provided for convenience.\n"
             *  "However, the _correct_ way of scaling your UI is currently to reload your font at the designed size, "
             *  "rebuild the font atlas, and call style.ScaleAllSizes() on a reference ImGuiStyle structure.\n"
             *  "Using those settings here will give you poor quality results.");
             * PushItemWidth(GetFontSize() * 8);
             * DragFloat("global scale", &io.FontGlobalScale, 0.005f, MIN_SCALE, MAX_SCALE, "%.2f",
             * ImGuiSliderFlags_AlwaysClamp); // Scale everything //static float window_scale = 1.0f;
             * //if (DragFloat("window scale", &window_scale, 0.005f, MIN_SCALE, MAX_SCALE, "%.2f",
             * ImGuiSliderFlags_AlwaysClamp)) // Scale only this window //    SetWindowFontScale(window_scale);
             * PopItemWidth();
             */

            imgui.end_tab_item(g)
        }

        if imgui.begin_tab_item(g, "Rendering") {
            _ = imgui.checkbox(g, "Anti-aliased lines", &style.anti_aliased_lines)
            imgui.same_line(g)
            help_marker(
                g,
                "When disabling anti-aliasing lines, you'll probably want to disable borders in your style as well."
            )
            imgui.begin_disabled(g, style.anti_aliased_lines == false)
            _ = imgui.checkbox(g, "Anti-aliased line ends", &style.anti_aliased_line_ends)
            imgui.end_disabled(g)

            // Upstream's obsolete "Anti-aliased lines use texture" checkbox isn't here (README, What Isn't Ported)

            _ = imgui.checkbox(g, "Anti-aliased fill", &style.anti_aliased_fill)
            _ = imgui.checkbox(
                g,
                "Debug: DrawList Defaults to _StrokeLegacy",
                &imgui.get_io(g).config_debug_draw_list_defaults_to_stroke_legacy
            )

            imgui.push_item_width(g, imgui.get_font_size(g) * 8)
            _ = imgui.drag_float(
                g,
                "Curve Tessellation Max Error",
                &style.curve_tessellation_max_error,
                0.02,
                0.10,
                10.0,
                "%{.2}"
            )
            if style.curve_tessellation_max_error < 0.10 {
                style.curve_tessellation_max_error = 0.10
            }

            /*
             * When editing the "Circle Segment Max Error" value, draw a preview of its effect on auto-tessellated
             * circles.
             */
            _ = imgui.drag_float(
                g,
                "Circle Tessellation Max Error",
                &style.circle_tessellation_max_error,
                0.005,
                0.10,
                5.0,
                "%{.2}",
                imgui.ImGuiSliderFlags_AlwaysClamp
            )
            show_samples :: imgui.is_item_active(g)
            if show_samples {
                imgui.set_next_window_pos(g, imgui.get_cursor_screen_pos(g))
            }
            if show_samples && imgui.begin_tooltip(g) {
                imgui.text_unformatted(g, "(R = radius, N = approx number of segments)")
                imgui.spacing(g)
                draw_list :: imgui.get_window_draw_list(g)
                min_widget_width :: imgui.calc_text_size(g, "R: MMM\nN: MMM").x
                for n in 0..<8 {
                    RAD_MIN :: 5.0
                    RAD_MAX :: 70.0
                    rad :: RAD_MIN + (RAD_MAX - RAD_MIN) * cast[f32](n) / (8.0 - 1.0)

                    imgui.begin_group(g)

                    // N is not always exact here due to how PathArcTo() function work internally
                    imgui.text(g, "R: %{.0}\nN: %", rad, imgui.draw_list_calc_circle_auto_segment_count(draw_list, rad))

                    canvas_width :: max(min_widget_width, rad * 2.0)
                    offset_x :: intrinsics.floor(canvas_width * 0.5)
                    offset_y :: intrinsics.floor(cast[f32](RAD_MAX))

                    p1 :: imgui.get_cursor_screen_pos(g)
                    imgui.draw_list_add_circle(
                        draw_list,
                        f32.[p1.x + offset_x, p1.y + offset_y],
                        rad,
                        imgui.get_color_u32(g, .Text)
                    )
                    imgui.dummy(g, f32.[canvas_width, RAD_MAX * 2])

                    /*
                     * const ImVec2 p2 = GetCursorScreenPos();
                     * draw_list->AddCircleFilled(ImVec2(p2.x + offset_x, p2.y + offset_y), rad,
                     * GetColorU32(ImGuiCol_Text)); Dummy(ImVec2(canvas_width, RAD_MAX * 2));
                     */

                    imgui.end_group(g)
                    imgui.same_line(g)
                }
                imgui.end_tooltip(g)
            }
            imgui.same_line(g)
            help_marker(
                g,
                "When drawing circle primitives with \"num_segments == 0\" tessellation will be calculated automatically."
            )

            /*
             * Not exposing zero here so user doesn't "lose" the UI (zero alpha clips all widgets). But application code
             * could have a toggle to switch between zero and non-zero.
             */
            _ = imgui.drag_float(g, "Global Alpha", &style.alpha, 0.005, 0.20, 1.0, "%{.2}")
            _ = imgui.drag_float(g, "Disabled Alpha", &style.disabled_alpha, 0.005, 0.0, 1.0, "%{.2}")
            imgui.same_line(g)
            help_marker(g, "Additional alpha multiplier for disabled items (multiply over current value of Alpha).")
            imgui.pop_item_width(g)

            imgui.end_tab_item(g)
        }

        imgui.end_tab_bar(g)
    }
    imgui.pop_item_width(g)
}

/** Spaces that pad a color's name in the export, as upstream's "%*s" of "" does. */
COLOR_NAME_PADDING :: "                       "

/** Upstream's memcmp of two ImVec4: whether their bits are the same, so -0.0 differs from 0.0 and a NaN is itself. */
same_color :: fn(a : imgui.ImVec4, b : imgui.ImVec4) -> bool {
    for i in 0..<4 {
        if bit_cast[u32](a[i]) != bit_cast[u32](b[i]) {
            return false
        }
    }
    return true
}
