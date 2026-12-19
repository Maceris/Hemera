package imgui_window

import io
import strings from "std:strings"
import window from "std:window"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"

/*
 * The spike's two windows on screen: each frame built, drawn by the CPU backend into pixels the window's size, and
 * presented to a window from std/window, until it's closed. The mouse isn't given to Dear ImGui yet, so nothing in it
 * can be clicked.
 */

SANS :: #file_data("../../../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")

/** Build a frame of the demo's two windows, as the spike does, with the mouse away from them. */
frame :: fn(g : ptr[mut imgui.ImGuiContext], frames : u64) {
    imgui.new_frame(g)

    imgui.set_next_window_pos(g, f32.[20, 20], imgui.ImGuiCond.FirstUseEver)
    if imgui.begin(g, "Dear ImGui, in Hemera") {
        imgui.text_unformatted(g, "Begin, End, Text, Button and SameLine,")
        imgui.text_unformatted(g, "tessellated as upstream's ImDrawList does.")
        _ = imgui.button(g, "Click me")
        imgui.same_line(g)
        label :: strings.format("frame %", frames) or_else ""
        defer strings.free_string(label)
        imgui.text_unformatted(g, label)
        _ = imgui.button(g, "A wide button", f32.[-1, 0])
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

    _ = imgui.render(g)
}

main :: fn() {
    match window.open(window.Options.{title = "Dear ImGui, in Hemera", width = 640, height = 400}) {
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
show :: fn(win : ptr[mut window.Window]) {
    atlas :: new(imgui.ImFontAtlas)
    defer free(atlas)
    if !imgui.font_atlas_build(atlas, SANS[0..<SANS.count], 16) {
        println("the font didn't bake")
        return void
    }
    defer imgui.free_font_atlas(atlas)
    g :: imgui.create_context(atlas)
    defer imgui.destroy_context(g)
    g.style.window_rounding = 6
    g.style.frame_rounding = 3
    // Where the mouse is, as far as Dear ImGui knows: away from both windows
    g.io.mouse_pos = f32.[-1, -1]
    target :: new(imgui_impl_cpu.Target)
    defer free(target)
    defer imgui_impl_cpu.free_target(target)

    frames : u64 = 0
    loop {
        // Nothing to draw while it's minimized, so wait for it to come back
        events :: if window.is_minimized(win) { window.wait_events(win) } else { window.poll_events(win) }
        for event in events {
            match event {
                case CloseRequested => return void
                case _ => {}
            }
        }
        if window.is_minimized(win) {
            continue
        }
        size :: window.size(win)
        g.io.display_size = f32.[cast[f32](size.width), cast[f32](size.height)]
        frame(g, frames)
        imgui_impl_cpu.target_clear(
            target,
            cast[usize](size.width),
            cast[usize](size.height),
            imgui.im_col32(115, 140, 153, 255)
        )
        imgui_impl_cpu.render_draw_data(target, atlas, &g.draw_data)
        _ = window.present(win, target.pixels, size.width, size.height, cast[usize](size.width) * 4)
        frames += 1
    }
}
