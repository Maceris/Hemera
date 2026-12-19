package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Long Text / ShowExampleAppLongText().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_LONG_TEXT_PORTED :: true

// [SECTION] Example App: Long Text / ShowExampleAppLongText()

/** ShowExampleAppLongText's statics. */
ShowExampleAppLongTextState :: struct {
    test_type : i32,
    /** Its text is on the heap, freed with the state. */
    log : imgui.ImGuiTextBuffer,
    lines : i32,
}

/** Frees what the state holds on the heap. */
free_show_example_app_long_text_state :: fn(state : ptr[mut ShowExampleAppLongTextState]) {
    array_free(&state.log.buf)
}

// Demonstrate/test rendering huge amount of text, and the incidence of clipping.
show_example_app_long_text :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppLongTextState],
    p_open : ptr[mut bool]
) {
    imgui.set_next_window_size(g, f32.[520, 600], imgui.ImGuiCond.FirstUseEver)
    if !imgui.begin(g, "Example: Long text display", p_open) {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 10204, "Examples/Long text display")

    imgui.text(g, "Printing unusually long amount of text.")
    _ = imgui.combo(
        g,
        "Test type",
        &state.test_type,
        "Single call to TextUnformatted()\0"
            + "Multiple calls to Text(), clipped\0"
            + "Multiple calls to Text(), not clipped (slow)\0"
    )
    imgui.text(g, "Buffer contents: % lines, % bytes", state.lines, imgui.text_buffer_size(&state.log))
    if imgui.button(g, "Clear") {
        imgui.text_buffer_clear(g, &state.log)
        state.lines = 0
    }
    imgui.same_line(g)
    if imgui.button(g, "Add 1000 lines") {
        for i in 0..<1000 {
            imgui.text_buffer_appendf(&state.log, "% The quick brown fox jumps over the lazy dog\n", state.lines + i)
        }
        state.lines += 1000
    }
    _ = imgui.begin_child(g, "Log")
    if state.test_type == 0 {
        // Single call to TextUnformatted() with a big buffer
        imgui.text_unformatted(g, imgui.text_buffer_begin(&state.log))
    }
    else if state.test_type == 1 {
        // Multiple calls to Text(), manually coarsely clipped - demonstrate how to use the ImGuiListClipper helper.
        imgui.push_style_var(g, imgui.ImGuiStyleVar.ItemSpacing, f32.[0, 0])
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, state.lines)
        loop {
            for i in clipper.display_start..<clipper.display_end {
                imgui.text(g, "% The quick brown fox jumps over the lazy dog", i)
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        imgui.free_list_clipper(g, &clipper)
        imgui.pop_style_var(g)
    }
    else if state.test_type == 2 {
        // Multiple calls to Text(), not clipped (slow)
        imgui.push_style_var(g, imgui.ImGuiStyleVar.ItemSpacing, f32.[0, 0])
        for i in 0..<state.lines {
            imgui.text(g, "% The quick brown fox jumps over the lazy dog", i)
        }
        imgui.pop_style_var(g)
    }
    imgui.end_child(g)
    imgui.end(g)
}
