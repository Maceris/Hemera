package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Helpers: ExampleImageViewer.
 */

/** Whether all of this section is ported. */
DEMO_HELPERS_EXAMPLE_IMAGE_VIEWER_PORTED :: true

// [SECTION] Helpers: ExampleImageViewer

ExampleImageViewerData :: struct {
    image_bg_color : u32  = imgui.im_col32(100, 100, 100, 255),
    grid_color     : u32  = imgui.im_col32(255, 255, 255, 100),
    grid_enabled   : bool = true,
    view_reset     : bool = true,
    /** in image space */
    view_offset : imgui.ImVec2,
    zoom        : f32 = 10.0,
    zoom_min    : f32 = 1.0,
    zoom_max    : f32 = 10000.0,
}

example_image_viewer_draw_options :: fn(g : ptr[mut imgui.ImGuiContext], data : ptr[mut ExampleImageViewerData]) {
    // | ImGuiInputFlags_RouteGlobal
    imgui.set_next_item_shortcut(g, cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.G), imgui.ImGuiInputFlags_Tooltip)
    _ = imgui.checkbox(g, "Grid", &data.grid_enabled)
    imgui.same_line(g)
    imgui.set_next_item_width(g, imgui.get_font_size(g) * 10.0)
    zoom_100 := data.zoom * 100.0
    if imgui.drag_float(
        g,
        "##Zoom",
        &zoom_100,
        5.0,
        data.zoom_min * 100.0,
        data.zoom_max * 100.0,
        "%{.0}%%",
        imgui.ImGuiSliderFlags_AlwaysClamp
    ) {
        data.zoom = zoom_100 / 100.0
    }
}

example_image_viewer_draw_canvas :: fn(
    g : ptr[mut imgui.ImGuiContext],
    data : ptr[mut ExampleImageViewerData],
    canvas_size : imgui.ImVec2,
    image_tex_ref #escaping : imgui.ImTextureRef,
    image_w : i32,
    image_h : i32
) {
    io :: imgui.get_io(g)
    platform_io :: imgui.get_platform_io(g)
    draw_list :: imgui.get_window_draw_list(g)
    assert(canvas_size.x >= 0.0 && canvas_size.y >= 0.0, "the canvas's size isn't negative")

    // Layout canvas
    _ = imgui.invisible_button(g, "##Canvas", canvas_size)
    canvas_min :: imgui.get_item_rect_min(g)
    canvas_max :: imgui.get_item_rect_max(g)

    if data.view_reset {
        // Add half a pixel padding
        data.view_offset = f32.[(canvas_size.x * 0.5 / data.zoom) - 0.5, (canvas_size.y * 0.5 / data.zoom) - 0.5]
    }
    data.view_reset = false

    // Handle inputs
    if imgui.set_item_key_owner(g, imgui.ImGuiKey.MouseWheelY) {
        if io.mouse_wheel != 0.0 {
            data.zoom = clamp(data.zoom * (1.0 + io.mouse_wheel * 0.10), data.zoom_min, data.zoom_max)
        }
    }
    // (float)(int)ViewZoom;
    zoom :: data.zoom
    if imgui.is_item_active(g) && imgui.is_mouse_dragging(g, .Left) {
        data.view_offset.x -= io.mouse_delta.x / zoom
        data.view_offset.y -= io.mouse_delta.y / zoom
    }

    // Display image
    image_min : imgui.ImVec2
    image_max : imgui.ImVec2
    image_min.x = cast[f32](cast[i32]((canvas_min.x - (data.view_offset.x * zoom)) + (canvas_size.x * 0.5)))
    image_min.y = cast[f32](cast[i32]((canvas_min.y - (data.view_offset.y * zoom)) + (canvas_size.y * 0.5)))
    image_max.x = cast[f32](cast[i32](image_min.x + cast[f32](image_w) * zoom))
    image_max.y = cast[f32](cast[i32](image_min.y + cast[f32](image_h) * zoom))
    imgui.draw_list_add_rect(
        draw_list,
        f32.[canvas_min.x - 1.0, canvas_min.y - 1.0],
        f32.[canvas_max.x + 1.0, canvas_max.y + 1.0],
        imgui.im_col32(255, 255, 255, 255)
    )
    imgui.draw_list_push_clip_rect(draw_list, canvas_min, canvas_max, true)
    imgui.draw_list_add_rect_filled(draw_list, image_min, image_max, data.image_bg_color)
    match platform_io.draw_callback_set_sampler_nearest {
        case Some(callback) => imgui.draw_list_add_callback(draw_list, callback)
        case None => {}
    }
    imgui.draw_list_add_image(draw_list, image_tex_ref, image_min, image_max)
    match platform_io.draw_callback_set_sampler_linear {
        case Some(callback) => imgui.draw_list_add_callback(draw_list, callback)
        case None => {}
    }

    // Display grid lines for visible pixels
    if data.grid_enabled && zoom > 6.0 {
        step :: zoom
        px := cast[i32]((canvas_min.x - image_min.x) / step)
        loop {
            imgui.draw_list_add_line_v(
                draw_list,
                image_min.x + cast[f32](px) * step,
                canvas_min.y,
                canvas_max.y,
                data.grid_color,
                1.0
            )
            px += 1
        }
        while px <= cast[i32]((canvas_max.x - image_min.x) / step)
        py := cast[i32]((canvas_min.y - image_min.y) / step)
        loop {
            imgui.draw_list_add_line_h(
                draw_list,
                canvas_min.x,
                canvas_max.x,
                image_min.y + cast[f32](py) * step,
                data.grid_color,
                1.0
            )
            py += 1
        }
        while py <= cast[i32]((canvas_max.y - image_min.y) / step)
    }
    imgui.draw_list_pop_clip_rect(draw_list)
}
