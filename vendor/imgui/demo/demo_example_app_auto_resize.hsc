package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Auto Resize / ShowExampleAppAutoResize().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_AUTO_RESIZE_PORTED :: true

// [SECTION] Example App: Auto Resize / ShowExampleAppAutoResize()

/** ShowExampleAppAutoResize's statics. */
ShowExampleAppAutoResizeState :: struct {
    lines : i32 = 10,
}

/*
 * The port's own: count spaces then text, in buf, cut to fit; upstream's printf("%*s<text>", count, ""), which pads
 * an empty string to count spaces. Returns a view of buf.
 */
padded_text :: fn(buf : mut u8[], count : i32, text : string) -> string {
    spaces :: min(cast[usize](max(count, 0)), buf.count)
    for i in 0..<spaces {
        buf[i] = 0x20
    }
    rest :: format_to_buffer(buf[spaces..], "%", text)
    return string_of_bytes(buf[0..<min(spaces + rest.count, buf.count)])
}

// Demonstrate creating a window which gets auto-resized according to its content.
show_example_app_auto_resize :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppAutoResizeState],
    p_open : ptr[mut bool]
) {
    if !imgui.begin(g, "Example: Auto-resizing window", p_open, imgui.ImGuiWindowFlags_AlwaysAutoResize) {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 10266, "Examples/Auto-resizing window")

    imgui.text_unformatted(
        g,
        "Window will resize every-frame to the size of its content.\n"
            + "Note that you probably don't want to query the window size to\n"
            + "output your content because that would create a feedback loop."
    )
    _ = imgui.slider_int(g, "Number of lines", &state.lines, 1, 20)
    for i in 0..<state.lines {
        // Pad with space to extend size horizontally
        line_buf : u8[128]
        line_end_buf : u8[32]
        imgui.text_unformatted(
            g,
            padded_text(line_buf[..], i * 4, format_to_buffer(line_end_buf[..], "This is line %", i))
        )
    }
    imgui.end(g)
}
