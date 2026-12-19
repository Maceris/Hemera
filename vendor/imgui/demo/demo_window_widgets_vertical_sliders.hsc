package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsVerticalSliders().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_VERTICAL_SLIDERS_PORTED :: true

// [SECTION] DemoWindowWidgetsVerticalSliders()

/** DemoWindowWidgetsVerticalSliders's statics. */
DemoWindowWidgetsVerticalSlidersState :: struct {
    int_value : i32 = 0,
    values : f32[7] = f32.[0.0, 0.60, 0.35, 0.9, 0.70, 0.20, 0.0],
    values2 : f32[4] = f32.[0.20, 0.80, 0.40, 0.25],
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_vertical_sliders_state :: fn(state : ptr[mut DemoWindowWidgetsVerticalSlidersState]) {}

demo_window_widgets_vertical_sliders :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsVerticalSlidersState]
) {
    if imgui.tree_node(g, "Vertical Sliders") {
        imgui_demo_marker(g, 4594, "Widgets/Vertical Sliders")

        style :: imgui.get_style(g)
        slider_sz :: f32.[imgui.get_frame_height(g), imgui.get_frame_height(g) * 9]

        imgui.push_style_var_x(g, imgui.ImGuiStyleVar.ItemSpacing, cast[f32](cast[i32](style.item_spacing.x * 0.5)))
        imgui.push_style_var_float(g, imgui.ImGuiStyleVar.FrameRounding, cast[f32](cast[i32](slider_sz.x * 0.25)))
        imgui.push_style_var_float(g, imgui.ImGuiStyleVar.GrabRounding, cast[f32](cast[i32](slider_sz.x * 0.25)))
        spacing :: style.item_spacing.x

        _ = imgui.v_slider_int(g, "##int", slider_sz, &state.int_value, 0, 5)
        imgui.same_line(g)

        imgui.push_id(g, "set1")
        for i in 0..<7 {
            if i > 0 {
                imgui.same_line(g)
            }
            imgui.push_id_int(g, cast[i32](i))
            hue :: cast[f32](i) / 7.0
            imgui.push_style_color(g, imgui.ImGuiCol.FrameBg, imgui.color_hsv(hue, 0.5, 0.5).value)
            imgui.push_style_color(g, imgui.ImGuiCol.FrameBgHovered, imgui.color_hsv(hue, 0.6, 0.5).value)
            imgui.push_style_color(g, imgui.ImGuiCol.FrameBgActive, imgui.color_hsv(hue, 0.7, 0.5).value)
            imgui.push_style_color(g, imgui.ImGuiCol.SliderGrab, imgui.color_hsv(hue, 0.8, 0.7).value)
            imgui.push_style_color(g, imgui.ImGuiCol.SliderGrabActive, imgui.color_hsv(hue, 0.9, 0.9).value)
            _ = imgui.v_slider_float(g, "##v", slider_sz, &state.values[i], 0.0, 1.0, "")
            if imgui.is_item_active(g) || imgui.is_item_hovered(g) {
                imgui.set_tooltip(g, "%{.3}", state.values[i])
            }
            imgui.pop_style_color(g, 5)
            imgui.pop_id(g)
        }
        imgui.pop_id(g)

        imgui.same_line(g)
        imgui.push_id(g, "set2")
        rows :: 3
        slider_size_small :: f32.[
            slider_sz.x,
            cast[f32](cast[i32]((slider_sz.y - cast[f32](rows - 1) * spacing) / cast[f32](rows)))
        ]
        for nx in 0..<4 {
            if nx > 0 {
                imgui.same_line(g)
            }
            imgui.begin_group(g)
            for ny in 0..<rows {
                imgui.push_id_int(g, cast[i32](nx * rows + ny))
                _ = imgui.v_slider_float(g, "##v", slider_size_small, &state.values2[nx], 0.0, 1.0, "")
                if imgui.is_item_active(g) || imgui.is_item_hovered(g) {
                    imgui.set_tooltip(g, "%{.3}", state.values2[nx])
                }
                imgui.pop_id(g)
            }
            imgui.end_group(g)
        }
        imgui.pop_id(g)

        imgui.same_line(g)
        imgui.push_id(g, "set3")
        for i in 0..<4 {
            if i > 0 {
                imgui.same_line(g)
            }
            imgui.push_id_int(g, cast[i32](i))
            imgui.push_style_var_float(g, imgui.ImGuiStyleVar.GrabMinSize, slider_sz.y * 0.25)
            _ = imgui.v_slider_float(
                g,
                "##v",
                f32.[slider_sz.x * 2.0, slider_sz.y],
                &state.values[i],
                0.0,
                1.0,
                "%{.2}\nsec"
            )
            imgui.pop_style_var(g)
            imgui.pop_id(g)
        }
        imgui.pop_id(g)

        imgui.pop_style_var(g, 3)
        imgui.tree_pop(g)
    }
}
