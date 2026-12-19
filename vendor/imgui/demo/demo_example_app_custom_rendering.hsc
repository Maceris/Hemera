package imgui_demo

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Custom Rendering using ImDrawList API / ShowExampleAppCustomRendering().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_CUSTOM_RENDERING_PORTED :: true

// [SECTION] Example App: Custom Rendering using ImDrawList API / ShowExampleAppCustomRendering()

/*
 * See our Wiki guides:
 * - ImDrawList Vector Rendering Reference: https://github.com/ocornut/imgui/wiki/Draw-List
 * - Pixel Perfect Anti-aliased Rendering: https://github.com/ocornut/imgui/wiki/Pixel-Perfect-Rendering
 * - How Anti-aliased Polyline Rendering is Implemented: https://github.com/ocornut/imgui/wiki/Polyline-Rendering
 */

/** ShowExampleAppCustomRendering's statics. */
ShowExampleAppCustomRenderingState :: struct {
    // Primitives
    sz                         : f32          = 42.0,
    base_rounding              : f32          = 8.0,
    base_thickness             : f32          = 3.0,
    animate_rounding           : bool,
    animate_thickness          : bool,
    ngon_segments              : i32          = 6,
    circle_segments_override   : bool,
    circle_segments_override_v : i32          = 12,
    curve_segments_override    : bool,
    curve_segments_override_v  : i32          = 8,
    colf_stroke                : imgui.ImVec4 = f32.[1.000, 0.384, 0.169, 1.000],
    colf_fill                  : imgui.ImVec4 = f32.[0.416, 0.378, 0.420, 1.000],
    /** Upstream: an ImDrawFlags; an i32 here, as RadioButton takes an int* */
    prim_stroke_flags : i32,
    prim_other_flags : imgui.ImDrawFlags = imgui.ImDrawFlags_AALineEnds,
    /** First init copy current state. */
    scope_flags : imgui.ImDrawFlags,
    /** The port's own: whether scope_flags got its first value, as upstream's static initializer gives it. */
    scope_flags_initialized : bool,

    // Canvas
    /** On the heap, freed with the state. */
    points                  : imgui.ImVec2[..],
    scrolling               : imgui.ImVec2,
    opt_enable_grid         : bool = true,
    opt_enable_context_menu : bool = true,
    adding_line             : bool,

    // BG/FG draw lists
    draw_bg : bool = true,
    draw_fg : bool = true,
}

/** Frees what the state holds on the heap. */
free_show_example_app_custom_rendering_state :: fn(state : ptr[mut ShowExampleAppCustomRenderingState]) {
    array_free(&state.points)
}

// |_| looking shape. Normalized.
CUSTOM_RENDERING_CONCAVE_SHAPE :: imgui.ImVec2.[
    f32.[0.0, 0.0],
    f32.[0.3, 0.0],
    f32.[0.3, 0.7],
    f32.[0.7, 0.7],
    f32.[0.7, 0.0],
    f32.[1.0, 0.0],
    f32.[1.0, 1.0],
    f32.[0.0, 1.0]
]
CUSTOM_RENDERING_ZIGZAG_SHAPE :: imgui.ImVec2.[
    f32.[0.0, 0.0],
    f32.[0.9, 0.0],
    f32.[1.0, 0.1],
    f32.[1.0, 0.9],
    f32.[0.9, 1.0],
    f32.[0.3, 1.0],
    f32.[0.3, 0.4],
    f32.[0.9, 0.4]
]

// Demonstrate using the low-level ImDrawList to draw custom shapes.
show_example_app_custom_rendering :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppCustomRenderingState],
    p_open : ptr[mut bool]
) {
    if !imgui.begin(g, "Example: Custom rendering", p_open) {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 10539, "Examples/Custom rendering")

    /*
     * Tip: If you do a lot of custom rendering, you probably want to use your own geometrical types and benefit from
     * overloaded operators, etc. Define IM_VEC2_CLASS_EXTRA in imconfig.h to create implicit conversions between your
     * types and ImVec2/ImVec4. Dear ImGui defines overloaded operators but they are internal to imgui.cpp and not
     * exposed outside (to avoid messing with your types) In this example we are not using the maths operators!
     */

    if imgui.begin_tab_bar(g, "##TabBar") {
        if imgui.begin_tab_item(g, "Primitives") {
            imgui_demo_marker(g, 10550, "Examples/Custom rendering/Primitives")
            imgui.push_item_width(g, -imgui.get_font_size(g) * 15)
            imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInput, true)
            draw_list :: imgui.get_window_draw_list(g)

            /*
             * Draw gradients
             * (note that those are currently exacerbating our sRGB/Linear issues)
             * Calling ImGui::GetColorU32() multiplies the given colors by the current Style Alpha, but you may pass the
             * IM_COL32() directly as well..
             */
            imgui.text(g, "Gradients")
            gradient_size :: f32.[imgui.calc_item_width(g), imgui.get_frame_height(g)]
            {
                _ = imgui.invisible_button(g, "##gradient1", gradient_size)
                col_a :: imgui.get_color_u32_u32(g, imgui.im_col32(0, 0, 0, 255))
                col_b :: imgui.get_color_u32_u32(g, imgui.im_col32(255, 255, 255, 255))
                imgui.draw_list_add_rect_filled_multi_color(
                    draw_list,
                    imgui.get_item_rect_min(g),
                    imgui.get_item_rect_max(g),
                    col_a,
                    col_b,
                    col_b,
                    col_a
                )
            }
            {
                _ = imgui.invisible_button(g, "##gradient2", gradient_size)
                col_a :: imgui.get_color_u32_u32(g, imgui.im_col32(0, 255, 0, 255))
                col_b :: imgui.get_color_u32_u32(g, imgui.im_col32(255, 0, 0, 255))
                imgui.draw_list_add_rect_filled_multi_color(
                    draw_list,
                    imgui.get_item_rect_min(g),
                    imgui.get_item_rect_max(g),
                    col_a,
                    col_b,
                    col_b,
                    col_a
                )
            }

            // Draw a bunch of primitives
            imgui.text(g, "All primitives")

            _ = imgui.drag_float(g, "Size", &state.sz, 0.2, 0.2, 100.0, "%{.0}")

            rounding_anim_period :: 3.0
            rounding_wave :: 1.0
                - abs(
                    math.truncated_remainder(cast[f32](imgui.get_time(g)), rounding_anim_period)
                        * (2.0 / rounding_anim_period)
                        - 1.0
                )
            // Sub-integer rounding works but has discontinuities in small values, so best disable we
            rounding :: if state.animate_rounding {
                cast[f32](cast[i32](rounding_wave * state.base_rounding * 10.0)) / 10.0
            }
            else {
                state.base_rounding
            }
            _ = imgui.drag_float(g, "Rounding", &state.base_rounding, 0.02, 0.0, 32.0, "%{.1}")
            imgui.same_line(g)
            _ = imgui.checkbox(g, "Animate##rounding", &state.animate_rounding)
            imgui.same_line(g)
            imgui.text(g, "%{.2}", rounding)

            thickness_anim_period :: 5.0
            thickness_wave :: 1.0
                - abs(
                    math.truncated_remainder(cast[f32](imgui.get_time(g)), thickness_anim_period)
                        * (2.0 / thickness_anim_period)
                        - 1.0
                )
            thickness :: if state.animate_thickness {
                thickness_wave * state.base_thickness
            }
            else {
                state.base_thickness
            }
            _ = imgui.drag_float(g, "Thickness", &state.base_thickness, 0.02, 0.0, 32.0, "%{.2}")
            imgui.same_line(g)
            _ = imgui.checkbox(g, "Animate##thickness", &state.animate_thickness)
            imgui.same_line(g)
            imgui.text(g, "%{.2}", thickness)

            _ = imgui.slider_int(g, "N-gon sides", &state.ngon_segments, 3, 12)
            _ = imgui.checkbox(g, "##CircleSegmentOverride", &state.circle_segments_override)
            imgui.same_line(g, 0.0, imgui.get_style(g).item_inner_spacing.x)
            state.circle_segments_override |= imgui.slider_int(
                g,
                "Circle segments override",
                &state.circle_segments_override_v,
                3,
                30
            )
            _ = imgui.checkbox(g, "##CurvesSegmentOverride", &state.curve_segments_override)
            imgui.same_line(g, 0.0, imgui.get_style(g).item_inner_spacing.x)
            state.curve_segments_override |= imgui.slider_int(
                g,
                "Curves segments override",
                &state.curve_segments_override_v,
                3,
                30
            )
            _ = imgui.color_edit4(g, "Stroke Color", &state.colf_stroke)
            _ = imgui.color_edit4(g, "Fill Color", &state.colf_fill)

            imgui.separator_text(g, "Per primitive flags (AddXXX functions)")
            _ = imgui.radio_button(g, "Default", &state.prim_stroke_flags, cast[i32](imgui.ImDrawFlags_None))
            imgui.same_line(g)
            _ = imgui.radio_button(g, "Inside", &state.prim_stroke_flags, cast[i32](imgui.ImDrawFlags_StrokeInside))
            imgui.same_line(g)
            _ = imgui.radio_button(g, "Center", &state.prim_stroke_flags, cast[i32](imgui.ImDrawFlags_StrokeCenter))
            imgui.same_line(g)
            _ = imgui.radio_button(
                g,
                "CenterBiased",
                &state.prim_stroke_flags,
                cast[i32](imgui.ImDrawFlags_StrokeCenterBiased)
            )
            imgui.same_line(g)
            _ = imgui.radio_button(g, "Outside", &state.prim_stroke_flags, cast[i32](imgui.ImDrawFlags_StrokeOutside))
            imgui.same_line(g)
            _ = imgui.radio_button(g, "Legacy", &state.prim_stroke_flags, cast[i32](imgui.ImDrawFlags_StrokeLegacy))
            // Note: Only for functions taking flags.
            _ = imgui.checkbox_flags(g, "AAFill", &state.prim_other_flags, imgui.ImDrawFlags_AAFill)
            imgui.same_line(g)
            // Note: Only for functions taking flags.
            _ = imgui.checkbox_flags(g, "AALines", &state.prim_other_flags, imgui.ImDrawFlags_AALines)
            imgui.same_line(g)
            _ = imgui.checkbox_flags(g, "AALineEnds", &state.prim_other_flags, imgui.ImDrawFlags_AALineEnds)
            imgui.same_line(g)
            _ = imgui.checkbox_flags(g, "JoinMiter", &state.prim_other_flags, imgui.ImDrawFlags_JoinMiter)
            imgui.same_line(g)
            _ = imgui.checkbox_flags(g, "CapSquare", &state.prim_other_flags, imgui.ImDrawFlags_CapSquare)
            // ImGui::CheckboxFlags("UseTexForRoundCorners", &prim_other_flags, ImDrawFlags_UseTexForRoundCorners);

            // First init copy current state.
            if !state.scope_flags_initialized {
                state.scope_flags = draw_list.flags & imgui.ImDrawFlags_AllowInPushScope_
                state.scope_flags_initialized = true
            }
            imgui.separator_text(g, "Current ImDrawList flags (e.g. PushDrawFlag function)")
            imgui.push_id(g, "ScopeFlags")
            _ = imgui.checkbox_flags(g, "AAFill", &state.scope_flags, imgui.ImDrawFlags_AAFill)
            imgui.same_line(g)
            _ = imgui.checkbox_flags(g, "AALines", &state.scope_flags, imgui.ImDrawFlags_AALines)
            imgui.same_line(g)
            _ = imgui.checkbox_flags(g, "AALineEnds", &state.scope_flags, imgui.ImDrawFlags_AALineEnds)
            imgui.same_line(g)
            _ = imgui.checkbox_flags(g, "StrokeLegacy", &state.scope_flags, imgui.ImDrawFlags_StrokeLegacy)
            // ImGui::CheckboxFlags("UseTexForRoundCorners", &scope_flags, ImDrawFlags_UseTexForRoundCorners);
            imgui.pop_id(g)
            imgui.spacing(g)

            // Reset all existing (very unusual: done for this demo)
            imgui.draw_list_push_draw_flag(draw_list, imgui.ImDrawFlags_AllowInPushScope_, false)
            imgui.draw_list_push_draw_flag(draw_list, state.scope_flags, true)
            flags :: cast[imgui.ImDrawFlags](state.prim_stroke_flags) | state.prim_other_flags

            sz :: state.sz
            start_pos :: imgui.get_cursor_screen_pos(g)
            pi :: 3.141592
            step :: sz + 10.0
            corners_tl_br :: imgui.ImDrawFlags_RoundTopLeft | imgui.ImDrawFlags_RoundBottomRight
            half_sz :: sz * 0.5
            circle_segments :: if state.circle_segments_override { state.circle_segments_override_v } else { 0 }
            curve_segments :: if state.curve_segments_override { state.curve_segments_override_v } else { 0 }
            // Control points for curves
            cp3 :: imgui.ImVec2.[f32.[0.0, sz * 0.6], f32.[sz * 0.5, -sz * 0.4], f32.[sz, sz]]
            cp4 :: imgui.ImVec2.[
                f32.[0.0, 0.0],
                f32.[sz * 1.3, sz * 0.3],
                f32.[sz - sz * 1.3, sz - sz * 0.3],
                f32.[sz, sz]
            ]
            concave_shape :: CUSTOM_RENDERING_CONCAVE_SHAPE
            zigzag_shape :: CUSTOM_RENDERING_ZIGZAG_SHAPE
            rotating_square : imgui.ImVec2[4]
            for side in 0..<4 {
                t :: cast[f32](imgui.get_time(g)) * 0.1 + cast[f32](side) * pi * 0.5
                rotating_square[side] = f32.[math.cos(t) * half_sz, math.sin(t) * half_sz]
            }

            x := start_pos.x
            y := start_pos.y
            for row in 0..<4 {
                x = start_pos.x
                draw_fill :: row == 2 || row == 3
                draw_strokes :: row == 0 || row == 1 || row == 3
                if draw_fill {
                    // FILLED SHAPES
                    col :: imgui.color_convert_float4_to_u32(state.colf_fill)
                    // N-gon
                    imgui.draw_list_add_ngon_filled(
                        draw_list,
                        f32.[x + half_sz, y + half_sz],
                        half_sz,
                        col,
                        state.ngon_segments
                    )
                    x += step
                    // Circle
                    imgui.draw_list_add_circle_filled(
                        draw_list,
                        f32.[x + half_sz, y + half_sz],
                        half_sz,
                        col,
                        circle_segments
                    )
                    x += step
                    // Ellipse
                    imgui.draw_list_add_ellipse_filled(
                        draw_list,
                        f32.[x + half_sz, y + half_sz],
                        f32.[half_sz, sz * 0.3],
                        col,
                        -0.3,
                        circle_segments
                    )
                    x += step
                    // Square
                    imgui.draw_list_add_rect_filled(draw_list, f32.[x, y], f32.[x + sz, y + sz], col, 0.0, flags)
                    x += step
                    // Square with all rounded corners
                    imgui.draw_list_add_rect_filled(draw_list, f32.[x, y], f32.[x + sz, y + sz], col, rounding, flags)
                    x += step
                    // Square with two rounded corners
                    imgui.draw_list_add_rect_filled(
                        draw_list,
                        f32.[x, y],
                        f32.[x + sz, y + sz],
                        col,
                        rounding,
                        flags | corners_tl_br
                    )
                    x += step
                    // Triangle
                    imgui.draw_list_add_triangle_filled(
                        draw_list,
                        f32.[x + sz * 0.5, y],
                        f32.[x + sz, y + sz],
                        f32.[x, y + sz],
                        col
                    )
                    x += step
                    // Thin triangle
                    imgui.draw_list_add_triangle_filled(
                        draw_list,
                        f32.[x + sz * 0.2, y],
                        f32.[x + sz * 0.4, y + sz],
                        f32.[x, y + sz],
                        col
                    )
                    x += step - cast[f32](cast[i32](sz * 0.6))

                    // Concave shape: U
                    for p in concave_shape {
                        imgui.draw_list_path_line_to(
                            draw_list,
                            f32.[x + cast[f32](cast[i32](sz * p.x)), y + cast[f32](cast[i32](sz * p.y))]
                        )
                    }
                    imgui.draw_list_path_fill_concave(draw_list, col)
                    x += step

                    // Concave shape: Zig-Zag with sharp angles (see difference with/without JoinMiter)
                    for p in zigzag_shape {
                        imgui.draw_list_path_line_to(
                            draw_list,
                            f32.[x + cast[f32](cast[i32](sz * p.x)), y + cast[f32](cast[i32](sz * p.y))]
                        )
                    }
                    imgui.draw_list_path_fill_concave(draw_list, col)
                    x += step

                    /*
                     * Horizontal/Vertical lines
                     * (here for consistency with the strokes section. AddRectFilled() is roughly close to AddLineH(),
                     * AddLineV()
                     */
                    imgui.draw_list_add_rect_filled(draw_list, f32.[x, y], f32.[x + sz, y + thickness], col)
                    x += step
                    imgui.draw_list_add_rect_filled(draw_list, f32.[x, y], f32.[x + thickness, y + sz], col)
                    x += step - cast[f32](cast[i32](half_sz))
                    // -V560
                    if !(draw_fill && draw_strokes) {
                        block_sz : i32 = 1
                        off : i32 = 0
                        loop {
                            imgui.draw_list_add_rect_filled(
                                draw_list,
                                f32.[x, y + cast[f32](off)],
                                f32.[x + cast[f32](block_sz), y + cast[f32](off + block_sz)],
                                col
                            )
                            off += block_sz + 1
                            block_sz += 1
                        }
                        while block_sz < 16 && cast[f32](off + block_sz) <= sz
                    }
                    x += step - cast[f32](cast[i32](half_sz))

                    // Rotating square
                    for n in 0..<4 {
                        imgui.draw_list_path_line_to(
                            draw_list,
                            f32.[x + half_sz + rotating_square[n].x, y + half_sz + rotating_square[n].y]
                        )
                    }
                    imgui.draw_list_path_fill_convex(draw_list, col, flags)
                    x += step

                    // Path
                    imgui.draw_list_path_arc_to(draw_list, f32.[x + half_sz, y + half_sz], half_sz, pi * -0.5, pi * 1.1)
                    imgui.draw_list_path_fill_convex(draw_list, col)
                    x += step

                    // Quadratic Bezier Curve (3 control points)
                    imgui.draw_list_path_line_to(draw_list, f32.[x + cp3[0].x, y + cp3[0].y])
                    imgui.draw_list_path_bezier_quadratic_curve_to(
                        draw_list,
                        f32.[x + cp3[1].x, y + cp3[1].y],
                        f32.[x + cp3[2].x, y + cp3[2].y],
                        curve_segments
                    )
                    imgui.draw_list_path_fill_convex(draw_list, col)
                    x += step

                    // -V560
                    if !(draw_fill && draw_strokes) {
                        imgui.draw_list_add_rect_filled_multi_color(
                            draw_list,
                            f32.[x, y],
                            f32.[x + sz, y + sz],
                            imgui.im_col32(0, 0, 0, 255),
                            imgui.im_col32(255, 0, 0, 255),
                            imgui.im_col32(255, 255, 0, 255),
                            imgui.im_col32(0, 255, 0, 255)
                        )
                        x += step
                    }
                }
                if draw_fill && draw_strokes {
                    x = start_pos.x
                }
                if draw_strokes {
                    /*
                     * STROKES
                     * First row uses a thickness of 1.0f, second row uses the configurable thickness
                     */
                    col :: imgui.color_convert_float4_to_u32(state.colf_stroke)
                    th :: if row == 0 { 1.0 } else { thickness }
                    // N-gon
                    imgui.draw_list_add_ngon(
                        draw_list,
                        f32.[x + half_sz, y + half_sz],
                        half_sz,
                        col,
                        state.ngon_segments,
                        th,
                        flags
                    )
                    x += step
                    // Circle
                    imgui.draw_list_add_circle(
                        draw_list,
                        f32.[x + half_sz, y + half_sz],
                        half_sz,
                        col,
                        circle_segments,
                        th,
                        flags
                    )
                    x += step
                    // Ellipse
                    imgui.draw_list_add_ellipse(
                        draw_list,
                        f32.[x + half_sz, y + half_sz],
                        f32.[half_sz, sz * 0.3],
                        col,
                        -0.3,
                        circle_segments,
                        th,
                        flags
                    )
                    x += step
                    // Square
                    imgui.draw_list_add_rect(draw_list, f32.[x, y], f32.[x + sz, y + sz], col, 0.0, th, flags)
                    x += step
                    // Square with all rounded corners
                    imgui.draw_list_add_rect(draw_list, f32.[x, y], f32.[x + sz, y + sz], col, rounding, th, flags)
                    x += step
                    // Square with two rounded corners
                    imgui.draw_list_add_rect(
                        draw_list,
                        f32.[x, y],
                        f32.[x + sz, y + sz],
                        col,
                        rounding,
                        th,
                        flags | corners_tl_br
                    )
                    x += step
                    // Triangle
                    imgui.draw_list_add_triangle(
                        draw_list,
                        f32.[x + sz * 0.5, y],
                        f32.[x + sz, y + sz],
                        f32.[x, y + sz],
                        col,
                        th,
                        flags
                    )
                    x += step
                    // Thin triangle
                    imgui.draw_list_add_triangle(
                        draw_list,
                        f32.[x + sz * 0.2, y],
                        f32.[x + sz * 0.4, y + sz],
                        f32.[x, y + sz],
                        col,
                        th,
                        flags
                    )
                    x += step - cast[f32](cast[i32](sz * 0.6))

                    // Concave shape: U
                    for p in concave_shape {
                        imgui.draw_list_path_line_to(
                            draw_list,
                            f32.[x + cast[f32](cast[i32](sz * p.x)), y + cast[f32](cast[i32](sz * p.y))]
                        )
                    }
                    imgui.draw_list_path_stroke(draw_list, col, th, flags | imgui.ImDrawFlags_Closed)
                    x += step

                    // Concave shape: Zig-Zag with sharp angles (see difference with/without JoinMiter)
                    for p in zigzag_shape {
                        imgui.draw_list_path_line_to(
                            draw_list,
                            f32.[x + cast[f32](cast[i32](sz * p.x)), y + cast[f32](cast[i32](sz * p.y))]
                        )
                    }
                    imgui.draw_list_path_stroke(draw_list, col, th, flags | imgui.ImDrawFlags_Closed)
                    x += step

                    // Horizontal/Vertical/Diagonal lines
                    off :: cast[f32](cast[i32](sz * 0.4))
                    imgui.draw_list_add_line_h(draw_list, x, x + sz, y, col, th, flags)
                    imgui.draw_list_add_line(draw_list, f32.[x, y + off], f32.[x + sz, y + off], col, th, flags)
                    x += step
                    imgui.draw_list_add_line_v(draw_list, x, y, y + sz, col, th, flags)
                    imgui.draw_list_add_line(draw_list, f32.[x + off, y + sz], f32.[x + off, y], col, th, flags)
                    x += step - cast[f32](cast[i32](half_sz))
                    // -V560
                    if !(draw_fill && draw_strokes) {
                        imgui.draw_list_add_line(draw_list, f32.[x, y], f32.[x + half_sz, y + sz], col, th, flags)
                        imgui.draw_list_add_line(draw_list, f32.[x, y + sz], f32.[x + half_sz, y], col, th, flags)
                    }
                    x += step - cast[f32](cast[i32](half_sz))

                    // Rotating square
                    for n in 0..<4 {
                        imgui.draw_list_path_line_to(
                            draw_list,
                            f32.[x + half_sz + rotating_square[n].x, y + half_sz + rotating_square[n].y]
                        )
                    }
                    imgui.draw_list_path_stroke(draw_list, col, th, flags | imgui.ImDrawFlags_Closed)
                    /*
                     * for (int n = 0; n < 4; n++) // ...made of individual line
                     *    draw_list->AddLine({ x + half_sz + rotating_square[n].x, y + half_sz + rotating_square[n].y },
                     *    { x + half_sz + rotating_square[(n + 1) & 3].x, y + half_sz + rotating_square[(n + 1) & 3].y
                     *    }, col, th, flags);
                     */
                    x += step

                    // Path
                    imgui.draw_list_path_arc_to(draw_list, f32.[x + half_sz, y + half_sz], half_sz, pi * -0.5, pi * 1.1)
                    imgui.draw_list_path_stroke(draw_list, col, th, flags)
                    x += step

                    // Quadratic Bezier Curve (3 control points)
                    imgui.draw_list_add_bezier_quadratic(
                        draw_list,
                        f32.[x + cp3[0].x, y + cp3[0].y],
                        f32.[x + cp3[1].x, y + cp3[1].y],
                        f32.[x + cp3[2].x, y + cp3[2].y],
                        col,
                        th,
                        curve_segments,
                        flags
                    )
                    x += step

                    /*
                     * Cubic Bezier Curve (4 control points)
                     * -V560
                     */
                    if !(draw_fill && draw_strokes) {
                        imgui.draw_list_add_bezier_cubic(
                            draw_list,
                            f32.[x + cp4[0].x, y + cp4[0].y],
                            f32.[x + cp4[1].x, y + cp4[1].y],
                            f32.[x + cp4[2].x, y + cp4[2].y],
                            f32.[x + cp4[3].x, y + cp4[3].y],
                            col,
                            th,
                            curve_segments,
                            flags
                        )
                        x += step
                    }
                }
                y += step
            }

            imgui.dummy(g, f32.[step * 15.5, step * 4.0])
            imgui.draw_list_pop_draw_flag(draw_list)
            imgui.draw_list_pop_draw_flag(draw_list)

            imgui.text(g, "ImDrawList Vector Rendering Reference:")
            _ = imgui.text_link_open_url(g, "https://github.com/ocornut/imgui/wiki/Draw-List")

            imgui.pop_item_flag(g)
            imgui.pop_item_width(g)
            imgui.end_tab_item(g)
        }

        if imgui.begin_tab_item(g, "Canvas") {
            imgui_demo_marker(g, 10812, "Examples/Custom rendering/Canvas")

            _ = imgui.checkbox(g, "Enable grid", &state.opt_enable_grid)
            _ = imgui.checkbox(g, "Enable context menu", &state.opt_enable_context_menu)
            imgui.text(g, "Mouse Left: drag to add lines,\nMouse Right: drag to scroll, click for context menu.")

            /*
             * Typically you would use a BeginChild()/EndChild() pair to benefit from a clipping region + own scrolling.
             * Here we demonstrate that this can be replaced by simple offsetting + custom drawing +
             * PushClipRect/PopClipRect() calls.
             * To use a child window instead we could use, e.g:
             *      ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0, 0));      // Disable padding
             *      ImGui::PushStyleColor(ImGuiCol_ChildBg, IM_COL32(50, 50, 50, 255));  // Set a background color
             *      ImGui::BeginChild("canvas", ImVec2(0.0f, 0.0f), ImGuiChildFlags_Borders, ImGuiWindowFlags_NoMove);
             *      ImGui::PopStyleColor();
             *      ImGui::PopStyleVar();
             *      [...]
             *      ImGui::EndChild();
             */

            /*
             * Using InvisibleButton() as a convenience 1) it will advance the layout cursor and 2) allows us to use
             * IsItemHovered()/IsItemActive()
             */
            // ImDrawList API uses screen coordinates!
            canvas_p0 :: imgui.get_cursor_screen_pos(g)
            // Resize canvas to what's available
            canvas_sz := imgui.get_content_region_avail(g)
            if canvas_sz.x < 50.0 {
                canvas_sz.x = 50.0
            }
            if canvas_sz.y < 50.0 {
                canvas_sz.y = 50.0
            }
            canvas_p1 :: f32.[canvas_p0.x + canvas_sz.x, canvas_p0.y + canvas_sz.y]

            // Draw border and background color
            io :: imgui.get_io(g)
            draw_list :: imgui.get_window_draw_list(g)
            imgui.draw_list_add_rect_filled(draw_list, canvas_p0, canvas_p1, imgui.im_col32(50, 50, 50, 255))
            imgui.draw_list_add_rect(draw_list, canvas_p0, canvas_p1, imgui.im_col32(255, 255, 255, 255))

            // This will catch our interactions
            _ = imgui.invisible_button(
                g,
                "canvas",
                canvas_sz,
                imgui.ImGuiButtonFlags_MouseButtonLeft | imgui.ImGuiButtonFlags_MouseButtonRight
            )
            // Hovered
            is_hovered :: imgui.is_item_hovered(g)
            // Held
            is_active :: imgui.is_item_active(g)
            // Lock scrolled origin
            origin :: f32.[canvas_p0.x + state.scrolling.x, canvas_p0.y + state.scrolling.y]
            mouse_pos_in_canvas :: f32.[io.mouse_pos.x - origin.x, io.mouse_pos.y - origin.y]

            // Add first and second point
            if is_hovered && !state.adding_line && imgui.is_mouse_clicked(g, imgui.ImGuiMouseButton.Left) {
                array_add(&state.points, mouse_pos_in_canvas)
                array_add(&state.points, mouse_pos_in_canvas)
                state.adding_line = true
            }
            if state.adding_line {
                // Bounds: adding_line is set only after two points were added, and removing them clears it
                if state.points.count > 0 {
                    state.points[state.points.count - 1] = mouse_pos_in_canvas
                }
                if !imgui.is_mouse_down(g, imgui.ImGuiMouseButton.Left) {
                    state.adding_line = false
                }
            }

            /*
             * Pan (we use a zero mouse threshold when there's no context menu)
             * You may decide to make that threshold dynamic based on whether the mouse is hovering something etc.
             */
            mouse_threshold_for_pan : f32 : if state.opt_enable_context_menu { -1.0 } else { 0.0 }
            if is_active && imgui.is_mouse_dragging(g, imgui.ImGuiMouseButton.Right, mouse_threshold_for_pan) {
                state.scrolling.x += io.mouse_delta.x
                state.scrolling.y += io.mouse_delta.y
            }

            // Context menu (under default mouse threshold)
            drag_delta :: imgui.get_mouse_drag_delta(g, imgui.ImGuiMouseButton.Right)
            if state.opt_enable_context_menu && drag_delta.x == 0.0 && drag_delta.y == 0.0 {
                imgui.open_popup_on_item_click(g, "context", imgui.ImGuiPopupFlags_MouseButtonRight)
            }
            if imgui.begin_popup(g, "context") {
                if state.adding_line {
                    array_resize(&state.points, state.points.count - min(state.points.count, 2))
                }
                state.adding_line = false
                if imgui.menu_item(g, "Remove one", "", false, state.points.count > 0) {
                    array_resize(&state.points, state.points.count - min(state.points.count, 2))
                }
                if imgui.menu_item(g, "Remove all", "", false, state.points.count > 0) {
                    array_resize(&state.points, 0)
                }
                imgui.end_popup(g)
            }

            // Draw grid + all lines in the canvas
            imgui.draw_list_push_clip_rect(draw_list, canvas_p0, canvas_p1, true)
            if state.opt_enable_grid {
                GRID_STEP :: 64.0
                grid_x := math.truncated_remainder(state.scrolling.x, GRID_STEP)
                loop {
                    imgui.draw_list_add_line_v(
                        draw_list,
                        canvas_p0.x + grid_x,
                        canvas_p0.y,
                        canvas_p1.y,
                        imgui.im_col32(200, 200, 200, 40)
                    )
                    grid_x += GRID_STEP
                }
                while grid_x < canvas_sz.x
                grid_y := math.truncated_remainder(state.scrolling.y, GRID_STEP)
                loop {
                    imgui.draw_list_add_line_h(
                        draw_list,
                        canvas_p0.x,
                        canvas_p1.x,
                        canvas_p0.y + grid_y,
                        imgui.im_col32(200, 200, 200, 40)
                    )
                    grid_y += GRID_STEP
                }
                while grid_y < canvas_sz.y
            }
            n : usize = 0
            loop {
                // Bounds: the loop's condition, which the checks don't carry into the body
                if n + 1 < state.points.count {
                    p0 :: state.points[n]
                    p1 :: state.points[n + 1]
                    imgui.draw_list_add_line(
                        draw_list,
                        f32.[origin.x + p0.x, origin.y + p0.y],
                        f32.[origin.x + p1.x, origin.y + p1.y],
                        imgui.im_col32(255, 255, 0, 255),
                        2.0
                    )
                }
                n += 2
            }
            while n < state.points.count
            imgui.draw_list_pop_clip_rect(draw_list)

            imgui.end_tab_item(g)
        }

        if imgui.begin_tab_item(g, "BG/FG draw lists") {
            imgui_demo_marker(g, 10910, "Examples/Custom rendering/BG & FG draw lists")
            _ = imgui.checkbox(g, "Draw in Background draw list", &state.draw_bg)
            imgui.same_line(g)
            help_marker(g, "The Background draw list will be rendered below every Dear ImGui windows.")
            _ = imgui.checkbox(g, "Draw in Foreground draw list", &state.draw_fg)
            imgui.same_line(g)
            help_marker(g, "The Foreground draw list will be rendered over every Dear ImGui windows.")
            window_pos :: imgui.get_window_pos(g)
            window_size :: imgui.get_window_size(g)
            window_center :: f32.[window_pos.x + window_size.x * 0.5, window_pos.y + window_size.y * 0.5]
            if state.draw_bg {
                match imgui.get_background_draw_list(g) {
                    case Some(
                        bg_draw_list
                    ) => imgui.draw_list_add_circle(
                        bg_draw_list,
                        window_center,
                        window_size.x * 0.6,
                        imgui.im_col32(255, 0, 0, 200),
                        0,
                        10 + 4
                    )
                    case None => {}
                }
            }
            if state.draw_fg {
                match imgui.get_foreground_draw_list(g) {
                    case Some(
                        fg_draw_list
                    ) => imgui.draw_list_add_circle(
                        fg_draw_list,
                        window_center,
                        window_size.y * 0.6,
                        imgui.im_col32(0, 255, 0, 200),
                        0,
                        10
                    )
                    case None => {}
                }
            }
            imgui.end_tab_item(g)
        }

        /*
         * Demonstrate out-of-order rendering via channels splitting
         * We use functions in ImDrawList as each draw list contains a convenience splitter,
         * but you can also instantiate your own ImDrawListSplitter if you need to nest them.
         */
        if imgui.begin_tab_item(g, "Draw Channels") {
            imgui_demo_marker(g, 10932, "Examples/Custom rendering/Draw Channels")
            draw_list :: imgui.get_window_draw_list(g)
            {
                imgui.text(g, "Blue shape is drawn first: appears in back")
                imgui.text(g, "Red shape is drawn after: appears in front")
                p0 :: imgui.get_cursor_screen_pos(g)
                // Blue
                imgui.draw_list_add_rect_filled(
                    draw_list,
                    f32.[p0.x, p0.y],
                    f32.[p0.x + 50, p0.y + 50],
                    imgui.im_col32(0, 0, 255, 255)
                )
                // Red
                imgui.draw_list_add_rect_filled(
                    draw_list,
                    f32.[p0.x + 25, p0.y + 25],
                    f32.[p0.x + 75, p0.y + 75],
                    imgui.im_col32(255, 0, 0, 255)
                )
                imgui.dummy(g, f32.[75, 75])
            }
            imgui.separator(g)
            {
                imgui.text(g, "Blue shape is drawn first, into channel 1: appears in front")
                imgui.text(g, "Red shape is drawn after, into channel 0: appears in back")
                p1 :: imgui.get_cursor_screen_pos(g)

                /*
                 * Create 2 channels and draw a Blue shape THEN a Red shape.
                 * You can create any number of channels. Tables API use 1 channel per column in order to better batch
                 * draw calls.
                 */
                imgui.draw_list_channels_split(draw_list, 2)
                imgui.draw_list_channels_set_current(draw_list, 1)
                // Blue
                imgui.draw_list_add_rect_filled(
                    draw_list,
                    f32.[p1.x, p1.y],
                    f32.[p1.x + 50, p1.y + 50],
                    imgui.im_col32(0, 0, 255, 255)
                )
                imgui.draw_list_channels_set_current(draw_list, 0)
                // Red
                imgui.draw_list_add_rect_filled(
                    draw_list,
                    f32.[p1.x + 25, p1.y + 25],
                    f32.[p1.x + 75, p1.y + 75],
                    imgui.im_col32(255, 0, 0, 255)
                )

                /*
                 * Flatten/reorder channels. Red shape is in channel 0 and it appears below the Blue shape in channel 1.
                 * This works by copying draw indices only (vertices are not copied).
                 */
                imgui.draw_list_channels_merge(draw_list)
                imgui.dummy(g, f32.[75, 75])
                imgui.text(g, "After reordering, contents of channel 0 appears below channel 1.")
            }
            imgui.end_tab_item(g)
        }

        imgui.end_tab_bar(g)
    }

    imgui.end(g)
}
