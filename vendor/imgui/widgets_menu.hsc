package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section MenuItem, BeginMenu, EndMenu, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MENU_PORTED :: true

// [SECTION] MenuItem, BeginMenu, EndMenu, etc.

/*
 * - ImGuiMenuColumns [Internal]
 * - BeginMenuBar()
 * - EndMenuBar()
 * - BeginMainMenuBar()
 * - EndMainMenuBar()
 * - BeginMenu()
 * - EndMenu()
 * - MenuItemEx() [Internal]
 * - MenuItem()
 */

// Helpers for internal use
/**
 * ImGuiMenuColumns::Update: last frame's widths become this frame's offsets, at each Begin.
 *
 * @param spacing The space between columns in use, in pixels; cut to a whole number.
 * @param window_reappearing Whether to forget last frame's widths first.
 */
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

/**
 * ImGuiMenuColumns::CalcNextTotalWidth: the columns' widths summed, with spacing between those in use, into
 * next_total_width.
 *
 * @param update_offsets Whether to lock in each column's offset too.
 */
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

/**
 * ImGuiMenuColumns::DeclColumns: an item's four columns, each widening its column for the next frame.
 *
 * @param w_icon The icon's width, in pixels (0 for none); each is cut to a whole number.
 * @param w_label The label's.
 * @param w_shortcut The shortcut's.
 * @param w_mark The check mark's or arrow's.
 * @return The width an item takes, in pixels: the wider of this frame's columns and last frame's.
 */
menu_columns_decl_columns :: fn(
    menu_columns : ptr[mut ImGuiMenuColumns],
    w_icon : f32,
    w_label : f32,
    w_shortcut : f32,
    w_mark : f32
) -> f32 {
    menu_columns.widths[0] = max(menu_columns.widths[0], cast[u16](w_icon))
    menu_columns.widths[1] = max(menu_columns.widths[1], cast[u16](w_label))
    menu_columns.widths[2] = max(menu_columns.widths[2], cast[u16](w_shortcut))
    menu_columns.widths[3] = max(menu_columns.widths[3], cast[u16](w_mark))
    menu_columns_calc_next_total_width(menu_columns, false)
    return cast[f32](max(menu_columns.total_width, menu_columns.next_total_width))
}

/*
 * FIXME: Provided a rectangle perhaps e.g. a BeginMenuBarEx() could be used anywhere..
 * Currently the main responsibility of this function is to set up clip-rect + horizontal layout + menu navigation
 * layer. Ideally we also want this to be responsible for claiming space out of the main window scrolling rectangle, in
 * which case ImGuiWindowFlags_MenuBar will become unnecessary. Then later the same system could be used for multiple
 * menu-bars, scrollbars, side-bars.
 */
/**
 * BeginMenuBar: start appending to the current window's menu bar; items go left to right on the menu layer.
 *
 * @return Whether the window has a menu bar (ImGuiWindowFlags_MenuBar) and isn't skipping items: then call
 *     end_menu_bar after the bar's items. Not while already appending to it.
 */
begin_menu_bar :: fn(g : ptr[mut ImGuiContext]) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }
    if (window.flags & ImGuiWindowFlags_MenuBar) == 0 {
        return false
    }

    assert(!window.dc.menu_bar_appending, "ImGui: begin_menu_bar while already appending to the menu bar")
    begin_group(g) // Backup position on layer 0 // FIXME: Misleading to use a group for that backup/restore
    push_id(g, "##MenuBar")

    /*
     * We don't clip with current window clipping rectangle as it is already set to the area below. However we clip
     * with window full rect.
     * We remove 1 worth of rounding to Max.x to that text in long menus and small windows don't tend to display over
     * the lower-right rounded area, which looks particularly glitchy.
     */
    border_top :: max(im_round(window.window_border_size * 0.5 - window.title_bar_height), 0)
    border_half :: im_round(window.window_border_size * 0.5)
    bar_rect :: window_menu_bar_rect(window)
    clip_rect := ImRect.{
        f32.[im_floor(bar_rect.min.x + border_half), im_floor(bar_rect.min.y + border_top)],
        f32.[
            im_floor(max(bar_rect.min.x, bar_rect.max.x - max(window.window_rounding, border_half))),
            im_floor(bar_rect.max.y)
        ]
    }
    clip_rect = rect_clip_with(clip_rect, window.outer_rect_clipped)
    push_clip_rect(g, clip_rect.min, clip_rect.max, false)

    /*
     * We overwrite CursorMaxPos because BeginGroup sets it to CursorPos (essentially the .EmitItem hack in
     * end_menu_bar() would need something analogous here, maybe a BeginGroupEx() with flags).
     */
    window.dc.cursor_pos = f32.[
        bar_rect.min.x + window.dc.menu_bar_offset.x,
        bar_rect.min.y + window.dc.menu_bar_offset.y
    ]
    window.dc.cursor_max_pos = window.dc.cursor_pos
    window.dc.layout_type = .Horizontal
    window.dc.is_same_line = false
    window.dc.nav_layer_current = .Menu
    window.dc.menu_bar_appending = true
    align_text_to_frame_padding(g)
    return true
}

/** EndMenuBar: end what begin_menu_bar began, when it returned true. */
end_menu_bar :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    assert((window.flags & ImGuiWindowFlags_MenuBar) != 0, "ImGui: end_menu_bar in a window without a menu bar")
    assert(window.dc.menu_bar_appending, "ImGui: end_menu_bar without begin_menu_bar")

    end_menu_bar_nav(g, window)

    pop_clip_rect(g)
    pop_id(g)
    /*
     * Save horizontal position so next append can reuse it. This is kinda equivalent to a per-layer CursorPos.
     */
    window.dc.menu_bar_offset.x = window.dc.cursor_pos.x - window.pos.x

    /*
     * FIXME: Extremely confusing, cleanup by (a) working on WorkRect stack system (b) not using a Group confusingly
     * here.
     */
    group_count :: g.group_stack.count
    assert(group_count > 0, "ImGui: end_menu_bar without the group begin_menu_bar began")
    // Bounds: the assert's count > 0
    if group_count == 0 {
        return void
    }
    group_data :: &g.group_stack[group_count - 1]
    group_data.emit_item = false
    restore_cursor_max_pos :: group_data.backup_cursor_max_pos
    // Convert ideal extents for scrolling layer equivalent.
    window.dc.ideal_max_pos.x = max(window.dc.ideal_max_pos.x, window.dc.cursor_max_pos.x - window.scroll.x)
    end_group(g) // Restore position on layer 0 // FIXME: Misleading to use a group for that backup/restore
    window.dc.layout_type = .Vertical
    window.dc.is_same_line = false
    window.dc.nav_layer_current = .Main
    window.dc.menu_bar_appending = false
    window.dc.cursor_max_pos = restore_cursor_max_pos
}

/**
 * EndMenuBar's navigation, upstream's first statement there: a move left or right out of a child menu moves among the
 * bar's menus, otherwise moves wrap around the bar. The port's own split of it.
 *
 * @param window The menu bar's window, g.current_window.
 */
end_menu_bar_nav :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    nav_child_menu :: match g.nav_window {
        case Some(it) => (it.flags & ImGuiWindowFlags_ChildMenu) != 0
        case None => false
    }
    // Nav: When a move request within one of our child menu failed, capture the request to navigate among our siblings.
    if nav_move_request_but_no_result_yet(g)
        && (g.nav_move_dir == .Left || g.nav_move_dir == .Right)
        && nav_child_menu {
        // Try to find out if the request is for one of our child menu
        nav_earliest_child := g.nav_window or_else window
        loop {
            parent :: match nav_earliest_child.parent_window {
                case Some(it) => it
                case None => break
            }
            if (parent.flags & ImGuiWindowFlags_ChildMenu) == 0 {
                break
            }
            nav_earliest_child = parent
        }
        if is_window(nav_earliest_child.parent_window, window)
            && nav_earliest_child.dc.parent_layout_type == .Horizontal
            && (g.nav_move_flags & ImGuiNavMoveFlags_Forwarded) == 0 {
            /*
             * To do so we claim focus back, restore NavId and then process the movement request for yet another
             * frame. This involve a one-frame delay which isn't very problematic in this situation. We could remove it
             * by scoring in advance for multiple window (probably not worth bothering)
             */
            layer :: ImGuiNavLayer.Menu
            // Sanity check (FIXME: Seems unnecessary)
            assert(
                (window.dc.nav_layers_active_mask_next & cast[i16](1 << cast[u32](layer))) != 0,
                "ImGui: the menu bar's nav layer is active"
            )
            focus_window(g, g.current_window)
            set_nav_id(g, window.nav_last_ids[cast[usize](layer)], layer, 0, window.nav_rect_rel[cast[usize](layer)])
            // FIXME-NAV: How to deal with this when not using g.IO.ConfigNavCursorVisibleAuto?
            if g.nav_cursor_visible {
                // Hide nav cursor for the current frame so we don't see the intermediary selection. Will be set again
                g.nav_cursor_visible = false
                g.nav_cursor_hide_frames = 2
            }
            g.nav_highlight_item_under_nav = true
            g.nav_mouse_pos_dirty = true
            nav_move_request_forward(g, g.nav_move_dir, g.nav_move_clip_dir, g.nav_move_flags, g.nav_move_scroll_flags) // Repeat
        }
    }
    else {
        nav_move_request_try_wrapping(g, window, ImGuiNavMoveFlags_WrapX)
    }
}

/*
 * Important: calling order matters!
 * FIXME: Somehow overlapping with docking tech.
 * FIXME: The "rect-cut" aspect of this could be formalized into a lower-level helper (rect-cut: https://halt.software/dead-simple-layouts)
 */
/**
 * BeginViewportSideBar: a window along one edge of a viewport's work area, which takes its room out of the work area
 * from the next frame on. Call end whatever it returns.
 *
 * @param name The window's name.
 * @param viewport_p The viewport; null for the main one.
 * @param dir The edge: not ImGuiDir.None.
 * @param axis_size Its height (Up, Down) or width (Left, Right), in pixels.
 * @param window_flags_arg More flags for its window; it's always without title bar, resize, move and docking.
 * @return What begin returned.
 */
begin_viewport_side_bar :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    viewport_p : ptr[mut ImGuiViewport]?,
    dir : ImGuiDir,
    axis_size : f32,
    window_flags_arg : ImGuiWindowFlags
) -> bool {
    assert(dir != .None, "ImGui: begin_viewport_side_bar with ImGuiDir.None")
    window_flags := window_flags_arg

    bar_window :: find_window_by_name(g, name)
    chosen :: viewport_p or_else get_main_viewport(g) or_else compute[ptr[mut ImGuiViewport]] {
                assert(false, "ImGui: begin_viewport_side_bar before the main viewport exists")
                intrinsics.trap()
            }
    // Upstream casts: every viewport is an ImGuiViewportP
    viewport :: cast[ptr[mut ImGuiViewportP]](chosen)
    begun :: match bar_window {
        case Some(it) => it.begin_count != 0
        case None => false
    }
    if !begun {
        // Calculate and set window size/position
        avail_rect :: viewport_p_get_build_work_rect(viewport)
        axis :: if dir == .Up || dir == .Down { 1 } else { 0 }
        pos := avail_rect.min
        if dir == .Right || dir == .Down {
            pos[axis] = avail_rect.max[axis] - axis_size
        }
        size := rect_get_size(&avail_rect)
        size[axis] = axis_size
        set_next_window_pos(g, pos)
        set_next_window_size(g, size)

        // Report our size into work area (for next frame) using actual window size
        if dir == .Up || dir == .Left {
            viewport.build_work_inset_min[axis] += axis_size
        }
        else if dir == .Down || dir == .Right {
            viewport.build_work_inset_max[axis] += axis_size
        }
    }

    window_flags |= ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoResize
        | ImGuiWindowFlags_NoMove
        | ImGuiWindowFlags_NoDocking
    /*
     * Enforce viewport so we don't create our own viewport when ImGuiConfigFlags_ViewportsNoMerge is set.
     */
    set_next_window_viewport(g, viewport.id)
    push_style_var_float(g, .WindowRounding, 0)
    push_style_var(g, .WindowMinSize, f32.[0, 0]) // Lift normal size constraint
    is_open :: begin(g, name, null, window_flags)
    pop_style_var(g, 2)

    return is_open
}

/**
 * BeginMainMenuBar: a full-width menu bar at the top of the main viewport, in a window of its own.
 *
 * @return Whether it's open: then submit its menus and call end_main_menu_bar. When false it has already ended.
 */
begin_main_menu_bar :: fn(g : ptr[mut ImGuiContext]) -> bool {
    main :: get_main_viewport(g) or_else compute[ptr[mut ImGuiViewport]] {
            assert(false, "ImGui: begin_main_menu_bar before the main viewport exists")
            intrinsics.trap()
        }
    // Upstream casts: the main viewport is an ImGuiViewportP
    viewport :: cast[ptr[mut ImGuiViewportP]](main)

    // Notify of viewport change so GetFrameHeight() can be accurate in case of DPI change
    set_current_viewport(g, null, viewport)

    /*
     * For the main menu bar, which cannot be moved, we honor g.Style.DisplaySafeAreaPadding to ensure text can be
     * visible on a TV set.
     * FIXME: This could be generalized as an opt-in way to clamp window->DC.CursorStartPos to avoid SafeArea?
     * FIXME: Consider removing support for safe area down the line... it's messy. Nowadays consoles have support for
     * TV calibration in OS settings.
     */
    g.next_window_data.menu_bar_offset_min_val = f32.[
        g.style.display_safe_area_padding.x,
        max(g.style.display_safe_area_padding.y - g.style.frame_padding.y, 0)
    ]
    window_flags :: ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoSavedSettings | ImGuiWindowFlags_MenuBar
    height :: get_frame_height(g)
    is_open :: begin_viewport_side_bar(g, "##MainMenuBar", main, .Up, height, window_flags)
    g.next_window_data.menu_bar_offset_min_val = f32.[0, 0]
    if !is_open {
        end(g)
        return false
    }

    /*
     * Temporarily disable _NoSavedSettings, in the off-chance that tables or child windows submitted within the
     * menu-bar may want to use settings. (#8356)
     */
    current :: current_window_must(g)
    current.flags &= ~ImGuiWindowFlags_NoSavedSettings
    _ = begin_menu_bar(g)
    return is_open
}

/** EndMainMenuBar: end what begin_main_menu_bar began, when it returned true. */
end_main_menu_bar :: fn(g : ptr[mut ImGuiContext]) {
    current :: current_window_must(g)
    // Not technically testing that it is the main menu bar
    if !im_assert_user_error(g, current.dc.menu_bar_appending, "Calling EndMainMenuBar() not from a menu-bar!") {
        return void
    }

    end_menu_bar(g)
    current.flags |= ImGuiWindowFlags_NoSavedSettings // Restore _NoSavedSettings (#8356)

    /*
     * When the user has left the menu layer (typically: closed menus through activation of an item), we restore focus
     * to the previous window
     * FIXME: With this strategy we won't be able to restore a NULL focus.
     */
    if is_window(g.nav_window, current) && g.nav_layer == .Main && !g.nav_any_request && g.active_id == 0 {
        focus_top_most_window_under_one(
            g,
            g.nav_window,
            null,
            null,
            ImGuiFocusRequestFlags_UnlessBelowModal | ImGuiFocusRequestFlags_RestoreFocusedChild
        )
    }

    end(g)
}

/**
 * IsRootOfOpenMenuSet: whether the current window is the root of a set of open menus, so its menu items may be hovered
 * while a child menu of it is focused.
 */
is_root_of_open_menu_set :: fn(g : ptr[mut ImGuiContext]) -> bool {
    window :: current_window_must(g)
    if g.open_popup_stack.count <= g.begin_popup_stack.count || (window.flags & ImGuiWindowFlags_ChildMenu) != 0 {
        return false
    }

    /*
     * Initially we used 'upper_popup->OpenParentId == window->IDStack.back()' to differentiate multiple menu sets from
     * each other (e.g. inside menu bar vs loose menu items) based on parent ID.
     * This would however prevent the use of e.g. PushID() user code submitting menus.
     * Previously this worked between popup and a first child menu because the first child menu always had the
     * _ChildWindow flag, making hovering on parent popup possible while first child menu was focused - but this was
     * generally a bug with other side effects.
     * Instead we don't treat Popup specifically (in order to consistently support menu features in them), maybe the
     * first child menu of a Popup doesn't have the _ChildWindow flag, and we rely on this IsRootOfOpenMenuSet() check
     * to allow hovering between root window/popup and first child menu.
     * In the end, lack of ID check made it so we could no longer differentiate between separate menu sets. To
     * compensate for that, we at least check parent window nav layer.
     * This fixes the most common case of menu opening on hover when moving between window content and menu bar.
     * Multiple different menu sets in same nav layer would still open on hover, but that should be a lesser problem,
     * because if such menus are close in proximity in window content then it won't feel weird and if they are far
     * apart it likely won't be a problem anyone runs into.
     */
    upper_popup :: &g.open_popup_stack[g.begin_popup_stack.count]
    if cast[i32](window.dc.nav_layer_current) != upper_popup.parent_nav_layer {
        return false
    }
    match upper_popup.window {
        case Some(upper_window) => {
            return (upper_window.flags & ImGuiWindowFlags_ChildMenu) != 0
                && is_window_child_of(upper_window, window, true, false)
        }
        case None => return false
    }
}

/**
 * BeginMenuEx: a menu, in a menu bar (opened by a click, then by hovering) or in a menu (opened by hovering), which
 * shows its items in a popup while it's open.
 *
 * @param label Shown, up to any "##"; and its ID within the window. A second call with the same label in a frame
 *     appends to the same menu.
 * @param icon Shown before the label in a vertical menu; "" for none.
 * @param enabled Whether it can be opened; a menu that becomes disabled closes.
 * @return Whether it's open: then submit its items and call end_menu.
 */
begin_menu_ex :: fn(g : ptr[mut ImGuiContext], label : string, icon : string, enabled : bool = true) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)
    menu_is_open := is_popup_open_id(g, id, ImGuiPopupFlags_None)

    /*
     * Sub-menus are ChildWindow so that mouse can be hovering across them (otherwise top-most popup menu would steal
     * focus and not allow hovering on parent menu)
     * The first menu in a hierarchy isn't so hovering doesn't get across (otherwise e.g. resizing borders with
     * ImGuiButtonFlags_FlattenChildren would react), but top-most BeginMenu() will bypass that limitation.
     */
    window_flags := ImGuiWindowFlags_ChildMenu
        | ImGuiWindowFlags_AlwaysAutoResize
        | ImGuiWindowFlags_NoMove
        | ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoSavedSettings
        | ImGuiWindowFlags_NoNavFocus
    if (window.flags & ImGuiWindowFlags_ChildMenu) != 0 {
        window_flags |= ImGuiWindowFlags_ChildWindow
    }

    /*
     * If a menu with same the ID was already submitted, we will append to it, matching the behavior of Begin().
     * We are relying on a O(N) search - so O(N log N) over the frame - which seems like the most efficient for the
     * expected small amount of BeginMenu() calls per frame.
     * If somehow this is ever becoming a problem we can switch to use e.g. ImGuiStorage mapping key to last frame
     * used.
     */
    if runtime.array_find(g.menus_id_submitted_this_frame, id) is_some {
        if menu_is_open {
            /*
             * menu_is_open can be 'false' when the popup is completely clipped (e.g. zero size display)
             */
            menu_is_open = begin_popup_menu_ex(g, id, label, window_flags)
        }
        else {
            next_window_data_clear_flags(&g.next_window_data) // we behave like Begin() and need to consume those values
        }
        return menu_is_open
    }

    // Tag menu as used. Next time BeginMenu() with same ID is called it will append to existing menu
    runtime.array_add(&g.menus_id_submitted_this_frame, id)

    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

    /*
     * Odd hack to allow hovering across menus of a same menu-set (otherwise we wouldn't be able to hover parent
     * without always being a Child window)
     * This is only done for items for the menu set and not the full parent window.
     */
    menuset_is_open :: is_root_of_open_menu_set(g)
    if menuset_is_open {
        g.next_item_data.item_flags_set |= ImGuiItemFlags_NoWindowHoverableCheck
    }

    /*
     * The reference position stored in popup_pos will be used by Begin() to find a suitable position for the child
     * menu, However the final position is going to be different! It is chosen by FindBestWindowPosForPopup().
     * e.g. Menus tend to overlap each other horizontally to amplify relative Z-ordering.
     */
    popup_pos := f32.[0, 0]
    pos :: window.dc.cursor_pos
    push_id(g, label)
    if !enabled {
        begin_disabled(g)
    }

    pressed := false

    backup_rounding :: style.selectable_rounding
    style.selectable_rounding = style.menu_item_rounding
    selectable_flags :: ImGuiSelectableFlags_NoAutoClosePopups | ImGuiSelectableFlags_SelectOnClick
    offsets :: &window.dc.menu_columns
    if window.dc.layout_type == .Horizontal {
        /*
         * Menu inside a horizontal menu bar
         * Selectable extend their highlight by half ItemSpacing in each direction.
         * For ChildMenu, the popup position will be overwritten by the call to FindBestWindowPosForPopup() in Begin()
         */
        window.dc.cursor_pos.x += im_trunc(style.item_spacing.x * 0.5)
        push_style_var_x(g, .ItemSpacing, style.item_spacing.x * 2)
        text_pos :: f32.[
            window.dc.cursor_pos.x + cast[f32](offsets.offset_label),
            pos.y + window.dc.curr_line_text_base_offset
        ]
        pressed = selectable(g, "", menu_is_open, selectable_flags, label_size)
        if g.log_enabled {
            log_set_next_text_decoration(g, "[", "]")
        }
        render_text(g, text_pos, label_shown, false)
        pop_style_var(g)
        /*
         * -1 spacing to compensate the spacing added when Selectable() did a SameLine(). It would also work to call
         * SameLine() ourselves after the PopStyleVar().
         */
        window.dc.cursor_pos.x += im_trunc(style.item_spacing.x * (-1.0 + 0.5))
        popup_pos = f32.[
            pos.x - 1 - im_trunc(style.item_spacing.x * 0.5),
            text_pos.y - style.frame_padding.y + window.menu_bar_height
        ]
    }
    else {
        /*
         * Menu inside a regular/vertical menu
         * (In a typical menu window where all items are BeginMenu() or MenuItem() calls, extra_w will always be 0.0f.
         *  Only when they are other items sticking out we're going to add spacing, yet only register minimum width
         *  into the layout system.)
         */
        icon_w :: if icon.count != 0 { calc_text_size(g, icon).x } else { cast[f32](0) }
        checkmark_w :: im_trunc(g.font_size * 1.20)
        min_w :: menu_columns_decl_columns(offsets, icon_w, label_size.x, 0, checkmark_w) // Feedback to next frame
        extra_w :: max(cast[f32](0), get_content_region_avail(g).x - min_w)
        text_pos :: f32.[window.dc.cursor_pos.x, pos.y + window.dc.curr_line_text_base_offset]
        pressed = selectable(
            g,
            "",
            menu_is_open,
            selectable_flags | ImGuiSelectableFlags_SpanAvailWidth,
            f32.[min_w, label_size.y]
        )
        if g.log_enabled {
            log_set_next_text_decoration(g, "", ">")
        }
        render_text(g, f32.[text_pos.x + cast[f32](offsets.offset_label), text_pos.y], label_shown, false)
        if icon_w > 0 {
            render_text(g, f32.[text_pos.x + cast[f32](offsets.offset_icon), text_pos.y], icon)
        }
        render_arrow(
            g,
            window.draw_list,
            f32.[text_pos.x + cast[f32](offsets.offset_mark) + extra_w + g.font_size * 0.30, text_pos.y],
            get_color_u32(g, .Text),
            .Right
        )
        popup_pos = f32.[pos.x, text_pos.y - style.window_padding.y]
    }
    style.selectable_rounding = backup_rounding
    if !enabled {
        end_disabled(g)
    }

    /*
     * Once dragged, release ActiveId + key ownership. This is to allow the idiom of mouse down a menu, dragging
     * elsewhere, up on some other MenuItem(). (#8233, #9394)
     * Could move logic into lower-level ImGuiButtonFlags_AutoReleaseActiveId + ImGuiButtonFlags_AutoReleaseKeyOwner?
     * Easier once we get rid of the Selectable() middle-man here.
     */
    if g.active_id == id && g.hovered_id != id && g.active_id_source == .Mouse && is_mouse_dragging(g, .Left) {
        clear_active_id(g)
        set_key_owner(g, .MouseLeft, ImGuiKeyOwner_NoOwner)
    }

    hovered :: g.hovered_id == id && enabled && !g.nav_highlight_item_under_nav

    want_open := false
    want_open_nav_init := false
    want_close := false
    if window.dc.layout_type == .Vertical {
        // (window->Flags & (ImGuiWindowFlags_Popup|ImGuiWindowFlags_ChildMenu))
        /*
         * Close menu when not hovering it anymore unless we are moving roughly in the direction of the menu
         * Implement http://bjk5.com/post/44698559168/breaking-down-amazons-mega-dropdown to avoid using timers, so
         * menus feels more reactive.
         */
        moving_toward_child_menu := false
        // Popup candidate (testing below)
        child_menu_window : ptr[mut ImGuiWindow]? = null
        if g.begin_popup_stack.count < g.open_popup_stack.count {
            child_popup :: &g.open_popup_stack[g.begin_popup_stack.count]
            match child_popup.window {
                case Some(it) => {
                    if is_window(it.parent_window, window) {
                        child_menu_window = it
                    }
                }
                case None => {}
            }
        }
        match child_menu_window {
            case Some(child_menu) => {
                if is_window(g.hovered_window, window) {
                    ref_unit :: g.font_size // FIXME-DPI
                    child_dir :: if window.pos.x < child_menu.pos.x { cast[f32](1) } else { -1 }
                    next_window_rect :: window_rect(child_menu)
                    ta := g.io.mouse_pos - g.io.mouse_delta
                    tb := if child_dir > 0 { rect_get_tl(&next_window_rect) } else { rect_get_tr(&next_window_rect) }
                    tc := if child_dir > 0 { rect_get_bl(&next_window_rect) } else { rect_get_br(&next_window_rect) }
                    // Add a bit of extra slack.
                    pad_farmost_h :: clamp(abs(ta.x - tb.x) * 0.30, ref_unit * 0.5, ref_unit * 2.5)
                    ta.x += child_dir * -0.5
                    tb.x += child_dir * ref_unit
                    tc.x += child_dir * ref_unit
                    /*
                     * Triangle has maximum height to limit the slope and the bias toward large sub-menus
                     */
                    tb.y = ta.y + max((tb.y - pad_farmost_h) - ta.y, -ref_unit * 8)
                    tc.y = ta.y + min((tc.y + pad_farmost_h) - ta.y, ref_unit * 8)
                    moving_toward_child_menu = im_triangle_contains_point(ta, tb, tc, g.io.mouse_pos)
                    /*
                     * GetForegroundDrawList()->AddTriangleFilled(ta, tb, tc, moving_toward_child_menu ?
                     * IM_COL32(0,128,0,128) : IM_COL32(128,0,0,128)); // [DEBUG]
                     */
                }
            }
            case None => {}
        }

        /*
         * The 'HovereWindow == window' check creates an inconsistency (e.g. moving away from menu slowly tends to hit
         * same window, whereas moving away fast does not)
         * But we also need to not close the top-menu menu when moving over void. Perhaps we should extend the
         * triangle check to a larger polygon.
         * (Remember to test this on BeginPopup("A")->BeginMenu("B") sequence which behaves slightly differently as B
         * isn't a Child of A and hovering isn't shared.)
         */
        if menu_is_open
            && !hovered
            && is_window(g.hovered_window, window)
            && !moving_toward_child_menu
            && !g.nav_highlight_item_under_nav
            && g.active_id == 0 {
            want_close = true
        }

        /*
         * Open
         * (note: at this point 'hovered' actually includes the NavDisableMouseHover == false test)
         */
        if !menu_is_open && pressed {
            // Click/activate to open
            want_open = true
        }
        else if !menu_is_open && hovered && !moving_toward_child_menu {
            // Hover to open
            want_open = true
        }
        else if !menu_is_open && hovered && g.hovered_id_timer >= 0.30 && g.mouse_stationary_timer >= 0.30 {
            // Hover to open (timer fallback)
            want_open = true
        }
        if g.nav_id == id && g.nav_move_dir == .Right {
            // Nav-Right to open
            want_open = true
            want_open_nav_init = true
            nav_move_request_cancel(g)
            set_nav_cursor_visible_after_move(g)
        }
    }
    else {
        // Menu bar
        if menu_is_open && pressed && menuset_is_open {
            // Click an open menu again to close it
            want_close = true
            want_open = false
            menu_is_open = false
        }
        else if pressed || (hovered && menuset_is_open && !menu_is_open) {
            // First click to open, then hover to open others
            want_open = true
        }
        else if g.nav_id == id && g.nav_move_dir == .Down {
            // Nav-Down to open
            want_open = true
            nav_move_request_cancel(g)
        }
    }

    if !enabled {
        /*
         * explicitly close if an open menu becomes disabled, facilitate users code a lot in pattern such as
         * 'if (BeginMenu("options", has_object)) { ..use object.. }'
         */
        want_close = true
    }
    if want_close && is_popup_open_id(g, id, ImGuiPopupFlags_None) {
        close_popup_to_level(g, cast[i32](g.begin_popup_stack.count), true)
    }

    imgui_test_engine_item_info(
        g,
        id,
        label,
        g.last_item_data.status_flags
            | ImGuiItemStatusFlags_Openable
            | (if menu_is_open { ImGuiItemStatusFlags_Opened } else { 0 })
    )
    pop_id(g)

    if g.active_id == id && want_open {
        g.active_id_no_clear_on_focus_loss = true
    }

    if want_open && !menu_is_open && g.open_popup_stack.count > g.begin_popup_stack.count {
        /*
         * Don't reopen/recycle same menu level in the same frame if it is a different menu ID, first close the other
         * menu and yield for a frame.
         */
        _ = open_popup(g, label)
    }
    else if want_open {
        menu_is_open = true
        _ = open_popup(g, label, ImGuiPopupFlags_NoReopen) // | (want_open_nav_init ? ImGuiPopupFlags_NoReopenAlwaysNavInit : 0));
    }

    if menu_is_open {
        last_item_in_parent :: g.last_item_data
        /*
         * Note: misleading: the value will serve as reference for FindBestWindowPosForPopup(), not actual pos.
         */
        set_next_window_pos(g, popup_pos, .Always)
        // First level will use _PopupRounding, subsequent will use _ChildRounding
        push_style_var_float(g, .ChildRounding, style.popup_rounding)
        /*
         * menu_is_open may be 'false' when the popup is completely clipped (e.g. zero size display)
         */
        menu_is_open = begin_popup_menu_ex(g, id, label, window_flags)
        pop_style_var(g)
        if menu_is_open {
            /*
             * Implement what ImGuiPopupFlags_NoReopenAlwaysNavInit would do:
             * Perform an init request in the case the popup was already open (via a previous mouse hover)
             */
            if want_open && want_open_nav_init && !g.nav_init_request {
                focus_window(g, g.current_window, ImGuiFocusRequestFlags_UnlessBelowModal)
                nav_init_window(g, current_window_must(g), false)
            }

            /*
             * Restore LastItemData so IsItemXXXX functions can work after BeginMenu()/EndMenu()
             * (This fixes using IsItemClicked() and IsItemHovered(), but IsItemHovered() also relies on its support for
             * ImGuiItemFlags_NoWindowHoverableCheck)
             */
            g.last_item_data = last_item_in_parent
            if is_window(g.hovered_window, window) {
                g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredWindow
            }
        }
    }
    else {
        next_window_data_clear_flags(&g.next_window_data) // We behave like Begin() and need to consume those values
    }

    return menu_is_open
}

/**
 * BeginMenu: a menu with no icon, as begin_menu_ex.
 *
 * @param label Shown, up to any "##"; and its ID within the window.
 * @param enabled Whether it can be opened.
 * @return Whether it's open: then submit its items and call end_menu.
 */
begin_menu :: fn(g : ptr[mut ImGuiContext], label : string, enabled : bool = true) -> bool {
    return begin_menu_ex(g, label, "", enabled)
}

/** EndMenu: end what begin_menu began, when it returned true; in the menu's own window only. */
end_menu :: fn(g : ptr[mut ImGuiContext]) {
    // Nav: When a left move request our menu failed, close ourselves.
    window :: current_window_must(g)
    if !im_assert_user_error(
        g,
        (window.flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_ChildMenu))
            == (ImGuiWindowFlags_Popup | ImGuiWindowFlags_ChildMenu),
        "Calling EndMenu() in wrong window!"
    ) {
        return void
    }

    // Should always be != NULL is we passed assert.
    parent_vertical :: match window.parent_window {
        case Some(parent_window) => parent_window.dc.layout_type == .Vertical
        case None => false
    }
    if window.begin_count == window.begin_count_previous_frame {
        if g.nav_move_dir == .Left && nav_move_request_but_no_result_yet(g) {
            match g.nav_window {
                case Some(nav_window) => {
                    if is_window(nav_window.root_window_for_nav, window) && parent_vertical {
                        close_popup_to_level(g, cast[i32](g.begin_popup_stack.count) - 1, true)
                        nav_move_request_cancel(g)
                    }
                }
                case None => {}
            }
        }
    }

    end_popup(g)
}

/**
 * MenuItemEx: an item of a menu, which closes the menus when chosen (unless ImGuiItemFlags_AutoClosePopups is off).
 *
 * @param label Shown, up to any "##"; and its ID within the window.
 * @param icon Shown before the label in a vertical menu; "" for none.
 * @param shortcut Shown to its right, in the disabled text color, only as a hint (it isn't handled); "" for none. Not
 *     shown in a menu bar.
 * @param selected Whether a check mark is shown (a highlight in a menu bar).
 * @param enabled Whether it can be chosen.
 * @return Whether it was chosen this frame.
 */
menu_item_ex :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    icon : string,
    shortcut : string = "",
    selected : bool = false,
    enabled : bool = true
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    pos :: window.dc.cursor_pos
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

    // See BeginMenuEx() for comments about this.
    menuset_is_open :: is_root_of_open_menu_set(g)
    if menuset_is_open {
        g.next_item_data.item_flags_set |= ImGuiItemFlags_NoWindowHoverableCheck
    }

    /*
     * We've been using the equivalent of ImGuiSelectableFlags_SetNavIdOnHover on all Selectable() since early Nav
     * system days (commit 43ee5d73), but I am unsure whether this should be kept at all. For now moved it to be an
     * opt-in feature used by menus only.
     */
    pressed := false
    push_id(g, label)
    if !enabled {
        begin_disabled(g)
    }

    // We use ImGuiSelectableFlags_NoSetKeyOwner to allow down on one menu item, move, up on another.
    backup_rounding :: style.selectable_rounding
    style.selectable_rounding = style.menu_item_rounding
    selectable_flags :: ImGuiSelectableFlags_SelectOnRelease | ImGuiSelectableFlags_SetNavIdOnHover
    offsets :: &window.dc.menu_columns
    if window.dc.layout_type == .Horizontal {
        /*
         * Mimic the exact layout spacing of BeginMenu() to allow MenuItem() inside a menu bar, which is a little
         * misleading but may be useful
         * Note that in this situation: we don't render the shortcut, we render a highlight instead of the selected
         * tick mark.
         */
        window.dc.cursor_pos.x += im_trunc(style.item_spacing.x * 0.5)
        text_pos :: f32.[
            window.dc.cursor_pos.x + cast[f32](offsets.offset_label),
            window.dc.cursor_pos.y + window.dc.curr_line_text_base_offset
        ]
        push_style_var_x(g, .ItemSpacing, style.item_spacing.x * 2)
        pressed = selectable(g, "", selected, selectable_flags, f32.[label_size.x, 0])
        pop_style_var(g)
        if (g.last_item_data.status_flags & ImGuiItemStatusFlags_Visible) != 0 {
            render_text(g, text_pos, label_shown, false)
        }
        /*
         * -1 spacing to compensate the spacing added when Selectable() did a SameLine(). It would also work to call
         * SameLine() ourselves after the PopStyleVar().
         */
        window.dc.cursor_pos.x += im_trunc(style.item_spacing.x * (-1.0 + 0.5))
    }
    else {
        /*
         * Menu item inside a vertical menu
         * (In a typical menu window where all items are BeginMenu() or MenuItem() calls, extra_w will always be 0.0f.
         *  Only when they are other items sticking out we're going to add spacing, yet only register minimum width
         *  into the layout system.)
         */
        icon_w :: if icon.count != 0 { calc_text_size(g, icon).x } else { cast[f32](0) }
        shortcut_w :: if shortcut.count != 0 { calc_text_size(g, shortcut).x } else { cast[f32](0) }
        /*
         * FIXME: Always accounted for, even in a menu with none, because 'selected' has no neutral setting.
         */
        checkmark_w :: im_trunc(g.font_size * 1.20)
        min_w :: menu_columns_decl_columns(offsets, icon_w, label_size.x, shortcut_w, checkmark_w) // Feedback for next frame
        stretch_w :: max(cast[f32](0), get_content_region_avail(g).x - min_w)
        text_pos :: f32.[pos.x, pos.y + window.dc.curr_line_text_base_offset]
        pressed = selectable(
            g,
            "",
            false,
            selectable_flags | ImGuiSelectableFlags_SpanAvailWidth,
            f32.[min_w, label_size.y]
        )
        if (g.last_item_data.status_flags & ImGuiItemStatusFlags_Visible) != 0 {
            render_text(g, text_pos + f32.[cast[f32](offsets.offset_label), 0], label_shown, false)
            if icon_w > 0 {
                render_text(g, text_pos + f32.[cast[f32](offsets.offset_icon), 0], icon)
            }
            if shortcut_w > 0 {
                push_style_color(g, .Text, style.colors[cast[usize](ImGuiCol.TextDisabled)])
                if g.log_enabled {
                    log_set_next_text_decoration(g, "(", ")")
                }
                render_text(g, text_pos + f32.[cast[f32](offsets.offset_shortcut) + stretch_w, 0], shortcut, false)
                pop_style_color(g)
            }
            if selected {
                render_check_mark(
                    window.draw_list,
                    text_pos
                        + f32.[
                            cast[f32](offsets.offset_mark) + stretch_w + g.font_size * 0.40,
                            g.font_size * 0.134 * 0.5
                        ],
                    get_color_u32(g, .Text),
                    g.font_size * 0.866
                )
            }
        }
    }
    style.selectable_rounding = backup_rounding

    /*
     * Once dragged, release ActiveId + key ownership. This is to allow the idiom of mouse down a menu, dragging
     * elsewhere, up on some other MenuItem(). (#8233, #9394)
     * Could move logic into lower-level ImGuiButtonFlags_AutoReleaseActiveId + ImGuiButtonFlags_AutoReleaseKeyOwner?
     * Easier once we get rid of the Selectable() middle-man here.
     */
    id :: g.last_item_data.id
    if g.active_id == id && g.hovered_id != id && g.active_id_source == .Mouse && is_mouse_dragging(g, .Left) {
        clear_active_id(g)
        set_key_owner(g, .MouseLeft, ImGuiKeyOwner_NoOwner)
    }

    imgui_test_engine_item_info(
        g,
        g.last_item_data.id,
        label,
        g.last_item_data.status_flags
            | ImGuiItemStatusFlags_Checkable
            | (if selected { ImGuiItemStatusFlags_Checked } else { 0 })
    )
    if !enabled {
        end_disabled(g)
    }
    pop_id(g)

    return pressed
}

/**
 * MenuItem: an item of a menu, with no icon, as menu_item_ex.
 *
 * @param label Shown, up to any "##"; and its ID within the window.
 * @param shortcut Shown to its right as a hint (it isn't handled); "" for none.
 * @param selected Whether a check mark is shown.
 * @param enabled Whether it can be chosen.
 * @return Whether it was chosen this frame.
 */
menu_item :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    shortcut : string = "",
    selected : bool = false,
    enabled : bool = true
) -> bool {
    return menu_item_ex(g, label, "", shortcut, selected, enabled)
}

/**
 * MenuItem with p_selected: an item of a menu with a check mark showing a bool, which choosing it toggles.
 *
 * @param label Shown, up to any "##"; and its ID within the window.
 * @param shortcut Shown to its right as a hint (it isn't handled); "" for none.
 * @param p_selected The bool the check mark shows, toggled when the item is chosen; null for none (never checked).
 * @param enabled Whether it can be chosen.
 * @return Whether it was chosen this frame.
 */
menu_item_bool_ptr :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    shortcut : string,
    p_selected : ptr[mut bool]?,
    enabled : bool = true
) -> bool {
    selected :: match p_selected {
        case Some(it) => it^
        case None => false
    }
    if menu_item_ex(g, label, "", shortcut, selected, enabled) {
        match p_selected {
            case Some(it) => it^ = !it^
            case None => {}
        }
        return true
    }
    return false
}
