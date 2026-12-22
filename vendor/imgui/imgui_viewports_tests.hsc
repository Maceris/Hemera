package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of VIEWPORTS, PLATFORM WINDOWS with ImGuiConfigFlags_ViewportsEnable, upstream's behavior as the expectation.
 * Their platform backend is a mock of the test's own, as the suite's (test_driver/driver_viewports.hsc) is: platform
 * windows that are records in memory, on one 1920x1080 monitor, with the main viewport's window at (100, 100).
 */

/** A mock platform window: the viewport it's for, where and how big Dear ImGui last made it, and its title. */
VpTestWindow :: struct {
    id          : ImGuiID,
    pos         : ImVec2,
    size        : ImVec2,
    title       : u8[64],
    title_count : usize,
}

/** The mock platform backend's state, in io.backend_platform_user_data. */
VpTestBackend :: struct {
    windows : VpTestWindow[..],
    /** How many platform windows were made and destroyed. */
    created : i32,
    destroyed : i32,
}

vp_test_backend :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut VpTestBackend] {
    assert(g.io.backend_platform_user_data != null, "the mock platform backend is installed")
    return cast[ptr[mut VpTestBackend]](g.io.backend_platform_user_data)
}

/** A viewport's mock platform window; null when it has none. */
vp_test_find_window :: fn(g : ptr[mut ImGuiContext], viewport : ptr[ImGuiViewport]) -> ptr[mut VpTestWindow]? {
    for &window in vp_test_backend(g).windows {
        if window.id == viewport.id {
            return window
        }
    }
    return null
}

vp_test_create_window :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) {
    bd :: vp_test_backend(g)
    runtime.array_add(&bd.windows, VpTestWindow.{id = viewport.id, pos = viewport.pos, size = viewport.size})
    bd.created += 1
}

vp_test_destroy_window :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) {
    bd :: vp_test_backend(g)
    for window, n in bd.windows {
        if window.id == viewport.id {
            runtime.array_remove(&bd.windows, n)
            bd.destroyed += 1
            break
        }
    }
    if viewport.platform_user_data == cast[rawptr](bd) {
        viewport.platform_user_data = null
    }
}

vp_test_show_window :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) {}

vp_test_set_window_pos :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport], pos : ImVec2) {
    match vp_test_find_window(g, viewport) {
        case Some(window) => {
            window.pos = pos
        }
        case None => {}
    }
}

vp_test_get_window_pos :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) -> ImVec2 {
    window :: vp_test_find_window(g, viewport) or_else intrinsics.trap()
    return window.pos
}

vp_test_set_window_size :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport], size : ImVec2) {
    match vp_test_find_window(g, viewport) {
        case Some(window) => {
            window.size = size
        }
        case None => {}
    }
}

vp_test_get_window_size :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport]) -> ImVec2 {
    window :: vp_test_find_window(g, viewport) or_else intrinsics.trap()
    return window.size
}

vp_test_set_window_title :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewport], title : string) {
    match vp_test_find_window(g, viewport) {
        case Some(window) => {
            bytes :: string_bytes(title)
            count :: min(bytes.count, window.title.count)
            for i in 0..<count {
                window.title[i] = bytes[i]
            }
            window.title_count = count
        }
        case None => {}
    }
}

/** A context with viewports enabled over the mock backend, before its first frame. */
new_viewports_ui :: fn() -> ptr[mut UiFixture] {
    ui :: new_ui()
    g :: ui.g
    g.io.config_flags |= ImGuiConfigFlags_ViewportsEnable
    g.io.backend_flags |= ImGuiBackendFlags_PlatformHasViewports | ImGuiBackendFlags_RendererHasViewports
    bd :: new(VpTestBackend)
    g.io.backend_platform_user_data = bd
    runtime.array_add(
        &g.platform_io.monitors,
        ImGuiPlatformMonitor.{
            main_pos = f32.[0, 0],
            main_size = f32.[1920, 1080],
            work_pos = f32.[0, 0],
            work_size = f32.[1920, 1000],
            dpi_scale = 1,
        }
    )
    main_viewport :: main_viewport_p(g)
    main_viewport.platform_user_data = bd
    runtime.array_add(&bd.windows, VpTestWindow.{id = main_viewport.id, pos = f32.[100, 100], size = f32.[640, 480]})
    pio :: &g.platform_io
    pio.platform_create_window = vp_test_create_window
    pio.platform_destroy_window = vp_test_destroy_window
    pio.platform_show_window = vp_test_show_window
    pio.platform_set_window_pos = vp_test_set_window_pos
    pio.platform_get_window_pos = vp_test_get_window_pos
    pio.platform_set_window_size = vp_test_set_window_size
    pio.platform_get_window_size = vp_test_get_window_size
    pio.platform_set_window_title = vp_test_set_window_title
    return ui
}

free_viewports_ui :: fn(ui : ptr[mut UiFixture]) {
    g :: ui.g
    destroy_platform_windows(g)
    bd :: vp_test_backend(g)
    g.io.backend_platform_user_data = null
    runtime.array_free(&bd.windows)
    free(bd)
    free_ui(ui)
}

/**
 * A frame with viewports, the mouse where asked: "Test Window", 200x200 at (20, 20) in the main viewport's work area
 * the first time, then rendered and its platform windows updated, as an application's main loop does.
 */
run_viewports_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool) -> ptr[mut ImGuiWindow] {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    main_viewport :: main_viewport_p(g)
    set_next_window_size(g, f32.[200, 200], ImGuiCond.FirstUseEver)
    set_next_window_pos(g, main_viewport.work_pos + f32.[20, 20], ImGuiCond.FirstUseEver)
    _ = begin(g, "Test Window", null, ImGuiWindowFlags_NoSavedSettings)
    text_unformatted(g, "hello!")
    window :: get_current_window(g)
    end(g)
    render(g)
    update_platform_windows(g)
    render_platform_windows_default(g)
    return window
}

/** Drag a window by its title bar so it ends at a place: press there, move in two steps, and let go. */
drag_window_to :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], pos : ImVec2) {
    grab :: f32.[60, 8]
    start :: window.pos + grab
    _ = run_viewports_frame(g, start, false)
    _ = run_viewports_frame(g, start, true)
    _ = run_viewports_frame(g, (start + pos + grab) * 0.5, true)
    _ = run_viewports_frame(g, pos + grab, true)
    _ = run_viewports_frame(g, pos + grab, false)
    _ = run_viewports_frame(g, pos + grab, false)
}

/** Where the mouse is out of every window, in the main viewport. */
VP_NOWHERE :: f32.[700, 500]

a_window_dragged_out_of_the_main_viewport_gets_its_own #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_viewports_ui()
    defer free_viewports_ui(ui)
    g :: ui.g
    window :: run_viewports_frame(g, VP_NOWHERE, false)
    _ = run_viewports_frame(g, VP_NOWHERE, false)
    main_viewport :: main_viewport_p(g)
    testing.expect(t, main_viewport.pos.x == 100 && main_viewport.pos.y == 100, "the main viewport is at its window")
    testing.expect(t, window.pos.x == 120 && window.pos.y == 120, "the window is at (20, 20) in it")
    testing.expect(t, window.viewport == main_viewport, "in the main viewport")
    testing.expect(t, !window.viewport_owned, "which it doesn't own")
    testing.expect_eq(t, vp_test_backend(g).windows.count, 1, "the main viewport's is the only platform window")

    // Outside, create its own viewport
    out :: main_viewport.pos - f32.[20, 20]
    drag_window_to(g, window, out)
    testing.expect(t, window.pos.x == out.x && window.pos.y == out.y, "dragged where it was let go")
    testing.expect(t, window.viewport != main_viewport, "out of the main viewport")
    testing.expect(t, window.viewport_owned, "into one it owns")
    own :: window_must_viewport(window)
    testing.expect(t, is_window(own.window, window), "whose window it is")
    testing.expect(t, own.pos.x == out.x && own.pos.y == out.y, "where the window is")
    testing.expect(t, own.platform_window_created, "with a platform window")
    platform_window :: vp_test_find_window(g, cast[ptr[ImGuiViewport]](own)) or_else compute[ptr[mut VpTestWindow]] {
            return testing.require(t, false, "the backend made a window for it")
        }
    testing.expect(t, platform_window.pos.x == out.x && platform_window.pos.y == out.y, "at the window's place")
    testing.expect(
        t,
        platform_window.size.x == window.size.x && platform_window.size.y == window.size.y,
        "of the window's size"
    )
    testing.expect(
        t,
        string_of_bytes(platform_window.title[0..<min(platform_window.title_count, platform_window.title.count)])
            == "Test Window",
        "titled with the window's name"
    )
    testing.expect_eq(t, g.platform_io.viewports.count, 2, "both viewports listed for the platform")
    return .Ok
}

a_window_in_its_own_viewport_moves_its_platform_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_viewports_ui()
    defer free_viewports_ui(ui)
    g :: ui.g
    window :: run_viewports_frame(g, VP_NOWHERE, false)
    _ = run_viewports_frame(g, VP_NOWHERE, false)
    drag_window_to(g, window, f32.[80, 80])
    own :: window_must_viewport(window)
    testing.require(t, window.viewport_owned, "out of the main viewport, into its own")?

    // Still outside the main viewport: the platform window follows
    drag_window_to(g, window, f32.[40, 60])
    testing.expect(t, window.viewport == own, "it keeps its viewport")
    testing.expect(t, own.pos.x == 40 && own.pos.y == 60, "which follows it")
    platform_window :: vp_test_find_window(g, cast[ptr[ImGuiViewport]](own)) or_else compute[ptr[mut VpTestWindow]] {
            return testing.require(t, false, "its platform window is still there")
        }
    testing.expect(t, platform_window.pos.x == 40 && platform_window.pos.y == 60, "and so does its platform window")
    testing.expect_eq(t, vp_test_backend(g).created, 1, "the same platform window, moved")
    return .Ok
}

a_window_dragged_back_merges_into_the_main_viewport #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_viewports_ui()
    defer free_viewports_ui(ui)
    g :: ui.g
    window :: run_viewports_frame(g, VP_NOWHERE, false)
    _ = run_viewports_frame(g, VP_NOWHERE, false)
    main_viewport :: main_viewport_p(g)
    drag_window_to(g, window, main_viewport.pos - f32.[20, 20])
    testing.require(t, window.viewport_owned, "out of the main viewport, into its own")?
    own_id :: window_must_viewport(window).id

    // Back inside
    inside :: main_viewport.work_pos + f32.[20, 20]
    drag_window_to(g, window, inside)
    testing.expect(t, window.viewport == main_viewport, "merged back into the main viewport")
    testing.expect(t, !window.viewport_owned, "which it doesn't own")
    testing.expect(t, main_viewport.window == null, "and no window does")
    testing.expect(t, window.pos.x == inside.x && window.pos.y == inside.y, "where it was let go")
    testing.expect_eq(t, vp_test_backend(g).destroyed, 1, "its platform window destroyed")
    testing.expect_eq(t, vp_test_backend(g).windows.count, 1, "leaving the main viewport's")

    // The viewport it left is erased after two frames unused
    _ = run_viewports_frame(g, VP_NOWHERE, false)
    _ = run_viewports_frame(g, VP_NOWHERE, false)
    testing.expect(t, find_viewport_by_id(g, own_id) == null, "its viewport erased")
    testing.expect_eq(t, g.viewports.count, 1, "leaving the main one")
    return .Ok
}

viewports_off_keep_every_window_in_the_main_viewport #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    _ = run_window_frame(g, NOWHERE, false)
    set_window_pos_str(g, "W", f32.[-300, -300])
    _ = run_window_frame(g, NOWHERE, false)
    testing.expect(t, window.viewport == main_viewport_p(g), "a window off the display stays in the main viewport")
    testing.expect_eq(t, g.viewports.count, 1, "and no viewport is made")
    // Without viewports, update_platform_windows only marks the frame's platform windows updated
    update_platform_windows(g)
    testing.expect_eq(t, g.frame_count_platform_ended, g.frame_count, "the frame's platform windows updated")
    return .Ok
}

platform_monitors_are_found_by_point_and_by_overlap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    testing.expect_eq(t, find_platform_monitor_for_rect(g, ImRect.{f32.[0, 0], f32.[10, 10]}), -1, "no monitors")
    runtime.array_add(
        &g.platform_io.monitors,
        ImGuiPlatformMonitor.{main_pos = f32.[0, 0], main_size = f32.[1000, 800], dpi_scale = 1}
    )
    runtime.array_add(
        &g.platform_io.monitors,
        ImGuiPlatformMonitor.{main_pos = f32.[1000, 0], main_size = f32.[1000, 800], dpi_scale = 2}
    )
    testing.expect_eq(t, find_platform_monitor_for_pos(g, f32.[10, 10]), 0, "a point on the first")
    testing.expect_eq(t, find_platform_monitor_for_pos(g, f32.[1500, 10]), 1, "a point on the second")
    testing.expect_eq(t, find_platform_monitor_for_pos(g, f32.[-5, 10]), -1, "a point on neither")
    testing.expect_eq(
        t,
        find_platform_monitor_for_rect(g, ImRect.{f32.[900, 0], f32.[1300, 100]}),
        1,
        "a rectangle mostly on the second"
    )
    testing.expect_eq(
        t,
        find_platform_monitor_for_rect(g, ImRect.{f32.[-500, -500], f32.[-400, -400]}),
        0,
        "one on neither falls back to the first"
    )
    return .Ok
}
