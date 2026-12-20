package imgui_window

import io
import strings from "std:strings"
import window from "std:window"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import imgui_impl_window from "vendor:imgui/backends/window"
import imgui_demo from "vendor:imgui/demo"

/*
 * The spike's two windows on screen: each frame built, drawn by the CPU backend into pixels the window's size, and
 * presented to a window from std/window, until it's closed. The window's events go to Dear ImGui through the window
 * backend, so its buttons can be clicked and its windows dragged. Beside them, Dear ImGui's demo window
 * (vendor:imgui/demo), which a checkbox in the first window shows again once it's closed.
 */

SANS :: #file_data("../../../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")

/**
 * Build a frame of the spike's two windows, the clicks so far counted, and the demo window while `show_demo` is set.
 */
frame :: fn(
    g : ptr[mut imgui.ImGuiContext],
    frames : u64,
    clicks : ptr[mut i32],
    demo : ptr[mut imgui_demo.DemoState],
    show_demo : ptr[mut bool]
) {
    imgui.new_frame(g)

    imgui.set_next_window_pos(g, f32.[20, 20], imgui.ImGuiCond.FirstUseEver)
    if imgui.begin(g, "Dear ImGui, in Hemera") {
        imgui.text_unformatted(g, "Begin, End, Text, Button and SameLine,")
        imgui.text_unformatted(g, "tessellated as upstream's ImDrawList does.")
        if imgui.button(g, "Click me") {
            clicks^ += 1
        }
        imgui.same_line(g)
        label :: strings.format("frame %, clicked % times", frames, clicks^) or_else ""
        defer strings.free_string(label)
        imgui.text_unformatted(g, label)
        _ = imgui.button(g, "A wide button", f32.[-1, 0])
        _ = imgui.checkbox(g, "Demo window", show_demo)
    }
    imgui.end(g)

    imgui.set_next_window_pos(g, f32.[300, 150], imgui.ImGuiCond.FirstUseEver)
    if imgui.begin(g, "Another window###second") {
        imgui.text_unformatted(g, "Rounded corners: AddRect,")
        imgui.text_unformatted(g, "AddRectFilled, PathArcToFast.")
        _ = imgui.button(g, "OK")
        imgui.same_line(g)
        _ = imgui.button(g, "Cancel")
    }
    imgui.end(g)

    if show_demo^ {
        imgui_demo.show_demo_window(g, demo, show_demo)
    }

    imgui.render(g)
}

main :: fn() {
    match window.open(window.Options.{title = "Dear ImGui, in Hemera", width = 1280, height = 800}) {
        case Ok(made) => {
            show(made)
            window.close(made)
        }
        case Error(error) => {
            message :: strings.format("couldn't open a window: %", error) or_else "couldn't open a window"
            println(message)
        }
    }
}

/** Draw the demo into a window each frame, until it's asked to close. */
show :: fn(win #escaping : ptr[mut window.Window]) {
    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    renderer :: new(imgui_impl_cpu.Renderer)
    defer free(renderer)
    imgui_impl_cpu.init(renderer, &g.io)
    defer imgui_impl_cpu.shutdown(renderer, &g.io, &g.platform_io)
    atlas :: g.io.fonts or_return void
    cfg := imgui.ImFontConfig.{}
    // The font's data is the program's: the atlas mustn't free it
    cfg.font_data_owned_by_atlas = false
    if imgui.font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg) == null {
        println("the font didn't load")
        return void
    }
    g.style.window_rounding = 6
    g.style.frame_rounding = 3
    bd :: imgui_impl_window.init(&g.io, win)
    defer imgui_impl_window.shutdown(&g.io, bd)
    target :: new(imgui_impl_cpu.Target)
    defer free(target)
    defer imgui_impl_cpu.free_target(target)

    frames : u64 = 0
    clicks : i32 = 0
    demo := imgui_demo.DemoState.{}
    defer imgui_demo.free_demo_state(&demo)
    show_demo := true
    loop {
        // Nothing to draw while it's minimized, so wait for it to come back
        events :: if window.is_minimized(win) { window.wait_events(win) } else { window.poll_events(win) }
        for event in events {
            match event {
                case CloseRequested => return void
                case _ => {}
            }
            imgui_impl_window.process_event(&g.io, event)
        }
        if window.is_minimized(win) {
            continue
        }
        imgui_impl_window.new_frame(&g.io, bd)
        size :: window.size(win)
        frame(g, frames, &clicks, &demo, &show_demo)
        imgui_impl_cpu.target_clear(
            target,
            cast[usize](size.width),
            cast[usize](size.height),
            imgui.im_col32(115, 140, 153, 255)
        )
        match imgui.get_draw_data(g) {
            case Some(draw_data) => imgui_impl_cpu.render_draw_data(target, renderer, draw_data)
            case None => {}
        }

        _ = window.present(win, target.pixels, size.width, size.height, cast[usize](size.width) * 4)

        /*
         * Update and Render additional Platform Windows, as upstream's examples do. The CPU renderer draws only into
         * the main window and has no viewport handlers, so new_frame turns ImGuiConfigFlags_ViewportsEnable off (the
         * demo's checkbox sets it) and this does nothing; it's here for a renderer that has them.
         */
        if (g.io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
            imgui.update_platform_windows(g)
            imgui.render_platform_windows_default(g)
        }
        frames += 1
    }
}
