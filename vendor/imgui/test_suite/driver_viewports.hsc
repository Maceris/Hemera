package imgui_test_suite

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import maps from "std:maps"
import testing from "std:testing"
import imgui from ".."

/*
 * Mock viewports: the platform backend upstream's suite runs its viewport tests over ("-viewport-mock"), ported from
 * the test engine's shared/imgui_app.cpp, Copyright (c) 2018-2026 Omar Cornut, under the MIT license in LICENSE.txt
 * (shared/LICENSE.txt, the same as the suite's). Its platform windows are never shown: each is a record, in memory, of
 * the place, size and title Dear ImGui gave it, which the backend's getters give back, on one 1920x1080 monitor, with
 * the main viewport's window at (100, 100). Its data is the context's io.backend_platform_user_data, so a context that
 * has a platform backend of its own can't have it.
 *
 * The API, for the driver and the tests:
 *
 * - viewports_mock_install(g): ImGuiConfigFlags_ViewportsEnable and the mock, on a context that hasn't begun its first
 *   frame, as the suite's app sets them up with "-viewport-mock". A test sets ImGuiTestFlags_RequireViewports to run
 *   with them (once the driver calls the hooks: DRIVER_VIEWPORTS_HOOKED).
 * - viewports_mock_after_render(g): what the app does after each render, update_platform_windows and
 *   render_platform_windows_default, when viewports are enabled; the driver calls it after every imgui.render.
 * - viewports_mock_shutdown(g): the platform windows destroyed and the mock's data freed, before destroy_context.
 * - viewports_mock_find_window(g, viewport): the mock's record of a viewport's platform window, for a test to read
 *   (pos, size, viewports_mock_window_title); null when the viewport has none.
 * - viewports_mock_focused_viewport_id(g): the viewport whose platform window has the OS focus.
 *
 * The driver's hooks, which context.hsc (the coordinator's) is to call:
 *
 * - run_test_with_vars, where ImGuiTestFlags_RequireViewports is checked: viewports_mock_install(ctx.ui_context) right
 *   after make_ui_context, before the first yield, and viewports_mock_shutdown(ctx.ui_context) right before
 *   imgui.destroy_context;
 * - yield, yield_with_draw_callbacks and run_test_with_vars's last render: viewports_mock_after_render(g) right after
 *   each imgui.render(g).
 */

/**
 * Whether context.hsc calls the hooks above. Until it does, a test with ImGuiTestFlags_RequireViewports is skipped,
 * since it would run without viewports and check nothing.
 */
DRIVER_VIEWPORTS_HOOKED :: true

// [SECTION] Mock backend for multi-viewports (Shared): The viewports are not visible

/*
 * FIXME: Add OS/WM emulating feature: resist moving.
 * FIXME: Add OS/WM emulating feature: resist resizing.
 */

/** A virtual window: ImGui_ImplMockViewport_ViewportData. */
MockViewportWindow :: struct {
    /** The viewport's ID. */
    id : imgui.ImGuiID,
    /** Where Dear ImGui last put it, in the platform's coordinates (pixels). */
    pos : imgui.ImVec2,
    /** Its size as Dear ImGui last set it, in pixels. */
    size : imgui.ImVec2,
    /** There's no getter so we don't mind if the title is truncated: its first title_count bytes. */
    title : u8[256],
    title_count : usize,
}

/** ImGui_ImplMockViewport_Data: the mock's state, in io.backend_platform_user_data. */
MockViewportsData :: struct {
    /** We can't store in viewport->PlatformUserData to allow combining with real backends. */
    windows : MockViewportWindow[..],
    /** The viewport whose platform window has the focus; 0 for none. */
    focused_viewport_id : imgui.ImGuiID,
}

/**
 * ImGui_ImplNullViewport_GetBackendData: the mock's state on a context.
 *
 * @return The data viewports_mock_install made, until viewports_mock_shutdown; null when it isn't installed.
 */
viewports_mock_data :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut MockViewportsData]? {
    if g.io.backend_platform_user_data == null {
        return null
    }
    return cast[ptr[mut MockViewportsData]](g.io.backend_platform_user_data)
}

/** The mock's state on a context it's installed on, as each of its handlers is called only there. */
viewports_mock_data_must :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut MockViewportsData] {
    return viewports_mock_data(g) or_else compute[ptr[mut MockViewportsData]] {
            assert(false, "the mock viewports aren't installed on this context")
            intrinsics.trap()
        }
}

/**
 * ImGui_ImplNullViewport_FindViewportData: the mock's record of a viewport's platform window.
 *
 * @return The record, in the mock's data until a platform window is made or destroyed; null when the viewport has no
 *     platform window, or the mock isn't installed.
 */
viewports_mock_find_window :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[imgui.ImGuiViewport]
) -> ptr[mut MockViewportWindow]? {
    bd :: viewports_mock_data(g) or_return null
    for &vd in bd.windows {
        if vd.id == viewport.id {
            return vd
        }
    }
    return null
}

/** The title Dear ImGui last gave a mock platform window, cut at 255 bytes; in the record, until it's retitled. */
viewports_mock_window_title :: fn(vd : ptr[MockViewportWindow]) -> string {
    return string_of_bytes(vd.title[0..<min(vd.title_count, vd.title.count)])
}

/** The viewport whose mock platform window has the OS focus; 0 for none, or when the mock isn't installed. */
viewports_mock_focused_viewport_id :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiID {
    bd :: viewports_mock_data(g) or_return 0
    return bd.focused_viewport_id
}

/**
 * ImGuiApp_InstallMockViewportsBackend, with what the suite's app does before it for "-viewport-mock": viewports
 * enabled, the platform and renderer handlers cleared and the mock's installed, both backend flags for viewports, one
 * monitor, and the main viewport's platform window at (100, 100). Call it before the context's first new_frame.
 */
viewports_mock_install :: fn(g : ptr[mut imgui.ImGuiContext]) {
    io :: &g.io
    assert(g.frame_count == 0, "the mock viewports are installed before the first frame")
    assert(io.backend_platform_user_data == null, "the mock viewports are installed on a context with no backend")
    io.config_flags |= imgui.ImGuiConfigFlags_ViewportsEnable

    platform_io :: &g.platform_io
    bd :: new(MockViewportsData)
    io.backend_platform_user_data = bd
    /*
     * Upstream's app installs the mock before the test engine sets its clipboard handlers, which ClearPlatformHandlers
     * would clear; the driver sets its own as it makes the context, so they're kept here.
     */
    get_clipboard_text :: platform_io.platform_get_clipboard_text_fn
    set_clipboard_text :: platform_io.platform_set_clipboard_text_fn
    imgui.platform_io_clear_platform_handlers(platform_io)
    imgui.platform_io_clear_renderer_handlers(platform_io)
    platform_io.platform_get_clipboard_text_fn = get_clipboard_text
    platform_io.platform_set_clipboard_text_fn = set_clipboard_text

    io.backend_flags |= imgui.ImGuiBackendFlags_PlatformHasViewports | imgui.ImGuiBackendFlags_RendererHasViewports

    // This data may be filled in already, in case we use a mock viewports with a regular backend like GLFW/SDL.
    main_viewport :: imgui.get_main_viewport(g) or_else intrinsics.trap()
    if main_viewport.platform_user_data == null && main_viewport.platform_handle == null {
        monitor := imgui.ImGuiPlatformMonitor.{}
        monitor.dpi_scale = 1.0
        monitor.main_pos = f32.[0, 0]
        monitor.main_size = f32.[1920, 1080]
        monitor.work_pos = f32.[0, 0]
        monitor.work_size = f32.[1920, 1000]
        runtime.array_reset(&platform_io.monitors)
        runtime.array_add(&platform_io.monitors, monitor)
        /*
         * This is merely to satisfy ErrorCheckNewFrameSanityChecks()
         * Upstream stores (void*)-1; the mock's data is a pointer that's never null too, and is told apart the same
         * way.
         */
        main_viewport.platform_user_data = bd
    }
    {
        vd := MockViewportWindow.{}
        vd.id = main_viewport.id
        vd.pos = f32.[100, 100]
        vd.size = f32.[1600, 1200]
        runtime.array_add(&bd.windows, vd)
    }

    platform_io.platform_create_window = mock_create_window
    platform_io.platform_destroy_window = mock_destroy_window
    platform_io.platform_show_window = mock_show_window
    platform_io.platform_set_window_pos = mock_set_window_pos
    platform_io.platform_get_window_pos = mock_get_window_pos
    platform_io.platform_set_window_size = mock_set_window_size
    platform_io.platform_get_window_size = mock_get_window_size
    platform_io.platform_get_window_dpi_scale = mock_get_window_dpi_scale
    platform_io.platform_set_window_focus = mock_set_window_focus
    platform_io.platform_get_window_focus = mock_get_window_focus
    platform_io.platform_get_window_minimized = mock_get_window_minimized
    platform_io.platform_set_window_title = mock_set_window_title
    platform_io.platform_on_changed_viewport = mock_on_changed_viewport
    platform_io.platform_render_window = null
    platform_io.platform_swap_buffers = mock_swap_buffers
    platform_io.platform_set_window_alpha = mock_set_window_alpha

    // Disable existing rendering backend as well, if any
    platform_io.renderer_create_window = null
    platform_io.renderer_destroy_window = null
    platform_io.renderer_set_window_size = null
    /*
     * Upstream's Renderer_RenderWindow is its null renderer's, which marks the textures made and updated and runs the
     * draw callbacks; the driver has no renderer for the main viewport either (yield_with_draw_callbacks runs its
     * callbacks), so the other viewports get none.
     */
    platform_io.renderer_render_window = null
    platform_io.renderer_swap_buffers = null
}

/**
 * The suite's app's render, for the platform windows: update_platform_windows and render_platform_windows_default,
 * when viewports are enabled. Call it after each imgui.render, before the next new_frame.
 */
viewports_mock_after_render :: fn(g : ptr[mut imgui.ImGuiContext]) {
    if (g.io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
        imgui.update_platform_windows(g)
        imgui.render_platform_windows_default(g)
    }
}

/**
 * What a backend's shutdown does, for the mock: every platform window destroyed (destroy_platform_windows), the
 * handlers cleared and the mock's data freed. Call it before destroy_context; nothing when the mock isn't installed.
 */
viewports_mock_shutdown :: fn(g : ptr[mut imgui.ImGuiContext]) {
    bd :: viewports_mock_data(g) or_return void
    imgui.destroy_platform_windows(g)
    platform_io :: &g.platform_io
    get_clipboard_text :: platform_io.platform_get_clipboard_text_fn
    set_clipboard_text :: platform_io.platform_set_clipboard_text_fn
    imgui.platform_io_clear_platform_handlers(platform_io)
    platform_io.platform_get_clipboard_text_fn = get_clipboard_text
    platform_io.platform_set_clipboard_text_fn = set_clipboard_text
    g.io.backend_flags &= ~(imgui.ImGuiBackendFlags_PlatformHasViewports | imgui.ImGuiBackendFlags_RendererHasViewports)
    g.io.backend_platform_user_data = null
    runtime.array_free(&bd.windows)
    free(bd)
}

/** Platform_CreateWindow: a record of the viewport's window, where and as big as the viewport is. */
mock_create_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: viewports_mock_data_must(g)
    vd := MockViewportWindow.{}
    vd.id = viewport.id
    vd.pos = viewport.pos
    vd.size = viewport.size
    runtime.array_add(&bd.windows, vd)
}

/** Platform_DestroyWindow: the viewport's record dropped, and the focus given to the viewport that was below it. */
mock_destroy_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: viewports_mock_data_must(g)
    for vd, n in bd.windows {
        if vd.id == viewport.id {
            runtime.array_remove(&bd.windows, n)
            break
        }
    }

    // Transfer focus to previous viewport
    if bd.focused_viewport_id == viewport.id {
        top_most_viewport_under_this_one : ptr[mut imgui.ImGuiViewportP]? = null
        for other_viewport in g.viewports {
            if cast[ptr[mut imgui.ImGuiViewport]](other_viewport) == viewport {
                continue
            }
            higher :: match top_most_viewport_under_this_one {
                case Some(top_most) => top_most.last_focused_stamp_count < other_viewport.last_focused_stamp_count
                case None => true
            }
            if higher {
                top_most_viewport_under_this_one = other_viewport
            }
        }
        bd.focused_viewport_id = 0
        match top_most_viewport_under_this_one {
            case Some(top_most) => {
                bd.focused_viewport_id = top_most.id
            }
            case None => {}
        }
    }

    /*
     * Because default backends tend to create data for main viewport during init we give them a change of destroying
     * it. (otherwise we could null the PlatformUserData/RendererUserData fields would it would lead to a leak when
     * using that strange mock-viewport + real backend debug feature)
     * Upstream calls the real backend's Platform_DestroyWindow first, when there's one; here there never is.
     */
    if viewport.platform_user_data == cast[rawptr](bd) {
        viewport.platform_user_data = null
    }
}

/** Platform_ShowWindow: nothing, as the windows aren't visible. */
mock_show_window :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {}

/** Platform_SetWindowPos: the record moved. */
mock_set_window_pos :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    pos : imgui.ImVec2
) {
    match viewports_mock_find_window(g, viewport) {
        case Some(vd) => {
            vd.pos = pos
        }
        case None => {}
    }
}

/**
 * Platform_GetWindowPos: where the record is.
 * Upstream asks a real backend for the main viewport's, when there's one; here there never is.
 */
mock_get_window_pos :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> imgui.ImVec2 {
    vd :: viewports_mock_find_window(g, viewport) or_else compute[ptr[mut MockViewportWindow]] {
            assert(false, "the mock viewports have no window for this viewport")
            intrinsics.trap()
        }
    return vd.pos
}

/** Platform_SetWindowSize: the record resized. */
mock_set_window_size :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    size : imgui.ImVec2
) {
    match viewports_mock_find_window(g, viewport) {
        case Some(vd) => {
            vd.size = size
        }
        case None => {}
    }
}

/**
 * Platform_GetWindowSize: the record's size.
 * Upstream asks a real backend for the main viewport's, when there's one; here there never is.
 */
mock_get_window_size :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> imgui.ImVec2 {
    vd :: viewports_mock_find_window(g, viewport) or_else compute[ptr[mut MockViewportWindow]] {
            assert(false, "the mock viewports have no window for this viewport")
            intrinsics.trap()
        }
    return vd.size
}

/** Platform_GetWindowDpiScale: 1, for every window. */
mock_get_window_dpi_scale :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> f32 {
    return 1.0
}

/** Platform_SetWindowFocus: the viewport's window has the focus. */
mock_set_window_focus :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    bd :: viewports_mock_data_must(g)
    bd.focused_viewport_id = viewport.id
}

/** Platform_GetWindowFocus: whether the viewport's window has the focus. */
mock_get_window_focus :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> bool {
    bd :: viewports_mock_data_must(g)
    return viewport.id == bd.focused_viewport_id
}

/** Platform_GetWindowMinimized: never. */
mock_get_window_minimized :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) -> bool {
    return false
}

/** Platform_SetWindowTitle: the record's title, cut at 255 bytes. */
mock_set_window_title :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], title : string) {
    match viewports_mock_find_window(g, viewport) {
        case Some(vd) => {
            bytes :: string_bytes(title)
            // ImFormatString's truncation: room for the terminating zero upstream's buffer keeps
            count :: min(bytes.count, vd.title.count - 1)
            for i in 0..<count {
                vd.title[i] = bytes[i]
            }
            vd.title_count = count
        }
        case None => {}
    }
}

/**
 * Platform_OnChangedViewport: [DEBUG] Display a rectangle in main viewport corresponding to our virtual viewports (only
 * meaningful when they overlap of course). Ideally we should do that before the main viewport render, but let's hook
 * wherever we can...
 */
mock_on_changed_viewport :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    main_viewport :: imgui.get_main_viewport(g) or_else intrinsics.trap()
    if viewport != main_viewport {
        r :: imgui.viewport_p_get_main_rect(cast[ptr[imgui.ImGuiViewportP]](viewport))
        match imgui.get_foreground_draw_list(g, main_viewport) {
            case Some(draw_list) => {
                imgui.draw_list_add_rect(draw_list, r.min, r.max, imgui.im_col32(255, 0, 0, 255), 0.0, 3.0)
            }
            case None => {}
        }
    }
}

/** Platform_SwapBuffers: nothing. */
mock_swap_buffers :: fn(
    g : ptr[mut imgui.ImGuiContext],
    viewport : ptr[mut imgui.ImGuiViewport],
    render_arg : rawptr
) {}

/** Platform_SetWindowAlpha: nothing. */
mock_set_window_alpha :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport], alpha : f32) {}

// [SECTION] The mock's own tests

/*
 * They run frames by hand, as the app's loop does (new_frame, the GUI, render, viewports_mock_after_render), since
 * yield doesn't call the hooks yet.
 */

/** A context as a test gets one, with the mock viewports installed; free it with free_mock_viewports_context. */
new_mock_viewports_context :: fn() -> ptr[mut imgui.ImGuiContext] {
    engine :: new(ImGuiTestEngine)
    g :: make_ui_context(engine)
    viewports_mock_install(g)
    return g
}

free_mock_viewports_context :: fn(g : ptr[mut imgui.ImGuiContext]) {
    engine :: engine_of(g)
    viewports_mock_shutdown(g)
    imgui.destroy_context(g)
    maps.map_free(&engine.items)
    free(engine)
}

/** A frame with a window "Out" at pos, set every frame, rendered and its platform windows updated. */
mock_viewports_frame :: fn(g : ptr[mut imgui.ImGuiContext], pos : imgui.ImVec2) -> ptr[mut imgui.ImGuiWindow] {
    imgui.new_frame(g)
    imgui.set_next_window_pos(g, pos, imgui.ImGuiCond.Always)
    imgui.set_next_window_size(g, f32.[200, 100], imgui.ImGuiCond.Always)
    _ = imgui.begin(g, "Out###Window", null, imgui.ImGuiWindowFlags_NoSavedSettings)
    imgui.text_unformatted(g, "hello!")
    window :: imgui.get_current_window(g)
    imgui.end(g)
    imgui.render(g)
    viewports_mock_after_render(g)
    return window
}

/** Installing the mock enables viewports over one monitor, and puts the main viewport's window at (100, 100). */
driver_viewports_mock_install #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_mock_viewports_context()
    defer free_mock_viewports_context(g)
    testing.expect(t, (g.io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0, "viewports enabled")
    testing.expect_eq(t, g.platform_io.monitors.count, 1, "one monitor")
    testing.expect(t, g.platform_io.platform_get_clipboard_text_fn != null, "the driver's clipboard kept")
    _ = mock_viewports_frame(g, f32.[300, 300])
    main_viewport :: imgui.main_viewport_p(g)
    testing.expect(t, main_viewport.pos.x == 100 && main_viewport.pos.y == 100, "the main viewport at its window")
    testing.expect(
        t,
        main_viewport.size.x == DISPLAY_SIZE.x && main_viewport.size.y == DISPLAY_SIZE.y,
        "as big as the display"
    )
    return .Ok
}

/** A window out of the main viewport gets a mock platform window, which follows it, titled with its name. */
driver_viewports_mock_windows_follow #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_mock_viewports_context()
    defer free_mock_viewports_context(g)
    window := mock_viewports_frame(g, f32.[20, 20])
    window = mock_viewports_frame(g, f32.[20, 20])
    testing.require(t, window.viewport_owned, "a window out of the main viewport owns one")?
    viewport :: cast[ptr[imgui.ImGuiViewport]](imgui.window_must_viewport(window))
    vd :: viewports_mock_find_window(g, viewport) or_else compute[ptr[mut MockViewportWindow]] {
            return testing.require(t, false, "the mock made its platform window")
        }
    testing.expect(t, vd.pos.x == 20 && vd.pos.y == 20, "at the window's place")
    testing.expect(t, vd.size.x == 200 && vd.size.y == 100, "of its size")
    testing.expect(t, viewports_mock_window_title(vd) == "Out", "titled with its shown name")

    _ = mock_viewports_frame(g, f32.[30, 40])
    moved :: viewports_mock_find_window(g, viewport) or_else compute[ptr[mut MockViewportWindow]] {
            return testing.require(t, false, "the platform window is still there")
        }
    testing.expect(t, moved.pos.x == 30 && moved.pos.y == 40, "moved with the window")
    return .Ok
}

/** A window gone, its viewport's mock platform window goes, and so does the focus it had. */
driver_viewports_mock_windows_destroyed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_mock_viewports_context()
    defer free_mock_viewports_context(g)
    window := mock_viewports_frame(g, f32.[20, 20])
    window = mock_viewports_frame(g, f32.[20, 20])
    viewport :: imgui.window_must_viewport(window)
    match g.platform_io.platform_set_window_focus {
        case Some(set_window_focus) => set_window_focus(g, cast[ptr[mut imgui.ImGuiViewport]](viewport))
        case None => return testing.require(t, false, "the mock sets the focus")
    }
    testing.expect_eq(t, viewports_mock_focused_viewport_id(g), viewport.id, "its platform window focused")
    bd :: viewports_mock_data(g) or_else compute[ptr[mut MockViewportsData]] {
            return testing.require(t, false, "the mock is installed")
        }
    testing.expect_eq(t, bd.windows.count, 2, "the main viewport's and the window's")

    // Frames without the window
    for frame in 0..<3 {
        imgui.new_frame(g)
        imgui.render(g)
        viewports_mock_after_render(g)
    }
    testing.expect_eq(t, bd.windows.count, 1, "its platform window destroyed")
    testing.expect_eq(
        t,
        viewports_mock_focused_viewport_id(g),
        imgui.IMGUI_VIEWPORT_DEFAULT_ID,
        "the focus given to the main viewport's"
    )
    return .Ok
}
