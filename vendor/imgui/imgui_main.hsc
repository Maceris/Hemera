package imgui

import runtime from "base:runtime"
import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MAIN CODE (most of the code! lots of stuff, needs tidying up!)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_MAIN_PORTED :: false

// [SECTION] MAIN CODE (most of the code! lots of stuff, needs tidying up!)

set_current_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("SetCurrentWindow isn't ported")
}

gc_compact_transient_misc_buffers :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("GcCompactTransientMiscBuffers isn't ported")
}

/*
 * Free up/compact internal window buffers, we can use this when a window becomes unused.
 * Not freed:
 * - ImGuiWindow, ImGuiWindowSettings, Name, StateStorage, ColumnsStorage (may hold useful data)
 * This should have no noticeable visual effect. When the window reappear however, expect new allocation/buffer
 * growth/copy cost. FIXME: Consider exposing of elaborating GC policy, e.g. being able to trim excessive ImDrawList
 * gaps. (#9303)
 */
gc_compact_transient_window_buffers :: fn(window : ptr[mut ImGuiWindow]) {
    not_ported("GcCompactTransientWindowBuffers isn't ported")
}

gc_awake_transient_window_buffers :: fn(window : ptr[mut ImGuiWindow]) {
    not_ported("GcAwakeTransientWindowBuffers isn't ported")
}

/** SetActiveID. */
set_active_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, window #escaping : ptr[mut ImGuiWindow]?) {
    g.active_id = id
    g.active_id_window = window
    if id != 0 {
        g.active_id_is_alive = id
    }
}

/** ClearActiveID. */
clear_active_id :: fn(g : ptr[mut ImGuiContext]) {
    set_active_id(g, 0, null)
}

set_hovered_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("SetHoveredID isn't ported")
}

get_hovered_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    not_ported("GetHoveredID isn't ported")
}

mark_item_edited :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("MarkItemEdited isn't ported")
}

is_window_content_hoverable :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    flags : ImGuiHoveredFlags
) -> bool {
    not_ported("IsWindowContentHoverable isn't ported")
}

calc_delay_from_hovered_flags :: fn(g : ptr[mut ImGuiContext], flags : ImGuiHoveredFlags) -> f32 {
    not_ported("CalcDelayFromHoveredFlags isn't ported")
}

apply_hover_flags_for_tooltip :: fn(
    user_flags : ImGuiHoveredFlags,
    shared_flags : ImGuiHoveredFlags
) -> ImGuiHoveredFlags {
    not_ported("ApplyHoverFlagsForTooltip isn't ported")
}

/*
 * This is roughly matching the behavior of internal-facing ItemHoverable()
 * - we allow hovering to be true when ActiveId==window->MoveID, so that clicking on non-interactive items such as a
 *   Text() item still returns true with IsItemHovered()
 * - this should work even for non-interactive items that have no ID, so we cannot use LastItemId
 */
is_item_hovered :: fn(g : ptr[mut ImGuiContext], flags : ImGuiHoveredFlags) -> bool {
    not_ported("IsItemHovered isn't ported")
}

/*
 * Internal facing ItemHoverable() used when submitting widgets. THIS IS A SUBMISSION NOT A HOVER CHECK.
 * Returns whether the item was hovered, logic differs slightly from IsItemHovered().
 * (this does not rely on LastItemData it can be called from a ButtonBehavior() call not following an ItemAdd() call)
 * FIXME-LEGACY: the 'ImGuiItemFlags item_flags' parameter was added on 2023-06-28.
 * If you used this in your legacy/custom widgets code:
 * - Commonly: if your ItemHoverable() call comes after an ItemAdd() call: pass 'item_flags = g.LastItemData.ItemFlags'.
 * - Rare: otherwise you may pass 'item_flags = 0' (ImGuiItemFlags_None) unless you want to benefit from special
 *   behavior handled by ItemHoverable.
 */
/** ItemHoverable: whether the mouse is over an item and nothing else has it; sets the hovered ID when so. */
item_hoverable :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    window :: get_current_window(g)
    if !is_window(g.hovered_window, window) {
        return false
    }
    if !is_mouse_hovering_rect(g, bb.min, bb.max) {
        return false
    }
    if g.hovered_id != 0 && g.hovered_id != id {
        return false
    }
    if g.active_id != 0 && g.active_id != id {
        return false
    }
    if id != 0 {
        g.hovered_id = id
    }
    return true
}

/*
 * FIXME: This is inlined/duplicated in ItemAdd()
 * FIXME: The id != 0 path is not used by our codebase, may get rid of it?
 */
is_clipped_ex :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    not_ported("IsClippedEx isn't ported")
}

/*
 * This is also inlined in ItemAdd()
 * Note: if ImGuiItemStatusFlags_HasDisplayRect is set, user needs to set g.LastItemData.DisplayRect.
 */
set_last_item_data :: fn(
    g : ptr[mut ImGuiContext],
    item_id : ImGuiID,
    item_flags : ImGuiItemFlags,
    status_flags : ImGuiItemStatusFlags,
    item_rect : ImRect
) {
    not_ported("SetLastItemData isn't ported")
}

set_last_item_data_for_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], rect : ImRect) {
    not_ported("SetLastItemDataForWindow isn't ported")
}

set_last_item_data_for_child_window_item :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    rect : ImRect
) {
    not_ported("SetLastItemDataForChildWindowItem isn't ported")
}

calc_wrap_width_for_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, wrap_pos_x : f32) -> f32 {
    not_ported("CalcWrapWidthForPos isn't ported")
}

// IM_ALLOC() == ImGui::MemAlloc()
mem_alloc :: fn(g : ptr[mut ImGuiContext], size : usize) -> rawptr {
    not_ported("MemAlloc isn't ported")
}

// IM_FREE() == ImGui::MemFree()
mem_free :: fn(g : ptr[mut ImGuiContext], ptr : rawptr) {
    not_ported("MemFree isn't ported")
}

demo_marker :: fn(g : ptr[mut ImGuiContext], file : string, line : i32, section : string) {
    not_ported("DemoMarker isn't ported")
}

/*
 * We record the number of allocation in recent frames, as a way to audit/sanitize our guiding principles of "no
 * allocations on idle/repeating frames"
 */
debug_alloc_hook :: fn(info : ptr[mut ImGuiDebugAllocInfo], frame_count : i32, ptr : rawptr, size : usize) {
    not_ported("DebugAllocHook isn't ported")
}

// A conformant backend should return NULL on failure (e.g. clipboard data is not text).
get_clipboard_text :: fn(g : ptr[mut ImGuiContext]) -> string {
    not_ported("GetClipboardText isn't ported")
}

set_clipboard_text :: fn(g : ptr[mut ImGuiContext], text : string) {
    not_ported("SetClipboardText isn't ported")
}

get_version :: fn() -> string {
    not_ported("GetVersion isn't ported")
}

// This variant exists to facilitate backends experimenting with multi-threaded parallel context. (#8069, #6293, #5856)
get_io :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiIO] {
    not_ported("GetIO isn't ported")
}

// This variant exists to facilitate backends experimenting with multi-threaded parallel context. (#8069, #6293, #5856)
get_platform_io :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiPlatformIO] {
    not_ported("GetPlatformIO isn't ported")
}

// Pass this to your backend rendering function! Valid after Render() and until the next call to NewFrame()
get_draw_data :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImDrawData]? {
    not_ported("GetDrawData isn't ported")
}

get_time :: fn(g : ptr[mut ImGuiContext]) -> f64 {
    not_ported("GetTime isn't ported")
}

get_frame_count :: fn(g : ptr[mut ImGuiContext]) -> i32 {
    not_ported("GetFrameCount isn't ported")
}

get_viewport_bg_fg_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewportP],
    drawlist_no : usize,
    drawlist_name : string
) -> ptr[mut ImDrawList]? {
    not_ported("GetViewportBgFgDrawList isn't ported")
}

get_background_draw_list :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) -> ptr[mut ImDrawList]? {
    not_ported("GetBackgroundDrawList isn't ported")
}

get_foreground_draw_list :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) -> ptr[mut ImDrawList]? {
    not_ported("GetForegroundDrawList isn't ported")
}

get_draw_list_shared_data :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImDrawListSharedData]? {
    not_ported("GetDrawListSharedData isn't ported")
}

start_mouse_moving_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("StartMouseMovingWindow isn't ported")
}

/*
 * We use 'undock == false' when dragging from title bar to allow moving groups of floating nodes without undocking
 * them.
 */
start_mouse_moving_window_or_node :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    node : ptr[mut ImGuiDockNode],
    undock : bool
) {
    not_ported("StartMouseMovingWindowOrNode isn't ported")
}

/*
 * This is not 100% symmetric with StartMouseMovingWindow().
 * We do NOT clear ActiveID, because:
 * - It would lead to rather confusing recursive code paths. Caller can call ClearActiveID() if desired.
 * - Some code intentionally cancel moving but keep the ActiveID to lock inputs (e.g. code path taken when clicking a
 *   disabled item).
 */
stop_mouse_moving_window :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("StopMouseMovingWindow isn't ported")
}

/*
 * Handle mouse moving window
 * Note: moving window with the navigation keys (Square + d-pad / Ctrl+Tab + Arrows) are processed in
 * NavUpdateWindowing() FIXME: We don't have strong guarantee that g.MovingWindow stay synced with g.ActiveId ==
 * g.MovingWindow->MoveId. This is currently enforced by the fact that BeginDragDropSource() is setting all
 * g.ActiveIdUsingXXXX flags to inhibit navigation inputs, but if we should more thoroughly test cases where g.ActiveId
 * or g.MovingWindow gets changed and not the other.
 */
/** UpdateMouseMovingWindowNewFrame: the window being dragged follows the mouse, until it's let go. */
update_mouse_moving_window_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    match g.moving_window {
        case Some(window) => {
            keep_alive_id(g, window.move_id)
            if g.io.mouse_down[0] {
                window.pos = f32.[
                    im_trunc(g.io.mouse_pos.x - g.active_id_click_offset.x),
                    im_trunc(g.io.mouse_pos.y - g.active_id_click_offset.y)
                ]
                focus_window(g, window)
            }
            else {
                g.moving_window = null
                clear_active_id(g)
            }
        }
        case None => {}
    }
}

/*
 * Initiate focusing and moving window when clicking on empty space or title bar.
 * Initiate focusing window when clicking on a disabled item.
 * Handle left-click and right-click focus.
 */
/** UpdateMouseMovingWindowEndFrame: a click on a window where no item took it starts dragging the window. */
update_mouse_moving_window_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    if g.active_id != 0 || g.hovered_id != 0 || !g.io.mouse_clicked[0] {
        return void
    }
    match g.hovered_window {
        case Some(window) => {
            focus_window(g, window)
            if (window.flags & ImGuiWindowFlags_NoMove) == 0 {
                set_active_id(g, window.move_id, window)
                g.active_id_click_offset = g.io.mouse_pos - window.pos
                g.moving_window = window
            }
        }
        case None => {
            g.nav_window = null
        }
    }
}

/*
 * This is called during NewFrame()->UpdateViewportsNewFrame() only.
 * Need to keep in sync with SetWindowPos()
 */
translate_window :: fn(window : ptr[mut ImGuiWindow], delta : ImVec2) {
    not_ported("TranslateWindow isn't ported")
}

scale_window :: fn(window : ptr[mut ImGuiWindow], scale : f32) {
    not_ported("ScaleWindow isn't ported")
}

is_window_active_and_visible :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("IsWindowActiveAndVisible isn't ported")
}

/*
 * The reason this is exposed in imgui_internal.h is: on touch-based system that don't have hovering, we want to
 * dispatch inputs to the right target (imgui vs imgui+app)
 */
update_hovered_window_and_capture_flags :: fn(g : ptr[mut ImGuiContext], mouse_pos : ImVec2) {
    not_ported("UpdateHoveredWindowAndCaptureFlags isn't ported")
}

/*
 * Called once a frame. Followed by SetCurrentFont() which sets up the remaining data.
 * FIXME-VIEWPORT: the concept of a single ClipRectFullscreen is not ideal!
 */
setup_draw_list_shared_data :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetupDrawListSharedData isn't ported")
}

/** NewFrame: input worked out, last frame's IDs aged, the shared draw data set from the atlas and style. */
new_frame :: fn(g : ptr[mut ImGuiContext]) {
    assert(g.io.delta_time > 0, "ImGui: delta_time has to be more than 0")
    assert(!g.within_frame_scope, "ImGui: new_frame without render after the last")
    g.within_frame_scope = true
    g.time += cast[f64](g.io.delta_time)
    g.frame_count += 1

    data :: g.draw_list_shared_data
    data.texture = g.atlas.texture
    data.tex_uv_white_pixel = g.atlas.tex_uv_white_pixel
    data.tex_uv_lines = g.atlas.tex_uv_lines
    data.clip_rect_fullscreen = f32.[0, 0, g.io.display_size.x, g.io.display_size.y]
    draw_list_shared_data_set_circle_tessellation_max_error(data, g.style.circle_tessellation_max_error)
    flags := ImDrawFlags_None
    if g.style.anti_aliased_lines {
        flags |= ImDrawFlags_AALines | ImDrawFlags_AALineEnds
    }
    if g.style.anti_aliased_fill {
        flags |= ImDrawFlags_AAFill
    }
    data.initial_flags = flags

    // Last frame's hovered and active IDs: an active one no item kept alive is let go
    g.hovered_id_previous_frame = g.hovered_id
    g.hovered_id = 0
    if g.active_id != 0 && g.active_id_is_alive != g.active_id && g.active_id_previous_frame == g.active_id {
        clear_active_id(g)
    }
    g.active_id_previous_frame = g.active_id
    g.active_id_is_alive = 0

    update_mouse_inputs(g)
    update_mouse_moving_window_new_frame(g)
    g.hovered_window = find_hovered_window(g)
    g.io.want_capture_mouse = g.hovered_window != null || g.active_id != 0

    for window in g.windows {
        window.was_active = window.active
        window.active = false
    }
    array_reset(&g.window_stack)
    g.current_window = null
}

// FIXME: Add a more explicit sort order in the window structure.
child_window_comparer :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("ChildWindowComparer isn't ported")
}

add_window_to_sort_buffer :: fn(out_sorted_windows : ptr[mut ptr[mut ImGuiWindow][..]], window : ptr[mut ImGuiWindow]) {
    not_ported("AddWindowToSortBuffer isn't ported")
}

add_window_to_draw_data :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], layer : i32) {
    not_ported("AddWindowToDrawData isn't ported")
}

get_window_display_layer :: fn(window : ptr[mut ImGuiWindow]) -> i32 {
    not_ported("GetWindowDisplayLayer isn't ported")
}

// Layer is locked for the root window, however child windows may use a different viewport (e.g. extruding menu)
add_root_window_to_draw_data :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("AddRootWindowToDrawData isn't ported")
}

flatten_draw_data_into_single_layer :: fn(builder : ptr[mut ImDrawDataBuilder]) {
    not_ported("FlattenDrawDataIntoSingleLayer isn't ported")
}

init_viewport_draw_data :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    not_ported("InitViewportDrawData isn't ported")
}

/*
 * Push a clipping rectangle for both ImGui logic (hit-testing etc.) and low-level ImDrawList rendering.
 * - When using this function it is sane to ensure that floats are perfectly rounded to integer values,
 * so that e.g. (int)(max.x-min.x) in the user's renderer produces the correct result.
 * - If the code here changes, may need to update code of functions like NextColumn() and PushColumnClipRect():
 * some frequently called functions which modify both channels and clipping simultaneously tend to use the
 * more specialized SetWindowClipRectBeforeSetChannel() to avoid extraneous updates of underlying ImDrawCmds.
 * - This is analogous to PushFont()/PopFont() in the sense that we are mixing a global stack and a window stack,
 * which in the case of ClipRect is not so problematic but tends to be more restrictive for fonts.
 */
push_clip_rect :: fn(
    g : ptr[mut ImGuiContext],
    clip_rect_min : ImVec2,
    clip_rect_max : ImVec2,
    intersect_with_current_clip_rect : bool
) {
    not_ported("PushClipRect isn't ported")
}

pop_clip_rect :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopClipRect isn't ported")
}

render_dimmed_background_behind_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], col : u32) {
    not_ported("RenderDimmedBackgroundBehindWindow isn't ported")
}

find_bottom_most_visible_window_within_begin_stack :: fn(
    g : ptr[mut ImGuiContext],
    parent_window : ptr[mut ImGuiWindow]
) -> ptr[mut ImGuiWindow]? {
    not_ported("FindBottomMostVisibleWindowWithinBeginStack isn't ported")
}

/*
 * Important: AddWindowToDrawData() has not been called yet, meaning DockNodeHost windows need a
 * DrawList->ChannelsMerge() before usage. We call ChannelsMerge() lazily here as it is faster than doing a full
 * iteration of g.Windows[] prior to calling RenderDimmedBackgrounds().
 */
render_dimmed_backgrounds :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("RenderDimmedBackgrounds isn't ported")
}

/*
 * This is normally called by Render(). You may want to call it directly if you want to avoid calling Render() but the
 * gain will be very minimal.
 */
end_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndFrame isn't ported")
}

/*
 * Prepare the data for rendering so you can call GetDrawData()
 * (As with anything within the ImGui:: namespace this doesn't touch your GPU or graphics API at all:
 * it is the role of the ImGui_ImplXXXX_RenderDrawData() function provided by the renderer backend)
 */
/**
 * Render: the frame's done; its windows' lists, back to front, gathered into draw data.
 *
 * @return The draw data, the context's, valid until the next new_frame.
 */
render :: fn(g : ptr[mut ImGuiContext]) -> ptr[ImDrawData] {
    assert(g.within_frame_scope, "ImGui: render without new_frame")
    assert(g.window_stack.count == 0, "ImGui: a Begin without its End")
    update_mouse_moving_window_end_frame(g)
    g.within_frame_scope = false
    draw_data :: &g.draw_data
    array_reset(&draw_data.cmd_lists)
    draw_data.total_idx_count = 0
    draw_data.total_vtx_count = 0
    draw_data.display_pos = f32.[0, 0]
    draw_data.framebuffer_scale = f32.[1, 1]
    draw_data.display_size = g.io.display_size
    for window in g.windows {
        if !window.active || window.hidden_frames > 0 {
            continue
        }
        dl :: &window.draw_list
        draw_list_pop_unused_draw_cmd(dl)
        if dl.cmd_buffer.count == 0 {
            continue
        }
        array_add(&draw_data.cmd_lists, dl)
        draw_data.total_idx_count += dl.idx_buffer.count
        draw_data.total_vtx_count += dl.vtx_buffer.count
    }
    draw_data.valid = true
    return draw_data
}

/*
 * Calculate text size. Text can be multi-line. Optionally ignore text after a ## marker.
 * CalcTextSize("") should return ImVec2(0.0f, g.FontSize)
 */
/** CalcTextSize: a label's size in the current font, its "##" part hidden when asked. */
calc_text_size :: fn(g : ptr[ImGuiContext], text : string, hide_text_after_double_hash : bool = false) -> ImVec2 {
    bytes :: string_bytes(text)
    end :: if hide_text_after_double_hash { find_rendered_text_end(bytes) } else { bytes.count }
    if end == 0 {
        return f32.[0, g.font_size]
    }
    size :: font_calc_text_size_a(g.atlas, g.font_size, bytes[0..<end])
    return f32.[im_trunc(size.x + 0.99999), size.y]
}

/*
 * Find window given position, search front-to-back
 * - Typically write output back to g.HoveredWindow and g.HoveredWindowUnderMovingWindow.
 * - FIXME: Note that we have an inconsequential lag here: OuterRectClipped is updated in Begin(), so windows moved
 *   programmatically
 * with SetWindowPos() and not SetNextWindowPos() will have that rectangle lagging by a frame at the time
 * FindHoveredWindow() is called, aka before the next Begin(). Moving window isn't affected.
 * - The 'find_first_and_in_any_viewport = true' mode is only used by TestEngine. It is simpler to maintain here.
 */
find_hovered_window_ex :: fn(
    g : ptr[mut ImGuiContext],
    pos : ImVec2,
    find_first_and_in_any_viewport : bool,
    out_hovered_window : ptr[mut ptr[mut ImGuiWindow]],
    out_hovered_window_under_moving_window : ptr[mut ptr[mut ImGuiWindow]]
) {
    not_ported("FindHoveredWindowEx isn't ported")
}

is_item_active :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemActive isn't ported")
}

is_item_activated :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemActivated isn't ported")
}

is_item_deactivated :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemDeactivated isn't ported")
}

/*
 * Since 1.92.9: consider using NoLiveEdit flags if all you need to that values are not written bo backing variable
 * while typing.
 */
is_item_deactivated_after_edit :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemDeactivatedAfterEdit isn't ported")
}

// == (GetItemID() == GetFocusID() && GetFocusID() != 0)
is_item_focused :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemFocused isn't ported")
}

is_item_disabled :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemDisabled isn't ported")
}

/*
 * Important: this can be useful but it is NOT equivalent to the behavior of e.g.Button()!
 * Most widgets have specific reactions based on mouse-up/down state, mouse position etc.
 */
is_item_clicked :: fn(g : ptr[mut ImGuiContext], mouse_button : ImGuiMouseButton) -> bool {
    not_ported("IsItemClicked isn't ported")
}

is_item_toggled_open :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemToggledOpen isn't ported")
}

/*
 * Call after a Selectable() or TreeNode() items inside a BeginMultiSelect()/EndMultiSelect() scope.
 * - Useful if you need the per-item information before reaching EndMultiSelect(), e.g. for rendering purpose.
 * Outside of a multi-select block:
 * - It would be misleading/ambiguous to report this signal, as widgets return e.g. a pressed event,
 * and user code is in charge of altering selection in ways we cannot predict.
 * Prefer using 'if (IsItemClicked() && !IsItemToggledOpen())' for a manual reimplementation of selection.
 */
is_item_toggled_selection :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemToggledSelection isn't ported")
}

/*
 * IMPORTANT: If you are trying to check whether your mouse should be dispatched to Dear ImGui or to your underlying
 * app, you should not use this function! Use the 'io.WantCaptureMouse' boolean for that!
 * Refer to FAQ entry "How can I tell whether to dispatch mouse/keyboard to Dear ImGui or my application?" for details.
 */
is_any_item_hovered :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsAnyItemHovered isn't ported")
}

is_any_item_active :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsAnyItemActive isn't ported")
}

is_any_item_focused :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsAnyItemFocused isn't ported")
}

is_item_visible :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemVisible isn't ported")
}

is_item_edited :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsItemEdited isn't ported")
}

/*
 * Allow next item to be overlapped by subsequent items.
 * This works by requiring HoveredId to match for two subsequent frames,
 * so if a following items overwrite it our interactions will naturally be disabled.
 */
set_next_item_allow_overlap :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetNextItemAllowOverlap isn't ported")
}

/*
 * This is a shortcut for not taking ownership of 100+ keys, frequently used by drag operations.
 * FIXME: It might be undesirable that this will likely disable KeyOwner-aware shortcuts systems. Consider a more
 * fine-tuned version if needed?
 */
set_active_id_using_all_keyboard_keys :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetActiveIdUsingAllKeyboardKeys isn't ported")
}

get_item_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    not_ported("GetItemID isn't ported")
}

get_item_rect_min :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetItemRectMin isn't ported")
}

get_item_rect_max :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetItemRectMax isn't ported")
}

get_item_rect_size :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetItemRectSize isn't ported")
}

get_item_flags :: fn(g : ptr[mut ImGuiContext]) -> ImGuiItemFlags {
    not_ported("GetItemFlags isn't ported")
}

/*
 * Prior to v1.90 2023/10/16, the BeginChild() function took a 'bool border = false' parameter instead of
 * 'ImGuiChildFlags child_flags = 0'. ImGuiChildFlags_Borders is defined as always == 1 in order to allow old code
 * passing 'true'. Read comments in imgui.h for details!
 */
begin_child :: fn(
    g : ptr[mut ImGuiContext],
    str_id : string,
    size_arg : ImVec2,
    child_flags : ImGuiChildFlags,
    window_flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginChild isn't ported")
}

begin_child_id :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    size_arg : ImVec2,
    child_flags : ImGuiChildFlags,
    window_flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginChild isn't ported")
}

begin_child_ex :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    id : ImGuiID,
    size_arg : ImVec2,
    child_flags : ImGuiChildFlags,
    window_flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginChildEx isn't ported")
}

end_child :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndChild isn't ported")
}

find_front_most_visible_child_window :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow]? {
    not_ported("FindFrontMostVisibleChildWindow isn't ported")
}

set_window_condition_allow_flags :: fn(window : ptr[mut ImGuiWindow], flags : ImGuiCond, enabled : bool) {
    not_ported("SetWindowConditionAllowFlags isn't ported")
}

/** FindWindowByID. */
find_window_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiWindow]? {
    for window in g.windows {
        if window.id == id {
            return window
        }
    }
    return null
}

find_window_by_name :: fn(g : ptr[mut ImGuiContext], name : string) -> ptr[mut ImGuiWindow]? {
    not_ported("FindWindowByName isn't ported")
}

apply_window_settings :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    settings : ptr[mut ImGuiWindowSettings]
) {
    not_ported("ApplyWindowSettings isn't ported")
}

/*
 * Note that 'settings' may be NULL.
 * Sets _Once, _Appearing, _FirstUseEver. _FirstUseEver will be cleared again if there are settings.
 */
init_or_load_window_settings :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    settings : ptr[mut ImGuiWindowSettings]
) {
    not_ported("InitOrLoadWindowSettings isn't ported")
}

/** CreateNewWindow: at upstream's default place, hidden its first frame while it measures what it holds. */
create_new_window :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, flags : ImGuiWindowFlags) -> ptr[mut ImGuiWindow] {
    window :: new(ImGuiWindow)
    window.id = id
    window.flags = flags
    window.ctx = g.io.ctx
    window.move_id = im_hash_str("#MOVE", id)
    window.pos = f32.[60, 60]
    window.size_full = g.style.window_min_size
    window.size = window.size_full
    window.hidden_frames = 1
    window.auto_fit_frames = 2
    window.last_frame_active = -1
    window.draw_list.data = g.draw_list_shared_data
    array_add(&g.windows, window)
    return window
}

get_window_for_title_display :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow]? {
    not_ported("GetWindowForTitleDisplay isn't ported")
}

get_window_for_title_and_menu_height :: fn(window : ptr[mut ImGuiWindow]) -> ptr[mut ImGuiWindow]? {
    not_ported("GetWindowForTitleAndMenuHeight isn't ported")
}

calc_window_min_size :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    not_ported("CalcWindowMinSize isn't ported")
}

calc_window_size_after_constraint :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size_desired : ImVec2,
    resize_axis_mask : i32
) -> ImVec2 {
    not_ported("CalcWindowSizeAfterConstraint isn't ported")
}

calc_window_content_sizes :: fn(
    window : ptr[mut ImGuiWindow],
    content_size_current : ptr[mut ImVec2],
    content_size_ideal : ptr[mut ImVec2]
) {
    not_ported("CalcWindowContentSizes isn't ported")
}

/** CalcWindowAutoFitSize: what fits its content, its padding and its title bar. */
calc_window_auto_fit_size :: fn(g : ptr[ImGuiContext], window : ptr[ImGuiWindow]) -> ImVec2 {
    style :: &g.style
    size := window.content_size + style.window_padding * 2
    size.y += window.title_bar_height
    return f32.[max(size.x, style.window_min_size.x), max(size.y, style.window_min_size.y)]
}

calc_window_next_auto_fit_size :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    not_ported("CalcWindowNextAutoFitSize isn't ported")
}

get_window_bg_color_idx :: fn(window : ptr[mut ImGuiWindow]) -> ImGuiCol {
    not_ported("GetWindowBgColorIdx isn't ported")
}

/*
 * Keep the requested or derived anchor after constraints, including resizing the other axis, auto-fit and navigation
 * resizing.
 */
calc_resize_pos_size_after_constraint :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size_desired : ImVec2,
    resize_axis_mask : i32,
    pos_anchor : ImVec2,
    pos_pivot : ImVec2,
    out_pos : ptr[mut ImVec2],
    out_size : ptr[mut ImVec2]
) {
    not_ported("CalcResizePosSizeAfterConstraint isn't ported")
}

/*
 * Originally written for resize grips, hence using "corner" terminology, but also used for borders.
 * - corner_norm selects the target corner/border.
 * - resize_axis_mask selects the dragged axes; constraints on the other axis preserve its top/left edge unless
 *   explicitly anchored.
 */
calc_resize_pos_size_for_location :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    target_pos_arg : ImVec2,
    corner_norm : ImVec2,
    resize_axis_mask : i32,
    clamp_rect : ImRect,
    pos_anchor : ImVec2,
    pos_pivot : ImVec2,
    out_pos : ptr[mut ImVec2],
    out_size : ptr[mut ImVec2]
) {
    not_ported("CalcResizePosSizeForLocation isn't ported")
}

// Data for resizing from borders and corner grips.
ImGuiResizeHandleDef :: struct {
    axis_mask : i32,
    mouse_cursor : ImGuiMouseCursor,
    /** Handle position: border midpoint or corner                       // == (SegmentN1 + SegmentN2) * 0.5f; */
    pos_n : ImVec2,
    /** Default drag anchor; undriven axes preserve their top/left edge  // == ImMax(InnerDir, ImVec2(0.0f, 0.0f)); */
    pivot_n : ImVec2,
    /** Normal toward inside                                             // == ImVec2(1.0f, 1.0f) - PosN * 2.0f; */
    inner_dir : ImVec2,
    /** End positions, normalized (0,0: upper left). Identical for corner grips. */
    segment_n1 : ImVec2,
    /** End positions, normalized (0,0: upper left). Identical for corner grips. */
    segment_n2 : ImVec2,
    /** Border angle toward outside */
    outer_angle : f32,
    /** Corner grip arc */
    angle_min12 : i32,
    /** Corner grip arc */
    angle_max12 : i32,
}

// Upstream's static: static const ImGuiResizeHandleDef GResizeHandleDefs[8] =

get_window_resize_handle_rect :: fn(
    window : ptr[mut ImGuiWindow],
    handle_n : i32,
    inner_size : f32,
    outer_size : f32
) -> ImRect {
    not_ported("GetWindowResizeHandleRect isn't ported")
}

/*
 * 0..3: borders (Left, Right, Up, Down)
 * 4..7: corners (Top-Left, Top-Right, Bottom-Left, Bottom-Right)
 * (prior to 1.93.2 the corner order was: Bottom-Right, Bottom-Left, Top-Left, Top-Right)
 * FIXME: for docking this only works for floating dock nodes.
 */
get_window_resize_handle_id :: fn(window : ptr[mut ImGuiWindow], n : i32) -> ImGuiID {
    not_ported("GetWindowResizeHandleID isn't ported")
}

/*
 * You probably shouldn't be using this. If you are, please open a GitHub issue to discuss it.
 * - Programmatic and automatic size changes are currently not reported.
 * - Reported as true while user is interacting with resize handles and will keep return true even if dimensions haven't
 *   changed this frame.
 * Making the function available because:
 * - It's faster than polling for all GetWindowResizeHandleID()/GetWindowResizeCornerID()/GetWindowResizeBorderID()
 *   identifiers.
 * - I would rather have a point of discovery where I can communicate to people alternative solutions.
 * If you want to disable resizing from specific borders/corners, you can now use SetNextWindowAllowResizeFlags().
 * If you want to wait until manual resizing is done in order to recompute some buffers, you might use
 * !IsAnyItemActive() as well. FIXME: for docking this only works for floating dock nodes.
 */
is_window_resizing_manual :: fn(window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("IsWindowResizingManual isn't ported")
}

// allow_resize_flags: bits 0-3: borders, bits 4-7: corners grips
update_window_calc_allow_resize_flags :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    pos_anchor : ImVec2,
    pos_pivot : ImVec2
) -> i32 {
    not_ported("UpdateWindowCalcAllowResizeFlags isn't ported")
}

/*
 * Handle resize for: Resize Grips, Borders, Gamepad
 * Return true when using auto-fit (double-click on resize grip)
 */
update_window_manual_resize :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    allow_resize_flags : i32,
    visibility_rect : ImRect,
    pos_anchor : ImVec2,
    pos_pivot : ImVec2
) -> i32 {
    not_ported("UpdateWindowManualResize isn't ported")
}

clamp_window_pos :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], visibility_rect : ImRect) {
    not_ported("ClampWindowPos isn't ported")
}

render_window_outer_single_border :: fn(
    window : ptr[mut ImGuiWindow],
    border_n : i32,
    border_col : u32,
    border_size : f32
) {
    not_ported("RenderWindowOuterSingleBorder isn't ported")
}

render_window_outer_borders :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("RenderWindowOuterBorders isn't ported")
}

/*
 * Draw background and borders
 * Draw and handle scrollbars
 */
render_window_decorations :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    title_bar_rect : ImRect,
    title_bar_is_highlight : bool,
    handle_borders_and_resize_grips : bool,
    allow_resize_flags : i32
) {
    not_ported("RenderWindowDecorations isn't ported")
}

/*
 * When inside a dock node, this is handled in DockNodeCalcTabBarLayout() instead.
 * Render title text, collapse button, close button
 */
render_window_title_bar_contents :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    title_bar_rect : ImRect,
    name : string,
    p_open : ptr[mut bool]
) {
    not_ported("RenderWindowTitleBarContents isn't ported")
}

update_window_parent_and_root_links :: fn(
    window : ptr[mut ImGuiWindow],
    flags : ImGuiWindowFlags,
    parent_window : ptr[mut ImGuiWindow]
) {
    not_ported("UpdateWindowParentAndRootLinks isn't ported")
}

/*
 * [EXPERIMENTAL] Called by Begin(). NextWindowData is valid at this point.
 * This is designed as a toy/test-bed for
 */
update_window_skip_refresh :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("UpdateWindowSkipRefresh isn't ported")
}

set_window_active_for_skip_refresh :: fn(window : ptr[mut ImGuiWindow]) {
    not_ported("SetWindowActiveForSkipRefresh isn't ported")
}

/*
 * Push a new Dear ImGui window to add widgets to.
 * - A default window called "Debug" is automatically stacked at the beginning of every frame so you can use widgets
 *   without explicitly calling a Begin/End pair.
 * - Begin/End can be called multiple times during the frame with the same window name to append content.
 * - The window name is used as a unique identifier to preserve window information across frames (and save rudimentary
 *   information to the .ini file).
 * You can use the "##" or "###" markers to use the same label with different id, or same id with different label. See
 * documentation at the top of this file.
 * - Return false when window is collapsed, so you can early out in your code. You always need to call ImGui::End() even
 *   if false is returned.
 * - Passing 'bool* p_open' displays a Close button on the upper-right corner of the window, the pointed value will be
 *   set to false when the button is pressed.
 */
/**
 * Begin: a window, made the current one, for items to go into until End. Each window's Begun at most once a frame.
 *
 * @param name Its title, and what it's known by: the same name is the same window from frame to frame; text after "##"
 *     isn't shown, and "###" names it by what follows alone.
 * @return Whether its contents can be seen: false when collapsed. End has to be called either way.
 */
begin :: fn(g : ptr[mut ImGuiContext], name : string, flags : ImGuiWindowFlags = ImGuiWindowFlags_None) -> bool {
    assert(g.within_frame_scope, "ImGui: begin outside new_frame and render")
    style :: &g.style
    id :: im_hash_str(name, 0)
    window :: find_window_by_id(g, id) or_else create_new_window(g, id, flags)
    assert(
        window.last_frame_active != g.frame_count,
        "ImGui: a window Begun twice in one frame isn't supported in the spike"
    )
    first_use :: window.last_frame_active == -1
    window.flags = flags
    window.last_frame_active = g.frame_count
    window.active = true
    array_add(&g.window_stack, window)
    g.current_window = window
    array_reset(&window.id_stack)
    array_add(&window.id_stack, id)

    // SetNextWindowPos and SetNextWindowSize
    next :: g.next_window_data
    if next.has_pos && (next.pos_cond == ImGuiCond.Always || first_use) {
        window.pos = f32.[im_trunc(next.pos.x), im_trunc(next.pos.y)]
    }
    if next.has_size && (next.size_cond == ImGuiCond.Always || first_use) {
        window.size_full = next.size
        window.auto_fit_frames = 0
    }
    g.next_window_data = ImGuiNextWindowData.{}

    window.title_bar_height = if (flags & ImGuiWindowFlags_NoTitleBar) != 0 {
        cast[f32](0)
    }
    else {
        g.font_size + style.frame_padding.y * 2
    }
    title_bar_rect :: ImRect.{
        window.pos,
        f32.[window.pos.x + window.size_full.x, window.pos.y + window.title_bar_height]
    }

    // A double click on the title bar collapses it, or opens it again
    if (flags & ImGuiWindowFlags_NoCollapse) == 0
        && window.title_bar_height > 0
        && is_window(g.hovered_window, window)
        && g.hovered_id == 0
        && g.hovered_id_previous_frame == 0
        && g.active_id == 0
        && g.io.mouse_clicked_count[0] == 2
        && rect_contains(title_bar_rect, g.io.mouse_pos) {
        window.collapsed = !window.collapsed
    }

    // Fit to what it held last frame
    if window.auto_fit_frames > 0 || (flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 {
        if !first_use {
            window.size_full = calc_window_auto_fit_size(g, window)
        }
        if window.auto_fit_frames > 0 {
            window.auto_fit_frames -= 1
        }
    }
    window.size = if window.collapsed { f32.[window.size_full.x, window.title_bar_height] } else { window.size_full }
    if window.hidden_frames > 0 && !first_use {
        window.hidden_frames -= 1
    }

    // Draw: background, title bar, border, title
    dl :: &window.draw_list
    draw_list_reset_for_new_frame(dl)
    draw_list_push_texture(dl, g.atlas.texture)
    draw_list_push_clip_rect_full_screen(dl)
    rounding :: style.window_rounding
    border_size :: style.window_border_size
    if window.collapsed {
        title_col :: get_color_u32(g, .TitleBgCollapsed)
        draw_list_add_rect_filled(dl, title_bar_rect.min, title_bar_rect.max, title_col, rounding)
        if border_size > 0 {
            draw_list_add_rect(
                dl,
                title_bar_rect.min,
                title_bar_rect.max,
                get_color_u32(g, .Border),
                rounding,
                border_size
            )
        }
    }
    else {
        if (flags & ImGuiWindowFlags_NoBackground) == 0 {
            bg_flags :: if window.title_bar_height > 0 { ImDrawFlags_RoundBottom } else { ImDrawFlags_None }
            draw_list_add_rect_filled(
                dl,
                window.pos + f32.[0, window.title_bar_height],
                window.pos + window.size,
                get_color_u32(g, .WindowBg),
                rounding,
                bg_flags
            )
        }
        if window.title_bar_height > 0 {
            title_col :: get_color_u32(
                g,
                if is_window(g.nav_window, window) { ImGuiCol.TitleBgActive } else { ImGuiCol.TitleBg }
            )
            draw_list_add_rect_filled(
                dl,
                title_bar_rect.min,
                title_bar_rect.max,
                title_col,
                rounding,
                ImDrawFlags_RoundTop
            )
        }
        if border_size > 0 {
            draw_list_add_rect(
                dl,
                window.pos,
                window.pos + window.size,
                get_color_u32(g, .Border),
                rounding,
                border_size
            )
            if window.title_bar_height > 0 {
                y :: title_bar_rect.max.y - 1
                draw_list_add_line(
                    dl,
                    f32.[title_bar_rect.min.x + border_size, y],
                    f32.[title_bar_rect.max.x - border_size, y],
                    get_color_u32(g, .Border),
                    border_size
                )
            }
        }
    }
    if window.title_bar_height > 0 {
        text_min :: title_bar_rect.min + f32.[style.frame_padding.x, 0]
        text_max :: title_bar_rect.max - f32.[style.frame_padding.x, 0]
        render_text_clipped(g, text_min, text_max, name, style.window_title_align, null)
    }

    // The layout cursor, at the top left of the contents
    dc :: &window.dc
    dc.indent_x = style.window_padding.x
    dc.cursor_start_pos = f32.[
        im_trunc(window.pos.x + dc.indent_x),
        im_trunc(window.pos.y + window.title_bar_height + style.window_padding.y)
    ]
    dc.cursor_pos = dc.cursor_start_pos
    dc.cursor_pos_prev_line = dc.cursor_pos
    dc.cursor_max_pos = dc.cursor_start_pos
    dc.curr_line_size = f32.[0, 0]
    dc.prev_line_size = f32.[0, 0]
    dc.curr_line_text_base_offset = 0
    dc.prev_line_text_base_offset = 0
    dc.is_same_line = false

    // Items are clipped inside the border and half the padding
    inner_min :: window.pos + f32.[0, window.title_bar_height]
    inner_max :: window.pos + window.size
    side :: max(im_trunc(style.window_padding.x * 0.5), border_size)
    clip_min :: f32.[im_trunc(0.5 + inner_min.x + side), im_trunc(0.5 + inner_min.y + style.frame_border_size)]
    clip_max :: f32.[im_trunc(0.5 + inner_max.x - side), im_trunc(0.5 + inner_max.y - border_size)]
    draw_list_push_clip_rect(dl, clip_min, clip_max, true)
    clip :: dl.cmd_header.clip_rect
    window.clip_rect = ImRect.{clip.xy, clip.zw}

    window.skip_items = window.collapsed
    return !window.collapsed
}

/** End: the current window's done; what its items took up is kept for fitting. */
end :: fn(g : ptr[mut ImGuiContext]) {
    window :: get_current_window(g)
    draw_list_pop_clip_rect(&window.draw_list)
    window.content_size = window.dc.cursor_max_pos - window.dc.cursor_start_pos
    _ = runtime.pop(&g.window_stack)
    count :: g.window_stack.count
    g.current_window = if count > 0 { g.window_stack[count - 1] } else { null }
}

push_item_flag :: fn(g : ptr[mut ImGuiContext], option : ImGuiItemFlags, enabled : bool) {
    not_ported("PushItemFlag isn't ported")
}

pop_item_flag :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopItemFlag isn't ported")
}

/*
 * BeginDisabled()/EndDisabled()
 * - Those can be nested but it cannot be used to enable an already disabled section (a single BeginDisabled(true) in
 *   the stack is enough to keep everything disabled)
 * - Visually this is currently altering alpha, but it is expected that in a future styling system this would work
 *   differently.
 * - Feedback welcome at https://github.com/ocornut/imgui/issues/211
 * - BeginDisabled(false)/EndDisabled() essentially does nothing but is provided to facilitate use of boolean
 *   expressions.
 * (as a micro-optimization: if you have tens of thousands of BeginDisabled(false)/EndDisabled() pairs, you might want
 * to reformulate your code to avoid making those calls)
 * - Note: mixing up BeginDisabled() and PushItemFlag(ImGuiItemFlags_Disabled) is currently NOT SUPPORTED.
 */
begin_disabled :: fn(g : ptr[mut ImGuiContext], disabled : bool) {
    not_ported("BeginDisabled isn't ported")
}

end_disabled :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndDisabled isn't ported")
}

/*
 * Could have been called BeginDisabledDisable() but it didn't want to be award nominated for most awkward function
 * name. Ideally we would use a shared e.g. BeginDisabled()->BeginDisabledEx() but earlier needs to be optimal.
 * The whole code for this is awkward, will reevaluate if we find a way to implement SetNextItemDisabled().
 */
begin_disabled_override_reenable :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("BeginDisabledOverrideReenable isn't ported")
}

end_disabled_override_reenable :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndDisabledOverrideReenable isn't ported")
}

// ATTENTION THIS IS IN LEGACY LOCAL SPACE.
push_text_wrap_pos :: fn(g : ptr[mut ImGuiContext], wrap_local_pos_x : f32) {
    not_ported("PushTextWrapPos isn't ported")
}

pop_text_wrap_pos :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopTextWrapPos isn't ported")
}

get_combined_root_window :: fn(
    window : ptr[mut ImGuiWindow],
    popup_hierarchy : bool,
    dock_hierarchy : bool
) -> ptr[mut ImGuiWindow]? {
    not_ported("GetCombinedRootWindow isn't ported")
}

is_window_child_of :: fn(
    window : ptr[mut ImGuiWindow],
    potential_parent : ptr[mut ImGuiWindow],
    popup_hierarchy : bool,
    dock_hierarchy : bool
) -> bool {
    not_ported("IsWindowChildOf isn't ported")
}

is_window_in_begin_stack :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("IsWindowInBeginStack isn't ported")
}

is_window_within_begin_stack_of :: fn(window : ptr[mut ImGuiWindow], potential_parent : ptr[mut ImGuiWindow]) -> bool {
    not_ported("IsWindowWithinBeginStackOf isn't ported")
}

is_window_above :: fn(
    g : ptr[mut ImGuiContext],
    potential_above : ptr[mut ImGuiWindow],
    potential_below : ptr[mut ImGuiWindow]
) -> bool {
    not_ported("IsWindowAbove isn't ported")
}

/*
 * Is current window hovered and hoverable (e.g. not blocked by a popup/modal)? See ImGuiHoveredFlags_ for options.
 * IMPORTANT: If you are trying to check whether your mouse should be dispatched to Dear ImGui or to your underlying
 * app, you should not use this function! Use the 'io.WantCaptureMouse' boolean for that!
 * Refer to FAQ entry "How can I tell whether to dispatch mouse/keyboard to Dear ImGui or my application?" for details.
 */
is_window_hovered :: fn(g : ptr[mut ImGuiContext], flags : ImGuiHoveredFlags) -> bool {
    not_ported("IsWindowHovered isn't ported")
}

get_window_dock_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    not_ported("GetWindowDockID isn't ported")
}

is_window_docked :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsWindowDocked isn't ported")
}

get_window_width :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetWindowWidth isn't ported")
}

get_window_height :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetWindowHeight isn't ported")
}

get_window_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetWindowPos isn't ported")
}

set_window_pos_window :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], pos : ImVec2, cond : ImGuiCond) {
    not_ported("SetWindowPos isn't ported")
}

set_window_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, cond : ImGuiCond) {
    not_ported("SetWindowPos isn't ported")
}

set_window_pos_str :: fn(g : ptr[mut ImGuiContext], name : string, pos : ImVec2, cond : ImGuiCond) {
    not_ported("SetWindowPos isn't ported")
}

get_window_size :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetWindowSize isn't ported")
}

set_window_size_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    size : ImVec2,
    cond : ImGuiCond
) {
    not_ported("SetWindowSize isn't ported")
}

set_window_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, cond : ImGuiCond) {
    not_ported("SetWindowSize isn't ported")
}

set_window_size_str :: fn(g : ptr[mut ImGuiContext], name : string, size : ImVec2, cond : ImGuiCond) {
    not_ported("SetWindowSize isn't ported")
}

set_window_collapsed_window :: fn(window : ptr[mut ImGuiWindow], collapsed : bool, cond : ImGuiCond) {
    not_ported("SetWindowCollapsed isn't ported")
}

set_window_hit_test_hole :: fn(window : ptr[mut ImGuiWindow], pos : ImVec2, size : ImVec2) {
    not_ported("SetWindowHitTestHole isn't ported")
}

set_window_hidden_and_skip_items_for_current_frame :: fn(window : ptr[mut ImGuiWindow]) {
    not_ported("SetWindowHiddenAndSkipItemsForCurrentFrame isn't ported")
}

set_window_collapsed :: fn(g : ptr[mut ImGuiContext], collapsed : bool, cond : ImGuiCond) {
    not_ported("SetWindowCollapsed isn't ported")
}

is_window_collapsed :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsWindowCollapsed isn't ported")
}

is_window_appearing :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsWindowAppearing isn't ported")
}

set_window_collapsed_str :: fn(g : ptr[mut ImGuiContext], name : string, collapsed : bool, cond : ImGuiCond) {
    not_ported("SetWindowCollapsed isn't ported")
}

/*
 * SetNextWindowPos() anchors resizing at its pivot when applied, disabling handles on pinned edges. Call every frame to
 * keep this anchor.
 */
/** SetNextWindowPos. */
set_next_window_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2, cond : ImGuiCond = .Always) {
    g.next_window_data.has_pos = true
    g.next_window_data.pos = pos
    g.next_window_data.pos_cond = cond
}

/** SetNextWindowSize. */
set_next_window_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2, cond : ImGuiCond = .Always) {
    g.next_window_data.has_size = true
    g.next_window_data.size = size
    g.next_window_data.size_cond = cond
}

/*
 * For each axis:
 * - Use 0.0f as min or FLT_MAX as max if you don't want limits, e.g. size_min = (500.0f, 0.0f), size_max = (FLT_MAX,
 *   FLT_MAX) sets a minimum width.
 * - Use -1 for both min and max of same axis to preserve current size which itself is a constraint.
 * - See "Demo->Examples->Constrained-resizing window" for examples.
 */
set_next_window_size_constraints :: fn(
    g : ptr[mut ImGuiContext],
    size_min : ImVec2,
    size_max : ImVec2,
    custom_callback : ImGuiSizeCallback,
    custom_callback_user_data : rawptr
) {
    not_ported("SetNextWindowSizeConstraints isn't ported")
}

/*
 * Content size = inner scrollable rectangle, padded with WindowPadding.
 * SetNextWindowContentSize(ImVec2(100,100)) + ImGuiWindowFlags_AlwaysAutoResize will always allow submitting a 100x100
 * item.
 */
set_next_window_content_size :: fn(g : ptr[mut ImGuiContext], size : ImVec2) {
    not_ported("SetNextWindowContentSize isn't ported")
}

set_next_window_scroll :: fn(g : ptr[mut ImGuiContext], scroll : ImVec2) {
    not_ported("SetNextWindowScroll isn't ported")
}

set_next_window_collapsed :: fn(g : ptr[mut ImGuiContext], collapsed : bool, cond : ImGuiCond) {
    not_ported("SetNextWindowCollapsed isn't ported")
}

set_next_window_bg_alpha :: fn(g : ptr[mut ImGuiContext], alpha : f32) {
    not_ported("SetNextWindowBgAlpha isn't ported")
}

set_next_window_viewport :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("SetNextWindowViewport isn't ported")
}

set_next_window_dock_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, cond : ImGuiCond) {
    not_ported("SetNextWindowDockID isn't ported")
}

set_next_window_class :: fn(g : ptr[mut ImGuiContext], window_class : ptr[ImGuiWindowClass]) {
    not_ported("SetNextWindowClass isn't ported")
}

// This is experimental and meant to be a toy for exploring a future/wider range of features.
set_next_window_refresh_policy :: fn(g : ptr[mut ImGuiContext], flags : ImGuiWindowRefreshFlags) {
    not_ported("SetNextWindowRefreshPolicy isn't ported")
}

set_next_window_flags :: fn(g : ptr[mut ImGuiContext], flags : ImGuiWindowFlags, enabled : bool) {
    not_ported("SetNextWindowFlags isn't ported")
}

set_next_window_child_flags :: fn(g : ptr[mut ImGuiContext], flags : ImGuiChildFlags, enabled : bool) {
    not_ported("SetNextWindowChildFlags isn't ported")
}

/*
 * 0-3: borders (ImGuiDir_Left, etc.), 4-7: corners (tl, tr, bl, br). Intentionally not exposed as named flags.
 * Bypass pivot based filtering: a call to SetNextWindowPos() pivot would lock certain directions.
 * Selects the handles available to mouse and keyboard/gamepad resizing.
 */
set_next_window_allow_resize_flags :: fn(g : ptr[mut ImGuiContext], resize_flags : i32) {
    not_ported("SetNextWindowAllowResizeFlags isn't ported")
}

get_window_draw_list :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImDrawList]? {
    not_ported("GetWindowDrawList isn't ported")
}

get_window_dpi_scale :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetWindowDpiScale isn't ported")
}

get_window_viewport :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiViewport]? {
    not_ported("GetWindowViewport isn't ported")
}

get_font :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImFont]? {
    not_ported("GetFont isn't ported")
}

get_font_baked :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImFontBaked]? {
    not_ported("GetFontBaked isn't ported")
}

/*
 * Get current font size (= height in pixels) of current font, with global scale factors applied.
 * - Use style.FontSizeBase to get value before global scale factors.
 * - recap: ImGui::GetFontSize() == style.FontSizeBase * (style.FontScaleMain * style.FontScaleDpi *
 *   other_scaling_factors)
 */
get_font_size :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    not_ported("GetFontSize isn't ported")
}

get_font_tex_uv_white_pixel :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    not_ported("GetFontTexUvWhitePixel isn't ported")
}

push_focus_scope :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("PushFocusScope isn't ported")
}

pop_focus_scope :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("PopFocusScope isn't ported")
}

is_in_nav_focus_route :: fn(g : ptr[mut ImGuiContext], focus_scope_id : ImGuiID) -> bool {
    not_ported("IsInNavFocusRoute isn't ported")
}

set_nav_focus_scope :: fn(g : ptr[mut ImGuiContext], focus_scope_id : ImGuiID) {
    not_ported("SetNavFocusScope isn't ported")
}

// Focus = move navigation cursor, set scrolling, set focus window.
focus_item :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("FocusItem isn't ported")
}

activate_item_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("ActivateItemByID isn't ported")
}

/*
 * Note: this will likely be called ActivateItem() once we rework our Focus/Activation system!
 * But ActivateItem() should function without altering scroll/focus?
 */
set_keyboard_focus_here :: fn(g : ptr[mut ImGuiContext], offset : i32) {
    not_ported("SetKeyboardFocusHere isn't ported")
}

set_item_default_focus :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetItemDefaultFocus isn't ported")
}

set_state_storage :: fn(g : ptr[mut ImGuiContext], tree : ptr[mut ImGuiStorage]) {
    not_ported("SetStateStorage isn't ported")
}

get_state_storage :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiStorage]? {
    not_ported("GetStateStorage isn't ported")
}

is_rect_visible :: fn(g : ptr[mut ImGuiContext], size : ImVec2) -> bool {
    not_ported("IsRectVisible isn't ported")
}

is_rect_visible_vec2 :: fn(g : ptr[mut ImGuiContext], rect_min : ImVec2, rect_max : ImVec2) -> bool {
    not_ported("IsRectVisible isn't ported")
}

/** FindHoveredWindow: the frontmost window drawn last frame under the mouse. */
find_hovered_window :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    for i in 0..<g.windows.count #reverse {
        window :: g.windows[i]
        if window.was_active && window.hidden_frames == 0 && rect_contains(window_rect(window), g.io.mouse_pos) {
            return window
        }
    }
    return null
}
