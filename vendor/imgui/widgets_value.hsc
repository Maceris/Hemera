package imgui

import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Value helpers
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_VALUE_PORTED :: true

/*
 * [SECTION] Widgets: Value helpers
 * Those is not very useful, legacy API.
 */

// - Value()

/** Value(prefix, bool): "prefix: true" or "prefix: false" as a line of text. */
value :: fn(g : ptr[mut ImGuiContext], prefix : string, b : bool) {
    text(g, "%: %", prefix, if b { "true" } else { "false" })
}

/** Value(prefix, int) and Value(prefix, unsigned int): "prefix: v" as a line of text. */
value_int :: fn[T](g : ptr[mut ImGuiContext], prefix : string, v : T) {
    // Upstream formats the unsigned overload with %d, so values above INT_MAX show negative; here they show as they are
    text(g, "%: %", prefix, v)
}

/**
 * Value(prefix, float): "prefix: v" as a line of text.
 *
 * @param float_format How v is written, in Hemera's format syntax: one placeholder, like "%{.2}"; null for "%{.3}".
 */
value_float :: fn(g : ptr[mut ImGuiContext], prefix : string, v : f32, float_format : string? = null) {
    match float_format {
        case Some(float_format_string) => {
            fmt : u8[64]
            buf := text_buffer.make(fmt[..])
            text_buffer.append(&buf, "%: ")
            text_buffer.append(&buf, float_format_string)
            text(g, text_buffer.as_string(&buf), prefix, v)
        }
        case None => {
            text(g, "%: %{.3}", prefix, v)
        }
    }
}
