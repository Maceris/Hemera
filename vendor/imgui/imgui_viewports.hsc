package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section VIEWPORTS, PLATFORM WINDOWS: the main viewport, and the platform windows of the others when
 * ImGuiConfigFlags_ViewportsEnable is set, through the handlers in g.platform_io.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_VIEWPORTS_PORTED :: true

// [SECTION] VIEWPORTS, PLATFORM WINDOWS
/*
 * - GetMainViewport()
 * - FindViewportByID()
 * - FindViewportByPlatformHandle()
 * - SetCurrentViewport() [Internal]
 * - SetWindowViewport() [Internal]
 * - GetWindowAlwaysWantOwnViewport() [Internal]
 * - UpdateTryMergeWindowIntoHostViewport() [Internal]
 * - UpdateTryMergeWindowIntoHostViewports() [Internal]
 * - TranslateWindowsInViewport() [Internal]
 * - ScaleWindowsInViewport() [Internal]
 * - FindHoveredViewportFromPlatformWindowStack() [Internal]
 * - UpdateViewportsNewFrame() [Internal]
 * - UpdateViewportsEndFrame() [Internal]
 * - AddUpdateViewport() [Internal]
 * - WindowSelectViewport() [Internal]
 * - WindowSyncOwnedViewport() [Internal]
 * - UpdatePlatformWindows()
 * - RenderPlatformWindowsDefault()
 * - FindPlatformMonitorForPos() [Internal]
 * - FindPlatformMonitorForRect() [Internal]
 * - UpdateViewportPlatformMonitor() [Internal]
 * - DestroyPlatformWindow() [Internal]
 * - DestroyPlatformWindows()
 */

/**
 * ImGuiViewport::GetDebugName: the name of the window that owns a viewport, for logs.
 *
 * @return The window's name, as window_name gives it, in the window until it's renamed; "n/a" for a viewport no window
 *     owns, as the main one.
 */
viewport_get_debug_name :: fn(viewport : ptr[ImGuiViewport]) -> string {
    viewport_p :: cast[ptr[ImGuiViewportP]](viewport)
    match viewport_p.window {
        case Some(window) => return window_name(window)
        case None => return "n/a"
    }
}

/** Clear all Platform_XXX fields. Typically called on Platform Backend shutdown. */
platform_io_clear_platform_handlers :: fn(platform_io : ptr[mut ImGuiPlatformIO]) {
    platform_io.platform_get_clipboard_text_fn = null
    platform_io.platform_set_clipboard_text_fn = null
    platform_io.platform_open_in_shell_fn = null
    platform_io.platform_set_ime_data_fn = null
    platform_io.platform_clipboard_user_data = null
    platform_io.platform_open_in_shell_user_data = null
    platform_io.platform_ime_user_data = null
    platform_io.platform_create_window = null
    platform_io.platform_destroy_window = null
    platform_io.platform_show_window = null
    platform_io.platform_set_window_pos = null
    platform_io.platform_set_window_size = null
    platform_io.platform_get_window_pos = null
    platform_io.platform_get_window_size = null
    platform_io.platform_get_window_framebuffer_scale = null
    platform_io.platform_set_window_focus = null
    platform_io.platform_get_window_focus = null
    platform_io.platform_get_window_minimized = null
    platform_io.platform_set_window_title = null
    platform_io.platform_set_window_alpha = null
    platform_io.platform_update_window = null
    platform_io.platform_render_window = null
    platform_io.platform_swap_buffers = null
    platform_io.platform_get_window_dpi_scale = null
    platform_io.platform_on_changed_viewport = null
    platform_io.platform_get_window_work_area_insets = null
    platform_io.platform_create_vk_surface = null
    /*
     * Prevents losing the functionality provided by Platform_*_DefaultImpl on backend re-creation.
     * Until PLATFORM DEPENDENT HELPERS is ported
     */
    if IMGUI_PLATFORM_HELPERS_PORTED {
        initialize_default_platform_handlers(platform_io)
    }
}

/** Clear all Renderer_XXX fields. Typically called on Renderer Backend shutdown. */
platform_io_clear_renderer_handlers :: fn(platform_io : ptr[mut ImGuiPlatformIO]) {
    platform_io.renderer_texture_max_width = 0
    platform_io.renderer_texture_max_height = 0
    platform_io.renderer_render_state = null
    platform_io.renderer_create_window = null
    platform_io.renderer_destroy_window = null
    platform_io.renderer_set_window_size = null
    platform_io.renderer_render_window = null
    platform_io.renderer_swap_buffers = null
    platform_io.draw_callback_reset_render_state = null
    platform_io.draw_callback_set_sampler_linear = null
    platform_io.draw_callback_set_sampler_nearest = null
    platform_io.draw_callback_set_sampler_from_tex = null
}

/**
 * GetMainViewport: the viewport that is the application's own window, there from create_context on.
 *
 * @return The main viewport, g.viewports[0]; never null.
 */
get_main_viewport :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiViewport]? {
    return cast[ptr[mut ImGuiViewport]](main_viewport_p(g))
}

/** GetMainViewport, as its own type and never null: g.viewports[0], there from create_context on. */
main_viewport_p :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiViewportP] {
    // Bounds: initialize adds the main viewport and nothing takes it away, which the checks can't see
    assert(g.viewports.count > 0, "ImGui: no main viewport, as the context isn't initialized")
    return g.viewports[0]
}

// FIXME: This leaks access to viewports not listed in PlatformIO.Viewports[]. Problematic? (#4236)
/** FindViewportByID: the viewport with an ID; null when there's none. */
find_viewport_by_id :: fn(g : ptr[mut ImGuiContext], viewport_id : ImGuiID) -> ptr[mut ImGuiViewport]? {
    for viewport in g.viewports {
        if viewport.id == viewport_id {
            return cast[ptr[mut ImGuiViewport]](viewport)
        }
    }
    return null
}

/**
 * FindViewportByID as upstream's internal code calls it, (ImGuiViewportP*)FindViewportByID(id): the viewport with an
 * ID, as its own type; null when there's none.
 */
find_viewport_p_by_id :: fn(g : ptr[mut ImGuiContext], viewport_id : ImGuiID) -> ptr[mut ImGuiViewportP]? {
    for viewport in g.viewports {
        if viewport.id == viewport_id {
            return viewport
        }
    }
    return null
}

/** FindViewportByPlatformHandle: the viewport whose platform_handle this is; null when there's none. */
find_viewport_by_platform_handle :: fn(g : ptr[mut ImGuiContext], platform_handle : rawptr) -> ptr[mut ImGuiViewport]? {
    for viewport in g.viewports {
        if viewport.platform_handle == platform_handle {
            return cast[ptr[mut ImGuiViewport]](viewport)
        }
    }
    return null
}

/**
 * SetCurrentViewport: the viewport items go into, whose DPI scale becomes the current one.
 *
 * @param current_window Unused, as upstream's; null outside a window.
 * @param viewport The viewport, marked active this frame; null for none, between frames.
 */
set_current_viewport :: fn(
    g : ptr[mut ImGuiContext],
    current_window : ptr[mut ImGuiWindow]?,
    viewport #escaping : ptr[mut ImGuiViewportP]?
) {
    match viewport {
        case Some(it) => {
            it.last_frame_active = g.frame_count
        }
        case None => {}
    }
    if g.current_viewport == viewport {
        return void
    }
    g.current_dpi_scale = 1.0
    match viewport {
        case Some(it) => {
            g.current_dpi_scale = it.dpi_scale
        }
        case None => {}
    }
    g.current_viewport = viewport
    // Typical correct values would be between 1.0f and 4.0f
    assert(g.current_dpi_scale > 0 && g.current_dpi_scale < 99, "ImGui: a viewport's DPI scale is out of range")
    /*
     * IMGUI_DEBUG_LOG_VIEWPORT("[viewport] SetCurrentViewport changed '%s' 0x%08X\n", current_window ?
     * current_window->Name : NULL, viewport ? viewport->ID : 0);
     */
    match viewport {
        case Some(it) => {
            if g.io.config_dpi_scale_fonts {
                g.style.font_scale_dpi = g.current_dpi_scale
            }

            /*
             * Notify platform layer of viewport changes
             * FIXME-DPI: This is only currently used for experimenting with handling of multiple DPI
             */
            match g.platform_io.platform_on_changed_viewport {
                case Some(on_changed_viewport) => {
                    on_changed_viewport(g, cast[ptr[mut ImGuiViewport]](it))
                }
                case None => {}
            }
        }
        case None => {}
    }
}

/** SetWindowViewport: the viewport a window is in; one it owned and leaves is given no size. */
set_window_viewport :: fn(window : ptr[mut ImGuiWindow], viewport #escaping : ptr[mut ImGuiViewportP]) {
    // Abandon viewport
    if window.viewport_owned {
        match window.viewport {
            case Some(abandoned) => {
                if is_window(abandoned.window, window) {
                    abandoned.size = f32.[0, 0]
                }
            }
            case None => {}
        }
    }

    window.viewport = viewport
    window.viewport_id = viewport.id
    window.viewport_owned = is_window(viewport.window, window)
}

/**
 * GetWindowAlwaysWantOwnViewport: whether a window is kept in a viewport of its own, never merged into a host's: with
 * io.config_viewports_no_auto_merge or its class's ImGuiViewportFlags_NoAutoMerge, for a window that isn't docked, a
 * child, a menu, a tooltip or a popup but a modal.
 */
get_window_always_want_own_viewport :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    /*
     * Tooltips and menus are not automatically forced into their own viewport when the NoMerge flag is set, however
     * the multiplication of viewports makes them more likely to protrude and create their own.
     */
    if g.io.config_viewports_no_auto_merge
        || (window.window_class.viewport_flags_override_set & ImGuiViewportFlags_NoAutoMerge) != 0 {
        if (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable) != 0 {
            if !window.dock_is_active {
                if (window.flags
                    & (ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_ChildMenu | ImGuiWindowFlags_Tooltip))
                    == 0 {
                    if (window.flags & ImGuiWindowFlags_Popup) == 0 || (window.flags & ImGuiWindowFlags_Modal) != 0 {
                        return true
                    }
                }
            }
        }
    }
    return false
}

/*
 * Heuristic, see #8948: depends on how backends handle OS-level parenting.
 * Due to how parent viewport stack is laid out, note that IsViewportAbove(a,b) isn't always the same as
 * !IsViewportAbove(b,a).
 */
/** IsViewportAbove: whether a viewport's platform window is thought to be above another's. */
is_viewport_above :: fn(
    g : ptr[mut ImGuiContext],
    potential_above : ptr[mut ImGuiViewportP],
    potential_below : ptr[mut ImGuiViewportP]
) -> bool {
    below :: cast[ptr[mut ImGuiViewport]](potential_below)
    // If ImGuiBackendFlags_HasParentViewport is set, ->ParentViewport chain should be accurate.
    if (g.io.backend_flags & ImGuiBackendFlags_HasParentViewport) != 0 {
        v := cast[ptr[mut ImGuiViewport]](potential_above)
        loop {
            match v.parent_viewport {
                case Some(parent) => {
                    if parent == below {
                        return true
                    }
                    v = parent
                }
                case None => break
            }
        }
    }
    else {
        if potential_above.parent_viewport == below {
            return true
        }
    }

    if potential_above.last_focused_stamp_count > potential_below.last_focused_stamp_count {
        return true
    }
    return false
}

/**
 * UpdateTryMergeWindowIntoHostViewport: a root window moved into a viewport that hosts windows, with the windows of
 * the viewport it owned, when it fits there and no other platform window is between the two.
 *
 * @param window A root window (its root_window_dock_tree).
 * @param viewport_dst The viewport to merge it into.
 * @return Whether it was merged.
 */
update_try_merge_window_into_host_viewport :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow],
    viewport_dst #escaping : ptr[mut ImGuiViewportP]
) -> bool {
    assert(window.root_window_dock_tree == window, "ImGui: merging a window that isn't a root into a viewport")
    // Current viewport
    viewport_src :: window.viewport
    if viewport_src == viewport_dst {
        return false
    }
    if (viewport_dst.flags & ImGuiViewportFlags_CanHostOtherWindows) == 0 {
        return false
    }
    if (viewport_dst.flags & ImGuiViewportFlags_IsMinimized) != 0 {
        return false
    }
    dst_rect :: viewport_p_get_main_rect(viewport_dst)
    if !rect_contains_rect(&dst_rect, window_rect(window)) {
        return false
    }
    if get_window_always_want_own_viewport(g, window) {
        return false
    }

    for viewport_obstructing in g.viewports {
        if viewport_obstructing == viewport_src
            || viewport_obstructing == viewport_dst
            || !viewport_obstructing.platform_window_created {
            continue
        }
        if rect_overlaps(viewport_p_get_main_rect(viewport_obstructing), window_rect(window)) {
            if is_viewport_above(g, viewport_obstructing, viewport_dst) {
                src_above :: match viewport_src {
                    case Some(src) => is_viewport_above(g, src, viewport_obstructing)
                    case None => true
                }
                if src_above {
                    // viewport_obstructing is between viewport_src and viewport_dst -> Cannot merge.
                    return false
                }
            }
        }
    }

    // Move to the existing viewport, Move child/hosted windows as well (FIXME-OPT: iterate child)
    imgui_debug_log_viewport(
        g,
        "[viewport] Window '%' merge into Viewport 0X%{08X}\n",
        window_name(window),
        viewport_dst.id
    )
    if window.viewport_owned {
        for other in g.windows {
            if other.viewport == viewport_src {
                set_window_viewport(other, viewport_dst)
            }
        }
    }
    set_window_viewport(window, viewport_dst)
    if (window.flags & ImGuiWindowFlags_NoBringToFrontOnFocus) == 0 {
        bring_window_to_display_front(g, window)
    }

    return true
}

// FIXME: handle 0 to N host viewports
/** UpdateTryMergeWindowIntoHostViewports: update_try_merge_window_into_host_viewport into the main viewport. */
update_try_merge_window_into_host_viewports :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow]
) -> bool {
    return update_try_merge_window_into_host_viewport(g, window, main_viewport_p(g))
}

/*
 * Translate Dear ImGui windows when a Host Viewport has been moved
 * (This additionally keeps windows at the same place when ImGuiConfigFlags_ViewportsEnable is toggled!)
 */
/**
 * TranslateWindowsInViewport: the windows in a viewport moved by as much as it moved, when they still fit it.
 *
 * @param viewport A viewport that hosts windows, not one a window owns.
 */
translate_windows_in_viewport :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewportP],
    old_pos : ImVec2,
    new_pos : ImVec2,
    old_size : ImVec2,
    new_size : ImVec2
) {
    // IMGUI_DEBUG_LOG_VIEWPORT("[viewport] TranslateWindowsInViewport 0x%08X\n", viewport->ID);
    assert(
        viewport.window == null && (viewport.flags & ImGuiViewportFlags_CanHostOtherWindows) != 0,
        "ImGui: translating the windows of a viewport that can't host them"
    )

    /*
     * 1) We test if ImGuiConfigFlags_ViewportsEnable was just toggled, which allows us to conveniently
     * translate imgui windows from OS-window-local to absolute coordinates or vice-versa.
     * 2) If it's not going to fit into the new size, keep it at same absolute position.
     * One problem with this is that most Win32 applications don't update their render while dragging,
     * and so the window will appear to teleport when releasing the mouse.
     */
    translate_all_windows :: (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable)
        != (g.config_flags_last_frame & ImGuiConfigFlags_ViewportsEnable)
    test_still_fit_rect :: ImRect.{old_pos, old_pos + old_size}
    delta_pos :: new_pos - old_pos
    // FIXME-OPT
    for window in g.windows {
        same_size :: old_size.x == new_size.x && old_size.y == new_size.y
        if translate_all_windows
            || (window.viewport == viewport
                && (same_size || rect_contains_rect(&test_still_fit_rect, window_rect(window)))) {
            translate_window(window, delta_pos)
        }
    }
}

// Scale all windows (position, size). Use when e.g. changing DPI. (This is a lossy operation!)
/** ScaleWindowsInViewport: a viewport's windows, or the window that owns it, scaled. */
scale_windows_in_viewport :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP], scale : f32) {
    // IMGUI_DEBUG_LOG_VIEWPORT("[viewport] ScaleWindowsInViewport 0x%08X\n", viewport->ID);
    match viewport.window {
        case Some(window) => {
            scale_window(window, scale)
        }
        case None => {
            for window in g.windows {
                if window.viewport == viewport {
                    scale_window(window, scale)
                }
            }
        }
    }
}

/*
 * If the backend doesn't support ImGuiBackendFlags_HasMouseHoveredViewport or doesn't honor ImGuiViewportFlags_NoInputs
 * for it, we do a search ourselves. A) It won't take account of the possibility that non-imgui windows may be
 * in-between our dragged window and our target window. B) It requires Platform_GetWindowFocus to be implemented by
 * backend.
 */
/** FindHoveredViewportFromPlatformWindowStack: the front-most viewport taking inputs a point's in; null for none. */
find_hovered_viewport_from_platform_window_stack :: fn(
    g : ptr[mut ImGuiContext],
    mouse_platform_pos : ImVec2
) -> ptr[mut ImGuiViewportP]? {
    best_candidate : ptr[mut ImGuiViewportP]? = null
    for viewport in g.viewports {
        if (viewport.flags & (ImGuiViewportFlags_NoInputs | ImGuiViewportFlags_IsMinimized)) == 0
            && rect_contains(viewport_p_get_main_rect(viewport), mouse_platform_pos) {
            in_front :: match best_candidate {
                case Some(best) => best.last_focused_stamp_count < viewport.last_focused_stamp_count
                case None => true
            }
            if in_front && viewport.platform_window_created {
                best_candidate = viewport
            }
        }
    }
    return best_candidate
}

/*
 * Update viewports and monitor infos
 * Note that this is running even if 'ImGuiConfigFlags_ViewportsEnable' is not set, in order to clear unused viewports
 * (if any) and update monitor info.
 */
/**
 * UpdateViewportsNewFrame: the platform windows' minimized and focused states read, the main viewport sized to
 * io.display_size, viewports updated, and the mouse's one chosen.
 */
update_viewports_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.platform_io.viewports.count <= g.viewports.count, "ImGui: more platform viewports than viewports")

    /*
     * Update Minimized status (we need it first in order to decide if we'll apply Pos/Size of the main viewport)
     * Update Focused status
     */
    viewports_enabled :: (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable) != 0
    if viewports_enabled {
        focused_viewport : ptr[mut ImGuiViewportP]? = null
        for viewport in g.viewports {
            platform_funcs_available :: viewport.platform_window_created
            public :: cast[ptr[mut ImGuiViewport]](viewport)
            match g.platform_io.platform_get_window_minimized {
                case Some(get_window_minimized) => {
                    if platform_funcs_available {
                        is_minimized :: get_window_minimized(g, public)
                        if is_minimized {
                            viewport.flags |= ImGuiViewportFlags_IsMinimized
                        }
                        else {
                            viewport.flags &= ~ImGuiViewportFlags_IsMinimized
                        }
                    }
                }
                case None => {}
            }

            /*
             * Update our implicit z-order knowledge of platform windows, which is used when the backend cannot provide
             * io.MouseHoveredViewport. When setting Platform_GetWindowFocus, it is expected that the platform backend
             * can handle calls without crashing if it doesn't have data stored.
             */
            match g.platform_io.platform_get_window_focus {
                case Some(get_window_focus) => {
                    if platform_funcs_available {
                        is_focused :: get_window_focus(g, public)
                        if is_focused {
                            viewport.flags |= ImGuiViewportFlags_IsFocused
                        }
                        else {
                            viewport.flags &= ~ImGuiViewportFlags_IsFocused
                        }
                        if is_focused {
                            focused_viewport = viewport
                        }
                    }
                }
                case None => {}
            }
        }

        match focused_viewport {
            case Some(focused) => {
                // Focused viewport has changed?
                if g.platform_last_focused_viewport_id != focused.id {
                    imgui_debug_log_viewport(
                        g,
                        "[viewport] Focused viewport changed %{08X} -> %{08X} '%', attempting to apply our focus.\n",
                        g.platform_last_focused_viewport_id,
                        focused.id,
                        viewport_get_debug_name(cast[ptr[mut ImGuiViewport]](focused))
                    )
                    prev_focused_has_been_destroyed :: match find_viewport_by_id(
                        g,
                        g.platform_last_focused_viewport_id
                    ) {
                        case Some(prev_focused_viewport) => prev_focused_viewport.platform_window_created == false
                        case None => true
                    }

                    /*
                     * Store a tag so we can infer z-order easily from all our windows
                     * We compare PlatformLastFocusedViewportId so newly created viewports with _NoFocusOnAppearing
                     * flag will keep the front most stamp instead of losing it back to their parent viewport.
                     */
                    if focused.last_focused_stamp_count != g.viewport_focused_stamp_count {
                        g.viewport_focused_stamp_count += 1
                        focused.last_focused_stamp_count = g.viewport_focused_stamp_count
                    }
                    g.platform_last_focused_viewport_id = focused.id

                    /*
                     * Focus associated dear imgui window
                     * - if focus didn't happen with a click within imgui boundaries, e.g. Clicking platform title bar.
                     *   (#6299)
                     * - if focus didn't happen because we destroyed another window (#6462)
                     * FIXME: perhaps 'FocusTopMostWindowUnderOne()' can handle the 'focused_window->Window != NULL'
                     * case as well.
                     */
                    apply_imgui_focus_on_focused_viewport :: !is_any_mouse_down(g) && !prev_focused_has_been_destroyed
                    if apply_imgui_focus_on_focused_viewport && g.io.config_viewports_platform_focus_sets_im_gui_focus {
                        // Update so a window changing viewport won't lose focus.
                        nav_window_in_focused :: match g.nav_window {
                            case Some(nav_window) => nav_window.viewport == focused
                            case None => false
                        }
                        focused.last_focused_had_nav_window = focused.last_focused_had_nav_window
                            || nav_window_in_focused
                        focus_request_flags :: ImGuiFocusRequestFlags_UnlessBelowModal
                            | ImGuiFocusRequestFlags_RestoreFocusedChild
                        match focused.window {
                            case Some(focused_window) => {
                                focus_window(g, focused_window, focus_request_flags)
                            }
                            case None => {
                                if focused.last_focused_had_nav_window {
                                    // Focus top most in viewport
                                    focus_top_most_window_under_one(
                                        g,
                                        null,
                                        null,
                                        cast[ptr[mut ImGuiViewport]](focused),
                                        focus_request_flags
                                    )
                                }
                                else {
                                    // No window had focus last time viewport was focused
                                    focus_window(g, null, focus_request_flags)
                                }
                            }
                        }
                    }
                }
                had_nav_window :: match g.nav_window {
                    case Some(nav_window) => nav_window.viewport == focused
                    case None => false
                }
                focused.last_focused_had_nav_window = had_nav_window
            }
            case None => {}
        }
    }

    /*
     * Create/update main viewport with current platform position.
     * FIXME-VIEWPORT: Size is driven by backend/user code for backward-compatibility but we should aim to make this
     * more consistent.
     */
    main_viewport :: main_viewport_p(g)
    assert(main_viewport.id == IMGUI_VIEWPORT_DEFAULT_ID, "ImGui: the main viewport isn't viewports[0]")
    assert(main_viewport.window == null, "ImGui: the main viewport is a window's")
    main_viewport_pos := f32.[0, 0]
    main_viewport_size := g.io.display_size
    if viewports_enabled {
        match g.platform_io.platform_get_window_pos {
            case Some(get_window_pos) => {
                main_viewport_pos = get_window_pos(g, cast[ptr[mut ImGuiViewport]](main_viewport))
            }
            case None => {
                assert(false, "ImGui: viewports are enabled without platform_io.platform_get_window_pos")
            }
        }
    }
    if viewports_enabled && (main_viewport.flags & ImGuiViewportFlags_IsMinimized) != 0 {
        // Preserve last pos/size when minimized (FIXME: We don't do the same for Size outside of the viewport path)
        main_viewport_pos = main_viewport.pos
        main_viewport_size = main_viewport.size
    }
    _ = add_update_viewport(
        g,
        null,
        IMGUI_VIEWPORT_DEFAULT_ID,
        main_viewport_pos,
        main_viewport_size,
        ImGuiViewportFlags_OwnedByApp | ImGuiViewportFlags_CanHostOtherWindows
    )

    memory_compact_start_time :: if g.gc_compact_all || g.io.config_memory_compact_timer < 0 {
        FLT_MAX
    }
    else {
        cast[f32](g.time) - g.io.config_memory_compact_timer
    }

    g.current_dpi_scale = 0
    g.current_viewport = null
    g.mouse_viewport = null
    with {
        n : usize = 0
    }
    loop {
        // Bounds: the loop's condition, which a viewport destroyed above can't make false before here
        if n >= g.viewports.count {
            break
        }
        viewport :: g.viewports[n]
        viewport.idx = cast[i32](n)

        // Erase unused viewports
        if n > 0 && viewport.last_frame_active < g.frame_count - 2 {
            destroy_viewport(g, viewport)
            continue
        }

        platform_funcs_available :: viewport.platform_window_created
        if viewports_enabled {
            /*
             * Update Position and Size (from Platform Window to ImGui) if requested.
             * We do it early in the frame instead of waiting for UpdatePlatformWindows() to avoid a frame of lag when
             * moving/resizing using OS facilities.
             */
            if (viewport.flags & ImGuiViewportFlags_IsMinimized) == 0 && platform_funcs_available {
                public :: cast[ptr[mut ImGuiViewport]](viewport)
                // Viewport->WorkPos and WorkSize will be updated below
                if viewport.platform_request_move {
                    match g.platform_io.platform_get_window_pos {
                        case Some(get_window_pos) => {
                            viewport.pos = get_window_pos(g, public)
                            viewport.last_platform_pos = viewport.pos
                        }
                        case None => {
                            assert(false, "ImGui: viewports are enabled without platform_io.platform_get_window_pos")
                        }
                    }
                }
                if viewport.platform_request_resize {
                    match g.platform_io.platform_get_window_size {
                        case Some(get_window_size) => {
                            viewport.size = get_window_size(g, public)
                            viewport.last_platform_size = viewport.size
                        }
                        case None => {
                            assert(false, "ImGui: viewports are enabled without platform_io.platform_get_window_size")
                        }
                    }
                }
                match g.platform_io.platform_get_window_framebuffer_scale {
                    case Some(get_window_framebuffer_scale) => {
                        viewport.framebuffer_scale = get_window_framebuffer_scale(g, public)
                    }
                    case None => {}
                }
            }
        }

        // Update/copy monitor info
        update_viewport_platform_monitor(g, viewport)

        /*
         * Lock down space taken by menu bars and status bars + query initial insets from backend
         * Setup initial value for functions like BeginMainMenuBar(), DockSpaceOverViewport() etc.
         */
        viewport.work_inset_min = viewport.build_work_inset_min
        viewport.work_inset_max = viewport.build_work_inset_max
        viewport.build_work_inset_min = f32.[0, 0]
        viewport.build_work_inset_max = f32.[0, 0]
        if platform_funcs_available {
            match g.platform_io.platform_get_window_work_area_insets {
                case Some(get_window_work_area_insets) => {
                    insets :: get_window_work_area_insets(g, cast[ptr[mut ImGuiViewport]](viewport))
                    assert(
                        insets.x >= 0 && insets.y >= 0 && insets.z >= 0 && insets.w >= 0,
                        "ImGui: a viewport's work area insets are negative"
                    )
                    viewport.build_work_inset_min = f32.[insets.x, insets.y]
                    viewport.build_work_inset_max = f32.[insets.z, insets.w]
                }
                case None => {}
            }
        }
        viewport_p_update_work_rect(viewport)

        // Garbage collect transient buffers of recently BG/FG drawlists
        for dl_n in 0..<viewport.bg_fg_draw_lists.count {
            if viewport.bg_fg_draw_lists_last_time_active[dl_n] < memory_compact_start_time {
                match viewport.bg_fg_draw_lists[dl_n] {
                    case Some(draw_list) => {
                        free_draw_list(draw_list)
                        free(draw_list)
                        viewport.bg_fg_draw_lists[dl_n] = null
                    }
                    case None => {}
                }
            }
        }

        // Reset alpha every frame. Users of transparency (docking) need to request a lower alpha back.
        viewport.alpha = 1.0

        /*
         * Translate Dear ImGui windows when a Host Viewport has been moved
         * (This additionally keeps windows at the same place when ImGuiConfigFlags_ViewportsEnable is toggled!)
         */
        viewport_delta_pos :: viewport.pos - viewport.last_pos
        if (viewport.flags & ImGuiViewportFlags_CanHostOtherWindows) != 0
            && (viewport_delta_pos.x != 0 || viewport_delta_pos.y != 0) {
            translate_windows_in_viewport(
                g,
                viewport,
                viewport.last_pos,
                viewport.pos,
                viewport.last_size,
                viewport.size
            )
        }

        // Update DPI scale
        new_dpi_scale :: compute[f32] {
            if platform_funcs_available {
                match g.platform_io.platform_get_window_dpi_scale {
                    case Some(get_window_dpi_scale) => {
                        give get_window_dpi_scale(g, cast[ptr[mut ImGuiViewport]](viewport))
                    }
                    case None => {}
                }
            }
            if viewport.platform_monitor != -1 {
                // Upstream indexes Monitors[PlatformMonitor] unchecked; an index past them gives the fallback's here
                give viewport_monitor(g, viewport).dpi_scale
            }
            give if viewport.dpi_scale != 0 { viewport.dpi_scale } else { cast[f32](1.0) }
        }
        // Typical correct values would be between 1.0f and 4.0f
        assert(new_dpi_scale > 0 && new_dpi_scale < 99, "ImGui: a viewport's DPI scale is out of range")
        if viewport.dpi_scale != 0 && new_dpi_scale != viewport.dpi_scale {
            scale_factor :: new_dpi_scale / viewport.dpi_scale
            if g.io.config_dpi_scale_viewports {
                scale_windows_in_viewport(g, viewport, scale_factor)
            }
            /*
             * if (viewport == GetMainViewport())
             *    g.PlatformInterface.SetWindowSize(viewport, viewport->Size * scale_factor);
             *
             * Scale our window moving pivot so that the window will rescale roughly around the mouse position.
             * FIXME-VIEWPORT: This currently creates a resizing feedback loop when a window is straddling a DPI
             * transition border. (Minor: since our sizes do not perfectly linearly scale, deferring the click offset
             * scale until we know the actual window scale ratio may get us slightly more precise mouse positioning.)
             * if (g.MovingWindow != NULL && g.MovingWindow->Viewport == viewport)
             *    g.ActiveIdClickOffset = ImTrunc(g.ActiveIdClickOffset * scale_factor);
             */
        }
        viewport.dpi_scale = new_dpi_scale
        n += 1
    }
    while n < g.viewports.count

    // Update fallback monitor
    g.platform_monitors_full_work_rect = ImRect.{f32.[FLT_MAX, FLT_MAX], f32.[-FLT_MAX, -FLT_MAX]}
    if g.platform_io.monitors.count == 0 {
        monitor :: &g.fallback_monitor
        monitor.main_pos = main_viewport.pos
        monitor.main_size = main_viewport.size
        monitor.work_pos = main_viewport.work_pos
        monitor.work_size = main_viewport.work_size
        monitor.dpi_scale = main_viewport.dpi_scale
        rect_add(&g.platform_monitors_full_work_rect, monitor.work_pos)
        rect_add(&g.platform_monitors_full_work_rect, monitor.work_pos + monitor.work_size)
    }
    else {
        g.fallback_monitor = g.platform_io.monitors[0]
    }
    for &monitor in g.platform_io.monitors {
        rect_add(&g.platform_monitors_full_work_rect, monitor.work_pos)
        rect_add(&g.platform_monitors_full_work_rect, monitor.work_pos + monitor.work_size)
    }

    if !viewports_enabled {
        g.mouse_viewport = main_viewport
        return void
    }

    /*
     * Mouse handling: decide on the actual mouse viewport for this frame between the active/focused viewport and the
     * hovered viewport. Note that 'viewport_hovered' should skip over any viewport that has the
     * ImGuiViewportFlags_NoInputs flags set.
     */
    viewport_hovered : ptr[mut ImGuiViewportP]? = null
    if (g.io.backend_flags & ImGuiBackendFlags_HasMouseHoveredViewport) != 0 {
        if g.io.mouse_hovered_viewport != 0 {
            viewport_hovered = find_viewport_p_by_id(g, g.io.mouse_hovered_viewport)
        }
        match viewport_hovered {
            case Some(hovered) => {
                if (hovered.flags & ImGuiViewportFlags_NoInputs) != 0 {
                    // Backend failed to handle _NoInputs viewport: revert to our fallback.
                    viewport_hovered = find_hovered_viewport_from_platform_window_stack(g, g.io.mouse_pos)
                }
            }
            case None => {}
        }
    }
    else {
        /*
         * If the backend doesn't know how to honor ImGuiViewportFlags_NoInputs, we do a search ourselves. Note that
         * this search: A) won't take account of the possibility that non-imgui windows may be in-between our dragged
         * window and our target window. B) won't take account of how the backend applies parent<>child relationship
         * to secondary viewports, which affects their Z order. C) uses LastFocusedStampCount as a flawed replacement
         * for the last time a window was focused (we could/should fix that by introducing Focus functions in
         * PlatformIO)
         */
        viewport_hovered = find_hovered_viewport_from_platform_window_stack(g, g.io.mouse_pos)
    }
    if viewport_hovered != null {
        g.mouse_last_hovered_viewport = viewport_hovered
    }
    else if g.mouse_last_hovered_viewport == null {
        g.mouse_last_hovered_viewport = main_viewport
    }

    /*
     * Update mouse reference viewport
     * (when moving a window we aim at its viewport, but this will be overwritten below if we go in drag and drop mode)
     * (MovingViewport->Viewport will be NULL in the rare situation where the window disappeared while moving, set
     * UpdateMouseMovingWindowNewFrame() for details)
     */
    g.mouse_viewport = g.mouse_last_hovered_viewport
    match g.moving_window {
        case Some(moving_window) => {
            if moving_window.viewport != null {
                g.mouse_viewport = moving_window.viewport
            }
        }
        case None => {}
    }

    /*
     * When dragging something, always refer to the last hovered viewport.
     * - when releasing a moving window we will revert to aiming behind (at viewport_hovered)
     * - when we are between viewports, our dragged preview will tend to show in the last viewport _even_ if we don't
     *   have tooltips in their viewports (when lacking monitor info)
     * - consider the case of holding on a menu item to browse child menus: even though a mouse button is held,
     *   there's no active id because menu items only react on mouse release.
     * FIXME-VIEWPORT: This is essentially broken, when ImGuiBackendFlags_HasMouseHoveredViewport is set we want to
     * trust when viewport_hovered==NULL and use that.
     */
    is_mouse_dragging_with_an_expected_destination :: g.drag_drop_active
    if is_mouse_dragging_with_an_expected_destination && viewport_hovered == null {
        viewport_hovered = g.mouse_last_hovered_viewport
    }
    if is_mouse_dragging_with_an_expected_destination || g.active_id == 0 || !is_any_mouse_down(g) {
        match viewport_hovered {
            case Some(hovered) => {
                if g.mouse_viewport != hovered && (hovered.flags & ImGuiViewportFlags_NoInputs) == 0 {
                    g.mouse_viewport = hovered
                }
            }
            case None => {}
        }
    }

    assert(g.mouse_viewport != null, "ImGui: no viewport for the mouse")
}

// Update user-facing viewport list (g.Viewports -> g.PlatformIO.Viewports after filtering out some)
/** UpdateViewportsEndFrame: platform_io.viewports, the viewports used this frame. */
update_viewports_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    runtime.array_reset(&g.platform_io.viewports)
    for viewport, i in g.viewports {
        viewport.last_pos = viewport.pos
        viewport.last_size = viewport.size
        if viewport.last_frame_active < g.frame_count || viewport.size.x <= 0 || viewport.size.y <= 0 {
            // Always include main viewport in the list
            if i > 0 {
                continue
            }
        }
        match viewport.window {
            case Some(window) => {
                if !is_window_active_and_visible(window) {
                    continue
                }
            }
            case None => {
                assert(i == 0, "ImGui: a viewport other than the main one has no window")
            }
        }
        array_add(&g.platform_io.viewports, cast[ptr[mut ImGuiViewport]](viewport))
    }
    // Clear main viewport flags because UpdatePlatformWindows() won't do it and may not even be called
    viewport_p_clear_request_flags(main_viewport_p(g))
}

// FIXME: We should ideally refactor the system to call this every frame (we currently don't)
/**
 * AddUpdateViewport: the viewport with an ID made, or updated, at a place and size.
 *
 * @param window The window that owns it; null for one that hosts windows, as the main viewport.
 * @param id Its ID, not 0: the window's, when there's a window.
 * @return The viewport, in g.viewports until destroy_viewport; never null.
 */
add_update_viewport :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow]?,
    id : ImGuiID,
    pos : ImVec2,
    size : ImVec2,
    flags : ImGuiViewportFlags
) -> ptr[mut ImGuiViewportP] {
    assert(id != 0, "ImGui: a viewport's ID is 0")

    flags := flags | ImGuiViewportFlags_IsPlatformWindow
    match window {
        case Some(it) => {
            window_can_use_inputs :: ((it.flags & ImGuiWindowFlags_NoMouseInputs) != 0
                && (it.flags & ImGuiWindowFlags_NoNavInputs) != 0)
                == false
            moving_it :: match g.moving_window {
                case Some(moving_window) => is_window(moving_window.root_window_dock_tree, it)
                case None => false
            }
            if moving_it {
                flags |= ImGuiViewportFlags_NoInputs | ImGuiViewportFlags_NoFocusOnAppearing
            }
            else if (it.flags & ImGuiWindowFlags_Modal) != 0 {
                flags &= ~ImGuiViewportFlags_NoFocusOnAppearing
            }
            if !window_can_use_inputs {
                flags |= ImGuiViewportFlags_NoInputs
            }
            if (it.flags & ImGuiWindowFlags_NoFocusOnAppearing) != 0 {
                flags |= ImGuiViewportFlags_NoFocusOnAppearing
            }
        }
        case None => {}
    }

    viewport :: match find_viewport_p_by_id(g, id) {
        case Some(existing) => compute[ptr[mut ImGuiViewportP]] {
            // Always update for main viewport as we are already pulling correct platform pos/size (see #4900)
            prev_pos :: existing.pos
            prev_size :: existing.size
            if !existing.platform_request_move || existing.id == IMGUI_VIEWPORT_DEFAULT_ID {
                existing.pos = pos
            }
            if !existing.platform_request_resize || existing.id == IMGUI_VIEWPORT_DEFAULT_ID {
                existing.size = size
            }
            // Preserve existing flags
            existing.flags = flags | (existing.flags & (ImGuiViewportFlags_IsMinimized | ImGuiViewportFlags_IsFocused))
            if prev_pos.x != existing.pos.x
                || prev_pos.y != existing.pos.y
                || prev_size.x != existing.size.x
                || prev_size.y != existing.size.y {
                update_viewport_platform_monitor(g, existing)
            }
            give existing
        }
        case None => compute[ptr[mut ImGuiViewportP]] {
            // New viewport
            created :: new(ImGuiViewportP)
            created.id = id
            created.idx = cast[i32](g.viewports.count)
            created.pos = pos
            created.last_pos = pos
            created.size = size
            created.last_size = size
            created.flags = flags
            update_viewport_platform_monitor(g, created)
            array_add(&g.viewports, created)
            g.viewport_created_count += 1
            imgui_debug_log_viewport(g, "[viewport] Add Viewport %{08X} '%'\n", id, match window {
                case Some(it) => window_name(it)
                case None => "<NULL>"
            })

            /*
             * We assume the window becomes front-most (even when ImGuiViewportFlags_NoFocusOnAppearing is used).
             * This is useful for our platform z-order heuristic when io.MouseHoveredViewport is not available.
             */
            g.viewport_focused_stamp_count += 1
            created.last_focused_stamp_count = g.viewport_focused_stamp_count

            /*
             * We normally setup for all viewports in NewFrame() but here need to handle the mid-frame creation of a
             * new viewport. We need to extend the fullscreen clip rect so the OverlayDrawList clip is correct for the
             * first frame
             */
            data :: g.draw_list_shared_data
            data.clip_rect_fullscreen.x = min(data.clip_rect_fullscreen.x, created.pos.x)
            data.clip_rect_fullscreen.y = min(data.clip_rect_fullscreen.y, created.pos.y)
            data.clip_rect_fullscreen.z = max(data.clip_rect_fullscreen.z, created.pos.x + created.size.x)
            data.clip_rect_fullscreen.w = max(data.clip_rect_fullscreen.w, created.pos.y + created.size.y)

            /*
             * Store initial DpiScale before the OS platform window creation, based on expected monitor data.
             * This is so we can select an appropriate font size on the first frame of our window lifetime
             */
            created.dpi_scale = viewport_monitor(g, created).dpi_scale
            give created
        }
    }

    viewport.window = window
    viewport.last_frame_active = g.frame_count
    viewport_p_update_work_rect(viewport)
    match window {
        case Some(it) => {
            assert(viewport.id == it.id, "ImGui: a window's viewport has another ID")
        }
        case None => {}
    }

    /*
     * Initialize FramebufferScale for main viewport and new viewports, before UpdatePlatformWindows() ->
     * Platform_GetWindowFramebufferScale() has a chance to run.
     * FIXME: New viewport on monitors with a different scale will run for a frame with wrong scale? (#9502)
     * A workaround could be to cache last known FramebufferScale per monitor, so the heuristic can pull it from
     * monitor.
     */
    if viewport.framebuffer_scale.x <= 0
        || viewport.framebuffer_scale.y <= 0
        || viewport.id == IMGUI_VIEWPORT_DEFAULT_ID {
        viewport.framebuffer_scale = g.io.display_framebuffer_scale
    }

    match window {
        case Some(it) => {
            it.viewport_owned = true
        }
        case None => {}
    }

    return viewport
}

/** DestroyViewport: a viewport taken out of g.viewports, the windows in it left without one, and freed. */
destroy_viewport :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    // Clear references to this viewport in windows (window->ViewportId becomes the master data)
    for window in g.windows {
        if window.viewport != viewport {
            continue
        }
        window.viewport = null
        window.viewport_owned = false
    }
    if g.mouse_last_hovered_viewport == viewport {
        g.mouse_last_hovered_viewport = null
    }

    // Destroy
    imgui_debug_log_viewport(
        g,
        "[viewport] Delete Viewport %{08X} '%'\n",
        viewport.id,
        viewport_get_debug_name(cast[ptr[mut ImGuiViewport]](viewport))
    )
    // In most circumstances the platform window will already be destroyed here.
    destroy_platform_window(g, viewport)
    for listed in g.platform_io.viewports {
        assert(listed != cast[ptr[mut ImGuiViewport]](viewport), "ImGui: destroying a viewport the platform lists")
    }
    idx :: cast[usize](viewport.idx)
    assert(idx < g.viewports.count && g.viewports[idx] == viewport, "ImGui: a viewport's idx isn't its index")
    runtime.array_remove(&g.viewports, idx)
    free_viewport(viewport)
}

/*
 * Upstream's IM_DELETE(viewport) and ~ImGuiViewportP(): the viewport freed with its background and foreground draw
 * lists. The port's own function, as Hemera has no destructors.
 */
/** A viewport freed, with its background and foreground draw lists and its draw data's arrays. */
free_viewport :: fn(viewport : ptr[mut ImGuiViewportP]) {
    for maybe_draw_list in viewport.bg_fg_draw_lists {
        match maybe_draw_list {
            case Some(draw_list) => {
                free_draw_list(draw_list)
                free(draw_list)
            }
            case None => {}
        }
    }
    runtime.array_free(&viewport.draw_data_p.cmd_lists)
    runtime.array_free(&viewport.draw_data_builder.layer_data1)
    free(viewport)
}

// FIXME-VIEWPORT: This is all super messy and ought to be clarified or rewritten.
/**
 * WindowSelectViewport: the viewport a window Begun goes into: the main one, unless viewports are enabled; then its
 * parent's, the one asked for, one of its own, or a host's it merges into. Also whether it may protrude out of its
 * viewport onto the monitor (viewport_allow_platform_monitor_extend).
 */
window_select_viewport :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    flags :: window.flags
    window.viewport_allow_platform_monitor_extend = -1

    // Restore main viewport if multi-viewport is not supported by the backend
    main_viewport :: main_viewport_p(g)
    if (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable) == 0 {
        set_window_viewport(window, main_viewport)
        return void
    }
    window.viewport_owned = false

    // Appearing popups reset their viewport so they can inherit again
    if (flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip)) != 0 && window.appearing {
        window.viewport = null
        window.viewport_id = 0
    }

    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasViewport) == 0 {
        // By default inherit from parent window
        if window.viewport == null {
            match window.parent_window {
                case Some(parent_window) => {
                    if !parent_window.is_fallback_window || parent_window.was_active {
                        window.viewport = parent_window.viewport
                    }
                }
                case None => {}
            }
        }

        /*
         * Attempt to restore saved viewport id (= window that hasn't been activated yet), try to restore the viewport
         * based on saved 'window->ViewportPos' restored from .ini file
         */
        if window.viewport == null && window.viewport_id != 0 {
            window.viewport = find_viewport_p_by_id(g, window.viewport_id)
            if window.viewport == null && window.viewport_pos.x != FLT_MAX && window.viewport_pos.y != FLT_MAX {
                window.viewport = add_update_viewport(
                    g,
                    window,
                    window.id,
                    window.viewport_pos,
                    window.size,
                    ImGuiViewportFlags_None
                )
            }
        }
    }

    // The window's dock node's host window's viewport, which two of the cases below read
    dock_node_host_viewport : ptr[mut ImGuiViewportP]? = null
    match window.dock_node {
        case Some(dock_node) => {
            match dock_node.host_window {
                case Some(host_window) => {
                    dock_node_host_viewport = host_window.viewport
                }
                case None => {}
            }
        }
        case None => {}
    }
    moving_this_window :: match g.moving_window {
        case Some(moving_window) => moving_window.root_window_dock_tree == window
        case None => false
    }

    lock_viewport := false
    if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasViewport) != 0 {
        // Code explicitly requests a viewport
        window.viewport = find_viewport_p_by_id(g, g.next_window_data.viewport_id)
        // Store ID even if Viewport isn't resolved yet.
        window.viewport_id = g.next_window_data.viewport_id
        match window.viewport {
            case Some(viewport) => {
                if (window.flags & ImGuiWindowFlags_DockNodeHost) != 0 && viewport.window != null {
                    viewport.window = window
                    // Overwrite ID (always owned by node)
                    window.viewport_id = window.id
                    viewport.id = window.id
                }
            }
            case None => {}
        }
        lock_viewport = true
    }
    else if (flags & ImGuiWindowFlags_ChildWindow) != 0 || (flags & ImGuiWindowFlags_ChildMenu) != 0 {
        // Always inherit viewport from parent window
        parent_window :: window_must(window.parent_window)
        match window.dock_node {
            case Some(dock_node) => {
                match dock_node.host_window {
                    case Some(host_window) => {
                        assert(
                            host_window.viewport == parent_window.viewport,
                            "ImGui: a docked child window's host is in another viewport than its parent"
                        )
                    }
                    case None => {}
                }
            }
            case None => {}
        }
        window.viewport = parent_window.viewport
    }
    else if dock_node_host_viewport != null {
        /*
         * This covers the "always inherit viewport from parent window" case for when a window reattaches to a node
         * that was just created mid-frame
         */
        window.viewport = dock_node_host_viewport
    }
    else if (flags & ImGuiWindowFlags_Tooltip) != 0 {
        window.viewport = g.mouse_viewport
    }
    else if get_window_always_want_own_viewport(g, window) {
        window.viewport = add_update_viewport(g, window, window.id, window.pos, window.size, ImGuiViewportFlags_None)
    }
    else if moving_this_window && is_mouse_pos_valid(g) {
        owns_its_viewport :: match window.viewport {
            case Some(viewport) => is_window(viewport.window, window)
            case None => false
        }
        if owns_its_viewport {
            window.viewport = add_update_viewport(
                g,
                window,
                window.id,
                window.pos,
                window.size,
                ImGuiViewportFlags_None
            )
        }
    }
    else {
        /*
         * Merge into host viewport?
         * We cannot test window->ViewportOwned as it is set lower in the function.
         * Testing (g.ActiveId == 0 || g.ActiveIdAllowOverlap) to avoid merging during a short-term widget
         * interaction. Main intent was to avoid during resize (see #4212)
         */
        try_to_merge_into_host_viewport :: match window.viewport {
            case Some(viewport) => is_window(viewport.window, window) && (g.active_id == 0 || g.active_id_allow_overlap)
            case None => false
        }
        if try_to_merge_into_host_viewport {
            _ = update_try_merge_window_into_host_viewports(g, window)
        }
    }

    // Fallback: merge in default viewport if z-order matches, otherwise create a new viewport
    if window.viewport == null {
        if !update_try_merge_window_into_host_viewport(g, window, main_viewport) {
            window.viewport = add_update_viewport(
                g,
                window,
                window.id,
                window.pos,
                window.size,
                ImGuiViewportFlags_None
            )
        }
    }

    // Mark window as allowed to protrude outside of its viewport and into the current monitor
    if !lock_viewport {
        // The viewport another window owns, which this one is in
        other_window_viewport : ptr[mut ImGuiViewportP]? = null
        match window.viewport {
            case Some(viewport) => {
                match viewport.window {
                    case Some(owner) => {
                        if owner != window {
                            other_window_viewport = viewport
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }

        if (flags & (ImGuiWindowFlags_Tooltip | ImGuiWindowFlags_Popup)) != 0 {
            /*
             * We need to take account of the possibility that mouse may become invalid.
             * Popups/Tooltip always set ViewportAllowPlatformMonitorExtend so GetWindowAllowedExtentRect() will return
             * full monitor bounds.
             */
            mouse_ref := if (flags & ImGuiWindowFlags_Tooltip) != 0 {
                g.io.mouse_pos
            }
            else {
                // Bounds: a popup being Begun is on the popup stack, which the checks can't see
                assert(g.begin_popup_stack.count > 0, "ImGui: a popup Begun outside begin_popup_stack")
                g.begin_popup_stack[g.begin_popup_stack.count - 1].open_mouse_pos
            }
            use_mouse_ref :: !g.nav_cursor_visible || !g.nav_highlight_item_under_nav || g.nav_window == null
            mouse_valid :: is_mouse_pos_valid(g, &mouse_ref)
            if (window.appearing || (flags & (ImGuiWindowFlags_Tooltip | ImGuiWindowFlags_ChildMenu)) != 0)
                && (!use_mouse_ref || mouse_valid) {
                window.viewport_allow_platform_monitor_extend = find_platform_monitor_for_pos(
                    g,
                    if use_mouse_ref && mouse_valid { mouse_ref } else { nav_calc_preferred_ref_pos(g, window.flags) }
                )
            }
            else {
                window.viewport_allow_platform_monitor_extend = cast[i32](window_must_viewport(window).platform_monitor)
            }
        }
        else if other_window_viewport != null
            && (flags & ImGuiWindowFlags_ChildWindow) == 0
            && window.dock_node == null {
            viewport :: other_window_viewport or_else intrinsics.trap()
            /*
             * When called from Begin() we don't have access to a proper version of the Hidden flag yet, so we
             * replicate this code.
             */
            will_be_visible :: if window.dock_is_active && !window.dock_tab_is_visible { false } else { true }
            if (window.flags & ImGuiWindowFlags_DockNodeHost) != 0
                && viewport.last_frame_active < g.frame_count
                && will_be_visible {
                // Steal/transfer ownership
                imgui_debug_log_viewport(
                    g,
                    "[viewport] Window '%' steal Viewport %{08X} from Window '%'\n",
                    window_name(window),
                    viewport.id,
                    viewport_get_debug_name(cast[ptr[mut ImGuiViewport]](viewport))
                )
                viewport.window = window
                viewport.id = window.id
                viewport.last_name_hash = 0
            }
            else if !update_try_merge_window_into_host_viewports(g, window) {
                /*
                 * Merge?
                 * New viewport
                 */
                window.viewport = add_update_viewport(
                    g,
                    window,
                    window.id,
                    window.pos,
                    window.size,
                    ImGuiViewportFlags_NoFocusOnAppearing
                )
            }
        }
        else if window.viewport_allow_platform_monitor_extend < 0 && (flags & ImGuiWindowFlags_ChildWindow) == 0 {
            /*
             * Regular (non-child, non-popup) windows by default are also allowed to protrude
             * Child windows are kept contained within their parent.
             */
            window.viewport_allow_platform_monitor_extend = cast[i32](window_must_viewport(window).platform_monitor)
        }
    }

    // Update flags
    viewport :: window_must_viewport(window)
    window.viewport_owned = is_window(viewport.window, window)
    window.viewport_id = viewport.id

    /*
     * If the OS window has a title bar, hide our imgui title bar
     * if (window->ViewportOwned && !(window->Viewport->Flags & ImGuiViewportFlags_NoDecoration))
     *    window->Flags |= ImGuiWindowFlags_NoTitleBar;
     */
}

/**
 * WindowSyncOwnedViewport: a window and the viewport it owns kept at one place and size (from the platform window when
 * the OS moved or resized it, else from the window), and the viewport's flags and parent set from the window's.
 *
 * @param window A window that owns its viewport.
 * @param parent_window_in_stack The window Begin was called inside, a popup's parent viewport; null at the top level.
 */
window_sync_owned_viewport :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    parent_window_in_stack : ptr[mut ImGuiWindow]?
) {
    viewport :: window_must_viewport(window)
    viewport_rect_changed := false

    /*
     * Synchronize window --> viewport in most situations
     * Synchronize viewport -> window in case the platform window has been moved or resized from the OS/WM
     * Upstream compares with memcmp, which tells -0 from 0 (and two NaNs apart); != doesn't, which changes nothing
     * here: a window's position is never -0 by the arithmetic that sets it, and either way the two are equal after.
     */
    if viewport.platform_request_move {
        window.pos = viewport.pos
        mark_ini_settings_dirty(g, window)
    }
    else if viewport.pos.x != window.pos.x || viewport.pos.y != window.pos.y {
        viewport_rect_changed = true
        viewport.pos = window.pos
    }

    if viewport.platform_request_resize {
        window.size = viewport.size
        window.size_full.x = viewport.size.x
        if !window.collapsed {
            window.size_full.y = viewport.size.y
        }
        mark_ini_settings_dirty(g, window)
    }
    else if viewport.size.x != window.size.x || viewport.size.y != window.size.y {
        viewport_rect_changed = true
        viewport.size = window.size
    }
    viewport_p_update_work_rect(viewport)

    /*
     * The viewport may have changed monitor since the global update in UpdateViewportsNewFrame()
     * Either a SetNextWindowPos() call in the current frame or a SetWindowPos() call in the previous frame may have
     * this effect.
     */
    if viewport_rect_changed {
        update_viewport_platform_monitor(g, viewport)
    }

    // Update common viewport flags
    viewport_flags_to_clear :: ImGuiViewportFlags_TopMost
        | ImGuiViewportFlags_NoTaskBarIcon
        | ImGuiViewportFlags_NoDecoration
        | ImGuiViewportFlags_NoRendererClear
    viewport_flags := viewport.flags & ~viewport_flags_to_clear
    window_flags :: window.flags
    is_modal :: (window_flags & ImGuiWindowFlags_Modal) != 0
    is_short_lived_floating_window :: (window_flags
        & (ImGuiWindowFlags_ChildMenu | ImGuiWindowFlags_Tooltip | ImGuiWindowFlags_Popup))
        != 0
    if (window_flags & ImGuiWindowFlags_Tooltip) != 0 {
        viewport_flags |= ImGuiViewportFlags_TopMost
    }
    if (g.io.config_viewports_no_task_bar_icon || is_short_lived_floating_window) && !is_modal {
        viewport_flags |= ImGuiViewportFlags_NoTaskBarIcon
    }
    if g.io.config_viewports_no_decoration || is_short_lived_floating_window {
        viewport_flags |= ImGuiViewportFlags_NoDecoration
    }

    /*
     * Not correct to set modal as topmost because:
     * - Because other popups can be stacked above a modal (e.g. combo box in a modal)
     * - ImGuiViewportFlags_TopMost is currently handled differently in backends: in Win32 it is "appear top most"
     *   whereas in GLFW and SDL it is "stay topmost"
     * if (flags & ImGuiWindowFlags_Modal)
     *    viewport_flags |= ImGuiViewportFlags_TopMost;
     */

    /*
     * For popups and menus that may be protruding out of their parent viewport, we enable _NoFocusOnClick so that
     * clicking on them won't steal the OS focus away from their parent window (which may be reflected in the OS title
     * bar decoration). Setting _NoFocusOnClick would technically prevent us from bringing back to front in case they
     * are being covered by an OS window from a different app, but it shouldn't be much of a problem considering those
     * are already popups that are closed when clicking elsewhere.
     */
    if is_short_lived_floating_window && !is_modal {
        viewport_flags |= ImGuiViewportFlags_NoFocusOnAppearing | ImGuiViewportFlags_NoFocusOnClick
    }

    // We can overwrite viewport flags using ImGuiWindowClass (advanced users)
    if window.window_class.viewport_flags_override_set != 0 {
        viewport_flags |= window.window_class.viewport_flags_override_set
    }
    if window.window_class.viewport_flags_override_clear != 0 {
        viewport_flags &= ~window.window_class.viewport_flags_override_clear
    }

    /*
     * We can also tell the backend that clearing the platform window won't be necessary,
     * as our window background is filling the viewport and we have disabled BgAlpha.
     * FIXME: Work on support for per-viewport transparency (#2766)
     */
    if (window_flags & ImGuiWindowFlags_NoBackground) == 0 {
        viewport_flags |= ImGuiViewportFlags_NoRendererClear
    }

    viewport.flags = viewport_flags

    viewport.platform_icon_data = window.window_class.platform_icon_data

    /*
     * Update parent viewport ID
     * (the !IsFallbackWindow test mimics the one done in WindowSelectViewport())
     */
    parent_in_stack_usable :: match parent_window_in_stack {
        case Some(parent) => !parent.is_fallback_window || parent.was_active
        case None => false
    }
    if window.window_class.parent_viewport_id != cast[ImGuiID](-1) {
        old_parent_viewport_id :: viewport.parent_viewport_id
        viewport.parent_viewport_id = window.window_class.parent_viewport_id
        if viewport.parent_viewport_id != old_parent_viewport_id {
            viewport.parent_viewport = find_viewport_by_id(g, viewport.parent_viewport_id)
        }
    }
    else if (window_flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip)) != 0 && parent_in_stack_usable {
        parent_viewport :: window_must_viewport(window_must(parent_window_in_stack))
        viewport.parent_viewport = cast[ptr[mut ImGuiViewport]](parent_viewport)
        viewport.parent_viewport_id = parent_viewport.id
    }
    else {
        viewport.parent_viewport = if g.io.config_viewports_no_default_parent { null } else { get_main_viewport(g) }
        viewport.parent_viewport_id = if g.io.config_viewports_no_default_parent {
            0
        }
        else {
            IMGUI_VIEWPORT_DEFAULT_ID
        }
    }
}

/*
 * Called by user at the end of the main loop, after EndFrame()
 * This will handle the creation/update of all OS windows via functions defined in the ImGuiPlatformIO api.
 */
/**
 * UpdatePlatformWindows: the platform windows made, moved, resized, retitled and destroyed to match the viewports,
 * through g.platform_io's handlers; nothing unless ImGuiConfigFlags_ViewportsEnable is set. Called once a frame,
 * after render (or end_frame), and before the next new_frame.
 */
update_platform_windows :: fn(g : ptr[mut ImGuiContext]) {
    assert(
        g.frame_count_ended == g.frame_count,
        "Forgot to call Render() or EndFrame() before UpdatePlatformWindows()?"
    )
    assert(g.frame_count_platform_ended < g.frame_count, "ImGui: update_platform_windows called twice in a frame")
    g.frame_count_platform_ended = g.frame_count
    if (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable) == 0 {
        return void
    }

    /*
     * Create/resize/destroy platform windows to match each active viewport.
     * Skip the main viewport (index 0), which is always fully handled by the application!
     */
    platform_io :: &g.platform_io
    for viewport, i in g.viewports {
        if i == 0 {
            continue
        }
        public :: cast[ptr[mut ImGuiViewport]](viewport)

        /*
         * Destroy platform window if the viewport hasn't been submitted or if it is hosting a hidden window
         * (the implicit/fallback Debug##Default window will be registering its viewport then be disabled, causing a
         * dummy DestroyPlatformWindow to be made each frame)
         */
        // Upstream's local is destroy_platform_window, which here would hide the function of that name
        should_destroy_platform_window := false
        should_destroy_platform_window = should_destroy_platform_window
            || viewport.last_frame_active < g.frame_count - 1
        match viewport.window {
            case Some(window) => {
                should_destroy_platform_window = should_destroy_platform_window || !is_window_active_and_visible(window)
            }
            case None => {}
        }
        if should_destroy_platform_window {
            destroy_platform_window(g, viewport)
            continue
        }

        // New windows that appear directly in a new viewport won't always have a size on their first frame
        if viewport.last_frame_active < g.frame_count || viewport.size.x <= 0 || viewport.size.y <= 0 {
            continue
        }

        // Create window
        is_new_platform_window :: viewport.platform_window_created == false
        if is_new_platform_window {
            imgui_debug_log_viewport(
                g,
                "[viewport] Create Platform Window %{08X} '%'\n",
                viewport.id,
                viewport_get_debug_name(public)
            )
            match platform_io.platform_create_window {
                case Some(create_window) => create_window(g, public)
                case None => assert(false, "ImGui: viewports are enabled without platform_io.platform_create_window")
            }
            match platform_io.renderer_create_window {
                case Some(renderer_create_window) => renderer_create_window(g, public)
                case None => {}
            }
            g.platform_windows_created_count += 1
            viewport.last_name_hash = 0
            /*
             * By clearing those we'll enforce a call to Platform_SetWindowPos/Size below, before Platform_ShowWindow
             * (FIXME: Is that necessary?)
             */
            viewport.last_platform_pos = f32.[FLT_MAX, FLT_MAX]
            viewport.last_platform_size = f32.[FLT_MAX, FLT_MAX]
            // We don't need to call Renderer_SetWindowSize() as it is expected Renderer_CreateWindow() already did it.
            viewport.last_renderer_size = viewport.size
            viewport.platform_window_created = true
        }

        // Apply Position and Size (from ImGui to Platform/Renderer backends)
        if (viewport.last_platform_pos.x != viewport.pos.x || viewport.last_platform_pos.y != viewport.pos.y)
            && !viewport.platform_request_move {
            match platform_io.platform_set_window_pos {
                case Some(set_window_pos) => set_window_pos(g, public, viewport.pos)
                case None => assert(false, "ImGui: viewports are enabled without platform_io.platform_set_window_pos")
            }
        }
        if (viewport.last_platform_size.x != viewport.size.x || viewport.last_platform_size.y != viewport.size.y)
            && !viewport.platform_request_resize {
            match platform_io.platform_set_window_size {
                case Some(set_window_size) => set_window_size(g, public, viewport.size)
                case None => assert(false, "ImGui: viewports are enabled without platform_io.platform_set_window_size")
            }
        }
        if viewport.last_renderer_size.x != viewport.size.x || viewport.last_renderer_size.y != viewport.size.y {
            match platform_io.renderer_set_window_size {
                case Some(renderer_set_window_size) => renderer_set_window_size(g, public, viewport.size)
                case None => {}
            }
        }
        viewport.last_platform_pos = viewport.pos
        viewport.last_platform_size = viewport.size
        viewport.last_renderer_size = viewport.size

        // Update title bar (if it changed)
        window_for_title : ptr[mut ImGuiWindow]? = null
        match viewport.window {
            case Some(window) => {
                window_for_title = get_window_for_title_display(window)
            }
            case None => {}
        }
        match window_for_title {
            case Some(title_window) => {
                title_bytes :: string_bytes(window_name(title_window))
                title :: string_of_bytes(title_bytes[0..<find_rendered_text_end(title_bytes)])
                title_hash :: im_hash_str(title, 0)
                if viewport.last_name_hash != title_hash {
                    // Upstream cuts the name's buffer short with a 0 to pass it; the title here is a slice of it
                    match platform_io.platform_set_window_title {
                        case Some(set_window_title) => set_window_title(g, public, title)
                        case None => {
                            assert(false, "ImGui: viewports are enabled without platform_io.platform_set_window_title")
                        }
                    }
                    viewport.last_name_hash = title_hash
                }
            }
            case None => {}
        }

        // Update alpha (if it changed)
        if viewport.last_alpha != viewport.alpha {
            match platform_io.platform_set_window_alpha {
                case Some(set_window_alpha) => set_window_alpha(g, public, viewport.alpha)
                case None => {}
            }
        }
        viewport.last_alpha = viewport.alpha

        /*
         * Optional, general purpose call to allow the backend to perform general book-keeping even if things haven't
         * changed.
         */
        match platform_io.platform_update_window {
            case Some(update_window) => update_window(g, public)
            case None => {}
        }

        if is_new_platform_window {
            /*
             * On startup ensure new platform windows don't steal focus (give it a few frames, as nested contents may
             * lead to viewport being created a few frames late)
             */
            if g.frame_count < 3 {
                viewport.flags |= ImGuiViewportFlags_NoFocusOnAppearing
            }

            // Show window
            match platform_io.platform_show_window {
                case Some(show_window) => show_window(g, public)
                case None => assert(false, "ImGui: viewports are enabled without platform_io.platform_show_window")
            }
        }

        // Clear request flags
        viewport_p_clear_request_flags(viewport)
    }
}

/*
 * This is a default/basic function for performing the rendering/swap of multiple Platform Windows.
 * Custom renderers may prefer to not call this function at all, and instead iterate the publicly exposed platform data
 * and handle rendering/sync themselves. The Render/Swap functions stored in ImGuiPlatformIO are merely here to allow
 * for this helper to exist, but you can do it yourself:
 *
 *    ImGuiPlatformIO& platform_io = ImGui::GetPlatformIO();
 *    for (int i = 1; i < platform_io.Viewports.Size; i++)
 *        if ((platform_io.Viewports[i]->Flags & ImGuiViewportFlags_Minimized) == 0)
 *            MyRenderFunction(platform_io.Viewports[i], my_args);
 *    for (int i = 1; i < platform_io.Viewports.Size; i++)
 *        if ((platform_io.Viewports[i]->Flags & ImGuiViewportFlags_Minimized) == 0)
 *            MySwapBufferFunction(platform_io.Viewports[i], my_args);
 */
/**
 * RenderPlatformWindowsDefault: each platform window but the main one rendered, then each swapped, through
 * g.platform_io's render and swap handlers; minimized ones skipped.
 *
 * @param platform_render_arg Passed on to the platform's render and swap handlers; null for none.
 * @param renderer_render_arg Passed on to the renderer's; null for none.
 */
render_platform_windows_default :: fn(
    g : ptr[mut ImGuiContext],
    platform_render_arg : rawptr = null,
    renderer_render_arg : rawptr = null
) {
    // Skip the main viewport (index 0), which is always fully handled by the application!
    platform_io :: &g.platform_io
    for viewport, i in platform_io.viewports {
        if i == 0 || (viewport.flags & ImGuiViewportFlags_IsMinimized) != 0 {
            continue
        }
        match platform_io.platform_render_window {
            case Some(render_window) => render_window(g, viewport, platform_render_arg)
            case None => {}
        }
        match platform_io.renderer_render_window {
            case Some(render_window) => render_window(g, viewport, renderer_render_arg)
            case None => {}
        }
    }
    for viewport, i in platform_io.viewports {
        if i == 0 || (viewport.flags & ImGuiViewportFlags_IsMinimized) != 0 {
            continue
        }
        match platform_io.platform_swap_buffers {
            case Some(swap_buffers) => swap_buffers(g, viewport, platform_render_arg)
            case None => {}
        }
        match platform_io.renderer_swap_buffers {
            case Some(swap_buffers) => swap_buffers(g, viewport, renderer_render_arg)
            case None => {}
        }
    }
}

/** FindPlatformMonitorForPos: the index in platform_io.monitors of the monitor a point is on; -1 when none. */
find_platform_monitor_for_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2) -> i32 {
    for &monitor, monitor_n in g.platform_io.monitors {
        if rect_contains(ImRect.{monitor.main_pos, monitor.main_pos + monitor.main_size}, pos) {
            return cast[i32](monitor_n)
        }
    }
    return -1
}

/*
 * Search for the monitor with the largest intersection area with the given rectangle
 * We generally try to avoid searching loops but the monitor count should be very small here
 * FIXME-OPT: We could test the last monitor used for that viewport first, and early
 */
/**
 * FindPlatformMonitorForRect: the index in platform_io.monitors of the monitor most of a rectangle is on; -1 when
 * there are no monitors, 0 when it's on none.
 */
find_platform_monitor_for_rect :: fn(g : ptr[mut ImGuiContext], rect : ImRect) -> i32 {
    monitor_count :: cast[i32](g.platform_io.monitors.count)
    if monitor_count <= 1 {
        return monitor_count - 1
    }

    /*
     * Use a minimum threshold of 1.0f so a zero-sized rect won't false positive, and will still find the correct
     * monitor given its position. This is necessary for tooltips which always resize down to zero at first.
     */
    surface_threshold :: max(rect_get_width(&rect) * rect_get_height(&rect) * 0.5, cast[f32](1.0))
    // Default to the first monitor as fallback
    best_monitor_n : i32 = 0
    best_monitor_surface : f32 = 0.001

    for &monitor, monitor_n in g.platform_io.monitors {
        if best_monitor_surface >= surface_threshold {
            break
        }
        monitor_rect :: ImRect.{monitor.main_pos, monitor.main_pos + monitor.main_size}
        if rect_contains_rect(&monitor_rect, rect) {
            return cast[i32](monitor_n)
        }
        overlapping_rect := rect
        rect_clip_with_full(&overlapping_rect, monitor_rect)
        overlapping_surface :: rect_get_width(&overlapping_rect) * rect_get_height(&overlapping_rect)
        if overlapping_surface < best_monitor_surface {
            continue
        }
        best_monitor_surface = overlapping_surface
        best_monitor_n = cast[i32](monitor_n)
    }
    return best_monitor_n
}

/*
 * Update monitor from viewport rectangle (we'll use this info to clamp windows and save windows lost in a removed
 * monitor)
 */
/** UpdateViewportPlatformMonitor: the monitor a viewport is mostly on, its platform_monitor. */
update_viewport_platform_monitor :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    viewport.platform_monitor = cast[i16](find_platform_monitor_for_rect(g, viewport_p_get_main_rect(viewport)))
}

// Return value is always != NULL, but don't hold on to it across frames.
/** GetViewportPlatformMonitor: the monitor a viewport is on, or the fallback one; never null, not to be kept. */
get_viewport_platform_monitor :: fn(
    g : ptr[mut ImGuiContext],
    viewport_p : ptr[mut ImGuiViewport]
) -> ptr[ImGuiPlatformMonitor] {
    return viewport_monitor(g, cast[ptr[mut ImGuiViewportP]](viewport_p))
}

/**
 * GetViewportPlatformMonitor, for a viewport's own type and with a result that's never null.
 *
 * @return The monitor the viewport is on, or the fallback one; in g until the monitors change, so not to be kept.
 */
viewport_monitor :: fn(g : ptr[mut ImGuiContext], viewport : ptr[ImGuiViewportP]) -> ptr[ImGuiPlatformMonitor] {
    monitor_idx :: viewport.platform_monitor
    if monitor_idx >= 0 && cast[usize](monitor_idx) < g.platform_io.monitors.count {
        return &g.platform_io.monitors[cast[usize](monitor_idx)]
    }
    return &g.fallback_monitor
}

/** DestroyPlatformWindow: the backends told to destroy a viewport's OS window, when it has one. */
destroy_platform_window :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    public :: cast[ptr[mut ImGuiViewport]](viewport)
    if viewport.platform_window_created {
        imgui_debug_log_viewport(
            g,
            "[viewport] Destroy Platform Window %{08X} '%'\n",
            viewport.id,
            viewport_get_debug_name(public)
        )
        match g.platform_io.renderer_destroy_window {
            case Some(renderer_destroy_window) => {
                renderer_destroy_window(g, public)
            }
            case None => {}
        }
        match g.platform_io.platform_destroy_window {
            case Some(platform_destroy_window) => {
                platform_destroy_window(g, public)
            }
            case None => {}
        }
        assert(
            viewport.renderer_user_data == null && viewport.platform_user_data == null,
            "ImGui: a backend kept its data in a viewport whose window it destroyed"
        )

        /*
         * Don't clear PlatformWindowCreated for the main viewport, as we initially set that up to true in Initialize()
         * The better way may be to leave it to the backend to set this flag all-together, and make the flag public.
         */
        if viewport.id != IMGUI_VIEWPORT_DEFAULT_ID {
            viewport.platform_window_created = false
        }
    }
    else {
        assert(
            viewport.renderer_user_data == null
                && viewport.platform_user_data == null
                && viewport.platform_handle == null,
            "ImGui: a viewport without a platform window has a backend's data"
        )
    }
    viewport.renderer_user_data = null
    viewport.platform_user_data = null
    viewport.platform_handle = null
    viewport_p_clear_request_flags(viewport)
}

/*
 * We call the destroy window on every viewport (including the main viewport, index 0) to give a chance to the backend
 * to clear any data they may have stored in e.g. PlatformUserData, RendererUserData.
 * It is convenient for the platform backend code to store something in the main viewport, in order for e.g. the mouse
 * handling code to operate in a consistent manner.
 * It is expected that the backend can handle calls to Renderer_DestroyWindow/Platform_DestroyWindow without
 * crashing if it doesn't have data stored.
 */
/** DestroyPlatformWindows: every viewport's OS window destroyed, the main one's too. */
destroy_platform_windows :: fn(g : ptr[mut ImGuiContext]) {
    for viewport in g.viewports {
        destroy_platform_window(g, viewport)
    }
}
