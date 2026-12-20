package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section POPUPS.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_POPUPS_PORTED :: true

// [SECTION] POPUPS

// Supported flags: ImGuiPopupFlags_AnyPopupId, ImGuiPopupFlags_AnyPopupLevel
is_popup_open_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, popup_flags : ImGuiPopupFlags) -> bool {
    if (popup_flags & ImGuiPopupFlags_AnyPopupId) != 0 {
        /*
         * Return true if any popup is open at the current BeginPopup() level of the popup stack
         * This may be used to e.g. test for another popups already opened to handle popups priorities at the same
         * level.
         */
        assert(id == 0, "IsPopupOpen() with ImGuiPopupFlags_AnyPopupId takes no ID")
        if (popup_flags & ImGuiPopupFlags_AnyPopupLevel) != 0 {
            return g.open_popup_stack.count > 0
        }
        else {
            return g.open_popup_stack.count > g.begin_popup_stack.count
        }
    }
    else {
        if (popup_flags & ImGuiPopupFlags_AnyPopupLevel) != 0 {
            // Return true if the popup is open anywhere in the popup stack
            for popup_data in g.open_popup_stack {
                if popup_data.popup_id == id {
                    return true
                }
            }
            return false
        }
        else {
            /*
             * Return true if the popup is open at the current BeginPopup() level of the popup stack (this is the
             * most-common query)
             */
            level :: g.begin_popup_stack.count
            return g.open_popup_stack.count > level && g.open_popup_stack[level].popup_id == id
        }
    }
}

is_popup_open :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    id :: if (popup_flags & ImGuiPopupFlags_AnyPopupId) != 0 {
        cast[ImGuiID](0)
    }
    else {
        window_get_id(g, current_window_must(g), str_id)
    }
    if (popup_flags & ImGuiPopupFlags_AnyPopupLevel) != 0 && id != 0 {
        // But non-string version is legal and used internally
        assert(false, "Cannot use IsPopupOpen() with a string id and ImGuiPopupFlags_AnyPopupLevel.")
    }
    return is_popup_open_id(g, id, popup_flags)
}

// Also see FindBlockingModal(NULL)
get_top_most_popup_modal :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    for n in 0..<g.open_popup_stack.count #reverse {
        match g.open_popup_stack[n].window {
            case Some(popup) => {
                if (popup.flags & ImGuiWindowFlags_Modal) != 0 {
                    return popup
                }
            }
            case None => {}
        }
    }
    return null
}

// See Demo->Stacked Modal to confirm what this is for.
get_top_most_and_visible_popup_modal :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    for n in 0..<g.open_popup_stack.count #reverse {
        match g.open_popup_stack[n].window {
            case Some(popup) => {
                if (popup.flags & ImGuiWindowFlags_Modal) != 0 && is_window_active_and_visible(popup) {
                    return popup
                }
            }
            case None => {}
        }
    }
    return null
}

/*
 * When a modal popup is open, newly created windows that want focus (i.e. are not popups and do not specify
 * ImGuiWindowFlags_NoFocusOnAppearing) should be positioned behind that modal window, unless the window was created
 * inside the modal begin-stack. In case of multiple stacked modals newly created window honors begin stack order and
 * does not go below its own modal parent.
 * - WindowA            // FindBlockingModal() returns Modal1
 *   - WindowB          //                  .. returns Modal1
 *   - Modal1           //                  .. returns Modal2
 *      - WindowC       //                  .. returns Modal2
 *          - WindowD   //                  .. returns Modal2
 *          - Modal2    //                  .. returns Modal2
 *            - WindowE //                  .. returns NULL
 * Notes:
 * - FindBlockingModal(NULL) == NULL is generally equivalent to GetTopMostPopupModal() == NULL.
 *   Only difference is here we check for ->Active/WasActive but it may be unnecessary.
 */
find_blocking_modal :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]?) -> ptr[mut ImGuiWindow]? {
    if g.open_popup_stack.count <= 0 {
        return null
    }

    /*
     * Find a modal that has common parent with specified window. Specified window should be positioned behind that
     * modal.
     */
    for popup_data in g.open_popup_stack {
        popup_window : ptr[mut ImGuiWindow]
        match popup_data.window {
            case Some(it) => {
                popup_window = it
            }
            case None => {
                continue
            }
        }
        if (popup_window.flags & ImGuiWindowFlags_Modal) == 0 {
            continue
        }
        /*
         * Check WasActive, because this code may run before popup renders on current frame, also check Active to
         * handle newly created windows.
         */
        if !popup_window.active && !popup_window.was_active {
            continue
        }
        // FindBlockingModal(NULL) test for if FocusWindow(NULL) is naturally possible via a mouse click.
        it :: window or_return popup_window
        // Window may be over modal
        if is_window_within_begin_stack_of(it, popup_window) {
            continue
        }
        // Place window right below first block modal
        return popup_window
    }
    return null
}

open_popup :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    id :: window_get_id(g, current_window_must(g), str_id)
    imgui_debug_log_popup(g, "[popup] OpenPopup(\"%\" -> 0x%{08X})\n", str_id, id)
    return open_popup_ex(g, id, popup_flags)
}

open_popup_id :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    return open_popup_ex(g, id, popup_flags)
}

/*
 * Mark popup as open (toggle toward open state).
 * - Return true when the popup is toggled open, which allows you to capture local state if needed.
 * You may also call IsWindowAppearing() inside the later BeginPopup() scope if you need to prepare/compute data for the
 * popup.
 * - Popups are closed when user click outside, or activate a pressable item, or CloseCurrentPopup() is called within a
 *   BeginPopup()/EndPopup() block.
 * - Popup identifiers are relative to the current ID-stack (so OpenPopup and BeginPopup needs to be at the same level).
 * - One open popup per level of the popup hierarchy (NB: when assigning we reset the Window member of ImGuiPopupRef to
 *   NULL).
 */
open_popup_ex :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    parent_window :: current_window_must(g)
    current_stack_size :: g.begin_popup_stack.count

    if (popup_flags & ImGuiPopupFlags_NoOpenOverExistingPopup) != 0 {
        if is_popup_open_id(g, 0, ImGuiPopupFlags_AnyPopupId) {
            return false
        }
    }

    // Tagged as new ref as Window will be set back to NULL if we write this into OpenPopupStack.
    popup_ref := ImGuiPopupData.{}
    popup_ref.popup_id = id
    popup_ref.window = null
    // When popup closes focus may be restored to NavWindow (depend on window type).
    popup_ref.restore_nav_window = g.nav_window
    popup_ref.open_frame_count = g.frame_count
    popup_ref.open_parent_id = runtime.peek(parent_window.id_stack[..])
    popup_ref.open_popup_pos = nav_calc_preferred_ref_pos(g, ImGuiWindowFlags_Popup)
    popup_ref.open_mouse_pos = if is_mouse_pos_valid(g, &g.io.mouse_pos) {
        g.io.mouse_pos
    }
    else {
        popup_ref.open_popup_pos
    }

    imgui_debug_log_popup(g, "[popup] OpenPopupEx(0x%{08X})\n", id)
    if g.open_popup_stack.count < current_stack_size + 1 {
        array_add(&g.open_popup_stack, popup_ref)
        return true
    }
    else {
        /*
         * Gently handle the user mistakenly calling OpenPopup() every frames: it is likely a programming mistake!
         * However, if we were to run the regular code path, the ui would become completely unusable because the popup
         * will always be in hidden-while-calculating-size state _while_ claiming focus. Which is extremely confusing
         * situation for the programmer.
         * Instead, for successive frames calls to OpenPopup(), we silently avoid reopening even if
         * ImGuiPopupFlags_NoReopen is not specified.
         */
        keep_existing := false
        // Bounds: the stack is past current_stack_size, as the if says, which the debug log's call before it forgets
        if current_stack_size >= g.open_popup_stack.count {
            return false
        }
        current :: &g.open_popup_stack[current_stack_size]
        if current.popup_id == id {
            if current.open_frame_count == g.frame_count - 1 || (popup_flags & ImGuiPopupFlags_NoReopen) != 0 {
                keep_existing = true
            }
        }
        if keep_existing {
            // No reopen
            current.open_frame_count = popup_ref.open_frame_count
        }
        else {
            // Reopen: close child popups if any, then flag popup for open/reopen (set position, focus, init navigation)
            close_popup_to_level(g, cast[i32](current_stack_size), true)
            array_add(&g.open_popup_stack, popup_ref)
        }

        /*
         * When reopening a popup we first refocus its parent, otherwise if its parent is itself a popup it would get
         * closed by ClosePopupsOverWindow().
         * This is equivalent to what ClosePopupToLevel() does.
         * if (g.OpenPopupStack[current_stack_size].PopupId == id)
         * FocusWindow(parent_window);
         */

        return !keep_existing
    }
}

/*
 * When popups are stacked, clicking on a lower level popups puts focus back to it and close popups above it.
 * This function closes any popups that are over 'ref_window'.
 */
close_popups_over_window :: fn(
    g : ptr[mut ImGuiContext],
    ref_window : ptr[mut ImGuiWindow]?,
    restore_focus_to_window_under_popup : bool
) {
    if g.open_popup_stack.count == 0 {
        return void
    }

    /*
     * Don't close our own child popup windows.
     * IMGUI_DEBUG_LOG_POPUP("[popup] ClosePopupsOverWindow(\"%s\") restore_under=%d\n", ref_window ? ref_window->Name
     * : "<NULL>", restore_focus_to_window_under_popup);
     */
    popup_count_to_keep : usize = 0
    match ref_window {
        case Some(ref) => {
            /*
             * Find the highest popup which is a descendant of the reference window (generally reference window =
             * NavWindow)
             */
            loop {
                popup :: g.open_popup_stack[popup_count_to_keep]
                match popup.window {
                    case Some(popup_window) => {
                        assert(
                            (popup_window.flags & ImGuiWindowFlags_Popup) != 0,
                            "ImGui: a window on the popup stack isn't a popup"
                        )

                        /*
                         * Trim the stack unless the popup is a direct parent of the reference window (the reference
                         * window is often the NavWindow)
                         * - Clicking/Focusing Window2 won't close Popup1:
                         *     Window -> Popup1 -> Window2(Ref)
                         * - Clicking/focusing Popup1 will close Popup2 and Popup3:
                         *     Window -> Popup1(Ref) -> Popup2 -> Popup3
                         * - Each popup may contain child windows, which is why we compare ->RootWindowDockTree!
                         *     Window -> Popup1 -> Popup1_Child -> Popup2 -> Popup2_Child
                         * We step through every popup from bottom to top to validate their position relative to
                         * reference window.
                         */
                        ref_window_is_descendant_of_popup := false
                        for n in popup_count_to_keep..<g.open_popup_stack.count {
                            match g.open_popup_stack[n].window {
                                case Some(it) => {
                                    /*
                                     * if (popup_window->RootWindowDockTree == ref_window->RootWindowDockTree) //
                                     * FIXME-MERGE
                                     */
                                    if is_window_within_begin_stack_of(ref, it) {
                                        ref_window_is_descendant_of_popup = true
                                        break
                                    }
                                }
                                case None => {}
                            }
                        }
                        if !ref_window_is_descendant_of_popup {
                            break
                        }
                    }
                    case None => {}
                }
                popup_count_to_keep += 1
            }
            while popup_count_to_keep < g.open_popup_stack.count
        }
        case None => {}
    }
    // This test is not required but it allows to set a convenient breakpoint on the statement below
    if popup_count_to_keep < g.open_popup_stack.count {
        imgui_debug_log_popup(g, "[popup] ClosePopupsOverWindow(\"%\")\n", match ref_window {
            case Some(it) => window_name(it)
            case None => "<NULL>"
        })
        close_popup_to_level(g, cast[i32](popup_count_to_keep), restore_focus_to_window_under_popup)
    }
}

close_popups_except_modals :: fn(g : ptr[mut ImGuiContext]) {
    popup_count_to_keep := g.open_popup_stack.count
    loop {
        // Bounds: the count only goes down from the stack's
        if popup_count_to_keep > g.open_popup_stack.count {
            break
        }
        window_is_modal_or_null :: match g.open_popup_stack[popup_count_to_keep - 1].window {
            case Some(window) => (window.flags & ImGuiWindowFlags_Modal) != 0
            case None => true
        }
        if window_is_modal_or_null {
            break
        }
        popup_count_to_keep -= 1
    }
    while popup_count_to_keep > 0
    // This test is not required but it allows to set a convenient breakpoint on the statement below
    if popup_count_to_keep < g.open_popup_stack.count {
        close_popup_to_level(g, cast[i32](popup_count_to_keep), true)
    }
}

close_popup_to_level :: fn(g : ptr[mut ImGuiContext], remaining : i32, restore_focus_to_window_under_popup : bool) {
    imgui_debug_log_popup(
        g,
        "[popup] ClosePopupToLevel(%), restore_under=%\n",
        remaining,
        cast[i32](restore_focus_to_window_under_popup)
    )
    assert(
        remaining >= 0 && cast[usize](remaining) < g.open_popup_stack.count,
        "ClosePopupToLevel(): no popup open at that level"
    )
    if (g.debug_log_flags & ImGuiDebugLogFlags_EventPopup) != 0 {
        for n in cast[usize](remaining)..<g.open_popup_stack.count {
            // Bounds: the debug log's call in the loop forgets the stack's count
            if n >= g.open_popup_stack.count {
                break
            }
            popup :: g.open_popup_stack[n]
            imgui_debug_log_popup(
                g,
                "[popup] - Closing PopupID 0x%{08X} Window \"%\"\n",
                popup.popup_id,
                match popup.window {
                    case Some(it) => window_name(it)
                    case None => "(null)"
                }
            )
        }
    }

    /*
     * Trim open popup stack
     * Bounds: the assert above, which the checks can't follow through the cast
     */
    if remaining < 0 || cast[usize](remaining) >= g.open_popup_stack.count {
        return void
    }
    prev_popup :: g.open_popup_stack[remaining]
    runtime.array_resize(&g.open_popup_stack, cast[usize](remaining))

    /*
     * Restore focus (unless popup window was not yet submitted, and didn't have a chance to take focus anyhow. See
     * #7325 for an edge case)
     */
    if restore_focus_to_window_under_popup {
        match prev_popup.window {
            case Some(popup_window) => {
                focus_window_ :: if (popup_window.flags & ImGuiWindowFlags_ChildMenu) != 0 {
                    popup_window.parent_window
                }
                else {
                    prev_popup.restore_nav_window
                }
                focus_window_was_inactive :: match focus_window_ {
                    case Some(it) => !it.was_active
                    case None => false
                }
                if focus_window_was_inactive {
                    // Fallback
                    focus_top_most_window_under_one(
                        g,
                        popup_window,
                        null,
                        null,
                        ImGuiFocusRequestFlags_RestoreFocusedChild
                    )
                }
                else {
                    focus_window(
                        g,
                        focus_window_,
                        if g.nav_layer == .Main {
                            ImGuiFocusRequestFlags_RestoreFocusedChild
                        }
                        else {
                            ImGuiFocusRequestFlags_None
                        }
                    )
                }
            }
            case None => {}
        }
    }
}

// Close the popup we have begin-ed into.
close_current_popup :: fn(g : ptr[mut ImGuiContext]) {
    popup_idx := cast[i32](g.begin_popup_stack.count) - 1
    if popup_idx < 0 || cast[usize](popup_idx) >= g.open_popup_stack.count {
        return void
    }
    // Bounds: popup_idx is begin_popup_stack.count - 1, which the checks can't follow through the cast
    if cast[usize](popup_idx) >= g.begin_popup_stack.count {
        return void
    }
    if g.begin_popup_stack[popup_idx].popup_id != g.open_popup_stack[popup_idx].popup_id {
        return void
    }

    // Closing a menu closes its top-most parent popup (unless a modal)
    loop {
        // Bounds: popup_idx only goes down from where it was checked
        if cast[usize](popup_idx) >= g.open_popup_stack.count {
            break
        }
        popup_window :: g.open_popup_stack[popup_idx].window
        parent_popup_window :: g.open_popup_stack[popup_idx - 1].window
        close_parent := false
        match popup_window {
            case Some(it) => {
                if (it.flags & ImGuiWindowFlags_ChildMenu) != 0 {
                    match parent_popup_window {
                        case Some(parent) => {
                            if (parent.flags & ImGuiWindowFlags_MenuBar) == 0 {
                                close_parent = true
                            }
                        }
                        case None => {}
                    }
                }
            }
            case None => {}
        }
        if !close_parent {
            break
        }
        popup_idx -= 1
    }
    while popup_idx > 0
    imgui_debug_log_popup(g, "[popup] CloseCurrentPopup % -> %\n", cast[i32](g.begin_popup_stack.count) - 1, popup_idx)
    close_popup_to_level(g, popup_idx, true)

    /*
     * A common pattern is to close a popup when selecting a menu item/selectable that will open another window.
     * To improve this usage pattern, we avoid nav highlight for a single frame in the parent window.
     * Similarly, we could avoid mouse hover highlight in this window but it is less visually problematic.
     */
    match g.nav_window {
        case Some(window) => {
            window.dc.nav_hide_highlight_one_frame = true
        }
        case None => {}
    }
}

// Attention! BeginPopup() adds default flags when calling BeginPopupEx()!
begin_popup_ex :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, extra_window_flags : ImGuiWindowFlags) -> bool {
    if !is_popup_open_id(g, id, ImGuiPopupFlags_None) {
        // We behave like Begin() and need to consume those values
        next_window_data_clear_flags(&g.next_window_data)
        return false
    }

    name_bytes : u8[20]
    // Use BeginPopupMenuEx()
    assert((extra_window_flags & ImGuiWindowFlags_ChildMenu) == 0, "Use BeginPopupMenuEx()")
    name := text_buffer.make(name_bytes[..])
    // No recycling, so we can close/open during the same frame
    text_buffer.append_format(&name, "##Popup_%{08x}", id)

    is_open :: begin(
        g,
        text_buffer.as_string(&name),
        null,
        extra_window_flags | ImGuiWindowFlags_Popup | ImGuiWindowFlags_NoDocking
    )
    // NB: Begin can return false when the popup is completely clipped (e.g. zero size display)
    if !is_open {
        end_popup(g)
    }
    // g.CurrentWindow->FocusRouteParentWindow = g.CurrentWindow->ParentWindowInBeginStack;
    return is_open
}

begin_popup_menu_ex :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    label : string,
    extra_window_flags : ImGuiWindowFlags
) -> bool {
    if !is_popup_open_id(g, id, ImGuiPopupFlags_None) {
        // We behave like Begin() and need to consume those values
        next_window_data_clear_flags(&g.next_window_data)
        return false
    }

    /*
     * As we bypass BeginChild(), set ImGuiChildFlags_AlwaysAutoResize as it is checked independently from
     * ImGuiWindowFlags_AlwaysAutoResize for now (see #9355)
     * Ideally we should remove setting ImGuiWindowFlags_AlwaysAutoResize in BeginChild().
     */
    if (extra_window_flags & ImGuiWindowFlags_ChildWindow) != 0
        && (extra_window_flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 {
        set_next_window_child_flags(g, ImGuiChildFlags_AlwaysAutoResize, true)
    }

    name_bytes : u8[128]
    assert((extra_window_flags & ImGuiWindowFlags_ChildMenu) != 0, "BeginPopupMenuEx() is for child menus")
    name := text_buffer.make(name_bytes[..])
    // Recycle windows based on depth
    text_buffer.append_format(&name, "%###Menu_%{02}", label, g.begin_menu_depth)
    is_open :: begin(g, text_buffer.as_string(&name), null, extra_window_flags | ImGuiWindowFlags_Popup)
    // NB: Begin can return false when the popup is completely clipped (e.g. zero size display)
    if !is_open {
        end_popup(g)
    }
    // g.CurrentWindow->FocusRouteParentWindow = g.CurrentWindow->ParentWindowInBeginStack;
    return is_open
}

begin_popup :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    flags_in : ImGuiWindowFlags = ImGuiWindowFlags_None
) -> bool {
    // Early out for performance
    if g.open_popup_stack.count <= g.begin_popup_stack.count {
        // We behave like Begin() and need to consume those values
        next_window_data_clear_flags(&g.next_window_data)
        return false
    }
    flags :: flags_in
        | ImGuiWindowFlags_AlwaysAutoResize
        | ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoSavedSettings
    id :: window_get_id(g, current_window_must(g), str_id)
    return begin_popup_ex(g, id, flags)
}

/*
 * If 'p_open' is specified for a modal popup window, the popup will have a regular close button which will close the
 * popup. Note that popup visibility status is owned by Dear ImGui (and manipulated with e.g. OpenPopup).
 * - *p_open set back to false in BeginPopupModal() when popup is not open.
 * - if you set *p_open to false before calling BeginPopupModal(), it will close the popup.
 */
begin_popup_modal :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    p_open : ptr[mut bool]? = null,
    flags_in : ImGuiWindowFlags = ImGuiWindowFlags_None
) -> bool {
    window :: current_window_must(g)
    id :: window_get_id(g, window, name)
    if !is_popup_open_id(g, id, ImGuiPopupFlags_None) {
        // We behave like Begin() and need to consume those values
        next_window_data_clear_flags(&g.next_window_data)
        match p_open {
            case Some(it) => {
                if it^ {
                    it^ = false
                }
            }
            case None => {}
        }
        return false
    }

    /*
     * Center modal windows by default for increased visibility
     * (this won't really last as settings will kick in, and is mostly for backward compatibility. user may do the same
     * themselves)
     * FIXME: Should test for (PosCond & window->SetWindowPosAllowFlags) with the upcoming window.
     */
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasPos) == 0 {
        // FIXME-VIEWPORT: What may be our reference viewport?
        viewport :: if window.was_active { window_must_viewport(window) } else { main_viewport_p(g) }
        set_next_window_pos(g, viewport_get_center(cast[ptr[ImGuiViewport]](viewport)), .FirstUseEver, f32.[0.5, 0.5])
    }

    flags :: flags_in
        | ImGuiWindowFlags_Popup
        | ImGuiWindowFlags_Modal
        | ImGuiWindowFlags_NoCollapse
        | ImGuiWindowFlags_NoDocking
    is_open :: begin(g, name, p_open, flags)
    p_open_cleared :: match p_open {
        case Some(it) => !it^
        case None => false
    }
    // NB: is_open can be 'false' when the popup is completely clipped (e.g. zero size display)
    if !is_open || p_open_cleared {
        end_popup(g)
        if is_open {
            close_popup_to_level(g, cast[i32](g.begin_popup_stack.count), true)
        }
        return false
    }
    return is_open
}

end_popup :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if !im_assert_user_error(
        g,
        (window.flags & ImGuiWindowFlags_Popup) != 0 && g.begin_popup_stack.count > 0,
        "Calling EndPopup() in wrong window!"
    ) {
        return void
    }

    /*
     * Make all menus and popups wrap around for now, may need to expose that policy (e.g. focus scope could include
     * wrap/loop policy flags used by new move requests)
     */
    if g.nav_window == window {
        nav_move_request_try_wrapping(g, window, ImGuiNavMoveFlags_LoopY)
    }

    // Child-popups don't need to be laid out
    backup_within_end_popup_id :: g.within_end_popup_id
    backup_within_end_child_id :: g.within_end_child_id
    g.within_end_popup_id = window.id
    if (window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
        g.within_end_child_id = window.id
    }
    end(g)
    g.within_end_popup_id = backup_within_end_popup_id
    g.within_end_child_id = backup_within_end_child_id
}

get_mouse_button_from_popup_flags :: fn(flags : ImGuiPopupFlags) -> ImGuiMouseButton {
    /*
     * Upstream takes the legacy values 1 and 2 (ImGuiPopupFlags_InvalidMask_) as ImGuiMouseButton_Right and _Middle
     * unless IMGUI_DISABLE_OBSOLETE_FUNCTIONS; the port has no obsolete API, so it asserts, as upstream does then.
     */
    assert(
        (flags & ImGuiPopupFlags_InvalidMask_) == 0,
        "ImGuiPopupFlags: pass ImGuiPopupFlags_MouseButtonRight and the like, not a mouse button"
    )
    if (flags & ImGuiPopupFlags_MouseButtonMask_) != 0 {
        return cast[ImGuiMouseButton](((flags & ImGuiPopupFlags_MouseButtonMask_) >> ImGuiPopupFlags_MouseButtonShift_)
            - 1)
    }
    // Default == 1
    return .Right
}

is_popup_open_request_for_item :: fn(g : ptr[mut ImGuiContext], popup_flags : ImGuiPopupFlags, id : ImGuiID) -> bool {
    mouse_button :: get_mouse_button_from_popup_flags(popup_flags)
    if is_mouse_released_id(g, mouse_button, id) && is_item_hovered(g, ImGuiHoveredFlags_AllowWhenBlockedByPopup) {
        return true
    }
    if g.nav_open_context_menu_item_id == id && (is_item_focused(g) || id == current_window_must(g).move_id) {
        return true
    }
    return false
}

is_popup_open_request_for_window :: fn(g : ptr[mut ImGuiContext], popup_flags : ImGuiPopupFlags) -> bool {
    mouse_button :: get_mouse_button_from_popup_flags(popup_flags)
    if is_mouse_released_id(g, mouse_button, ImGuiKeyOwner_NoOwner)
        && is_window_hovered(g, ImGuiHoveredFlags_AllowWhenBlockedByPopup) {
        if (popup_flags & ImGuiPopupFlags_NoOpenOverItems) == 0 || !is_any_item_hovered(g) {
            return true
        }
    }
    if g.nav_open_context_menu_window_id != 0 && current_window_must(g).id != 0 {
        /*
         * This enables ordering to be used to disambiguate item vs window (#8803)
         * Upstream passes g.NavWindow as it is, which can't be null there.
         */
        match g.nav_window {
            case Some(nav_window) => {
                if is_window_child_of(nav_window, current_window_must(g), false, false) {
                    return true
                }
            }
            case None => {}
        }
    }
    return false
}

/*
 * Helper to open a popup if mouse button is released over the item
 * - This is essentially the same as BeginPopupContextItem() but without the trailing BeginPopup()
 */
open_popup_on_item_click :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string? = null,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    if is_popup_open_request_for_item(g, popup_flags, g.last_item_data.id) {
        window :: current_window_must(g)
        /*
         * If user hasn't passed an ID, we can use the LastItemID. Using LastItemID as a Popup ID won't conflict!
         * You cannot pass a NULL str_id if the last item has no identifier (e.g. a Text() item)
         */
        id :: match str_id {
            case Some(it) => window_get_id(g, window, it)
            case None => g.last_item_data.id
        }
        assert(id != 0, "You cannot pass a NULL str_id if the last item has no identifier (e.g. a Text() item)")
        return open_popup_ex(g, id, popup_flags)
    }
    return false
}

/*
 * This is a helper to handle the simplest case of associating one named popup to one given widget.
 * - To create a popup associated to the last item, you generally want to pass a NULL value to str_id.
 * - To create a popup with a specific identifier, pass it in str_id.
 * - This is useful when using BeginPopupContextItem() on an item which doesn't have an identifier, e.g. a Text() call.
 * - This is useful when multiple code locations may want to manipulate/open the same popup, given an explicit id.
 * - You may want to handle the whole on user side if you have specific needs (e.g. tweaking IsItemHovered()
 *   parameters).
 * This is essentially the same as:
 * id = str_id ? GetID(str_id) : GetItemID();
 * OpenPopupOnItemClick(str_id, ImGuiPopupFlags_MouseButtonRight);
 * return BeginPopup(id);
 * Which is essentially the same as:
 * id = str_id ? GetID(str_id) : GetItemID();
 * if (IsItemHovered() && IsMouseReleased(ImGuiMouseButton_Right))
 * OpenPopup(id);
 * return BeginPopup(id);
 * The main difference being that this is tweaked to avoid computing the ID twice.
 */
begin_popup_context_item :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string? = null,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    window :: current_window_must(g)
    if window.skip_items {
        return false
    }
    /*
     * If user hasn't passed an ID, we can use the LastItem ID. Using LastItem ID as a Popup ID won't conflict!
     * You cannot pass a NULL str_id if the last item has no identifier (e.g. a Text() item)
     */
    id :: match str_id {
        case Some(it) => window_get_id(g, window, it)
        case None => g.last_item_data.id
    }
    assert(id != 0, "You cannot pass a NULL str_id if the last item has no identifier (e.g. a Text() item)")
    if is_popup_open_request_for_item(g, popup_flags, g.last_item_data.id) {
        _ = open_popup_ex(g, id, popup_flags)
    }
    return begin_popup_ex(
        g,
        id,
        ImGuiWindowFlags_AlwaysAutoResize | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoSavedSettings
    )
}

begin_popup_context_window :: fn(
    g : ptr[mut ImGuiContext],
    str_id_in : string? = null,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    window :: current_window_must(g)
    str_id :: str_id_in or_else "window_context"
    id :: window_get_id(g, window, str_id)
    if is_popup_open_request_for_window(g, popup_flags) {
        _ = open_popup_ex(g, id, popup_flags)
    }
    return begin_popup_ex(
        g,
        id,
        ImGuiWindowFlags_AlwaysAutoResize | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoSavedSettings
    )
}

begin_popup_context_void :: fn(
    g : ptr[mut ImGuiContext],
    str_id_in : string? = null,
    popup_flags : ImGuiPopupFlags = ImGuiPopupFlags_None
) -> bool {
    window :: current_window_must(g)
    str_id :: str_id_in or_else "void_context"
    // FIXME: Use a global ID?
    id :: window_get_id(g, window, str_id)
    mouse_button :: get_mouse_button_from_popup_flags(popup_flags)
    if is_mouse_released_id(g, mouse_button, id) && !is_window_hovered(g, ImGuiHoveredFlags_AnyWindow) {
        if get_top_most_popup_modal(g) == null {
            _ = open_popup_ex(g, id, popup_flags)
        }
    }
    return begin_popup_ex(
        g,
        id,
        ImGuiWindowFlags_AlwaysAutoResize | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoSavedSettings
    )
}

/*
 * r_avoid = the rectangle to avoid (e.g. for tooltip it is a rectangle around the mouse cursor which we want to avoid.
 * for popups it's a small point around the cursor.) r_outer = the visible area rectangle, minus safe area padding. If
 * our popup size won't fit because of safe area padding we ignore it. (r_outer is usually equivalent to the viewport
 * rectangle minus padding, but when multi-viewports are enabled and monitor information are available, it may represent
 * the entire platform monitor from the frame of reference of the current viewport. this allows us to have
 * tooltips/popups displayed out of the parent viewport.)
 */
find_best_window_pos_for_popup_ex :: fn(
    ref_pos : ImVec2,
    size : ImVec2,
    last_dir : ptr[mut ImGuiDir],
    r_outer : ImRect,
    r_avoid : ImRect,
    policy : ImGuiPopupPositionPolicy
) -> ImVec2 {
    base_pos_clamped :: f32.[
        clamp(ref_pos.x, r_outer.min.x, r_outer.max.x - size.x),
        clamp(ref_pos.y, r_outer.min.y, r_outer.max.y - size.y)
    ]
    /*
     * GetForegroundDrawList()->AddRect(r_avoid.Min, r_avoid.Max, IM_COL32(255,0,0,255));
     * GetForegroundDrawList()->AddRect(r_outer.Min, r_outer.Max, IM_COL32(0,255,0,255));
     */

    // Combo Box policy (we want a connecting edge)
    if policy == .ComboBox {
        preferred_dirs :: ImGuiDir.[.Down, .Right, .Left, .Up]
        for n in (if last_dir^ != .None { -1 } else { 0 })..<cast[int](preferred_dirs.count) {
            dir :: if n == -1 { last_dir^ } else { preferred_dirs[n] }
            // Already tried this direction?
            if n != -1 && dir == last_dir^ {
                continue
            }
            pos : ImVec2
            // Below, Toward Right (default)
            if dir == .Down {
                pos = f32.[r_avoid.min.x, r_avoid.max.y]
            }
            // Above, Toward Right
            if dir == .Right {
                pos = f32.[r_avoid.min.x, r_avoid.min.y - size.y]
            }
            // Below, Toward Left
            if dir == .Left {
                pos = f32.[r_avoid.max.x - size.x, r_avoid.max.y]
            }
            // Above, Toward Left
            if dir == .Up {
                pos = f32.[r_avoid.max.x - size.x, r_avoid.min.y - size.y]
            }
            if !rect_contains_rect(&r_outer, ImRect.{min = pos, max = pos + size}) {
                continue
            }
            last_dir^ = dir
            return pos
        }
    }

    /*
     * Tooltip and Default popup policy
     * (Always first try the direction we used on the last frame, if any)
     */
    if policy == .Tooltip || policy == .Default {
        preferred_dirs :: ImGuiDir.[.Right, .Down, .Up, .Left]
        for n in (if last_dir^ != .None { -1 } else { 0 })..<cast[int](preferred_dirs.count) {
            dir :: if n == -1 { last_dir^ } else { preferred_dirs[n] }
            // Already tried this direction?
            if n != -1 && dir == last_dir^ {
                continue
            }

            avail_w :: (if dir == .Left { r_avoid.min.x } else { r_outer.max.x })
                - (if dir == .Right { r_avoid.max.x } else { r_outer.min.x })
            avail_h :: (if dir == .Up { r_avoid.min.y } else { r_outer.max.y })
                - (if dir == .Down { r_avoid.max.y } else { r_outer.min.y })

            /*
             * If there's not enough room on one axis, there's no point in positioning on a side on this axis (e.g.
             * when not enough width, use a top/bottom position to maximize available width)
             */
            if avail_w < size.x && (dir == .Left || dir == .Right) {
                continue
            }
            if avail_h < size.y && (dir == .Up || dir == .Down) {
                continue
            }

            pos : ImVec2
            pos.x = if dir == .Left {
                r_avoid.min.x - size.x
            }
            else if dir == .Right {
                r_avoid.max.x
            }
            else {
                base_pos_clamped.x
            }
            pos.y = if dir == .Up {
                r_avoid.min.y - size.y
            }
            else if dir == .Down {
                r_avoid.max.y
            }
            else {
                base_pos_clamped.y
            }

            // Clamp top-left corner of popup
            pos.x = max(pos.x, r_outer.min.x)
            pos.y = max(pos.y, r_outer.min.y)

            last_dir^ = dir
            return pos
        }
    }

    // Fallback when not enough room:
    last_dir^ = .None

    // For tooltip we prefer avoiding the cursor at all cost even if it means that part of the tooltip won't be visible.
    if policy == .Tooltip {
        return ref_pos + f32.[2, 2]
    }

    // Otherwise try to keep within display
    pos := ref_pos
    pos.x = max(min(pos.x + size.x, r_outer.max.x) - size.x, r_outer.min.x)
    pos.y = max(min(pos.y + size.y, r_outer.max.y) - size.y, r_outer.min.y)
    return pos
}

// Note that this is used for popups, which can overlap the non work-area of individual viewports.
get_popup_allowed_extent_rect :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImRect {
    r_screen : ImRect
    if window.viewport_allow_platform_monitor_extend >= 0 {
        // Extent will be in the frame of reference of the given viewport (so Min is likely to be negative here)
        monitor_n :: window.viewport_allow_platform_monitor_extend
        // Bounds: Begin sets it to a monitor's index, which the checks can't follow
        if cast[usize](monitor_n) >= g.platform_io.monitors.count {
            assert(false, "ImGui: a window extends over a monitor that isn't there")
            intrinsics.trap()
        }
        monitor :: &g.platform_io.monitors[monitor_n]
        r_screen.min = monitor.work_pos
        r_screen.max = monitor.work_pos + monitor.work_size
    }
    else {
        // Use the full viewport area (not work area) for popups
        r_screen = viewport_p_get_main_rect(window_must_viewport(window))
    }
    padding :: g.style.display_safe_area_padding
    rect_expand_vec2(
        &r_screen,
        f32.[
            if rect_get_width(&r_screen) > padding.x * 2 { -padding.x } else { 0.0 },
            if rect_get_height(&r_screen) > padding.y * 2 { -padding.y } else { 0.0 }
        ]
    )
    return r_screen
}

find_best_window_pos_for_popup :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    r_outer :: get_popup_allowed_extent_rect(g, window)
    if (window.flags & ImGuiWindowFlags_ChildMenu) != 0 {
        /*
         * Child menus typically request _any_ position within the parent menu item, and then we move the new menu
         * outside the parent bounds.
         * This is how we end up with child menus appearing (most-commonly) on the right of the parent menu.
         */
        parent_window :: window_must(window.parent_window)
        /*
         * We want some overlap to convey the relative depth of each menu (currently the amount of overlap is
         * hard-coded to style.ItemSpacing.x).
         */
        horizontal_overlap :: g.style.item_inner_spacing.x
        r_avoid :: if parent_window.dc.menu_bar_appending {
            /*
             * Avoid parent menu-bar. If we wanted multi-line menu-bar, we may instead want to have the calling window
             * setup e.g. a NextWindowData.PosConstraintAvoidRect field
             */
            ImRect.{
                min = f32.[-FLT_MAX, parent_window.clip_rect.min.y],
                max = f32.[FLT_MAX, parent_window.clip_rect.max.y],
            }
        }
        else {
            ImRect.{
                min = f32.[parent_window.pos.x + horizontal_overlap, -FLT_MAX],
                max = f32.[
                    parent_window.pos.x + parent_window.size.x - horizontal_overlap - parent_window.scrollbar_sizes.x,
                    FLT_MAX
                ],
            }
        }
        return find_best_window_pos_for_popup_ex(
            window.pos,
            window.size,
            &window.auto_pos_last_direction,
            r_outer,
            r_avoid,
            .Default
        )
    }
    if (window.flags & ImGuiWindowFlags_Popup) != 0 {
        // Ideally we'd disable r_avoid here
        return find_best_window_pos_for_popup_ex(
            window.pos,
            window.size,
            &window.auto_pos_last_direction,
            r_outer,
            ImRect.{min = window.pos, max = window.pos},
            .Default
        )
    }
    if (window.flags & ImGuiWindowFlags_Tooltip) != 0 {
        /*
         * Position tooltip (always follows mouse + clamp within outer boundaries)
         * FIXME:
         * - Too many paths. One problem is that FindBestWindowPosForPopupEx() doesn't allow passing a suggested
         *   position (so touch screen path doesn't use it by default).
         * - Drag and drop tooltips are not using this path either: BeginTooltipEx() manually sets their position.
         * - Require some tidying up. In theory we could handle both cases in same location, but requires a bit of
         *   shuffling as drag and drop tooltips are calling SetNextWindowPos() leading to 'window_pos_set_by_api'
         *   being set in Begin().
         */
        assert(g.current_window == window, "ImGui: a tooltip is placed while it's the current window")
        scale :: g.style.mouse_cursor_scale
        ref_pos :: nav_calc_preferred_ref_pos(g, ImGuiWindowFlags_Tooltip)

        if g.io.mouse_source == .TouchScreen
            && nav_calc_preferred_ref_pos_source(g, ImGuiWindowFlags_Tooltip) == .Mouse {
            tooltip_pos :: ref_pos + TOOLTIP_DEFAULT_OFFSET_TOUCH * scale - (TOOLTIP_DEFAULT_PIVOT_TOUCH * window.size)
            if rect_contains_rect(&r_outer, ImRect.{min = tooltip_pos, max = tooltip_pos + window.size}) {
                return tooltip_pos
            }
        }

        tooltip_pos :: ref_pos + TOOLTIP_DEFAULT_OFFSET_MOUSE * scale
        r_avoid :: if g.nav_cursor_visible && g.nav_highlight_item_under_nav && !g.io.config_nav_move_set_mouse_pos {
            ImRect.{min = f32.[ref_pos.x - 16, ref_pos.y - 8], max = f32.[ref_pos.x + 16, ref_pos.y + 8]}
        }
        else {
            // FIXME: Hard-coded based on mouse cursor shape expectation. Exact dimension not very important.
            ImRect.{
                min = f32.[ref_pos.x - 16, ref_pos.y - 8],
                max = f32.[ref_pos.x + 24 * scale, ref_pos.y + 24 * scale],
            }
        }
        // GetForegroundDrawList()->AddRect(r_avoid.Min, r_avoid.Max, IM_COL32(255, 0, 255, 255));

        return find_best_window_pos_for_popup_ex(
            tooltip_pos,
            window.size,
            &window.auto_pos_last_direction,
            r_outer,
            r_avoid,
            .Tooltip
        )
    }
    assert(false, "FindBestWindowPosForPopup() is for popups, child menus and tooltips")
    return window.pos
}
