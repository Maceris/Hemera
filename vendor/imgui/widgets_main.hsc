package imgui

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Main.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MAIN_PORTED :: true

/*
 * From imgui_widgets.cpp's Data, which has no section of its own: the constant this section uses.
 * Widgets
 */
/**
 * Time for drag-hold to activate items accepting the ImGuiButtonFlags_PressedOnDragDropHold button behavior, in
 * seconds.
 */
DRAGDROP_HOLD_TO_OPEN_TIMER : f32 : 0.70

// [SECTION] Widgets: Main

/*
 * The button_behavior() function is key to many interactions and used by many/most widgets.
 * Because we handle so many cases (keyboard/gamepad navigation, drag and drop) and many specific behaviors (via
 * ImGuiButtonFlags_), this code is a little complex.
 * By far the most common path is interacting with the Mouse using the default ImGuiButtonFlags_PressedOnClickRelease
 * button behavior.
 * See the series of events below and the corresponding state reported by Dear ImGui:
 * -----------------------------------------------------------------------------------------------------------------
 * with PressedOnClickRelease:             return-value  IsItemHovered()  IsItemActive()  IsItemActivated()
 * IsItemDeactivated()  IsItemClicked()
 *   Frame N+0 (mouse is outside bb)        -             -                -               -                  -
 *   - Frame N+1 (mouse moves inside bb)      -             true             -               -                  -
 *   - Frame N+2 (mouse button is down)       -             true             true            true               -
 *   true Frame N+3 (mouse button is down)       -             true             true            -                  -
 *   - Frame N+4 (mouse moves outside bb)     -             -                true            -                  -
 *   - Frame N+5 (mouse moves inside bb)      -             true             true            -                  -
 *   - Frame N+6 (mouse button is released)   true          true             -               -                  true
 *   - Frame N+7 (mouse button is released)   -             true             -               -                  -
 *   - Frame N+8 (mouse moves outside bb)     -             -                -               -                  -
 *   -
 * -----------------------------------------------------------------------------------------------------------------
 * with PressedOnClick:                    return-value  IsItemHovered()  IsItemActive()  IsItemActivated()
 * IsItemDeactivated()  IsItemClicked()
 *   Frame N+2 (mouse button is down)       true          true             true            true               -
 *   true Frame N+3 (mouse button is down)       -             true             true            -                  -
 *   - Frame N+6 (mouse button is released)   -             true             -               -                  true
 *   - Frame N+7 (mouse button is released)   -             true             -               -                  -
 *   -
 * -----------------------------------------------------------------------------------------------------------------
 * with PressedOnRelease:                  return-value  IsItemHovered()  IsItemActive()  IsItemActivated()
 * IsItemDeactivated()  IsItemClicked()
 *   Frame N+2 (mouse button is down)       -             true             -               -                  -
 *   true Frame N+3 (mouse button is down)       -             true             -               -                  -
 *   - Frame N+6 (mouse button is released)   true          true             -               -                  -
 *   - Frame N+7 (mouse button is released)   -             true             -               -                  -
 *   -
 * -----------------------------------------------------------------------------------------------------------------
 * with PressedOnDoubleClick:              return-value  IsItemHovered()  IsItemActive()  IsItemActivated()
 * IsItemDeactivated()  IsItemClicked()
 *   Frame N+0 (mouse button is down)       -             true             -               -                  -
 *   true Frame N+1 (mouse button is down)       -             true             -               -                  -
 *   - Frame N+2 (mouse button is released)   -             true             -               -                  -
 *   - Frame N+3 (mouse button is released)   -             true             -               -                  -
 *   - Frame N+4 (mouse button is down)       true          true             true            true               -
 *   true Frame N+5 (mouse button is down)       -             true             true            -                  -
 *   - Frame N+6 (mouse button is released)   -             true             -               -                  true
 *   - Frame N+7 (mouse button is released)   -             true             -               -                  -
 *   -
 * -----------------------------------------------------------------------------------------------------------------
 * Note that some combinations are supported,
 * - PressedOnDragDropHold can generally be associated with any flag.
 * - PressedOnDoubleClick can be associated with PressedOnClickRelease/PressedOnRelease, in which case the second
 *   release event won't be reported.
 * -----------------------------------------------------------------------------------------------------------------
 * The behavior of the return-value changes when ImGuiItemFlags_ButtonRepeat is set:
 *                                         Repeat+                  Repeat+           Repeat+             Repeat+
 *                                         PressedOnClickRelease    PressedOnClick    PressedOnRelease    PressedOnDoubleClick
 * -----------------------------------------------------------------------------------------------------------------
 *   Frame N+0 (mouse button is down)       -                        true              -                   true
 *   ...                                    -                        -                 -                   -
 *   Frame N + RepeatDelay                  true                     true              -                   true
 *   ...                                    -                        -                 -                   -
 *   Frame N + RepeatDelay + RepeatRate*N   true                     true              -                   true
 * -----------------------------------------------------------------------------------------------------------------
 */

/*
 * - FIXME: For refactor we could output flags, incl mouse hovered vs nav keyboard vs nav triggered etc.
 * And better standardize how widgets use 'GetColor32((held && hovered) ? ... : hovered ? ...)' vs 'GetColor32(held ?
 * ... : hovered ? ...);' For mouse feedback we typically prefer the 'held && hovered' test, but for nav feedback not
 * always. Outputting hovered=true on Activation may be misleading.
 * - Since v1.91.2 (Sept 2024) we included io.ConfigDebugHighlightIdConflicts feature.
 * One idiom which was previously valid which will now emit a warning is when using multiple overlaid button_behavior()
 * with the same ID and different MouseButton values (see #8030). You can fix it by:
 * (1) switching to use a single button_behavior() with multiple _MouseButton flags.
 * or (2) surrounding those calls with push_item_flag(ImGuiItemFlags_AllowDuplicateId, true); ... pop_item_flag()
 */
/**
 * ButtonBehavior: how the mouse, and keyboard or gamepad navigation, act on a button-like item over a rectangle, as
 * the tables above show.
 *
 * @param bb Where it reacts to the mouse, in screen coordinates.
 * @param id The item's ID; not 0 when it's hovered.
 * @param out_hovered Where whether it's hovered (by the mouse, or the navigation cursor) is written; null for nowhere.
 * @param out_held Where whether it's held down is written; null for nowhere.
 * @param flags_in ImGuiButtonFlags_: which mouse buttons (the left by default), when it's pressed
 *     (ImGuiButtonFlags_PressedOnClickRelease by default, ImGuiButtonFlags_PressedOnClick with
 *     ImGuiItemFlags_ButtonRepeat) and the rest.
 * @return Whether it was pressed this frame.
 */
button_behavior :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    out_hovered : ptr[mut bool]?,
    out_held : ptr[mut bool]?,
    flags_in : ImGuiButtonFlags = ImGuiButtonFlags_None
) -> bool {
    window :: get_current_window(g)
    flags := flags_in

    /*
     * Default behavior inherited from item flags
     * Note that _both_ ButtonFlags and ItemFlags are valid sources, so copy one into the item_flags and only check
     * that.
     */
    item_flags := if g.last_item_data.id == id { g.last_item_data.item_flags } else { g.current_item_flags }
    if (flags & ImGuiButtonFlags_AllowOverlap) != 0 {
        item_flags |= ImGuiItemFlags_AllowOverlap
    }
    if (item_flags & ImGuiItemFlags_NoFocus) != 0 {
        flags |= ImGuiButtonFlags_NoFocus | ImGuiButtonFlags_NoNavFocus
    }

    // Default only reacts to left mouse button
    if (flags & ImGuiButtonFlags_MouseButtonMask_) == 0 {
        flags |= ImGuiButtonFlags_MouseButtonLeft
    }

    // Default behavior requires click + release inside bounding box
    if (flags & ImGuiButtonFlags_PressedOnMask_) == 0 {
        flags |= if (item_flags & ImGuiItemFlags_ButtonRepeat) != 0 {
            ImGuiButtonFlags_PressedOnClick
        }
        else {
            ImGuiButtonFlags_PressedOnDefault_
        }
    }

    backup_hovered_window :: g.hovered_window
    flatten_hovered_children := false
    if (flags & ImGuiButtonFlags_FlattenChildren) != 0 {
        match g.hovered_window {
            case Some(hovered_window) => {
                flatten_hovered_children = hovered_window.root_window_dock_tree == window.root_window_dock_tree
            }
            case None => {}
        }
    }
    if flatten_hovered_children {
        g.hovered_window = window
    }

    // Alternate registration spot, for when caller didn't use item_add()
    if g.last_item_data.id != id {
        imgui_test_engine_item_add(g, id, bb, null)
    }

    pressed := false
    hovered := item_hoverable(g, bb, id, item_flags)

    /*
     * Special mode for Drag and Drop used by openables (tree nodes, tabs etc.)
     * where holding the button pressed for a long time while drag a payload item triggers the button.
     */
    if g.drag_drop_active {
        if (flags & ImGuiButtonFlags_PressedOnDragDropHold) != 0
            && (g.drag_drop_source_flags & ImGuiDragDropFlags_SourceNoHoldToOpenOthers) == 0
            && is_item_hovered(g, ImGuiHoveredFlags_AllowWhenBlockedByActiveItem) {
            hovered = true
            set_hovered_id(g, id)
            if g.hovered_id_timer - g.io.delta_time <= DRAGDROP_HOLD_TO_OPEN_TIMER
                && g.hovered_id_timer >= DRAGDROP_HOLD_TO_OPEN_TIMER {
                pressed = true
                g.drag_drop_hold_just_pressed_id = id
                focus_window(g, window)
            }
        }
        if g.drag_drop_accept_id_prev == id
            && (g.drag_drop_accept_flags_prev & ImGuiDragDropFlags_AcceptDrawAsHovered) != 0 {
            hovered = true
        }
    }

    if flatten_hovered_children {
        g.hovered_window = backup_hovered_window
    }

    // Mouse handling
    test_owner_id :: if (flags & ImGuiButtonFlags_NoTestKeyOwner) != 0 { ImGuiKeyOwner_Any } else { id }
    if hovered {
        // Lazily check inside rare path.
        assert(id != 0, "ImGui: a hovered button has an ID")

        /*
         * Poll mouse buttons
         * - 'mouse_button_clicked' is generally carried into active_id_mouse_button when setting active_id.
         * - Technically we only need some values in one code path, but since this is gated by hovered test this is
         *   fine.
         */
        mouse_button_clicked := cast[i32](-1)
        mouse_button_released := cast[i32](-1)
        for button in 0..<cast[i32](3) {
            /*
             * Handle ImGuiButtonFlags_MouseButtonRight and ImGuiButtonFlags_MouseButtonMiddle here.
             */
            if (flags & (ImGuiButtonFlags_MouseButtonLeft << cast[u32](button))) != 0 {
                mouse_button :: cast[ImGuiMouseButton](cast[u32](button))
                if is_mouse_clicked_input_flags(g, mouse_button, ImGuiInputFlags_None, test_owner_id)
                    && mouse_button_clicked == -1 {
                    mouse_button_clicked = button
                }
                if is_mouse_released_id(g, mouse_button, test_owner_id) && mouse_button_released == -1 {
                    mouse_button_released = button
                }
            }
        }

        // Process initial action
        mods_ok :: (flags & ImGuiButtonFlags_NoKeyModsAllowed) == 0
            || (!g.io.key_ctrl && !g.io.key_shift && !g.io.key_alt)
        if mods_ok {
            if mouse_button_clicked != -1 && g.active_id != id {
                if (flags & ImGuiButtonFlags_NoSetKeyOwner) == 0 {
                    set_key_owner(g, mouse_button_to_key(cast[ImGuiMouseButton](cast[u32](mouse_button_clicked))), id)
                }
                if (flags & (ImGuiButtonFlags_PressedOnClickRelease | ImGuiButtonFlags_PressedOnClickReleaseAnywhere))
                    != 0 {
                    set_active_id(g, id, window)
                    g.active_id_mouse_button = cast[i8](mouse_button_clicked)
                    if (flags & ImGuiButtonFlags_NoNavFocus) == 0 {
                        // Until Keyboard/Gamepad Navigation is ported
                        if IMGUI_NAVIGATION_PORTED {
                            set_focus_id(g, id, window)
                        }
                        focus_window(g, window)
                    }
                    else if (flags & ImGuiButtonFlags_NoFocus) == 0 {
                        /*
                         * Still need to focus and bring to front, but try to avoid losing nav_id when navigating a
                         * child
                         */
                        focus_window(g, window, ImGuiFocusRequestFlags_RestoreFocusedChild)
                    }
                }
                if (flags & ImGuiButtonFlags_PressedOnClick) != 0
                    || ((flags & ImGuiButtonFlags_PressedOnDoubleClick) != 0
                        && g.io.mouse_clicked_count[cast[usize](mouse_button_clicked)] == 2) {
                    pressed = true
                    if (flags & ImGuiButtonFlags_NoHoldingActiveId) != 0 {
                        clear_active_id(g)
                    }
                    else {
                        // Hold on ID
                        set_active_id(g, id, window)
                    }
                    g.active_id_mouse_button = cast[i8](mouse_button_clicked)
                    if (flags & ImGuiButtonFlags_NoNavFocus) == 0 {
                        // Until Keyboard/Gamepad Navigation is ported
                        if IMGUI_NAVIGATION_PORTED {
                            set_focus_id(g, id, window)
                        }
                        focus_window(g, window)
                    }
                    else if (flags & ImGuiButtonFlags_NoFocus) == 0 {
                        /*
                         * Still need to focus and bring to front, but try to avoid losing nav_id when navigating a
                         * child
                         */
                        focus_window(g, window, ImGuiFocusRequestFlags_RestoreFocusedChild)
                    }
                }
                if (flags & ImGuiButtonFlags_PressedOnRelease) != 0 {
                    /*
                     * FIXME: Traditionally ImGuiButtonFlags_PressedOnRelease never took active_id. Adding it in
                     * 2026-03-20 since ImGuiButtonFlags_NoHoldingActiveId can always be added.
                     * We don't yet perform an explicit clear_active_id() to reduce scope of change, but this
                     * possibility could be investigated.
                     */
                    if (flags & ImGuiButtonFlags_NoHoldingActiveId) == 0 {
                        // Hold on ID
                        set_active_id(g, id, window)
                    }
                    g.active_id_mouse_button = cast[i8](mouse_button_clicked)
                }
            }
            if (flags & ImGuiButtonFlags_PressedOnRelease) != 0 {
                if mouse_button_released != -1 {
                    // Repeat mode trumps on release behavior
                    has_repeated_at_least_once :: (item_flags & ImGuiItemFlags_ButtonRepeat) != 0
                        && g.io.mouse_down_duration_prev[cast[usize](mouse_button_released)] >= g.io.key_repeat_delay
                    if !has_repeated_at_least_once {
                        pressed = true
                    }
                    if (flags & ImGuiButtonFlags_NoNavFocus) == 0 {
                        /*
                         * FIXME: Lack of focus_window() call here is inconsistent with other paths. Research why.
                         * Until Keyboard/Gamepad Navigation is ported
                         */
                        if IMGUI_NAVIGATION_PORTED {
                            set_focus_id(g, id, window)
                        }
                    }
                    clear_active_id(g)
                }
            }

            /*
             * 'Repeat' mode acts when held regardless of _PressedOn flags (see table above).
             * Relies on repeat logic of is_mouse_clicked() but we may as well do it ourselves if we end up exposing
             * finer RepeatDelay/RepeatRate settings.
             */
            /*
             * Upstream indexes MouseDownDuration with ActiveIdMouseButton even when that's -1 (an active ID set
             * programmatically); here that isn't a repeat.
             */
            if g.active_id == id && (item_flags & ImGuiItemFlags_ButtonRepeat) != 0 && g.active_id_mouse_button >= 0 {
                active_button :: cast[ImGuiMouseButton](cast[u32](g.active_id_mouse_button))
                // Bounds: a mouse button is below ImGuiMouseButton_COUNT
                active_index :: min(cast[usize](g.active_id_mouse_button), ImGuiMouseButton_COUNT - 1)
                if g.io.mouse_down_duration[active_index] > 0
                    && is_mouse_clicked_input_flags(g, active_button, ImGuiInputFlags_Repeat, test_owner_id) {
                    pressed = true
                }
            }
        }

        if pressed && g.io.config_nav_cursor_visible_auto {
            g.nav_cursor_visible = false
        }
    }

    /*
     * Keyboard/Gamepad navigation handling
     * We report navigated and navigation-activated items as hovered but we don't set g.hovered_id to not interfere with
     * mouse.
     */
    if (item_flags & ImGuiItemFlags_Disabled) == 0 {
        if g.nav_id == id && g.nav_cursor_visible && g.nav_highlight_item_under_nav {
            if (flags & ImGuiButtonFlags_NoHoveredOnFocus) == 0 {
                hovered = true
            }
        }
        if g.nav_activate_down_id == id {
            nav_activated_by_code :: g.nav_activate_id == id
            nav_activated_by_inputs := g.nav_activate_pressed_id == id
            if !nav_activated_by_inputs && (item_flags & ImGuiItemFlags_ButtonRepeat) != 0 {
                // Avoid pressing multiple keys from triggering excessive amount of repeat events
                key1 :: get_key_data(g, .Space)
                key2 :: get_key_data(g, .Enter)
                // ImGuiKey_NavGamepadActivate
                key3 :: get_key_data(
                    g,
                    if g.io.config_nav_swap_gamepad_buttons {
                        ImGuiKey.GamepadFaceRight
                    }
                    else {
                        ImGuiKey.GamepadFaceDown
                    }
                )
                t1 :: max(max(key1.down_duration, key2.down_duration), key3.down_duration)
                nav_activated_by_inputs = calc_typematic_repeat_amount(
                    t1 - g.io.delta_time,
                    t1,
                    g.io.key_repeat_delay,
                    g.io.key_repeat_rate
                )
                    > 0
            }
            if nav_activated_by_code || nav_activated_by_inputs {
                /*
                 * Set active id so it can be queried by user via is_item_active(), equivalent of holding the mouse
                 * button.
                 */
                pressed = true
                set_active_id(g, id, window)
                g.active_id_source = g.nav_input_source
                if (flags & ImGuiButtonFlags_NoNavFocus) == 0
                    && (g.nav_activate_flags & ImGuiActivateFlags_FromShortcut) == 0 {
                    // Until Keyboard/Gamepad Navigation is ported
                    if IMGUI_NAVIGATION_PORTED {
                        set_focus_id(g, id, window)
                    }
                }
                if (g.nav_activate_flags & ImGuiActivateFlags_FromShortcut) != 0 {
                    g.active_id_from_shortcut = true
                }
            }
        }
    }

    // Process while held
    held := false
    if g.active_id == id {
        if g.active_id_source == .Mouse {
            if g.active_id_is_just_activated {
                g.active_id_click_offset = g.io.mouse_pos - bb.min
            }

            mouse_button :: cast[i32](g.active_id_mouse_button)
            if mouse_button == -1 {
                /*
                 * Fallback for the rare situation were g.active_id was set programmatically or from another widget
                 * (e.g. #6304).
                 */
                clear_active_id(g)
            }
            else if is_mouse_down_id(g, cast[ImGuiMouseButton](cast[u32](mouse_button)), test_owner_id) {
                held = true
            }
            else {
                release_in :: hovered && (flags & ImGuiButtonFlags_PressedOnClickRelease) != 0
                release_anywhere :: (flags & ImGuiButtonFlags_PressedOnClickReleaseAnywhere) != 0
                if (release_in || release_anywhere) && !g.drag_drop_active {
                    /*
                     * Report as pressed when releasing the mouse (this is the most common path)
                     * Bounds: a mouse button is below ImGuiMouseButton_COUNT
                     */
                    button_index :: min(cast[usize](mouse_button), ImGuiMouseButton_COUNT - 1)
                    is_double_click_release :: (flags & ImGuiButtonFlags_PressedOnDoubleClick) != 0
                        && g.io.mouse_released[button_index]
                        && g.io.mouse_clicked_last_count[button_index] == 2
                    // Repeat mode trumps <on release>
                    is_repeating_already :: (item_flags & ImGuiItemFlags_ButtonRepeat) != 0
                        && g.io.mouse_down_duration_prev[button_index] >= g.io.key_repeat_delay
                    is_button_avail_or_owned :: test_key_owner(
                        g,
                        mouse_button_to_key(cast[ImGuiMouseButton](cast[u32](mouse_button))),
                        test_owner_id
                    )
                    if !is_double_click_release && !is_repeating_already && is_button_avail_or_owned {
                        pressed = true
                    }
                }
                clear_active_id(g)
            }
            if (flags & ImGuiButtonFlags_NoNavFocus) == 0 && g.io.config_nav_cursor_visible_auto {
                g.nav_cursor_visible = false
            }
        }
        else if g.active_id_source == .Keyboard || g.active_id_source == .Gamepad {
            // When activated using Nav, we hold on the active_id until activation button is released
            if g.nav_activate_down_id == id {
                // hovered == true not true as we are already likely hovered on direct activation.
                held = true
            }
            else {
                clear_active_id(g)
            }
        }
        if pressed {
            g.active_id_has_been_pressed_before = true
        }
    }

    // Activation highlight (this may be a remote activation)
    if g.nav_highlight_activated_id == id && (item_flags & ImGuiItemFlags_Disabled) == 0 {
        hovered = true
    }

    match out_hovered {
        case Some(it) => it^ = hovered
        case None => {}
    }
    match out_held {
        case Some(it) => it^ = held
        case None => {}
    }

    return pressed
}

/**
 * ButtonEx: a framed label that's pressed by a click let go over it, or as flags say.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @param size_arg 0 for each side to fit the label, below 0 for that far from the window's right or bottom.
 * @param flags As button_behavior takes them, and ImGuiButtonFlags_AlignTextBaseLine to move it down to the line's
 *     text baseline when its padding is smaller.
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
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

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

    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held, flags)

    // Render
    col :: get_color_u32(
        g,
        if held && hovered { ImGuiCol.ButtonActive } else if hovered { ImGuiCol.ButtonHovered } else { ImGuiCol.Button }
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
        label_shown,
        &label_size,
        style.button_text_align,
        &bb
    )

    /*
     * Automatically close popups
     * if (pressed && !(flags & ImGuiButtonFlags_DontClosePopups) && (window->Flags & ImGuiWindowFlags_Popup))
     *    close_current_popup();
     */

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return pressed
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
/** SmallButton: button() with no vertical padding, on the line's text baseline; whether it was pressed. */
small_button :: fn(g : ptr[mut ImGuiContext], label : string) -> bool {
    backup_padding_y :: g.style.frame_padding.y
    g.style.frame_padding.y = 0
    pressed :: button_ex(g, label, f32.[0, 0], ImGuiButtonFlags_AlignTextBaseLine)
    g.style.frame_padding.y = backup_padding_y
    return pressed
}

/*
 * Tip: use push_id()/pop_id() to push indices or pointers in the ID stack.
 * Then you can keep 'str_id' empty or the same for all your buttons (instead of creating a string based on a non-string
 * id)
 */
/**
 * InvisibleButton: a button that draws nothing, to build a widget of one's own on; whether it was pressed.
 *
 * @param size_arg Its size; 0 on a side for the rest of the available region that way.
 * @param flags As button_behavior takes them, and ImGuiButtonFlags_EnableNav to be reachable by navigation.
 */
invisible_button :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    size_arg : ImVec2,
    flags : ImGuiButtonFlags = ImGuiButtonFlags_None
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    // Ensure zero-size fits to contents
    size :: calc_item_size(
        g,
        f32.[if size_arg.x != 0 { size_arg.x } else { -FLT_MIN }, if size_arg.y != 0 { size_arg.y } else { -FLT_MIN }],
        0,
        0
    )

    id :: window_get_id(g, window, str_id)
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + size}
    item_size(g, size)
    if !item_add(
        g,
        bb,
        id,
        null,
        if (flags & ImGuiButtonFlags_EnableNav) != 0 { ImGuiItemFlags_None } else { ImGuiItemFlags_NoNav }
    ) {
        return false
    }

    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held, flags)
    render_nav_cursor(g, bb, id)

    imgui_test_engine_item_info(g, id, str_id, g.last_item_data.status_flags)
    return pressed
}

/**
 * ArrowButtonEx: a framed arrow button of a given size; whether it was pressed.
 *
 * @param dir Where the arrow points.
 * @param size Its size, in pixels.
 * @param flags As button_behavior takes them.
 */
arrow_button_ex :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    dir : ImGuiDir,
    size : ImVec2,
    flags : ImGuiButtonFlags = ImGuiButtonFlags_None
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    id :: window_get_id(g, window, str_id)
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + size}
    default_size :: get_frame_height(g)
    item_size(g, size, if size.y >= default_size { g.style.frame_padding.y } else { -1.0 })
    if !item_add(g, bb, id) {
        return false
    }

    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held, flags)

    // Render
    bg_col :: get_color_u32(
        g,
        if held && hovered { ImGuiCol.ButtonActive } else if hovered { ImGuiCol.ButtonHovered } else { ImGuiCol.Button }
    )
    text_col :: get_color_u32(g, .Text)
    render_nav_cursor(g, bb, id)
    render_frame(g, bb.min, bb.max, bg_col, true, g.style.frame_rounding)
    render_arrow(
        g,
        window.draw_list,
        bb.min + f32.[max(cast[f32](0), (size.x - g.font_size) * 0.5), max(cast[f32](0), (size.y - g.font_size) * 0.5)],
        text_col,
        dir
    )

    imgui_test_engine_item_info(g, id, str_id, g.last_item_data.status_flags)
    return pressed
}

/** ArrowButton: a framed arrow button, a frame high and square; whether it was pressed. */
arrow_button :: fn(g : ptr[mut ImGuiContext], str_id : string, dir : ImGuiDir) -> bool {
    sz :: get_frame_height(g)
    return arrow_button_ex(g, str_id, dir, f32.[sz, sz], ImGuiButtonFlags_None)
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

    hovered := false
    held := false
    pressed :: button_behavior(g, bb_interact, id, &hovered, &held)
    if is_clipped {
        return pressed
    }

    // Render
    bg_col :: get_color_u32(g, if held { ImGuiCol.ButtonActive } else { ImGuiCol.ButtonHovered })
    if hovered {
        draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, bg_col)
    }
    render_nav_cursor(g, bb, id, ImGuiNavRenderCursorFlags_Compact)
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

    return pressed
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
    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held, ImGuiButtonFlags_None)
    if is_clipped {
        return pressed
    }

    /*
     * Render
     * bool is_dock_menu = (window->DockNodeAsHost && !window->Collapsed);
     */
    bg_col :: get_color_u32(
        g,
        if held && hovered { ImGuiCol.ButtonActive } else if hovered { ImGuiCol.ButtonHovered } else { ImGuiCol.Button }
    )
    text_col :: get_color_u32(g, .Text)
    if hovered || held {
        draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, bg_col)
    }
    render_nav_cursor(g, bb, id, ImGuiNavRenderCursorFlags_Compact)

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

    return pressed
}

/** GetWindowScrollbarID: the ID of a window's scrollbar on an axis. */
get_window_scrollbar_id :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], axis : ImGuiAxis) -> ImGuiID {
    return window_get_id(g, window, if axis == .X { "#SCROLLX" } else { "#SCROLLY" })
}

// Return scrollbar rectangle, must only be called for corresponding axis if window->ScrollbarX/Y is set.
/** GetWindowScrollbarRect: where a window's scrollbar on an axis is, in screen coordinates. */
get_window_scrollbar_rect :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], axis : ImGuiAxis) -> ImRect {
    outer_rect :: window_rect(window)
    inner_rect :: window.inner_rect
    // (scrollbar_sizes.x = width of Y scrollbar; scrollbar_sizes.y = height of X scrollbar)
    scrollbar_size :: if axis == .X { window.scrollbar_sizes.y } else { window.scrollbar_sizes.x }
    assert(scrollbar_size >= 0, "ImGui: the window has this scrollbar")
    border_size :: im_round(window.window_border_size * 0.5)
    border_top :: if (window.flags & ImGuiWindowFlags_MenuBar) != 0 {
        im_round(g.style.frame_border_size * 0.5)
    }
    else if (window.flags & ImGuiWindowFlags_NoTitleBar) != 0 {
        border_size
    }
    else {
        0.0
    }
    if axis == .X {
        return ImRect.{
            f32.[
                inner_rect.min.x + border_size,
                max(outer_rect.min.y + border_size, outer_rect.max.y - border_size - scrollbar_size)
            ],
            f32.[inner_rect.max.x - border_size, outer_rect.max.y - border_size]
        }
    }
    else {
        return ImRect.{
            f32.[max(outer_rect.min.x, outer_rect.max.x - border_size - scrollbar_size), inner_rect.min.y + border_top],
            f32.[outer_rect.max.x - border_size, inner_rect.max.y - border_size]
        }
    }
}

/**
 * ExtendHitBoxWhenNearViewportEdge: a hit box's edge on an axis moved out to its root window's, when that window's
 * edge is the viewport's and the box is within threshold pixels of it, so the mouse at the screen's edge reaches it.
 */
extend_hit_box_when_near_viewport_edge :: fn(
    window : ptr[mut ImGuiWindow],
    bb : ptr[mut ImRect],
    threshold : f32,
    axis : ImGuiAxis
) {
    // Bounds: ImGuiAxis.None is no axis
    a :: min(cast[usize](axis), 1)
    root_rect :: window_rect(window_must(window.root_window))
    viewport_rect :: viewport_p_get_main_rect(window_must_viewport(window))
    if root_rect.min[a] == viewport_rect.min[a]
        && bb.min[a] > root_rect.min[a]
        && bb.min[a] - threshold <= root_rect.min[a] {
        bb.min[a] = root_rect.min[a]
    }
    if root_rect.max[a] == viewport_rect.max[a]
        && bb.max[a] < root_rect.max[a]
        && bb.max[a] + threshold >= root_rect.max[a] {
        bb.max[a] = root_rect.max[a]
    }
}

/** Scrollbar: the current window's scrollbar on an axis, which scrolls it. */
scrollbar :: fn(g : ptr[mut ImGuiContext], axis : ImGuiAxis) {
    window :: current_window_must(g)
    id :: get_window_scrollbar_id(g, window, axis)
    // Bounds: ImGuiAxis.None is no axis
    a :: min(cast[usize](axis), 1)

    // Calculate scrollbar bounding box
    bb :: get_window_scrollbar_rect(g, window, axis)
    host_rect :: window_rect(
        if window.dock_is_active { window_must(window_must_dock_node(window).host_window) } else { window }
    )
    rounding_corners :: calc_rounding_flags_for_rect_in_rect(bb, host_rect, g.style.window_border_size)
    size_visible :: window.inner_rect.max[a] - window.inner_rect.min[a]
    size_contents :: window.content_size[a] + window.window_padding[a] * 2
    scroll := cast[i64](window.scroll[a])
    _ = scrollbar_ex(g, bb, id, axis, &scroll, cast[i64](size_visible), cast[i64](size_contents), rounding_corners)
    window.scroll[a] = cast[f32](scroll)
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
/**
 * ScrollbarEx: a scrollbar in a rectangle, scrolling a value from 0 to size_contents_v - size_visible_v.
 *
 * @param p_scroll_v The scroll, in pixels; moved while the scrollbar's held.
 * @param size_visible_v How much of the contents is visible, in pixels.
 * @param size_contents_v How big the contents are, in pixels.
 * @param draw_rounding_flags Which of its background's corners are rounded, by the window's rounding.
 * @return Whether it's held.
 */
scrollbar_ex :: fn(
    g : ptr[mut ImGuiContext],
    bb_frame : ImRect,
    id : ImGuiID,
    axis : ImGuiAxis,
    p_scroll_v : ptr[mut i64],
    size_visible_v : i64,
    size_contents_v : i64,
    draw_rounding_flags : ImDrawFlags = ImDrawFlags_None
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }
    // Bounds: ImGuiAxis.None is no axis
    a :: min(cast[usize](axis), 1)

    bb_frame_width :: rect_get_width(&bb_frame)
    bb_frame_height :: rect_get_height(&bb_frame)
    if bb_frame_width <= 0 || bb_frame_height <= 0 {
        return false
    }

    /*
     * When we are too small, start hiding and disabling the grab (this reduce visual noise on very small window and
     * facilitate using the window resize grab)
     */
    alpha := cast[f32](1)
    if axis == .Y && bb_frame_height < bb_frame_width {
        alpha = im_saturate(bb_frame_height / max(bb_frame_width * 2, 1.0))
    }
    if alpha <= 0 {
        return false
    }

    style :: &g.style
    allow_interaction :: alpha >= 1

    bb := bb_frame
    padding :: im_trunc(min(style.scrollbar_padding, min(bb_frame_width, bb_frame_height) * 0.5))
    rect_expand(&bb, -padding)

    // V denote the main, longer axis of the scrollbar (= height for a vertical scrollbar)
    scrollbar_size_v :: if axis == .X { rect_get_width(&bb) } else { rect_get_height(&bb) }
    if scrollbar_size_v < 1 {
        return false
    }

    /*
     * Calculate the height of our grabbable box. It generally represent the amount visible (vs the total scrollable
     * amount) But we maintain a minimum size in pixel to allow for the user to still aim inside.
     */
    // Adding this assert to check if the ImMax(XXX,1.0f) is still needed. PLEASE CONTACT ME if this triggers.
    assert(max(size_contents_v, size_visible_v) > 0, "ImGui: something to scroll")
    win_size_v :: max(max(size_contents_v, size_visible_v), cast[i64](1))
    grab_h_minsize :: min(rect_get_size(&bb)[a], style.grab_min_size)
    grab_h_pixels :: cast[f32](cast[i32](clamp(
        scrollbar_size_v * (cast[f32](size_visible_v) / cast[f32](win_size_v)),
        grab_h_minsize,
        scrollbar_size_v
    )))
    grab_h_norm :: grab_h_pixels / scrollbar_size_v

    /*
     * As a special thing, we allow scrollbar near the edge of a screen/viewport to be reachable with mouse at the
     * extreme edge (#9276)
     */
    bb_hit := bb_frame
    extend_hit_box_when_near_viewport_edge(
        window,
        &bb_hit,
        g.style.window_border_size,
        if axis == .X { ImGuiAxis.Y } else { ImGuiAxis.X }
    )

    // Handle input right away. None of the code of begin() is relying on scrolling position before calling scrollbar().
    held := false
    hovered := false
    _ = item_add(g, bb_frame, id, null, ImGuiItemFlags_NoNav)
    _ = button_behavior(g, bb_hit, id, &hovered, &held, ImGuiButtonFlags_NoNavFocus)

    scroll_max :: max(cast[i64](1), size_contents_v - size_visible_v)
    scroll_ratio := im_saturate(cast[f32](p_scroll_v^) / cast[f32](scroll_max))
    // Grab position in normalized space
    grab_v_norm := scroll_ratio * (scrollbar_size_v - grab_h_pixels) / scrollbar_size_v
    if held && allow_interaction && grab_h_norm < 1 {
        scrollbar_pos_v :: bb.min[a]
        mouse_pos_v :: g.io.mouse_pos[a]

        // Click position in scrollbar normalized space (0.0f->1.0f)
        clicked_v_norm :: im_saturate((mouse_pos_v - scrollbar_pos_v) / scrollbar_size_v)

        held_dir :: if clicked_v_norm < grab_v_norm {
            cast[i32](-1)
        }
        else if clicked_v_norm > grab_v_norm + grab_h_norm {
            cast[i32](1)
        }
        else {
            cast[i32](0)
        }
        if g.active_id_is_just_activated {
            /*
             * On initial click when held_dir == 0 (clicked over grab): calculate the distance between mouse and the
             * center of the grab
             */
            scroll_to_clicked_location :: g.io.config_scrollbar_scroll_by_page == false
                || g.io.key_shift
                || held_dir == 0
            g.scrollbar_seek_mode = if scroll_to_clicked_location { 0 } else { cast[i16](held_dir) }
            g.scrollbar_click_delta_to_grab_center = if held_dir == 0 && !g.io.key_shift {
                clicked_v_norm - grab_v_norm - grab_h_norm * 0.5
            }
            else {
                0.0
            }
        }

        /*
         * Apply scroll (p_scroll_v will generally point on one member of window.scroll)
         * It is ok to modify scroll here because we are being called in begin() after the calculation of content_size
         * and before setting up our starting position
         */
        if g.scrollbar_seek_mode == 0 {
            // Absolute seeking
            scroll_v_norm :: im_saturate(
                (clicked_v_norm - g.scrollbar_click_delta_to_grab_center - grab_h_norm * 0.5) / (1 - grab_h_norm)
            )
            p_scroll_v^ = cast[i64](scroll_v_norm * cast[f32](scroll_max))
        }
        else {
            // Page by page
            if is_mouse_clicked_input_flags(g, .Left, ImGuiInputFlags_Repeat)
                && held_dir == cast[i32](g.scrollbar_seek_mode) {
                page_dir :: if g.scrollbar_seek_mode > 0 { cast[f32](1) } else { cast[f32](-1) }
                p_scroll_v^ = clamp(
                    p_scroll_v^ + cast[i64](page_dir * cast[f32](size_visible_v)),
                    cast[i64](0),
                    scroll_max
                )
            }
        }

        // Update values for rendering
        scroll_ratio = im_saturate(cast[f32](p_scroll_v^) / cast[f32](scroll_max))
        grab_v_norm = scroll_ratio * (scrollbar_size_v - grab_h_pixels) / scrollbar_size_v

        /*
         * Update distance to grab now that we have seek'ed and saturated
         * if (seek_absolute)
         *    g.ScrollbarClickDeltaToGrabCenter = clicked_v_norm - grab_v_norm - grab_h_norm * 0.5f;
         */
    }

    // Render
    bg_col :: get_color_u32(g, .ScrollbarBg)
    grab_col :: get_color_u32(
        g,
        if held {
            ImGuiCol.ScrollbarGrabActive
        }
        else if hovered {
            ImGuiCol.ScrollbarGrabHovered
        }
        else {
            ImGuiCol.ScrollbarGrab
        },
        alpha
    )
    draw_list_add_rect_filled(
        window.draw_list,
        bb_frame.min,
        bb_frame.max,
        bg_col,
        window.window_rounding,
        draw_rounding_flags
    )
    grab_rect := ImRect.{}
    if axis == .X {
        grab_x :: bb.min.x + (bb.max.x - bb.min.x) * grab_v_norm
        grab_rect = ImRect.{f32.[grab_x, bb.min.y], f32.[grab_x + grab_h_pixels, bb.max.y]}
    }
    else {
        grab_y :: bb.min.y + (bb.max.y - bb.min.y) * grab_v_norm
        grab_rect = ImRect.{f32.[bb.min.x, grab_y], f32.[bb.max.x, grab_y + grab_h_pixels]}
    }
    draw_list_add_rect_filled(window.draw_list, grab_rect.min, grab_rect.max, grab_col, style.scrollbar_rounding)

    return held
}

/*
 * - Read about ImTextureID/ImTextureRef here: https://github.com/ocornut/imgui/wiki/Image-Loading-and-Displaying-Examples
 * - 'uv0' and 'uv1' are texture coordinates. Read about them from the same link above.
 */
/**
 * ImageWithBg: a texture drawn as an item, over a background colour, with the style's image border and rounding.
 *
 * @param image_size Its size in pixels, without the border.
 * @param uv0 The texture coordinates at its top left.
 * @param uv1 The texture coordinates at its bottom right.
 * @param bg_col Drawn under it; transparent for none.
 * @param tint_col Multiplies its colours.
 */
image_with_bg :: fn(
    g : ptr[mut ImGuiContext],
    tex_ref #escaping : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2 = f32.[0, 0],
    uv1 : ImVec2 = f32.[1, 1],
    bg_col : ImVec4 = f32.[0, 0, 0, 0],
    tint_col : ImVec4 = f32.[1, 1, 1, 1]
) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    padding :: f32.[g.style.image_border_size, g.style.image_border_size]
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + image_size + padding * 2}
    item_size_rect(g, bb)
    if !item_add(g, bb, 0) {
        return void
    }

    // Render
    rounding :: g.style.image_rounding
    if bg_col.w > 0 {
        draw_list_add_rect_filled(
            window.draw_list,
            bb.min + padding,
            bb.max - padding,
            get_color_u32_vec4(g, bg_col),
            rounding
        )
    }
    if rounding > 0 {
        draw_list_add_image_rounded(
            window.draw_list,
            tex_ref,
            bb.min + padding,
            bb.max - padding,
            uv0,
            uv1,
            get_color_u32_vec4(g, tint_col),
            rounding
        )
    }
    else {
        draw_list_add_image(
            window.draw_list,
            tex_ref,
            bb.min + padding,
            bb.max - padding,
            uv0,
            uv1,
            get_color_u32_vec4(g, tint_col)
        )
    }
    if g.style.image_border_size > 0 {
        draw_list_add_rect(
            window.draw_list,
            bb.min,
            bb.max,
            get_color_u32(g, .Border),
            rounding,
            g.style.image_border_size
        )
    }
}

/** Image: image_with_bg() with no background and no tint. */
image :: fn(
    g : ptr[mut ImGuiContext],
    tex_ref #escaping : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2 = f32.[0, 0],
    uv1 : ImVec2 = f32.[1, 1]
) {
    image_with_bg(g, tex_ref, image_size, uv0, uv1)
}

/**
 * ImageButtonEx: a texture in a button's frame, the style's frame padding around it; whether it was pressed.
 *
 * @param image_size The texture's size in pixels, without the padding.
 * @param bg_col Drawn under the texture, inside the frame; transparent for none.
 * @param tint_col Multiplies the texture's colours.
 * @param flags As button_behavior takes them.
 */
image_button_ex :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    tex_ref #escaping : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2,
    uv1 : ImVec2,
    bg_col : ImVec4,
    tint_col : ImVec4,
    flags : ImGuiButtonFlags = ImGuiButtonFlags_None
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    padding :: g.style.frame_padding
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + image_size + padding * 2}
    item_size_rect(g, bb)
    if !item_add(g, bb, id) {
        return false
    }

    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held, flags)

    // Render
    col :: get_color_u32(
        g,
        if held && hovered { ImGuiCol.ButtonActive } else if hovered { ImGuiCol.ButtonHovered } else { ImGuiCol.Button }
    )
    render_nav_cursor(g, bb, id)
    render_frame(g, bb.min, bb.max, col, true, g.style.frame_rounding)
    if bg_col.w > 0 {
        draw_list_add_rect_filled(window.draw_list, bb.min + padding, bb.max - padding, get_color_u32_vec4(g, bg_col))
    }
    image_rounding :: max(g.style.frame_rounding - max(padding.x, padding.y), g.style.image_rounding)
    if image_rounding > 0 {
        draw_list_add_image_rounded(
            window.draw_list,
            tex_ref,
            bb.min + padding,
            bb.max - padding,
            uv0,
            uv1,
            get_color_u32_vec4(g, tint_col),
            image_rounding
        )
    }
    else {
        draw_list_add_image(
            window.draw_list,
            tex_ref,
            bb.min + padding,
            bb.max - padding,
            uv0,
            uv1,
            get_color_u32_vec4(g, tint_col)
        )
    }

    return pressed
}

/*
 * - image_button() adds style.frame_padding*2.0f to provided size. This is in order to facilitate fitting an image in a
 *   button.
 * - image_button() draws a background based on regular button() color + optionally an inner background if specified.
 *   (#8165) // FIXME: Maybe that's not the best design?
 */
/** ImageButton: image_button_ex(), its ID from str_id. */
image_button :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    tex_ref #escaping : ImTextureRef,
    image_size : ImVec2,
    uv0 : ImVec2 = f32.[0, 0],
    uv1 : ImVec2 = f32.[1, 1],
    bg_col : ImVec4 = f32.[0, 0, 0, 0],
    tint_col : ImVec4 = f32.[1, 1, 1, 1]
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }

    return image_button_ex(g, window_get_id(g, window, str_id), tex_ref, image_size, uv0, uv1, bg_col, tint_col)
}

/**
 * Checkbox: a square that's ticked while v is, and a label after it; a click toggles v.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @param v The value it shows and toggles.
 * @return Whether v was changed this frame.
 */
checkbox :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut bool]) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

    square_sz :: get_frame_height(g)
    pos :: window.dc.cursor_pos
    total_bb :: ImRect.{
        pos,
        pos
            + f32.[
                square_sz + (if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0.0 }),
                label_size.y + style.frame_padding.y * 2
            ]
    }
    item_size_rect(g, total_bb, style.frame_padding.y)
    is_visible :: item_add(g, total_bb, id)
    is_multi_select :: (g.last_item_data.item_flags & ImGuiItemFlags_IsMultiSelect) != 0
    if !is_visible {
        // Extra layer of "no logic clip" for box-select support
        if !is_multi_select
            || !g.box_select_state.unclip_mode
            || !rect_overlaps(g.box_select_state.unclip_rect, total_bb) {
            imgui_test_engine_item_info(
                g,
                id,
                label,
                g.last_item_data.status_flags
                    | ImGuiItemStatusFlags_Checkable
                    | (if v^ { ImGuiItemStatusFlags_Checked } else { ImGuiItemStatusFlags_None })
            )
            return false
        }
    }

    // Range-Selection/Multi-selection support (header)
    checked := v^
    if is_multi_select {
        multi_select_item_header(g, id, &checked, null)
    }

    hovered := false
    held := false
    pressed := button_behavior(g, total_bb, id, &hovered, &held)

    // Range-Selection/Multi-selection support (footer)
    if is_multi_select {
        multi_select_item_footer(g, id, &checked, &pressed, ImGuiMultiSelectFlags_CheckboxMode_)
    }
    else if pressed {
        checked = !checked
    }

    if v^ != checked {
        v^ = checked
        // return value
        pressed = true
        mark_item_edited(g, id)
    }

    check_bb :: ImRect.{pos, pos + f32.[square_sz, square_sz]}
    mixed_value :: (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0
    if is_visible {
        render_nav_cursor(g, total_bb, id)
        bg_col :: get_color_u32(
            g,
            if held && hovered {
                ImGuiCol.FrameBgActive
            }
            else if hovered {
                ImGuiCol.FrameBgHovered
            }
            else if mixed_value || checked {
                ImGuiCol.CheckboxSelectedBg
            }
            else {
                ImGuiCol.FrameBg
            }
        )
        check_col :: get_color_u32(g, .CheckMark)
        render_frame(g, check_bb.min, check_bb.max, bg_col, true, style.frame_rounding)
        if mixed_value {
            /*
             * Undocumented tristate/mixed/indeterminate checkbox (#2644)
             * This may seem awkwardly designed because the aim is to make ImGuiItemFlags_MixedValue supported by all
             * widgets (not just checkbox)
             */
            pad :: max(cast[f32](1), im_trunc(square_sz / 3.6))
            // IM_TRUNC(ImMin((square_sz - pad * 2.0f) * 0.20f, style.FrameRounding)); // Clamp rounding
            rounding :: cast[f32](0)
            draw_list_add_rect_filled(
                window.draw_list,
                check_bb.min + f32.[pad, pad],
                check_bb.max - f32.[pad, pad],
                check_col,
                rounding
            )
        }
        else if v^ {
            pad :: max(cast[f32](1), im_trunc(square_sz / 6))
            render_check_mark(window.draw_list, check_bb.min + f32.[pad, pad], check_col, square_sz - pad * 2)
        }
    }
    label_pos :: f32.[check_bb.max.x + style.item_inner_spacing.x, check_bb.min.y + style.frame_padding.y]
    if g.log_enabled {
        log_rendered_text(g, &label_pos, if mixed_value { "[~]" } else if v^ { "[x]" } else { "[ ]" })
    }
    if is_visible && label_size.x > 0 {
        render_text(g, label_pos, label_shown, false)
    }

    imgui_test_engine_item_info(
        g,
        id,
        label,
        g.last_item_data.status_flags
            | ImGuiItemStatusFlags_Checkable
            | (if v^ { ImGuiItemStatusFlags_Checked } else { ImGuiItemStatusFlags_None })
    )
    return pressed
}

/**
 * CheckboxFlags and CheckboxFlagsT, for every integer type: a checkbox ticked while all of flags_value's bits are set
 * in flags (shown mixed while only some are), which sets or clears them all.
 *
 * @param flags The flags it shows and changes.
 * @param flags_value The bits it's for.
 * @return Whether flags was changed this frame.
 */
checkbox_flags :: fn[T : compiler.Integer](
    g : ptr[mut ImGuiContext],
    label : string,
    flags : ptr[mut T],
    flags_value : T
) -> bool {
    all_on := (flags^ & flags_value) == flags_value
    any_on :: (flags^ & flags_value) != 0
    pressed := false
    if !all_on && any_on {
        g.next_item_data.item_flags_set |= ImGuiItemFlags_MixedValue
        pressed = checkbox(g, label, &all_on)
    }
    else {
        pressed = checkbox(g, label, &all_on)
    }
    if pressed {
        if all_on {
            flags^ |= flags_value
        }
        else {
            flags^ &= ~flags_value
        }
    }
    return pressed
}

/**
 * RadioButton, the bool form: a circle that's filled while active is, and a label after it.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @return Whether it was clicked this frame.
 */
radio_button_bool :: fn(g : ptr[mut ImGuiContext], label : string, active : bool) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

    square_sz :: get_frame_height(g)
    pos :: window.dc.cursor_pos
    check_bb :: ImRect.{pos, pos + f32.[square_sz, square_sz]}
    total_bb :: ImRect.{
        pos,
        pos
            + f32.[
                square_sz + (if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0.0 }),
                label_size.y + style.frame_padding.y * 2
            ]
    }
    item_size_rect(g, total_bb, style.frame_padding.y)
    if !item_add(g, total_bb, id) {
        return false
    }

    center := rect_get_center(&check_bb)
    center.x = im_round(center.x)
    center.y = im_round(center.y)
    radius :: (square_sz - 1) * 0.5

    hovered := false
    held := false
    pressed :: button_behavior(g, total_bb, id, &hovered, &held)
    if pressed {
        mark_item_edited(g, id)
    }

    render_nav_cursor(g, total_bb, id)
    num_segment :: draw_list_calc_circle_auto_segment_count(window.draw_list, radius)
    draw_list_add_circle_filled(
        window.draw_list,
        center,
        radius,
        get_color_u32(
            g,
            if held && hovered {
                ImGuiCol.FrameBgActive
            }
            else if hovered {
                ImGuiCol.FrameBgHovered
            }
            else {
                ImGuiCol.FrameBg
            }
        ),
        num_segment
    )
    if active && (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) == 0 {
        pad :: max(cast[f32](1), im_trunc(square_sz / 6))
        draw_list_add_circle_filled(window.draw_list, center, radius - pad, get_color_u32(g, .CheckMark))
    }

    if style.frame_border_size > 0 {
        draw_list_add_circle(
            window.draw_list,
            center + f32.[1, 1],
            radius,
            get_color_u32(g, .BorderShadow),
            num_segment,
            style.frame_border_size
        )
        draw_list_add_circle(
            window.draw_list,
            center,
            radius,
            get_color_u32(g, .Border),
            num_segment,
            style.frame_border_size
        )
    }

    label_pos :: f32.[check_bb.max.x + style.item_inner_spacing.x, check_bb.min.y + style.frame_padding.y]
    if g.log_enabled {
        log_rendered_text(g, &label_pos, if active { "(x)" } else { "( )" })
    }
    if label_size.x > 0 {
        render_text(g, label_pos, label_shown, false)
    }

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return pressed
}

/*
 * FIXME: This would work nicely if it was a public template, e.g. 'template<T> RadioButton(const char* label, T* v, T
 * v_button)', but I'm not sure how we would expose it..
 */
/**
 * RadioButton, the int form: radio_button_bool() active while v is v_button, setting v to v_button when clicked.
 *
 * @return Whether it was clicked this frame.
 */
radio_button :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut i32], v_button : i32) -> bool {
    pressed :: radio_button_bool(g, label, v^ == v_button)
    if pressed {
        v^ = v_button
    }
    return pressed
}

// size_arg (for each axis) < 0.0f: align to end, 0.0f: auto, > 0.0f: specified size
/**
 * ProgressBar: a frame filled from the left by a fraction, the fraction's percentage after the fill.
 *
 * @param fraction_in 0 to 1, clamped; below 0 for an indeterminate bar, animated by passing -1 * get_time() and so on;
 *     NaN is taken as 0.
 * @param size_arg Each side: below 0 for that far from the end of the available region, 0 for the default (the item
 *     width, a frame high), above 0 for that many pixels.
 * @param overlay Shown instead of the percentage; null for the percentage, which an indeterminate bar leaves out.
 */
progress_bar :: fn(
    g : ptr[mut ImGuiContext],
    fraction_in : f32,
    size_arg : ImVec2 = f32.[-FLT_MIN, 0],
    overlay : string? = null
) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    style :: &g.style

    pos :: window.dc.cursor_pos
    size :: calc_item_size(g, size_arg, calc_item_width(g), g.font_size + style.frame_padding.y * 2)
    bb := ImRect.{pos, pos + size}
    item_size(g, size, style.frame_padding.y)
    if !item_add(g, bb, 0) {
        return void
    }

    /*
     * Fraction < 0.0f will display an indeterminate progress bar animation
     * The value must be animated along with time, so e.g. passing '-1.0f * ImGui::GetTime()' as fraction works.
     */
    fraction := fraction_in
    is_indeterminate :: fraction < 0
    if !is_indeterminate {
        fraction = im_saturate(fraction)
    }

    // Out of courtesy we accept a NaN fraction without crashing
    fill_n0 := cast[f32](0)
    fill_n1 := if fraction == fraction { fraction } else { 0.0 }

    if is_indeterminate {
        fill_width_n :: cast[f32](0.2)
        // ImFmod
        fill_n0 = math.truncated_remainder(-fraction, 1.0) * (1 + fill_width_n) - fill_width_n
        fill_n1 = im_saturate(fill_n0 + fill_width_n)
        fill_n0 = im_saturate(fill_n0)
    }

    // Render
    render_frame(g, bb.min, bb.max, get_color_u32(g, .FrameBg), true, style.frame_rounding)
    rect_expand_vec2(&bb, f32.[-style.frame_border_size, -style.frame_border_size])
    fill_x0 :: bb.min.x + (bb.max.x - bb.min.x) * fill_n0
    fill_x1 :: bb.min.x + (bb.max.x - bb.min.x) * fill_n1
    if fill_x0 < fill_x1 {
        render_rect_filled_in_range_h(
            window.draw_list,
            bb,
            get_color_u32(g, .PlotHistogram),
            fill_x0,
            fill_x1,
            style.frame_rounding
        )
    }

    /*
     * Default displaying the fraction as percentage string, but user can override it
     * Don't display text for indeterminate bars by default
     */
    overlay_buf : u8[32]
    if !is_indeterminate || overlay != null {
        overlay_text := ""
        match overlay {
            case Some(it) => overlay_text = it
            case None => {
                formatted := text_buffer.make(overlay_buf[0..<overlay_buf.count])
                text_buffer.append_format(&formatted, "%{.0}%%", fraction * 100 + 0.01)
                overlay_text = text_buffer.as_string(&formatted)
            }
        }

        overlay_size :: calc_text_size(g, overlay_text)
        if overlay_size.x > 0 {
            text_x :: if is_indeterminate {
                (bb.min.x + bb.max.x - overlay_size.x) * 0.5
            }
            else {
                fill_x1 + style.item_spacing.x
            }
            render_text_clipped(
                g,
                f32.[clamp(text_x, bb.min.x, bb.max.x - overlay_size.x - style.item_inner_spacing.x), bb.min.y],
                bb.max,
                overlay_text,
                &overlay_size,
                f32.[0, 0.5],
                &bb
            )
        }
    }
}

/** Bullet: a bullet, as bullet_text() draws, with the next item on the same line after it. */
bullet :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    style :: &g.style
    line_height :: max(min(window.dc.curr_line_size.y, g.font_size + style.frame_padding.y * 2), g.font_size)
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + f32.[g.font_size, line_height]}
    item_size_rect(g, bb)
    if !item_add(g, bb, 0) {
        same_line(g, 0, style.frame_padding.x * 2)
        return void
    }

    // Render and stay on same line
    text_col :: get_color_u32(g, .Text)
    render_bullet(
        window.draw_list,
        bb.min + f32.[style.frame_padding.x + g.font_size * 0.5, line_height * 0.5],
        text_col
    )
    same_line(g, 0, style.frame_padding.x * 2)
}

/*
 * This is provided as a convenience for being an often requested feature.
 * FIXME-STYLE: we delayed adding as there is a larger plan to revamp the styling system.
 * Because of this we currently don't provide many styling options for this widget
 * (e.g. hovered/active colors are automatically inferred from a single color).
 */
/**
 * TextLink: a label drawn as a hyperlink, underlined in the style's link colour, the hand cursor over it.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @return Whether it was clicked this frame.
 */
text_link :: fn(g : ptr[mut ImGuiContext], label : string) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    id :: window_get_id(g, window, label)
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])

    pos :: f32.[window.dc.cursor_pos.x, window.dc.cursor_pos.y + window.dc.curr_line_text_base_offset]
    size :: calc_text_size(g, label_shown, false)
    bb :: ImRect.{pos, pos + size}
    item_size(g, size, 0)
    if !item_add(g, bb, id) {
        return false
    }

    hovered := false
    held := false
    pressed :: button_behavior(g, bb, id, &hovered, &held)
    render_nav_cursor(g, bb, id)

    if hovered {
        set_mouse_cursor(g, .Hand)
    }

    text_colf := g.style.colors[cast[usize](ImGuiCol.TextLink)]
    line_colf := text_colf
    {
        /*
         * FIXME-STYLE: Read comments above. This widget is NOT written in the same style as some earlier widgets,
         * as we are currently experimenting/planning a different styling system.
         */
        h := cast[f32](0)
        s := cast[f32](0)
        v := cast[f32](0)
        color_convert_rgb_to_hsv(text_colf.x, text_colf.y, text_colf.z, &h, &s, &v)
        if held || hovered {
            v = im_saturate(v + (if held { 0.4 } else { 0.3 }))
            // ImFmod
            h = math.truncated_remainder(h + 0.02, 1.0)
        }
        color_convert_hsv_to_rgb(h, s, v, &text_colf[0], &text_colf[1], &text_colf[2])
        v = im_saturate(v - 0.20)
        color_convert_hsv_to_rgb(h, s, v, &line_colf[0], &line_colf[1], &line_colf[2])
    }

    // FIXME-TEXT FIXME-DPI: Underline mode. Note how stb_truetype now expose stbtt_GetFontUnderlineMetrics().
    font_baked :: g.font_baked or_else compute[ptr[mut ImFontBaked]] {
            assert(false, "ImGui: no baked font, outside a frame")
            intrinsics.trap()
        }
    line_y :: bb.max.y + im_floor(font_baked.descent * g.font_baked_scale * 0.20)
    draw_list_add_line_h(
        window.draw_list,
        bb.min.x,
        bb.max.x,
        line_y,
        get_color_u32_vec4(g, line_colf),
        1 * cast[f32](cast[i32](g.style.main_scale))
    )

    push_style_color_u32(g, .Text, get_color_u32_vec4(g, text_colf))
    render_text(g, bb.min, label_shown, false)
    pop_style_color(g)

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return pressed
}

/**
 * TextLinkOpenURL: text_link(), which opens a URL through the platform's open-in-shell function when clicked, shows
 * it in a tooltip, and offers to copy it in a context menu.
 *
 * @param url_in The URL; null for the label.
 * @return Whether it was clicked this frame.
 */
text_link_open_url :: fn(g : ptr[mut ImGuiContext], label : string, url_in : string? = null) -> bool {
    url :: url_in or_else label
    pressed :: text_link(g, label)
    if pressed {
        match g.platform_io.platform_open_in_shell_fn {
            case Some(open_in_shell) => _ = open_in_shell(g, url)
            case None => {}
        }
    }
    // It is more reassuring for user to _always_ display URL when it is the same as the label.
    set_item_tooltip(g, localize_get_msg(g, .OpenLink_s), url)
    if begin_popup_context_item(g, "", ImGuiPopupFlags_None) {
        if menu_item(g, localize_get_msg(g, .CopyLink), "", false, true) {
            set_clipboard_text(g, url)
        }
        end_popup(g)
    }
    return pressed
}
