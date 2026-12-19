package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Constrained Resize / ShowExampleAppConstrainedResize().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_CONSTRAINED_RESIZE_PORTED :: true

// [SECTION] Example App: Constrained Resize / ShowExampleAppConstrainedResize()

// CustomConstraints, ShowExampleAppConstrainedResize's local struct

/*
 * Helper functions to demonstrate programmatic constraints
 * FIXME: This doesn't take account of decoration size (e.g. title bar), library should make this easier.
 */
custom_constraints_aspect_ratio :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    aspect_ratio :: cast[ptr[f32]](data.user_data)^
    if data.resize_axis_mask == 2 {
        data.desired_size.x = cast[f32](cast[i32](data.desired_size.y * aspect_ratio))
    }
    else if data.resize_axis_mask == 1 || data.desired_size.x / aspect_ratio > data.desired_size.y {
        data.desired_size.y = cast[f32](cast[i32](data.desired_size.x / aspect_ratio))
    }
    else {
        data.desired_size.x = cast[f32](cast[i32](data.desired_size.y * aspect_ratio))
    }
}

custom_constraints_square :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    // A single-axis request drives both dimensions. Otherwise, fit the requested rectangle.
    if data.resize_axis_mask == 1 {
        data.desired_size.y = data.desired_size.x
    }
    else if data.resize_axis_mask == 2 {
        data.desired_size.x = data.desired_size.y
    }
    else {
        data.desired_size.y = max(data.desired_size.x, data.desired_size.y)
        data.desired_size.x = data.desired_size.y
    }
}

custom_constraints_step :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    step :: cast[ptr[f32]](data.user_data)^
    data.desired_size = f32.[
        cast[f32](cast[i32](data.desired_size.x / step + 0.5)) * step,
        cast[f32](cast[i32](data.desired_size.y / step + 0.5)) * step
    ]
}

/** ShowExampleAppConstrainedResize's statics. */
ShowExampleAppConstrainedResizeState :: struct {
    // Options
    auto_resize : bool,
    window_padding : bool = true,
    /** Aspect Ratio */
    type_ : i32 = 7,
    display_lines : i32 = 10,
    /*
     * The port's own: upstream's aspect_ratio and fixed_step are locals, which SetNextWindowSizeConstraints keeps a
     * pointer to until the Begin() after. A pointer it keeps must be to the heap, so they're there, made the first
     * time and freed with the state.
     */
    aspect_ratio : ptr[mut f32]?,
    fixed_step : ptr[mut f32]?,
}

/** Frees what the state holds on the heap. */
free_show_example_app_constrained_resize_state :: fn(state : ptr[mut ShowExampleAppConstrainedResizeState]) {
    match state.aspect_ratio {
        case Some(p) => free(p)
        case None => {}
    }
    match state.fixed_step {
        case Some(p) => free(p)
        case None => {}
    }
    state^ = .{}
}

CONSTRAINED_RESIZE_TEST_DESC :: string.[
    "Between 100x100 and 500x500",
    "At least 100x100",
    "Resize vertical + lock current width",
    "Resize horizontal + lock current height",
    "Width Between 400 and 500",
    "Height at least 400",
    "Custom: Aspect Ratio 16:9",
    "Custom: Always Square",
    "Custom: Fixed Steps (100)"
]

/*
 * Demonstrate creating a window with custom resize constraints.
 * Note that size constraints currently don't work on a docked window (when in 'docking' branch)
 */
show_example_app_constrained_resize :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppConstrainedResizeState],
    p_open : ptr[mut bool]
) {
    test_desc :: CONSTRAINED_RESIZE_TEST_DESC

    // Submit constraint
    aspect_ratio :: state.aspect_ratio or_else new(f32)
    state.aspect_ratio = aspect_ratio
    aspect_ratio^ = 16.0 / 9.0
    fixed_step :: state.fixed_step or_else new(f32)
    state.fixed_step = fixed_step
    fixed_step^ = 100.0
    type_ :: state.type_
    // Between 100x100 and 500x500
    if type_ == 0 {
        imgui.set_next_window_size_constraints(g, f32.[100, 100], f32.[500, 500])
    }
    // Width > 100, Height > 100
    if type_ == 1 {
        imgui.set_next_window_size_constraints(g, f32.[100, 100], f32.[imgui.FLT_MAX, imgui.FLT_MAX])
    }
    // Resize vertical + lock current width
    if type_ == 2 {
        imgui.set_next_window_size_constraints(g, f32.[-1, 0], f32.[-1, imgui.FLT_MAX])
    }
    // Resize horizontal + lock current height
    if type_ == 3 {
        imgui.set_next_window_size_constraints(g, f32.[0, -1], f32.[imgui.FLT_MAX, -1])
    }
    // Width Between and 400 and 500
    if type_ == 4 {
        imgui.set_next_window_size_constraints(g, f32.[400, 0], f32.[500, imgui.FLT_MAX])
    }
    // Height at least 400
    if type_ == 5 {
        imgui.set_next_window_size_constraints(g, f32.[0, 400], f32.[imgui.FLT_MAX, imgui.FLT_MAX])
    }
    // Aspect ratio
    if type_ == 6 {
        imgui.set_next_window_size_constraints(
            g,
            f32.[0, 0],
            f32.[imgui.FLT_MAX, imgui.FLT_MAX],
            custom_constraints_aspect_ratio,
            cast[rawptr](aspect_ratio)
        )
    }
    // Always Square
    if type_ == 7 {
        imgui.set_next_window_size_constraints(
            g,
            f32.[0, 0],
            f32.[imgui.FLT_MAX, imgui.FLT_MAX],
            custom_constraints_square
        )
    }
    // Fixed Step
    if type_ == 8 {
        imgui.set_next_window_size_constraints(
            g,
            f32.[0, 0],
            f32.[imgui.FLT_MAX, imgui.FLT_MAX],
            custom_constraints_step,
            cast[rawptr](fixed_step)
        )
    }

    // Submit window
    if !state.window_padding {
        imgui.push_style_var(g, imgui.ImGuiStyleVar.WindowPadding, f32.[0.0, 0.0])
    }
    window_flags :: if state.auto_resize {
        imgui.ImGuiWindowFlags_AlwaysAutoResize
    }
    else {
        imgui.ImGuiWindowFlags_None
    }
    window_open :: imgui.begin(g, "Example: Constrained Resize", p_open, window_flags)
    if !state.window_padding {
        imgui.pop_style_var(g)
    }
    imgui_demo_marker(g, 10357, "Examples/Constrained Resizing window")
    if window_open {
        if imgui.get_io(g).key_shift {
            // Display a dummy viewport (in your real app you would likely use ImageButton() to display a texture)
            avail_size :: imgui.get_content_region_avail(g)
            pos :: imgui.get_cursor_screen_pos(g)
            _ = imgui.color_button(
                g,
                "viewport",
                f32.[0.5, 0.2, 0.5, 1.0],
                imgui.ImGuiColorEditFlags_NoTooltip | imgui.ImGuiColorEditFlags_NoDragDrop,
                avail_size
            )
            imgui.set_cursor_screen_pos(g, f32.[pos.x + 10, pos.y + 10])
            imgui.text(g, "%{.2} x %{.2}", avail_size.x, avail_size.y)
        }
        else {
            imgui.text(g, "(Hold Shift to display a dummy viewport)")
            if imgui.is_window_docked(g) {
                imgui.text(g, "Warning: Sizing Constraints won't work if the window is docked!")
            }
            if imgui.button(g, "Set 200x200") {
                imgui.set_window_size(g, f32.[200, 200])
            }
            imgui.same_line(g)
            if imgui.button(g, "Set 500x500") {
                imgui.set_window_size(g, f32.[500, 500])
            }
            imgui.same_line(g)
            if imgui.button(g, "Set 800x200") {
                imgui.set_window_size(g, f32.[800, 200])
            }
            imgui.set_next_item_width(g, imgui.get_font_size(g) * 20)
            _ = imgui.combo_str_array(g, "Constraint", &state.type_, test_desc[0..<test_desc.count])
            imgui.set_next_item_width(g, imgui.get_font_size(g) * 20)
            _ = imgui.drag_int(g, "Lines", &state.display_lines, 0.2, 1, 100)
            _ = imgui.checkbox(g, "Auto-resize", &state.auto_resize)
            _ = imgui.checkbox(g, "Window padding", &state.window_padding)
            for i in 0..<state.display_lines {
                line_buf : u8[512]
                imgui.text_unformatted(
                    g,
                    padded_text(line_buf[..], i * 4, "Hello, sailor! Making this line long enough for the example.")
                )
            }
        }
    }
    imgui.end(g)
}
