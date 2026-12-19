package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Main
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MAIN_PORTED :: false

// [SECTION] Widgets: Main

/*
 * - FIXME: For refactor we could output flags, incl mouse hovered vs nav keyboard vs nav triggered etc.
 * And better standardize how widgets use 'GetColor32((held && hovered) ? ... : hovered ? ...)' vs 'GetColor32(held ?
 * ... : hovered ? ...);' For mouse feedback we typically prefer the 'held && hovered' test, but for nav feedback not
 * always. Outputting hovered=true on Activation may be misleading.
 * - Since v1.91.2 (Sept 2024) we included io.ConfigDebugHighlightIdConflicts feature.
 * One idiom which was previously valid which will now emit a warning is when using multiple overlaid ButtonBehavior()
 * with the same ID and different MouseButton values (see #8030). You can fix it by:
 * (1) switching to use a single ButtonBehavior() with multiple _MouseButton flags.
 * or (2) surrounding those calls with PushItemFlag(ImGuiItemFlags_AllowDuplicateId, true); ... PopItemFlag()
 */
/**
 * ButtonBehavior, for the left mouse button and its default, ImGuiButtonFlags_PressedOnClickRelease: held from a
 * click on it, pressed when let go over it.
 *
 * Upstream gives hovered and held through out-pointers; a struct does here.
 */
button_behavior :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> ButtonState {
    window :: get_current_window(g)
    state := ButtonState.{hovered = item_hoverable(g, bb, id, g.last_item_data.item_flags)}
    if state.hovered && g.io.mouse_clicked[0] {
        set_active_id(g, id, window)
        // As upstream's ButtonBehavior does on activating, for drags that keep where the item was caught
        g.active_id_click_offset = g.io.mouse_pos - bb.min
        focus_window(g, window)
    }
    if g.active_id == id {
        if g.io.mouse_down[0] {
            state.held = true
        }
        else {
            if state.hovered && g.io.mouse_released[0] {
                state.pressed = true
            }
            clear_active_id(g)
        }
    }
    return state
}

/**
 * ButtonEx: a framed label that's pressed by a click let go over it.
 *
 * Until Widgets: Main is ported, button_behavior is the spike's, which takes no flags: only
 * ImGuiButtonFlags_AlignTextBaseLine, which ButtonEx reads itself, has an effect.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @param size_arg 0 for each side to fit the label, below 0 for that far from the window's right or bottom.
 * @param flags ImGuiButtonFlags_AlignTextBaseLine to move it down to the line's text baseline when its padding is
 *     smaller.
 * @return Whether it was pressed this frame.
 */
button_ex :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size_arg : ImVec2 = f32.[0, 0],
    flags : ImGuiButtonFlags = ImGuiButtonFlags_None
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)
    label_size :: calc_text_size(g, label, true)

    pos := window.dc.cursor_pos
    /*
     * Try to vertically align buttons that are smaller/have no padding so that text baseline matches (bit hacky, since
     * it shouldn't be a flag)
     */
    if (flags & ImGuiButtonFlags_AlignTextBaseLine) != 0
        && style.frame_padding.y < window.dc.curr_line_text_base_offset {
        pos.y += window.dc.curr_line_text_base_offset - style.frame_padding.y
    }
    size :: calc_item_size(
        g,
        size_arg,
        label_size.x + style.frame_padding.x * 2,
        label_size.y + style.frame_padding.y * 2
    )

    bb :: ImRect.{pos, pos + size}
    item_size(g, size, style.frame_padding.y)
    if !item_add(g, bb, id) {
        return false
    }

    state :: button_behavior(g, bb, id)

    // Render
    col :: get_color_u32(
        g,
        if state.held && state.hovered {
            ImGuiCol.ButtonActive
        }
        else if state.hovered {
            ImGuiCol.ButtonHovered
        }
        else {
            ImGuiCol.Button
        }
    )
    render_nav_cursor(g, bb, id)
    render_frame(g, bb.min, bb.max, col, true, style.frame_rounding)

    if g.log_enabled {
        log_set_next_text_decoration(g, "[", "]")
    }
    render_text_clipped(
        g,
        bb.min + style.frame_padding,
        bb.max - style.frame_padding,
        label,
        &label_size,
        style.button_text_align,
        &bb
    )

    /*
     * Automatically close popups
     * if (pressed && !(flags & ImGuiButtonFlags_DontClosePopups) && (window->Flags & ImGuiWindowFlags_Popup))
     *    CloseCurrentPopup();
     */

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return state.pressed
}

/**
 * Button: a framed label that's pressed by a click let go over it.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @param size_arg 0 for each side to fit the label, below 0 for that far from the window's right or bottom.
 * @return Whether it was pressed this frame.
 */
button :: fn(g : ptr[mut ImGuiContext], label : string, size_arg : ImVec2 = f32.[0, 0]) -> bool {
    return button_ex(g, label, size_arg, ImGuiButtonFlags_None)
}

// Small buttons fits within text without additional vertical spacing.
small_button :: fn(g : ptr[mut ImGuiContext], label : string) -> bool {
    not_ported("SmallButton isn't ported")
}

/*
 * Tip: use ImGui::PushID()/PopID() to push indices or pointers in the ID stack.
 * Then you can keep 'str_id' empty or the same for all your buttons (instead of creating a string based on a non-string
 * id)
 */
invisible_button :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    size_arg : ImVec2,
    flags : ImGuiButtonFlags
) -> bool {
    not_ported("InvisibleButton isn't ported")
}

arrow_button_ex :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    dir : ImGuiDir,
    size : ImVec2,
    flags : ImGuiButtonFlags
) -> bool {
    not_ported("ArrowButtonEx isn't ported")
}

arrow_button :: fn(g : ptr[mut ImGuiContext], str_id : string, dir : ImGuiDir) -> bool {
    not_ported("ArrowButton isn't ported")
}

// Button to close a window
/** CloseButton: a window's close button, a cross, font-size square, at pos; whether it was clicked. */
close_button :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, pos : ImVec2) -> bool {
    window :: current_window_must(g)

    /*
     * Tweak 1: Shrink hit-testing area if button covers an abnormally large proportion of the visible region. That's
     * in order to facilitate moving the window away. (#3825) This may better be applied as a general hit-rect reduction
     * mechanism for all widgets to ensure the area to move window is always accessible?
     */
    bb :: ImRect.{pos, pos + f32.[g.font_size, g.font_size]}
    bb_interact := bb
    area_to_visible_ratio :: rect_get_area(&window.outer_rect_clipped) / rect_get_area(&bb)
    if area_to_visible_ratio < 1.5 {
        rect_expand_vec2(&bb_interact, im_trunc_vec2(rect_get_size(&bb_interact) * -0.25))
    }

    /*
     * Tweak 2: We intentionally allow interaction when clipped so that a mechanical Alt,Right,Activate sequence can
     * always close a window. (this isn't the common behavior of buttons, but it doesn't affect the user because
     * navigation tends to keep items visible in scrolling layer).
     */
    is_clipped :: !item_add(g, bb_interact, id)

    state :: button_behavior(g, bb_interact, id)
    if is_clipped {
        return state.pressed
    }

    // Render
    bg_col :: get_color_u32(g, if state.held { ImGuiCol.ButtonActive } else { ImGuiCol.ButtonHovered })
    if state.hovered {
        draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, bg_col)
    }
    render_nav_cursor(g, bb, id, ImGuiNavRenderCursorFlags_Compact, -1)
    cross_col :: get_color_u32(g, .Text)
    cross_center :: rect_get_center(&bb)
    cross_extent :: g.font_size * 0.5 * 0.7071 - 1
    // FIXME-DPI
    cross_thickness :: 1 * cast[f32](cast[i32](g.style.main_scale))
    draw_list_add_line(
        window.draw_list,
        cross_center + f32.[cross_extent, cross_extent],
        cross_center + f32.[-cross_extent, -cross_extent],
        cross_col,
        cross_thickness
    )
    draw_list_add_line(
        window.draw_list,
        cross_center + f32.[cross_extent, -cross_extent],
        cross_center + f32.[-cross_extent, cross_extent],
        cross_col,
        cross_thickness
    )

    return state.pressed
}

// The Collapse button also functions as a Dock Menu button.
/**
 * CollapseButton: a window's collapse button, an arrow, font-size square, at pos; whether it was clicked. Dragging it
 * moves the window.
 *
 * @param dock_node The dock node it's the menu button of, which draws it as one; null for a window's own.
 */
collapse_button :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    pos : ImVec2,
    dock_node : ptr[mut ImGuiDockNode]?
) -> bool {
    window :: current_window_must(g)

    bb :: ImRect.{pos, pos + f32.[g.font_size, g.font_size]}
    is_clipped :: !item_add(g, bb, id)
    // Upstream: ButtonBehavior(bb, id, &hovered, &held, ImGuiButtonFlags_None)
    state :: button_behavior(g, bb, id)
    if is_clipped {
        return state.pressed
    }

    /*
     * Render
     * bool is_dock_menu = (window->DockNodeAsHost && !window->Collapsed);
     */
    bg_col :: get_color_u32(
        g,
        if state.held && state.hovered {
            ImGuiCol.ButtonActive
        }
        else if state.hovered {
            ImGuiCol.ButtonHovered
        }
        else {
            ImGuiCol.Button
        }
    )
    text_col :: get_color_u32(g, .Text)
    if state.hovered || state.held {
        draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, bg_col)
    }
    render_nav_cursor(g, bb, id, ImGuiNavRenderCursorFlags_Compact, -1)

    if dock_node != null {
        render_arrow_dock_menu(window.draw_list, bb.min, g.font_size, text_col)
    }
    else {
        render_arrow(
            g,
            window.draw_list,
            bb.min,
            text_col,
            if window.collapsed { ImGuiDir.Right } else { ImGuiDir.Down },
            1
        )
    }

    // Switch to moving the window after mouse is moved beyond the initial drag threshold
    if is_item_active(g) && is_mouse_dragging(g, .Left, -1) {
        // Undock from window/collapse menu button
        start_mouse_moving_window_or_node(g, window, dock_node, true)
    }

    return state.pressed
}

get_window_scrollbar_id :: fn(window : ptr[mut ImGuiWindow], axis : ImGuiAxis) -> ImGuiID {
    not_ported("GetWindowScrollbarID isn't ported")
}

// Return scrollbar rectangle, must only be called for corresponding axis if window->ScrollbarX/Y is set.
get_window_scrollbar_rect :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], axis : ImGuiAxis) -> ImRect {
    not_ported("GetWindowScrollbarRect isn't ported")
}

extend_hit_box_when_near_viewport_edge :: fn(
    window : ptr[mut ImGuiWindow],
    bb : ptr[mut ImRect],
    threshold : f32,
    axis : ImGuiAxis
) {
    not_ported("ExtendHitBoxWhenNearViewportEdge isn't ported")
}

scrollbar :: fn(g : ptr[mut ImGuiContext], axis : ImGuiAxis) {
    not_ported("Scrollbar isn't ported")
}

/*
 * Vertical/Horizontal scrollbar
 * The entire piece of code below is rather confusing because:
 * - We handle absolute seeking (when first clicking outside the grab) and relative manipulation (afterward or when
 *   clicking inside the grab)
 * - We store values as normalized ratios and in a form that allows the window content to change while we are holding
 *   onto a scrollbar
 * - We handle both horizontal and vertical scrollbars, which makes the terminology not ideal.
 * Still, the code should probably be made simpler.
 */
scrollbar_ex :: fn(
    g : ptr[mut ImGuiContext],
    bb_frame : ImRect,
    id : ImGuiID,
    axis : ImGuiAxis,
    p_scroll_v : ptr[mut i64],
    size_visible_v : i64,
    size_contents_v : i64,
    draw_rounding_flags : ImDrawFlags
) -> bool {
    not_ported("ScrollbarEx isn't ported")
}

/*
 * - Read about ImTextureID/ImTextureRef here: https://github.com/ocornut/imgui/wiki/Image-Loading-and-Displaying-Examples
 * - 'uv0' and 'uv1' are texture coordinates. Read about them from the same link above.
 */
image_with_bg :: fn(
    g : ptr[mut ImGuiContext],
    tex_ref : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2,
    uv1 : ImVec2,
    bg_col : ImVec4,
    tint_col : ImVec4
) {
    not_ported("ImageWithBg isn't ported")
}

image :: fn(g : ptr[mut ImGuiContext], tex_ref : ImTextureRef, image_size : ImVec2, uv0 : ImVec2, uv1 : ImVec2) {
    not_ported("Image isn't ported")
}

image_button_ex :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    tex_ref : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2,
    uv1 : ImVec2,
    bg_col : ImVec4,
    tint_col : ImVec4,
    flags : ImGuiButtonFlags
) -> bool {
    not_ported("ImageButtonEx isn't ported")
}

/*
 * - ImageButton() adds style.FramePadding*2.0f to provided size. This is in order to facilitate fitting an image in a
 *   button.
 * - ImageButton() draws a background based on regular Button() color + optionally an inner background if specified.
 *   (#8165) // FIXME: Maybe that's not the best design?
 */
image_button :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    tex_ref : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2,
    uv1 : ImVec2,
    bg_col : ImVec4,
    tint_col : ImVec4
) -> bool {
    not_ported("ImageButton isn't ported")
}

checkbox :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut bool]) -> bool {
    not_ported("Checkbox isn't ported")
}

checkbox_flags_t :: fn[T](g : ptr[mut ImGuiContext], label : string, flags : ptr[mut T], flags_value : T) -> bool {
    not_ported("CheckboxFlagsT isn't ported")
}

checkbox_flags :: fn(label : string, flags : ptr[mut i32], flags_value : i32) -> bool {
    not_ported("CheckboxFlags isn't ported")
}

radio_button_bool :: fn(g : ptr[mut ImGuiContext], label : string, active : bool) -> bool {
    not_ported("RadioButton isn't ported")
}

/*
 * FIXME: This would work nicely if it was a public template, e.g. 'template<T> RadioButton(const char* label, T* v, T
 * v_button)', but I'm not sure how we would expose it..
 */
radio_button :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut i32], v_button : i32) -> bool {
    not_ported("RadioButton isn't ported")
}

// size_arg (for each axis) < 0.0f: align to end, 0.0f: auto, > 0.0f: specified size
progress_bar :: fn(g : ptr[mut ImGuiContext], fraction : f32, size_arg : ImVec2, overlay : string) {
    not_ported("ProgressBar isn't ported")
}

bullet :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("Bullet isn't ported")
}

/*
 * This is provided as a convenience for being an often requested feature.
 * FIXME-STYLE: we delayed adding as there is a larger plan to revamp the styling system.
 * Because of this we currently don't provide many styling options for this widget
 * (e.g. hovered/active colors are automatically inferred from a single color).
 */
text_link :: fn(g : ptr[mut ImGuiContext], label : string) -> bool {
    not_ported("TextLink isn't ported")
}

text_link_open_url :: fn(g : ptr[mut ImGuiContext], label : string, url : string) -> bool {
    not_ported("TextLinkOpenURL isn't ported")
}

/** What ButtonBehavior says. */
ButtonState :: struct {
    pressed : bool,
    hovered : bool,
    held : bool,
}
