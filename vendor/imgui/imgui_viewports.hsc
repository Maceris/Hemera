package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section VIEWPORTS, PLATFORM WINDOWS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_VIEWPORTS_PORTED :: false

// [SECTION] VIEWPORTS, PLATFORM WINDOWS

viewport_get_debug_name :: fn(viewport : ptr[ImGuiViewport]) -> string {
    not_ported("ImGuiViewport::GetDebugName isn't ported")
}

/** Clear all Platform_XXX fields. Typically called on Platform Backend shutdown. */
platform_io_clear_platform_handlers :: fn(platform_io : ptr[mut ImGuiPlatformIO]) {
    not_ported("ImGuiPlatformIO::ClearPlatformHandlers isn't ported")
}

/** Clear all Renderer_XXX fields. Typically called on Renderer Backend shutdown. */
platform_io_clear_renderer_handlers :: fn(platform_io : ptr[mut ImGuiPlatformIO]) {
    not_ported("ImGuiPlatformIO::ClearRendererHandlers isn't ported")
}

get_main_viewport :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiViewport]? {
    not_ported("GetMainViewport isn't ported")
}

// FIXME: This leaks access to viewports not listed in PlatformIO.Viewports[]. Problematic? (#4236)
find_viewport_by_id :: fn(g : ptr[mut ImGuiContext], viewport_id : ImGuiID) -> ptr[mut ImGuiViewport]? {
    not_ported("FindViewportByID isn't ported")
}

find_viewport_by_platform_handle :: fn(g : ptr[mut ImGuiContext], platform_handle : rawptr) -> ptr[mut ImGuiViewport]? {
    not_ported("FindViewportByPlatformHandle isn't ported")
}

set_current_viewport :: fn(
    g : ptr[mut ImGuiContext],
    current_window : ptr[mut ImGuiWindow]?,
    viewport : ptr[mut ImGuiViewportP]
) {
    not_ported("SetCurrentViewport isn't ported")
}

set_window_viewport :: fn(window : ptr[mut ImGuiWindow], viewport : ptr[mut ImGuiViewportP]) {
    not_ported("SetWindowViewport isn't ported")
}

get_window_always_want_own_viewport :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("GetWindowAlwaysWantOwnViewport isn't ported")
}

/*
 * Heuristic, see #8948: depends on how backends handle OS-level parenting.
 * Due to how parent viewport stack is laid out, note that IsViewportAbove(a,b) isn't always the same as
 * !IsViewportAbove(b,a).
 */
is_viewport_above :: fn(
    g : ptr[mut ImGuiContext],
    potential_above : ptr[mut ImGuiViewportP],
    potential_below : ptr[mut ImGuiViewportP]
) -> bool {
    not_ported("IsViewportAbove isn't ported")
}

update_try_merge_window_into_host_viewport :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    viewport_dst : ptr[mut ImGuiViewportP]
) -> bool {
    not_ported("UpdateTryMergeWindowIntoHostViewport isn't ported")
}

// FIXME: handle 0 to N host viewports
update_try_merge_window_into_host_viewports :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    not_ported("UpdateTryMergeWindowIntoHostViewports isn't ported")
}

/*
 * Translate Dear ImGui windows when a Host Viewport has been moved
 * (This additionally keeps windows at the same place when ImGuiConfigFlags_ViewportsEnable is toggled!)
 */
translate_windows_in_viewport :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewportP],
    old_pos : ImVec2,
    new_pos : ImVec2,
    old_size : ImVec2,
    new_size : ImVec2
) {
    not_ported("TranslateWindowsInViewport isn't ported")
}

// Scale all windows (position, size). Use when e.g. changing DPI. (This is a lossy operation!)
scale_windows_in_viewport :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP], scale : f32) {
    not_ported("ScaleWindowsInViewport isn't ported")
}

/*
 * If the backend doesn't support ImGuiBackendFlags_HasMouseHoveredViewport or doesn't honor ImGuiViewportFlags_NoInputs
 * for it, we do a search ourselves. A) It won't take account of the possibility that non-imgui windows may be
 * in-between our dragged window and our target window. B) It requires Platform_GetWindowFocus to be implemented by
 * backend.
 */
find_hovered_viewport_from_platform_window_stack :: fn(
    g : ptr[mut ImGuiContext],
    mouse_platform_pos : ImVec2
) -> ptr[mut ImGuiViewportP]? {
    not_ported("FindHoveredViewportFromPlatformWindowStack isn't ported")
}

/*
 * Update viewports and monitor infos
 * Note that this is running even if 'ImGuiConfigFlags_ViewportsEnable' is not set, in order to clear unused viewports
 * (if any) and update monitor info.
 */
update_viewports_new_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateViewportsNewFrame isn't ported")
}

// Update user-facing viewport list (g.Viewports -> g.PlatformIO.Viewports after filtering out some)
update_viewports_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdateViewportsEndFrame isn't ported")
}

// FIXME: We should ideally refactor the system to call this every frame (we currently don't)
add_update_viewport :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    id : ImGuiID,
    pos : ImVec2,
    size : ImVec2,
    flags : ImGuiViewportFlags
) -> ptr[mut ImGuiViewportP]? {
    not_ported("AddUpdateViewport isn't ported")
}

destroy_viewport :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    not_ported("DestroyViewport isn't ported")
}

// FIXME-VIEWPORT: This is all super messy and ought to be clarified or rewritten.
window_select_viewport :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("WindowSelectViewport isn't ported")
}

window_sync_owned_viewport :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    parent_window_in_stack : ptr[mut ImGuiWindow]
) {
    not_ported("WindowSyncOwnedViewport isn't ported")
}

/*
 * Called by user at the end of the main loop, after EndFrame()
 * This will handle the creation/update of all OS windows via functions defined in the ImGuiPlatformIO api.
 */
update_platform_windows :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("UpdatePlatformWindows isn't ported")
}

/*
 * This is a default/basic function for performing the rendering/swap of multiple Platform Windows.
 * Custom renderers may prefer to not call this function at all, and instead iterate the publicly exposed platform data
 * and handle rendering/sync themselves. The Render/Swap functions stored in ImGuiPlatformIO are merely here to allow
 * for this helper to exist, but you can do it yourself: ImGuiPlatformIO& platform_io = ImGui::GetPlatformIO();
 * for (int i = 1; i < platform_io.Viewports.Size; i++)
 * if ((platform_io.Viewports[i]->Flags & ImGuiViewportFlags_Minimized) == 0)
 * MyRenderFunction(platform_io.Viewports[i], my_args);
 * for (int i = 1; i < platform_io.Viewports.Size; i++)
 * if ((platform_io.Viewports[i]->Flags & ImGuiViewportFlags_Minimized) == 0)
 * MySwapBufferFunction(platform_io.Viewports[i], my_args);
 */
render_platform_windows_default :: fn(
    g : ptr[mut ImGuiContext],
    platform_render_arg : rawptr,
    renderer_render_arg : rawptr
) {
    not_ported("RenderPlatformWindowsDefault isn't ported")
}

find_platform_monitor_for_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2) -> i32 {
    not_ported("FindPlatformMonitorForPos isn't ported")
}

/*
 * Search for the monitor with the largest intersection area with the given rectangle
 * We generally try to avoid searching loops but the monitor count should be very small here
 * FIXME-OPT: We could test the last monitor used for that viewport first, and early
 */
find_platform_monitor_for_rect :: fn(g : ptr[mut ImGuiContext], rect : ImRect) -> i32 {
    not_ported("FindPlatformMonitorForRect isn't ported")
}

/*
 * Update monitor from viewport rectangle (we'll use this info to clamp windows and save windows lost in a removed
 * monitor)
 */
update_viewport_platform_monitor :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    not_ported("UpdateViewportPlatformMonitor isn't ported")
}

// Return value is always != NULL, but don't hold on to it across frames.
get_viewport_platform_monitor :: fn(
    g : ptr[mut ImGuiContext],
    viewport_p : ptr[mut ImGuiViewport]
) -> ptr[ImGuiPlatformMonitor]? {
    not_ported("GetViewportPlatformMonitor isn't ported")
}

destroy_platform_window :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    not_ported("DestroyPlatformWindow isn't ported")
}

destroy_platform_windows :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("DestroyPlatformWindows isn't ported")
}
