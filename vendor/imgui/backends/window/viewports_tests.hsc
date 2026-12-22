package imgui_impl_window

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import time from "std:time"
import window from "std:window"
import imgui from "vendor:imgui"

/*
 * Tests of the backend's multiple viewports, over real std/window windows: a context with
 * ImGuiConfigFlags_ViewportsEnable, the main window opened hidden, and a Dear ImGui window put outside it, which gets a
 * platform window of its own. No renderer draws them: the context says it has one (RendererHasViewports) so Dear ImGui
 * keeps viewports on, and the platform windows are shown blank. Where std/window can't open a window (a system it has
 * no backend on, or no desktop), they skip.
 */

#if OS == .Windows {
    /** user32.dll, for what the tests read of a window that std/window doesn't give. */
    USER32 :: #library("user32")

    GetWindowTextW #foreign(USER32) : fn(handle : rawptr, text : ptr[mut u16], count : i32) -> i32 : ---
    GetLayeredWindowAttributes #foreign(USER32) : fn(
        handle : rawptr,
        key : ptr[mut u32],
        alpha : ptr[mut u8],
        flags : ptr[mut u32]
    ) -> i32 : ---
    SetCapture #foreign(USER32)      : fn(handle : rawptr) -> rawptr : ---
    ReleaseCapture #foreign(USER32)  : fn() -> i32                   : ---
    GetCapture #foreign(USER32)      : fn() -> rawptr                : ---
    IsWindowVisible #foreign(USER32) : fn(handle : rawptr) -> i32    : ---
}

/** How long a test waits for a frame to show what it expects, in nanoseconds: 5 seconds. */
WAIT_NANOSECONDS : i64 : 5000000000

/** A context with viewports over the backend, its main window, and the Dear ImGui window each frame submits. */
ViewportsFixture :: struct {
    g : ptr[mut imgui.ImGuiContext],
    /** The main window, opened hidden. */
    win : ptr[mut window.Window],
    bd : ptr[mut Data],
    /** The Dear ImGui window's name. */
    name : string,
    /** Where it's put each frame, on the desktop, and its size, in pixels. */
    pos : imgui.ImVec2,
    size : imgui.ImVec2,
    /** Whether it's submitted: a window not submitted closes, and its platform window goes. */
    shown : bool,
    /** Its viewport's alpha each frame: Dear ImGui sets 1 at each new_frame, and docking lowers it while dragging. */
    alpha : f32,
}

/**
 * Open the main window hidden at a place in the primary display's work area, 400 by 300 pixels, and a context over
 * it with viewports on, the backend started; or skip when there's no window or display.
 *
 * @return The fixture, which free_viewports_fixture frees; Skipped when there's no window here.
 */
new_viewports_fixture :: fn(t : ptr[mut testing.T]) -> Result[ptr[mut ViewportsFixture], testing.Stopped] {
    return new_viewports_fixture_sized(t, window.Size.{width = 400, height = 300})
}

/**
 * Open the main window hidden at a place in the primary display's work area, at a size, and a context over it with
 * viewports on, the backend started; or skip when there's no window or display.
 *
 * @param size The main window's drawing area, in the display's own pixels.
 * @return The fixture, which free_viewports_fixture frees; Skipped when there's no window here.
 */
new_viewports_fixture_sized :: fn(
    t : ptr[mut testing.T],
    size : window.Size
) -> Result[ptr[mut ViewportsFixture], testing.Stopped] {
    monitors := window.monitors()
    if monitors.count == 0 {
        runtime.array_free(&monitors)
        _ = testing.skip(t, "no display")
        return .Error(.Skipped)
    }
    home :: monitors[0].work_position
    runtime.array_free(&monitors)
    options :: window.Options.{
        title = "imgui_impl_window viewports test",
        width = size.width,
        height = size.height,
        visible = false,
        position = window.Point.{x = home.x + 40, y = home.y + 40},
    }
    match window.open(options) {
        case Ok(win) => {
            // Options' size is at 100% scale: the display's own pixels by set_size
            window.set_size(win, size)
            f :: new(ViewportsFixture)
            f.win = win
            f.g = imgui.create_context()
            io :: &f.g.io
            // No imgui.ini read or written beside the tests
            io.ini_filename = ""
            io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures
                | imgui.ImGuiBackendFlags_RendererHasViewports
            io.config_flags |= imgui.ImGuiConfigFlags_ViewportsEnable
            // The platform windows owned by the main one, so the backend's owners are tested
            io.config_viewports_no_default_parent = false
            f.bd = init(io, win)
            f.name = "Viewport Test"
            f.size = f32.[200, 150]
            f.alpha = 1
            return .Ok(f)
        }
        case Error(_) => {
            _ = testing.skip(t, "std/window can't open a window here")
            return .Error(.Skipped)
        }
    }
}

/** Stop the backend, which destroys the platform windows, then the context, and close the main window. */
free_viewports_fixture :: fn(f : ptr[mut ViewportsFixture]) {
    shutdown(&f.g.io, f.bd)
    imgui.destroy_context(f.g)
    window.close(f.win)
    free(f)
}

/** The main viewport's place on the desktop, its window's. */
main_pos :: fn(f : ptr[ViewportsFixture]) -> imgui.ImVec2 {
    origin :: window.screen_position(f.win)
    return f32.[cast[f32](origin.x), cast[f32](origin.y)]
}

/**
 * A frame, as an application's main loop with viewports has it: the main window's events to the backend, the
 * backend's and Dear ImGui's new frame, the test window when shown, render, and the platform windows updated.
 */
viewports_frame :: fn(f : ptr[mut ViewportsFixture]) {
    g :: f.g
    for event in window.poll_events(f.win) {
        process_event(&g.io, event)
    }
    new_frame(&g.io, f.bd)
    imgui.new_frame(g)
    if f.shown {
        imgui.set_next_window_pos(g, f.pos, .Always)
        imgui.set_next_window_size(g, f.size, .Always)
        flags :: imgui.ImGuiWindowFlags_NoSavedSettings | imgui.ImGuiWindowFlags_NoFocusOnAppearing
        _ = imgui.begin(g, f.name, null, flags)
        imgui.text_unformatted(g, "hello")
        match imgui.get_current_window(g).viewport {
            case Some(viewport) => {
                if f.alpha != 1 {
                    viewport.alpha = f.alpha
                }
            }
            case None => {}
        }
        imgui.end(g)
    }
    imgui.render(g)
    imgui.update_platform_windows(g)
    imgui.render_platform_windows_default(g)
}

/** Whether a wait that started at start is past WAIT_NANOSECONDS. */
timed_out :: fn(start : runtime.MonotonicTime) -> bool {
    waited :: runtime.duration_between(start, time.monotonic())
    return waited.seconds * 1000000000 + cast[i64](waited.nanos) > WAIT_NANOSECONDS
}

/** The test window's viewport, when it owns one with a platform window from the backend; null otherwise. */
own_viewport :: fn(f : ptr[mut ViewportsFixture]) -> ptr[mut imgui.ImGuiViewport]? {
    imgui_window :: imgui.find_window_by_name(f.g, f.name) or_return null
    if !imgui_window.viewport_owned {
        return null
    }
    viewport_p :: imgui_window.viewport or_return null
    viewport :: cast[ptr[mut imgui.ImGuiViewport]](viewport_p)
    if !viewport_p.platform_window_created || window_from_viewport(viewport) == null {
        return null
    }
    return viewport
}

/** Frames until the test window owns a viewport with a platform window, at most WAIT_NANOSECONDS. */
frames_until_own_viewport :: fn(f : ptr[mut ViewportsFixture]) -> ptr[mut imgui.ImGuiViewport]? {
    start :: time.monotonic()
    loop {
        viewports_frame(f)
        match own_viewport(f) {
            case Some(viewport) => return viewport
            case None => {}
        }
        if timed_out(start) {
            return null
        }
    }
}

/** Whether a platform window's drawing area is at a place, with a size, as Dear ImGui gave them. */
window_matches :: fn(win : ptr[window.Window], pos : imgui.ImVec2, size : imgui.ImVec2) -> bool {
    at :: window.screen_position(win)
    is :: window.size(win)
    return at.x == cast[i32](pos.x)
        && at.y == cast[i32](pos.y)
        && is.width == cast[u32](size.x)
        && is.height == cast[u32](size.y)
}

/** Frames until a platform window is at a place with a size, at most WAIT_NANOSECONDS; whether it got there. */
frames_until_window_matches :: fn(
    f : ptr[mut ViewportsFixture],
    win : ptr[window.Window],
    pos : imgui.ImVec2,
    size : imgui.ImVec2
) -> bool {
    start :: time.monotonic()
    loop {
        viewports_frame(f)
        if window_matches(win, pos, size) {
            return true
        }
        if timed_out(start) {
            return false
        }
    }
}

/** How many viewports have the backend's data for a platform window it opened. */
owned_platform_windows :: fn(g : ptr[mut imgui.ImGuiContext]) -> i32 {
    count : i32 = 0
    for viewport in g.viewports {
        match viewport_data(cast[ptr[imgui.ImGuiViewport]](viewport)) {
            case Some(vd) => {
                if vd.owned {
                    count += 1
                }
            }
            case None => {}
        }
    }
    return count
}

/** Frames until no viewport has a platform window the backend opened, at most WAIT_NANOSECONDS; whether none has. */
frames_until_no_platform_windows :: fn(f : ptr[mut ViewportsFixture]) -> bool {
    start :: time.monotonic()
    loop {
        viewports_frame(f)
        if owned_platform_windows(f.g) == 0 {
            return true
        }
        if timed_out(start) {
            return false
        }
    }
}

/** Whether a native window's title is a text, by GetWindowTextW, or its NSWindow's title; false elsewhere. */
native_title_is :: fn(handle : rawptr, expected : string) -> bool {
    #if OS == .Windows {
        units : u16[64]
        length :: GetWindowTextW(handle, &units[0], 64)
        bytes :: string_bytes(expected)
        if length < 0 || cast[usize](length) != bytes.count {
            return false
        }
        for byte, i in bytes {
            if i < units.count && units[i] != cast[u16](byte) {
                return false
            }
        }
        return true
    }
    #else {
        #if OS == .Mac {
            title :: window.text_of_ns_string(window.send(handle, "title"), context.allocator) or_else ""
            defer strings.free_string(title)
            return title == expected
        }
        #else {
            #if OS == .Linux {
                desktop := window.this_desktop() or_return false
                title : u8[..]
                defer runtime.array_free(&title)
                id :: cast[u32](cast[uintptr](handle))
                _ = window.read_property(desktop, id, window.atom_of(desktop, .NetWmName), &title)
                return string_of_bytes(title) == expected
            }
            #else {
                return false
            }
        }
    }
}

/** A native window's layered alpha, its NSWindow's, or its _NET_WM_WINDOW_OPACITY, 0 to 255; 255 with none. */
native_alpha :: fn(handle : rawptr) -> u8 {
    #if OS == .Windows {
        key : u32 = 0
        alpha : u8 = 255
        flags : u32 = 0
        if GetLayeredWindowAttributes(handle, &key, &alpha, &flags) == 0 {
            return 255
        }
        return alpha
    }
    #else {
        #if OS == .Mac {
            return cast[u8](window.give_double(handle, "alphaValue") * 255 + 0.5)
        }
        #else {
            #if OS == .Linux {
                desktop := window.this_desktop() or_return 255
                opacity : u8[..]
                defer runtime.array_free(&opacity)
                id :: cast[u32](cast[uintptr](handle))
                _ = window.read_property(desktop, id, window.atom_of(desktop, .NetWmWindowOpacity), &opacity)
                // Its top 8 bits; none is opaque
                return if opacity.count >= 4 { opacity[3] } else { 255 }
            }
            #else {
                return 255
            }
        }
    }
}

a_window_outside_the_main_one_gets_a_platform_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    f :: new_viewports_fixture(t)?
    defer free_viewports_fixture(f)
    g :: f.g
    platform_io :: &g.platform_io

    // The displays, as std/window gives them, the primary first
    monitors := window.monitors()
    defer runtime.array_free(&monitors)
    testing.expect_eq(t, platform_io.monitors.count, monitors.count, "a monitor for each display")
    if platform_io.monitors.count > 0 && monitors.count > 0 {
        primary :: platform_io.monitors[0]
        display :: monitors[0]
        testing.expect(t, display.primary, "std/window gives the primary display first")
        testing.expect(
            t,
            primary.main_pos.x == cast[f32](display.position.x) && primary.main_pos.y == cast[f32](display.position.y),
            "the primary display first, at its place"
        )
        testing.expect(
            t,
            primary.work_size.x == cast[f32](display.work_size.width)
                && primary.work_size.y == cast[f32](display.work_size.height),
            "with its work area"
        )
        testing.expect_eq(t, primary.dpi_scale, display.scale, "and its scale")
        testing.expect(t, primary.platform_handle == display.native, "and its handle")
    }

    // The main viewport is the main window
    main_viewport :: imgui.get_main_viewport(g)
    testing.expect(t, main_viewport.platform_handle == cast[rawptr](f.win), "the main viewport's handle is its window")
    testing.expect(t, main_viewport.platform_handle_raw == native_window(f.win), "and its raw one the native window")
    f.pos = main_pos(f) + f32.[450, 0]
    f.shown = true
    viewport :: frames_until_own_viewport(f) or_else compute[ptr[mut imgui.ImGuiViewport]] {
            return testing.require(t, false, "the window outside the main one gets a platform window")
        }
    testing.expect(
        t,
        main_viewport.pos.x == main_pos(f).x && main_viewport.pos.y == main_pos(f).y,
        "main at its window"
    )

    // Made at the viewport's place and size, titled with the window's name
    win :: window_from_viewport(viewport) or_else compute[ptr[mut window.Window]] {
            return testing.require(t, false, "its platform window is a std/window window")
        }
    testing.expect(t, frames_until_window_matches(f, win, f.pos, f.size), "at the window's place and size")
    testing.expect(t, viewport.platform_handle_raw == native_window(win), "the raw handle is its native window")
    testing.expect(t, native_title_is(viewport.platform_handle_raw, "Viewport Test"), "titled with the window's name")
    testing.expect_eq(t, owned_platform_windows(g), 1, "one platform window opened")
    testing.expect_eq(t, platform_io.viewports.count, 2, "two viewports for the platform")
    vd :: viewport_data(viewport) or_else compute[ptr[mut ViewportData]] {
            return testing.require(t, false, "the backend's data for it")
        }
    testing.expect(t, !vd.style.decorated, "undecorated, as io.config_viewports_no_decoration says")
    testing.expect(t, vd.parent == f.win, "owned by the main window, its parent viewport's")

    // Under the mouse at its center, the viewport the mouse would be over is its
    at :: window.screen_position(win)
    center :: window.Point.{x = at.x + 100, y = at.y + 75}
    if window.window_at(center) == win {
        testing.expect_eq(t, viewport_id_at(platform_io, center), viewport.id, "its viewport is the one at its center")
    }
    else {
        testing.note(t, "another program's window covers it, as the lock screen does")
    }
    testing.expect_eq(t, viewport_id_at(platform_io, null), cast[imgui.ImGuiID](0), "none where the mouse is nowhere")

    // Moved and resized
    f.pos = main_pos(f) + f32.[500, 60]
    f.size = f32.[260, 180]
    testing.expect(t, frames_until_window_matches(f, win, f.pos, f.size), "moved and resized with the window")
    testing.expect(t, own_viewport(f) == viewport, "the same viewport")
    testing.expect(t, window_from_viewport(viewport) == win, "and platform window")

    // See-through as its viewport's alpha
    f.alpha = 0.5
    viewports_frame(f)
    alpha :: native_alpha(viewport.platform_handle_raw)
    testing.expect(t, alpha == 127 || alpha == 128, "half see-through")
    f.alpha = 1
    viewports_frame(f)

    /*
     * Focus: Windows gives the keys only to a program allowed the foreground, which a test run in the background may
     * not be, so what the backend says is checked against what Windows did.
     */
    set_window_focus(g, viewport)
    start :: time.monotonic()
    loop {
        viewports_frame(f)
        if get_window_focus(g, viewport) || timed_out(start) {
            break
        }
    }
    if get_window_focus(g, viewport) {
        testing.expect(t, window.is_focused(win), "the platform window has the keys")
        viewports_frame(f)
        testing.expect(t, (viewport.flags & imgui.ImGuiViewportFlags_IsFocused) != 0, "and Dear ImGui knows it")
    }
    else {
        testing.expect(t, !window.is_focused(win), "refused: it hasn't the keys")
    }

    // Back inside the main window, it merges into the main viewport, and its platform window goes
    f.pos = main_pos(f) + f32.[20, 20]
    f.size = f32.[200, 150]
    testing.expect(t, frames_until_no_platform_windows(f), "its platform window goes once it's back")
    imgui_window :: imgui.find_window_by_name(g, f.name) or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the window is still there")
        }
    testing.expect(t, !imgui_window.viewport_owned, "in a viewport it doesn't own")
    testing.expect(t, main_viewport.platform_user_data != null, "the main viewport keeps its data")
    return .Ok
}

a_closed_window_loses_its_platform_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    f :: new_viewports_fixture(t)?
    defer free_viewports_fixture(f)
    f.name = "Viewport Closing"
    f.pos = main_pos(f) + f32.[450, 0]
    f.shown = true
    viewport :: frames_until_own_viewport(f) or_else compute[ptr[mut imgui.ImGuiViewport]] {
            return testing.require(t, false, "the window outside the main one gets a platform window")
        }
    testing.expect(t, window_from_viewport(viewport) != null, "a platform window")
    f.shown = false
    testing.expect(t, frames_until_no_platform_windows(f), "its platform window goes once it's closed")
    return .Ok
}

a_platform_windows_events_reach_dear_imgui #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    f :: new_viewports_fixture(t)?
    defer free_viewports_fixture(f)
    g :: f.g
    io :: &g.io
    f.pos = main_pos(f) + f32.[450, 0]
    f.shown = true
    viewport :: frames_until_own_viewport(f) or_else compute[ptr[mut imgui.ImGuiViewport]] {
            return testing.require(t, false, "the window outside the main one gets a platform window")
        }
    win :: window_from_viewport(viewport) or_else compute[ptr[mut window.Window]] {
            return testing.require(t, false, "its platform window is a std/window window")
        }
    _ = frames_until_window_matches(f, win, f.pos, f.size)

    // The pointer in a platform window is on the desktop with viewports on
    at :: window.screen_position(win)
    process_platform_window_event(io, f.bd, viewport, win, window.Event.PointerMoved(window.Point.{x = 5, y = 7}))
    moved :: last_event(g)
    testing.expect(t, moved.type_ == .MousePos, "the pointer moving queues a position")
    testing.expect(
        t,
        moved.mouse_pos.pos_x == cast[f32](at.x + 5) && moved.mouse_pos.pos_y == cast[f32](at.y + 7),
        "on the desktop"
    )
    // The main window's PointerLeft after it doesn't take the mouse away: it went from there to here
    before :: g.input_events_queue.count
    process_event(io, window.Event.PointerLeft)
    testing.expect_eq(t, g.input_events_queue.count, before, "another window's leaving is passed over")
    process_platform_window_event(io, f.bd, viewport, win, window.Event.PointerLeft)
    left :: last_event(g)
    testing.expect(t, left.type_ == .MousePos && left.mouse_pos.pos_x == -imgui.FLT_MAX, "its own leaving is nowhere")

    /*
     * The keys going from the main window to it: the main window's FocusLost after its FocusGained isn't a loss. The
     * program's first had them taken (io_add_focus_event passes over a focus the program already has).
     */
    process_event(io, window.Event.FocusGained)
    process_event(io, window.Event.FocusLost)
    process_platform_window_event(io, f.bd, viewport, win, window.Event.FocusGained)
    gained :: last_event(g)
    testing.expect(t, gained.type_ == .Focus && gained.app_focused.focused, "focus gained")
    focus_count :: g.input_events_queue.count
    process_event(io, window.Event.FocusLost)
    testing.expect_eq(t, g.input_events_queue.count, focus_count, "the other window's loss is passed over")
    process_platform_window_event(io, f.bd, viewport, win, window.Event.FocusLost)
    lost :: last_event(g)
    testing.expect(t, lost.type_ == .Focus && !lost.app_focused.focused, "its own loss is the program's")

    // Its close, move and resize are the viewport's requests
    process_platform_window_event(io, f.bd, viewport, win, window.Event.CloseRequested)
    testing.expect(t, viewport.platform_request_close, "closing asks Dear ImGui to close it")
    process_platform_window_event(io, f.bd, viewport, win, window.Event.Moved(at))
    testing.expect(t, viewport.platform_request_move, "a move has Dear ImGui read its place")
    process_platform_window_event(io, f.bd, viewport, win, window.Event.Resized(window.Size.{width = 1, height = 1}))
    testing.expect(t, viewport.platform_request_resize, "a resize has Dear ImGui read its size")

    // The displays changing has the next frame read them again
    process_event(io, window.Event.DisplaysChanged)
    testing.expect(t, f.bd.want_update_monitors, "the displays are read again")
    viewports_frame(f)
    testing.expect(t, !f.bd.want_update_monitors, "by the next frame")
    testing.expect(t, g.platform_io.monitors.count > 0, "which has them")
    return .Ok
}

/**
 * Capture the mouse for a native window, as a button going down in it does, or release it.
 *
 * @param handle The window, on this thread; null to release the capture. Elsewhere than on Windows,
 *     macOS and Linux, nothing's done.
 */
set_native_capture :: fn(handle : rawptr) {
    #if OS == .Windows {
        if handle == null {
            _ = ReleaseCapture()
        }
        else {
            _ = SetCapture(handle)
        }
    }
    #else {
        #if OS == .Mac {
            // AppKit has no call for it: a window has the capture while a button's held that went down in it
            match window.record_of(handle) {
                case Some(record) => record.window.buttons_held = 1
                case None => window.set_captured(null)
            }
        }
        #else {
            #if OS == .Linux {
                // Nor has X11, where it's the same
                desktop := window.this_desktop() or_return void
                match window.record_of_id(desktop, cast[u32](cast[uintptr](handle))) {
                    case Some(record) => record.window.buttons_held = 1
                    case None => window.release_capture(desktop)
                }
            }
            #else {
                _ = handle
            }
        }
    }
}

/**
 * The native window that has the mouse captured: by GetCapture, null when none of this thread's has; on macOS and
 * Linux, the one it was passed to; null elsewhere.
 */
native_capture :: fn() -> rawptr {
    #if OS == .Windows {
        return GetCapture()
    }
    #else {
        #if OS == .Mac {
            return window.captured()
        }
        #else {
            #if OS == .Linux {
                desktop := window.this_desktop() or_return null
                record := desktop.captured or_return null
                return cast[rawptr](cast[uintptr](record.id))
            }
            #else {
                return null
            }
        }
    }
}

/**
 * Whether a native window is shown, by IsWindowVisible, its NSWindow's isVisible, or being mapped on X11; false
 * elsewhere.
 */
native_visible :: fn(handle : rawptr) -> bool {
    #if OS == .Windows {
        return IsWindowVisible(handle) != 0
    }
    #else {
        #if OS == .Mac {
            return window.give_bool(handle, "isVisible")
        }
        #else {
            #if OS == .Linux {
                desktop := window.this_desktop() or_return false
                record := window.record_of_id(desktop, cast[u32](cast[uintptr](handle))) or_return false
                return record.shown
            }
            #else {
                _ = handle
                return false
            }
        }
    }
}

/** Whether Dear ImGui's input queue has the mouse leaving (a position of -FLT_MAX), and a focus lost. */
queued_leave_and_focus_lost :: fn(g : ptr[mut imgui.ImGuiContext]) -> bool {
    left := false
    lost := false
    for event in g.input_events_queue {
        left |= event.type_ == .MousePos && event.mouse_pos.pos_x == -imgui.FLT_MAX
        lost |= event.type_ == .Focus && !event.app_focused.focused
    }
    return left && lost
}

a_destroyed_platform_window_passes_on_the_mouse_and_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    f :: new_viewports_fixture(t)?
    defer free_viewports_fixture(f)
    g :: f.g
    io :: &g.io
    f.name = "Viewport Destroyed"
    f.pos = main_pos(f) + f32.[450, 0]
    f.shown = true
    viewport :: frames_until_own_viewport(f) or_else compute[ptr[mut imgui.ImGuiViewport]] {
            return testing.require(t, false, "the window outside the main one gets a platform window")
        }
    win :: window_from_viewport(viewport) or_else compute[ptr[mut window.Window]] {
            return testing.require(t, false, "its platform window is a std/window window")
        }

    // The mouse moved into it and the keys went to it, and a drag that started in it has the capture
    process_event(io, window.Event.FocusLost)
    process_platform_window_event(io, f.bd, viewport, win, window.Event.PointerMoved(window.Point.{x = 5, y = 7}))
    process_platform_window_event(io, f.bd, viewport, win, window.Event.FocusGained)
    set_native_capture(native_window(win))
    defer set_native_capture(null)

    // Closed, its platform window goes, and what it had goes with it to the main window, or nowhere
    f.shown = false
    testing.expect(t, frames_until_no_platform_windows(f), "its platform window goes once it's closed")
    testing.expect(t, f.bd.mouse_window == null, "the mouse isn't over it")
    testing.expect(t, f.bd.focused_window == null, "nor has it the keys")
    // Dear ImGui reads them at the next frame
    testing.expect(t, queued_leave_and_focus_lost(g), "the mouse left and the keys were lost")
    testing.expect(t, native_capture() == native_window(f.win), "the main window has the capture")
    return .Ok
}

/*
 * Drags, as a user's mouse makes them, given headless: every window hidden (the platform windows are never shown), the
 * pointer a window.SimulatedPointer, and its events posted to the window the system would send them to. Dear ImGui
 * sees them as it would a real mouse's, through the backend's events, update_mouse_data and window_at.
 */

/** A drag test's Dear ImGui windows and where its simulated pointer is, as the system would route its events. */
DragFixture :: struct {
    /** The context, its hidden main window and the backend. */
    f : ptr[mut ViewportsFixture],
    /** The simulated pointer, in the context while the test runs. */
    pointer : ptr[mut window.SimulatedPointer],
    /** The Dear ImGui windows each frame submits: the first count of them. */
    windows : DragWindow[2],
    /** How many of windows are submitted, 0 to 2. */
    count : usize,
    /**
     * The window the pointer's last events went to, which gets a PointerLeft when they go to another; null when they
     * went to none.
     */
    hovered : ptr[mut window.Window]?,
    /**
     * The window a held button went down in, which gets the pointer's events wherever it is, as the system's capture
     * gives them; null while no button's held.
     */
    captured : ptr[mut window.Window]?,
}

/** A Dear ImGui window a drag test submits each frame. */
DragWindow :: struct {
    name : string,
    /** Where it first appears, on the desktop, and its size: given once, so it can be dragged and resized. */
    first_pos : imgui.ImVec2,
    first_size : imgui.ImVec2,
}

/** platform_io.platform_show_window for the drag tests: the platform windows stay hidden. */
keep_hidden :: fn(g : ptr[mut imgui.ImGuiContext], viewport : ptr[mut imgui.ImGuiViewport]) {
    _ = g
    _ = viewport
}

/**
 * Start a drag test: a 640 by 480 main window, its platform windows kept hidden, and a pointer in the main window's
 * top left.
 *
 * @param pointer The simulated pointer the test pushed on the context.
 * @return The fixture, which free_drag_fixture frees; Skipped when there's no window here.
 */
new_drag_fixture :: fn(
    t : ptr[mut testing.T],
    pointer #escaping : ptr[mut window.SimulatedPointer]
) -> Result[ptr[mut DragFixture], testing.Stopped] {
    f :: new_viewports_fixture_sized(t, window.Size.{width = 640, height = 480})?
    f.g.platform_io.platform_show_window = keep_hidden
    d :: new(DragFixture)
    d.f = f
    d.pointer = pointer
    origin :: window.screen_position(f.win)
    pointer.position = window.Point.{x = origin.x + 2, y = origin.y + 2}
    return .Ok(d)
}

/** Free a drag test's fixture, and its viewports fixture. */
free_drag_fixture :: fn(d : ptr[mut DragFixture]) {
    free_viewports_fixture(d.f)
    free(d)
}

/** Add a Dear ImGui window for each frame to submit, at a place from the main window's top left, and a size. */
add_drag_window :: fn(d : ptr[mut DragFixture], name #escaping : string, offset : imgui.ImVec2, size : imgui.ImVec2) {
    added :: DragWindow.{name = name, first_pos = main_pos(d.f) + offset, first_size = size}
    if d.count < d.windows.count {
        d.windows[d.count] = added
        d.count += 1
    }
}

/** A drag test's frame: the main window's events, the backend's and Dear ImGui's new frame, its windows, render. */
drag_frame :: fn(d : ptr[mut DragFixture]) {
    g :: d.f.g
    for event in window.poll_events(d.f.win) {
        process_event(&g.io, event)
    }
    new_frame(&g.io, d.f.bd)
    imgui.new_frame(g)
    for submitted, i in d.windows {
        if i >= d.count {
            break
        }
        imgui.set_next_window_pos(g, submitted.first_pos, .FirstUseEver)
        imgui.set_next_window_size(g, submitted.first_size, .FirstUseEver)
        _ = imgui.begin(g, submitted.name, null, imgui.ImGuiWindowFlags_NoSavedSettings)
        imgui.text_unformatted(g, "drag me")
        imgui.end(g)
    }
    imgui.render(g)
    imgui.update_platform_windows(g)
    imgui.render_platform_windows_default(g)
}

/** Whether a window is the main one or a platform window the backend has open. */
is_open :: fn(d : ptr[DragFixture], win : ptr[window.Window]) -> bool {
    if win == d.f.win {
        return true
    }
    for viewport in d.f.g.viewports {
        match viewport_data(cast[ptr[imgui.ImGuiViewport]](viewport)) {
            case Some(vd) => {
                match vd.win {
                    case Some(open) => {
                        if open == win {
                            return true
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }
    return false
}

/**
 * The window the system would send the pointer's events to: the one that has it captured, or the main window once
 * that one's closed (the backend passes the capture to it); otherwise the one under it, as window_at finds it.
 */
pointer_target :: fn(d : ptr[mut DragFixture]) -> ptr[mut window.Window]? {
    match d.captured {
        case Some(win) => {
            if !is_open(d, win) {
                d.captured = d.f.win
            }
            return d.captured
        }
        case None => {}
    }
    at :: d.pointer.position or_return null
    return window.window_at(at)
}

/** Move the pointer to a place on the desktop in one step, post what its windows hear of it, and run a frame. */
move_pointer :: fn(d : ptr[mut DragFixture], point : window.Point) {
    d.pointer.position = point
    target :: pointer_target(d)
    match d.hovered {
        case Some(was) => {
            moved_on :: match target {
                case Some(now) => now != was
                case None => true
            }
            if moved_on && is_open(d, was) {
                window.post_event(was, .PointerLeft)
            }
        }
        case None => {}
    }
    d.hovered = target
    match target {
        case Some(win) => {
            origin :: window.screen_position(win)
            window.post_event(win, .PointerMoved(window.Point.{x = point.x - origin.x, y = point.y - origin.y}))
        }
        case None => {}
    }
    drag_frame(d)
}

/** Move the pointer to a place 10 pixels a frame at most along each axis, as the suite's driver does, then rest. */
walk_pointer :: fn(d : ptr[mut DragFixture], to : window.Point) {
    loop {
        at :: d.pointer.position or_else to
        if at == to {
            break
        }
        step :: window.Point.{x = at.x + clamp(to.x - at.x, -10, 10), y = at.y + clamp(to.y - at.y, -10, 10)}
        move_pointer(d, step)
    }
    drag_frame(d)
}

/** Press or let go of the left button where the pointer is, post it, and run two frames. */
press_left :: fn(d : ptr[mut DragFixture], down : bool) {
    target :: pointer_target(d)
    match target {
        case Some(win) => window.post_event(win, if down { window.Event.ButtonDown(.Left) } else { .ButtonUp(.Left) })
        case None => {}
    }
    d.captured = if down { target } else { null }
    drag_frame(d)
    drag_frame(d)
}

/** A place on a Dear ImGui window, as a desktop point, cut to whole pixels. */
point_at :: fn(pos : imgui.ImVec2) -> window.Point {
    return window.Point.{x = cast[i32](pos.x), y = cast[i32](pos.y)}
}

/** The middle of a Dear ImGui window's title bar, on the desktop. */
title_bar_point :: fn(w : ptr[imgui.ImGuiWindow]) -> window.Point {
    return point_at(w.pos + f32.[w.size.x / 2, w.title_bar_height / 2])
}

/** A Dear ImGui window by name, once it's been submitted, shown and not hidden for a frame to fit. */
frames_until_window :: fn(d : ptr[mut DragFixture], name : string) -> ptr[mut imgui.ImGuiWindow]? {
    start :: time.monotonic()
    loop {
        drag_frame(d)
        match imgui.find_window_by_name(d.f.g, name) {
            case Some(w) => {
                if w.was_active && w.hidden_frames_can_skip_items == 0 && w.viewport is_some {
                    return w
                }
            }
            case None => {}
        }
        if timed_out(start) {
            return null
        }
    }
}

/** A Dear ImGui window's own viewport's platform window, when it owns one with a window the backend opened. */
own_platform_window :: fn(w : ptr[imgui.ImGuiWindow]) -> ptr[mut window.Window]? {
    if !w.viewport_owned {
        return null
    }
    viewport :: w.viewport or_return null
    if !viewport.platform_window_created {
        return null
    }
    return window_from_viewport(cast[ptr[imgui.ImGuiViewport]](viewport))
}

/** Frames until a window has a platform window of its own at its place and size, at most WAIT_NANOSECONDS. */
frames_until_own_platform_window :: fn(
    d : ptr[mut DragFixture],
    w : ptr[imgui.ImGuiWindow]
) -> ptr[mut window.Window]? {
    start :: time.monotonic()
    loop {
        match own_platform_window(w) {
            case Some(win) => {
                if window_matches(win, w.pos, w.size) {
                    return win
                }
            }
            case None => {}
        }
        if timed_out(start) {
            return null
        }
        drag_frame(d)
    }
}

/** Frames until no viewport has a platform window the backend opened, at most WAIT_NANOSECONDS. */
frames_until_no_drag_platform_windows :: fn(d : ptr[mut DragFixture]) -> bool {
    start :: time.monotonic()
    loop {
        if owned_platform_windows(d.f.g) == 0 {
            return true
        }
        if timed_out(start) {
            return false
        }
        drag_frame(d)
    }
}

/**
 * Walk the pointer to a place, a frame each step, checking at each that once the window has a platform window it
 * follows the pointer: the window kept where it was from the pointer, and the platform window on it, hidden.
 *
 * @return How many steps the window had a platform window of its own; 0 when it never did, or when it didn't follow.
 */
walk_dragging :: fn(
    t : ptr[mut testing.T],
    d : ptr[mut DragFixture],
    w : ptr[imgui.ImGuiWindow],
    to : window.Point
) -> i32 {
    start_pointer :: d.pointer.position or_else to
    grab :: f32.[cast[f32](start_pointer.x), cast[f32](start_pointer.y)] - w.pos
    followed : i32 = 0
    loop {
        at :: d.pointer.position or_else to
        if at == to {
            break
        }
        step :: window.Point.{x = at.x + clamp(to.x - at.x, -10, 10), y = at.y + clamp(to.y - at.y, -10, 10)}
        move_pointer(d, step)
        match own_platform_window(w) {
            case Some(win) => {
                held :: f32.[cast[f32](step.x), cast[f32](step.y)] - w.pos
                if held.x != grab.x || held.y != grab.y || !window_matches(win, w.pos, w.size) {
                    testing.note(
                        t,
                        "at % the window was at %, its platform window at %",
                        step,
                        w.pos,
                        window.screen_position(win)
                    )
                    testing.expect(t, false, "the window and its platform window follow the pointer")
                    testing.end_note(t)
                    return 0
                }
                testing.expect(t, !native_visible(native_window(win)), "its platform window hidden")
                followed += 1
            }
            case None => {}
        }
    }
    drag_frame(d)
    return followed
}

drags_a_window_out_resizes_it_and_back_in #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // A context's data can't point into the stack
    pointer :: runtime.new(window.SimulatedPointer)
    defer runtime.free(pointer)
    node := runtime.extension_node(pointer)
    outcome := testing.Outcome.Ok
    push_context simulated (extensions = &node) {
        outcome = drag_out_resize_and_back_in(t, pointer)
    }
    return outcome
}

/** drags_a_window_out_resizes_it_and_back_in, with the simulated pointer in the context. */
drag_out_resize_and_back_in :: fn(
    t : ptr[mut testing.T],
    pointer #escaping : ptr[mut window.SimulatedPointer]
) -> testing.Outcome {
    d :: new_drag_fixture(t, pointer)?
    defer free_drag_fixture(d)
    g :: d.f.g
    add_drag_window(d, "Drag Me", f32.[40, 60], f32.[200, 150])
    w :: frames_until_window(d, "Drag Me") or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the window appears")
        }
    testing.require(t, !w.viewport_owned, "first in the main viewport")?
    main_viewport :: imgui.get_main_viewport(g)

    // Grabbed by its title bar: Dear ImGui moves it from the press on
    title :: title_bar_point(w)
    walk_pointer(d, title)
    testing.expect_eq(t, g.io.mouse_hovered_viewport, main_viewport.id, "the pointer over the main viewport")
    press_left(d, true)
    testing.require(t, g.moving_window == w, "the press on its title bar moves it")?

    // Dragged out of the main window, past its right edge: a platform window appears and follows the pointer
    out :: window.Point.{x = title.x + 640, y = title.y + 20}
    followed :: walk_dragging(t, d, w, out)
    testing.expect(t, followed > 0, "a platform window of its own once it's out, following the pointer")
    win :: own_platform_window(w) or_else compute[ptr[mut window.Window]] {
            return testing.require(t, false, "its platform window while it's dragged")
        }
    vd :: viewport_data(cast[ptr[imgui.ImGuiViewport]](w.viewport or_else intrinsics.trap())) or_else intrinsics.trap()
    testing.expect(t, vd.style.pass_through, "which the pointer passes through while it's moved (NoInputs)")
    testing.expect(t, window.window_at(out) != win, "so it isn't the window at the pointer")

    // Let go of: the window stays where it was dropped, with its platform window, which takes the pointer again
    press_left(d, false)
    testing.expect(t, g.moving_window == null, "no longer moved")
    dropped :: frames_until_own_platform_window(d, w) or_else compute[ptr[mut window.Window]] {
            return testing.require(t, false, "its platform window stays at its place and size")
        }
    testing.expect(t, dropped == win, "the same platform window")
    testing.expect_eq(t, title_bar_point(w), out, "the title bar where it was let go")
    start :: time.monotonic()
    loop {
        drag_frame(d)
    }
    while vd.style.pass_through && !timed_out(start)
    testing.expect(t, !vd.style.pass_through, "the pointer no longer passes through")
    testing.expect(t, window.window_at(out) == win, "the window at the pointer is its platform window")
    move_pointer(d, window.Point.{x = out.x + 1, y = out.y + 1})
    drag_frame(d)
    testing.expect_eq(
        t,
        g.io.mouse_hovered_viewport,
        (w.viewport or_else intrinsics.trap()).id,
        "the pointer over its viewport"
    )

    // Resized by its lower right grip, as Dear ImGui draws it: the platform window resized with it
    size_before :: w.size
    grip :: point_at(w.pos + w.size - f32.[4, 4])
    walk_pointer(d, grip)
    grip_id :: imgui.get_window_resize_handle_id(w, 7)
    press_left(d, true)
    testing.expect_eq(t, g.active_id, grip_id, "the press is on the resize grip")
    walk_pointer(d, window.Point.{x = grip.x + 60, y = grip.y + 40})
    press_left(d, false)
    testing.expect(t, w.size.x == size_before.x + 60 && w.size.y == size_before.y + 40, "resized by the drag")
    resized :: frames_until_own_platform_window(d, w)
    testing.expect(t, resized == win, "and its platform window with it")

    // Dragged back into the main window: merged into the main viewport, and its platform window closed
    walk_pointer(d, title_bar_point(w))
    press_left(d, true)
    testing.require(t, g.moving_window == w, "grabbed by its title bar again")?
    walk_pointer(d, window.Point.{x = title.x + 20, y = title.y + 20})
    press_left(d, false)
    testing.expect(t, frames_until_no_drag_platform_windows(d), "its platform window closes")
    testing.expect(t, !w.viewport_owned, "back in the main viewport")
    testing.expect(t, w.viewport == cast[ptr[mut imgui.ImGuiViewportP]](main_viewport), "the main one")
    return .Ok
}

docks_a_window_and_drags_its_tab_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    pointer :: runtime.new(window.SimulatedPointer)
    defer runtime.free(pointer)
    node := runtime.extension_node(pointer)
    outcome := testing.Outcome.Ok
    push_context simulated (extensions = &node) {
        outcome = dock_and_undock(t, pointer)
    }
    return outcome
}

/** docks_a_window_and_drags_its_tab_out, with the simulated pointer in the context. */
dock_and_undock :: fn(t : ptr[mut testing.T], pointer #escaping : ptr[mut window.SimulatedPointer]) -> testing.Outcome {
    d :: new_drag_fixture(t, pointer)?
    defer free_drag_fixture(d)
    g :: d.f.g
    g.io.config_flags |= imgui.ImGuiConfigFlags_DockingEnable
    add_drag_window(d, "Dock A", f32.[30, 40], f32.[180, 120])
    add_drag_window(d, "Dock B", f32.[300, 150], f32.[260, 220])
    a :: frames_until_window(d, "Dock A") or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the first window appears")
        }
    b :: frames_until_window(d, "Dock B") or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the second window appears")
        }

    // A dragged by its title bar onto the middle of B, its dock target for a tab, and let go of there
    walk_pointer(d, title_bar_point(a))
    press_left(d, true)
    testing.require(t, g.moving_window == a, "the press on its title bar moves it")?
    walk_pointer(d, point_at(b.pos + b.size * 0.5))
    press_left(d, false)
    start :: time.monotonic()
    loop {
        drag_frame(d)
    }
    while (a.dock_node is_none || a.dock_node != b.dock_node) && !timed_out(start)
    testing.require(t, a.dock_node is_some && a.dock_node == b.dock_node, "docked together, in one node")?
    testing.expect(t, a.dock_is_active && b.dock_is_active, "as tabs")
    testing.expect_eq(t, owned_platform_windows(g), 0, "in the main window still")

    // A's tab dragged out of the main window: undocked, it moves with the pointer into a platform window of its own
    tab_rect :: a.dc.dock_tab_item_rect
    tab :: point_at((tab_rect.min + tab_rect.max) * 0.5)
    walk_pointer(d, tab)
    press_left(d, true)
    out :: window.Point.{x = tab.x + 700, y = tab.y + 30}
    walk_pointer(d, out)
    testing.expect(t, g.moving_window == a, "undocked and moved by its tab")
    testing.expect(t, own_platform_window(a) is_some, "in a platform window of its own")
    press_left(d, false)
    win :: frames_until_own_platform_window(d, a) or_else compute[ptr[mut window.Window]] {
            return testing.require(t, false, "its platform window stays at its place and size")
        }
    testing.expect(t, a.dock_node is_none || !a.dock_is_active, "no longer docked")
    testing.expect(t, !b.viewport_owned, "the other still in the main window")
    testing.expect(t, !native_visible(native_window(win)), "its platform window hidden")
    testing.expect_eq(t, owned_platform_windows(g), 1, "the one platform window")
    return .Ok
}
