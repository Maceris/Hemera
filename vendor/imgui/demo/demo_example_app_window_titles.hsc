package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Manipulating Window Titles / ShowExampleAppWindowTitles().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_WINDOW_TITLES_PORTED :: true

// [SECTION] Example App: Manipulating Window Titles / ShowExampleAppWindowTitles()

/*
 * Demonstrate the use of "##" and "###" in identifiers to manipulate ID generation.
 * This applies to all regular items as well.
 * Read FAQ section "How can I have multiple widgets with the same label?" for details.
 *
 * @param p_open Unused, as upstream's.
 */
show_example_app_window_titles :: fn(g : ptr[mut imgui.ImGuiContext], p_open : ptr[mut bool]) {
    viewport :: imgui.main_viewport_p(g)
    base_pos :: viewport.pos

    /*
     * By default, Windows are uniquely identified by their title.
     * You can use the "##" and "###" markers to manipulate the display/ID.
     */

    // Using "##" to display same title but have unique identifier.
    imgui.set_next_window_pos(g, f32.[base_pos.x + 100, base_pos.y + 100], imgui.ImGuiCond.FirstUseEver)
    _ = imgui.begin(g, "Same title as another window##1")
    imgui_demo_marker(g, 10502, "Examples/Manipulating window titles##1")
    imgui.text(g, "This is window 1.\nMy title is the same as window 2, but my identifier is unique.")
    imgui.end(g)

    imgui.set_next_window_pos(g, f32.[base_pos.x + 100, base_pos.y + 200], imgui.ImGuiCond.FirstUseEver)
    _ = imgui.begin(g, "Same title as another window##2")
    imgui_demo_marker(g, 10508, "Examples/Manipulating window titles##2")
    imgui.text(g, "This is window 2.\nMy title is the same as window 1, but my identifier is unique.")
    imgui.end(g)

    // Using "###" to display a changing title but keep a static identifier "AnimatedTitle"
    buf : u8[128]
    spinner :: "|/-\\"
    title :: format_to_buffer(
        buf[..],
        "Animated title % %###AnimatedTitle",
        spinner[cast[usize](cast[i32](imgui.get_time(g) / 0.25) & 3)],
        imgui.get_frame_count(g)
    )
    imgui.set_next_window_pos(g, f32.[base_pos.x + 100, base_pos.y + 300], imgui.ImGuiCond.FirstUseEver)
    _ = imgui.begin(g, title)
    imgui_demo_marker(g, 10517, "Examples/Manipulating window titles##3")
    imgui.text(g, "This window has a changing title.")
    imgui.end(g)
}
