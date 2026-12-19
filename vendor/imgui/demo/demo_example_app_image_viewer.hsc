package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Image Viewer / ShowExampleAppImageViewer().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_IMAGE_VIEWER_PORTED :: true

// [SECTION] Example App: Image Viewer / ShowExampleAppImageViewer()

/** @param image_viewer Upstream's static ExampleImageViewerData. */
show_example_app_image_viewer :: fn(
    g : ptr[mut imgui.ImGuiContext],
    image_viewer : ptr[mut ExampleImageViewerData],
    p_open : ptr[mut bool]
) {
    /*
     * Upstream reads io.Fonts and its TexData without checking; the port's are optional, so the window is left empty
     * without them
     */
    atlas_opt :: imgui.get_io(g).fonts
    if imgui.begin(g, "Example: Image Viewer", p_open) {
        match atlas_opt {
            case Some(atlas) => match atlas.tex_data {
                case Some(tex_data) => {
                    // We don't have access to other textures in this demo!
                    tex_ref :: atlas.tex_ref
                    tex_w :: tex_data.width
                    tex_h :: tex_data.height
                    example_image_viewer_draw_options(g, image_viewer)
                    canvas_size := imgui.get_content_region_avail(g)
                    canvas_min_size :: if imgui.is_window_appearing(g) {
                        f32.[3.0 * cast[f32](tex_w), 4.0 * cast[f32](tex_h)]
                    }
                    else {
                        f32.[1.0, 1.0]
                    }
                    canvas_size = f32.[max(canvas_size.x, canvas_min_size.x), max(canvas_size.y, canvas_min_size.y)]
                    example_image_viewer_draw_canvas(g, image_viewer, canvas_size, tex_ref, tex_w, tex_h)
                }
                case None => {}
            }
            case None => {}
        }
    }
    imgui.end(g)
}
