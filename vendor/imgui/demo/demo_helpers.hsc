package imgui_demo

import text_buffer from "std:text_buffer"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Helpers.
 */

/** Whether all of this section is ported. */
DEMO_HELPERS_PORTED :: true

// [SECTION] Helpers

/*
 * Helper to display a little (?) mark which shows a tooltip when hovered.
 * In your own code you may want to display an actual icon if you are using a merged icon fonts (see docs/FONTS.md)
 */
help_marker :: fn(g : ptr[mut imgui.ImGuiContext], desc : string) {
    imgui.text_disabled(g, "(?)")
    if imgui.begin_item_tooltip(g) {
        imgui.push_text_wrap_pos(g, imgui.get_font_size(g) * 35.0)
        imgui.text_unformatted(g, desc)
        imgui.pop_text_wrap_pos(g)
        imgui.end_tooltip(g)
    }
}

show_docking_disabled_message :: fn(g : ptr[mut imgui.ImGuiContext]) {
    io :: imgui.get_io(g)
    imgui.text(g, "ERROR: Docking is not enabled! See Demo > Configuration.")
    imgui.text(g, "Set io.ConfigFlags |= ImGuiConfigFlags_DockingEnable in your code, or ")
    imgui.same_line(g, 0.0, 0.0)
    if imgui.small_button(g, "click here") {
        io.config_flags |= imgui.ImGuiConfigFlags_DockingEnable
    }
}

/*
 * Helper to wire demo markers located in code to an interactive browser (e.g. https://pthom.github.io/imgui_explorer)
 *
 * IMGUI_DEMO_MARKER(section). Upstream passes __LINE__; the port passes the line in upstream's imgui_demo.cpp at
 * DEAR_IMGUI_COMMIT, so a browser of upstream's source still finds it.
 */
imgui_demo_marker :: fn(g : ptr[mut imgui.ImGuiContext], line : i32, section : string) {
    imgui.demo_marker(g, "imgui_demo.cpp", line, section)
}

/*
 * The port's own: a `char buf[count]` as upstream's static initializer leaves it, `text` and zeros after it, for a
 * State struct's field default (through a constant made with #run, since a default can't call a function). `text` is
 * cut to leave the last byte zero.
 */
text_buffer_of :: fn[count](count : usize, text : string) -> u8[count] {
    result : u8[count]
    for i in 0..<text.count {
        // The last byte stays zero
        if i + 1 >= result.count {
            break
        }
        result[i] = cast[u8](text[i])
    }
    return result
}

/*
 * The port's own: snprintf(buf, IM_COUNTOF(buf), format, ...), Hemera's format string written into buf, cut short to
 * leave a zero after it. Returns the text written, a view of buf; "" when buf is empty.
 */
format_to_buffer :: fn(buf : mut u8[], format_string : string, values : any...) -> string {
    if buf.count == 0 {
        return ""
    }
    text := text_buffer.make(buf[0..<buf.count - 1])
    text_buffer.append_format(&text, format_string, values)
    // Bounds: the text is at most buf.count - 1 bytes, which the checks can't see through text_buffer
    end :: text.count
    if end < buf.count {
        buf[end] = 0
    }
    return text_buffer.as_string(&text)
}

/*
 * The port's own: the text in a buffer upstream reads as a C string, up to its first zero (the whole buffer if it has
 * none).
 */
text_of_buffer :: fn(buf : u8[]) -> string {
    for i in 0..<buf.count {
        if buf[i] == 0 {
            return string_of_bytes(buf[0..<i])
        }
    }
    return string_of_bytes(buf)
}
