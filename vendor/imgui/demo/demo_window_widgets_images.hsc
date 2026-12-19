package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsImages().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_IMAGES_PORTED :: true

// [SECTION] DemoWindowWidgetsImages()

/** DemoWindowWidgetsImages's statics. */
DemoWindowWidgetsImagesState :: struct {
    image_viewer : ExampleImageViewerData,
    pressed_count : i32,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_images_state :: fn(state : ptr[mut DemoWindowWidgetsImagesState]) {}

demo_window_widgets_images :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowWidgetsImagesState]) {
    if imgui.tree_node(g, "Images") {
        imgui_demo_marker(g, 1957, "Widgets/Images")
        io :: imgui.get_io(g)
        imgui.text_wrapped(
            g,
            "Below we are displaying the font texture (which is the only texture we have access to in this demo). "
                + "Use the 'ImTextureID' type as storage to pass pointers or identifier to your own texture data. "
                + "Hover the texture for a zoomed view!"
        )

        /*
         * Below we are displaying the font texture because it is the only texture we have access to inside the demo!
         * Read description about ImTextureID/ImTextureRef and FAQ for details about texture identifiers.
         * If you use one of the default imgui_impl_XXXX.cpp rendering backends, they all have comments at the top
         * of their respective source file to specify what they are using as texture identifier, for example:
         * - The imgui_impl_dx11.cpp renderer expects a 'ID3D11ShaderResourceView*' pointer.
         * - The imgui_impl_opengl3.cpp renderer expects a GLuint OpenGL texture identifier, etc.
         * So with the DirectX11 backend, you call ImGui::Image() with a 'ID3D11ShaderResourceView*' cast to
         * ImTextureID.
         * - If you decided that ImTextureID = MyEngineTexture*, then you can pass your MyEngineTexture* pointers
         *   to ImGui::Image(), and gather width/height through your own functions, etc.
         * - You can use ShowMetricsWindow() to inspect the draw data that are being passed to your renderer,
         *   it will help you debug issues if you are confused about it.
         * - Consider using the lower-level ImDrawList::AddImage() API, via ImGui::GetWindowDrawList()->AddImage().
         * - Read https://github.com/ocornut/imgui/blob/master/docs/FAQ.md
         * - Read https://github.com/ocornut/imgui/wiki/Image-Loading-and-Displaying-Examples
         */

        /*
         * Grab the current texture identifier used by the font atlas.
         * Upstream reads io.Fonts and its TexData without checking; the port's are optional, so nothing's shown without
         * them
         */
        atlas :: io.fonts or_else compute[ptr[mut imgui.ImFontAtlas]] {
                imgui.tree_pop(g)
                return void
            }
        tex_data :: atlas.tex_data or_else compute[ptr[mut imgui.ImTextureData]] {
                imgui.tree_pop(g)
                return void
            }
        my_tex_id :: atlas.tex_ref
        /*
         * Regular user code should never have to care about TexData-> fields, but since we want to display the entire
         * texture here, we pull Width/Height from it.
         */
        my_tex_w :: cast[f32](tex_data.width)
        my_tex_h :: cast[f32](tex_data.height)
        imgui.text(g, "%{.0}x%{.0}", my_tex_w, my_tex_h)

        // Basic drawing
        imgui.separator_text(g, "Image()/ImageWithBg() function")
        // Top-left
        uv_min :: f32.[0.0, 0.0]
        // Lower-right
        uv_max :: f32.[1.0, 1.0]
        // Hemera: max(1.0, x) with x an f32 binds the generic to f64 from the untyped constant; the cast keeps it f32
        imgui.push_style_var_float(
            g,
            imgui.ImGuiStyleVar.ImageBorderSize,
            max(cast[f32](1.0), imgui.get_style(g).image_border_size)
        )
        imgui.image_with_bg(g, my_tex_id, f32.[my_tex_w, my_tex_h], uv_min, uv_max, f32.[0.0, 0.0, 0.0, 1.0])
        imgui.pop_style_var(g)

        // Fancy widget
        imgui.separator_text(g, "Interactive Image Viewer")
        canvas_size :: f32.[imgui.get_content_region_avail(g).x, my_tex_h * 2.0]
        example_image_viewer_draw_options(g, &state.image_viewer)
        example_image_viewer_draw_canvas(
            g,
            &state.image_viewer,
            canvas_size,
            my_tex_id,
            cast[i32](my_tex_w),
            cast[i32](my_tex_h)
        )

        imgui_demo_marker(g, 2001, "Widgets/Images/Textured buttons")
        imgui.separator_text(g, "Textured Buttons")
        imgui.text_wrapped(g, "And now some textured buttons..")
        for i in 0..<8 {
            /*
             * UV coordinates are often (0.0f, 0.0f) and (1.0f, 1.0f) to display an entire textures.
             * Here are trying to display only a 32x32 pixels area of the texture, hence the UV computation.
             * Read about UV coordinates here: https://github.com/ocornut/imgui/wiki/Image-Loading-and-Displaying-Examples
             */
            imgui.push_id_int(g, cast[i32](i))
            if i > 0 {
                imgui.push_style_var(g, imgui.ImGuiStyleVar.FramePadding, f32.[cast[f32](i) - 1.0, cast[f32](i) - 1.0])
            }
            // Size of the image we want to make visible
            size :: f32.[32.0, 32.0]
            // UV coordinates for lower-left
            uv0 :: f32.[0.0, 0.0]
            // UV coordinates for (32,32) in our texture
            uv1 :: f32.[32.0 / my_tex_w, 32.0 / my_tex_h]
            // Black background
            bg_col :: f32.[0.0, 0.0, 0.0, 1.0]
            // No tint
            tint_col :: f32.[1.0, 1.0, 1.0, 1.0]
            if imgui.image_button(g, "", my_tex_id, size, uv0, uv1, bg_col, tint_col) {
                state.pressed_count += 1
            }
            if i > 0 {
                imgui.pop_style_var(g)
            }
            imgui.pop_id(g)
            imgui.same_line(g)
        }
        imgui.new_line(g)
        imgui.text(g, "Pressed % times.", state.pressed_count)
        imgui.tree_pop(g)
    }
}
