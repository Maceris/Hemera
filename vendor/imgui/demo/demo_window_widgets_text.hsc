package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsText().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_TEXT_PORTED :: true

// [SECTION] DemoWindowWidgetsText()

/** Upstream's buf's initial value: "nihongo" in kanjis, as UTF-8. */
DEMO_WINDOW_WIDGETS_TEXT_UTF8_BUF :: #run text_buffer_of(32, "\u{65E5}\u{672C}\u{8A9E}")

/** DemoWindowWidgetsText's statics. */
DemoWindowWidgetsTextState :: struct {
    custom_size  : f32    = 16.0,
    custom_scale : f32    = 1.0,
    wrap_width   : f32    = 200.0,
    buf          : u8[32] = DEMO_WINDOW_WIDGETS_TEXT_UTF8_BUF,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_text_state :: fn(state : ptr[mut DemoWindowWidgetsTextState]) {}

demo_window_widgets_text :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowWidgetsTextState]) {
    if imgui.tree_node(g, "Text") {
        imgui_demo_marker(g, 3917, "Widgets/Text")
        if imgui.tree_node(g, "Colorful Text") {
            imgui_demo_marker(g, 3920, "Widgets/Text/Colored Text")
            // Using shortcut. You can use PushStyleColor()/PopStyleColor() for more flexibility.
            imgui.text_colored(g, f32.[1.0, 0.0, 1.0, 1.0], "Pink")
            imgui.text_colored(g, f32.[1.0, 1.0, 0.0, 1.0], "Yellow")
            imgui.text_disabled(g, "Disabled")
            imgui.same_line(g)
            help_marker(g, "The TextDisabled color is stored in ImGuiStyle.")
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Font Size") {
            imgui_demo_marker(g, 3931, "Widgets/Text/Font Size")
            style :: imgui.get_style(g)
            global_scale :: style.font_scale_main * style.font_scale_dpi
            imgui.text(g, "style.FontScaleMain = %{.2}", style.font_scale_main)
            imgui.text(g, "style.FontScaleDpi = %{.2}", style.font_scale_dpi)
            // This is not technically accurate as internal scales may apply, but conceptually let's pretend it is.
            imgui.text(g, "global_scale = ~%{.2}", global_scale)
            imgui.text(g, "FontSize = %{.2}", imgui.get_font_size(g))

            imgui.separator_text(g, "")
            _ = imgui.slider_float(g, "custom_size", &state.custom_size, 10.0, 100.0, "%{.0}")
            imgui.text(g, "ImGui::PushFont(nullptr, custom_size);")
            imgui.push_font(g, null, state.custom_size)
            imgui.text(g, "FontSize = %{.2} (== %{.2} * global_scale)", imgui.get_font_size(g), state.custom_size)
            imgui.pop_font(g)

            imgui.separator_text(g, "")
            _ = imgui.slider_float(g, "custom_scale", &state.custom_scale, 0.5, 4.0, "%{.2}")
            imgui.text(g, "ImGui::PushFont(nullptr, style.FontSizeBase * custom_scale);")
            imgui.push_font(g, null, style.font_size_base * state.custom_scale)
            imgui.text(
                g,
                "FontSize = %{.2} (== style.FontSizeBase * %{.2} * global_scale)",
                imgui.get_font_size(g),
                state.custom_scale
            )
            imgui.pop_font(g)

            imgui.separator_text(g, "")
            scaling : f32 = 0.5
            loop {
                imgui.push_font(g, null, style.font_size_base * scaling)
                imgui.text(
                    g,
                    "FontSize = %{.2} (== style.FontSizeBase * %{.2} * global_scale)",
                    imgui.get_font_size(g),
                    scaling
                )
                imgui.pop_font(g)
                scaling += 0.5
            }
            while scaling <= 4.0

            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Word Wrapping") {
            imgui_demo_marker(g, 3968, "Widgets/Text/Word Wrapping")
            // Using shortcut. You can use PushTextWrapPos()/PopTextWrapPos() for more flexibility.
            imgui.text_wrapped(
                g,
                "This text should automatically wrap on the edge of the window. The current implementation "
                    + "for text wrapping follows simple rules suitable for English and possibly other languages."
            )
            imgui.spacing(g)

            _ = imgui.slider_float(g, "Wrap width", &state.wrap_width, -20, 600, "%{.0}")
            wrap_width :: state.wrap_width

            draw_list :: imgui.get_window_draw_list(g)
            for n in 0..<2 {
                imgui.text(g, "Test paragraph %:", n)
                pos :: imgui.get_cursor_screen_pos(g)
                marker_min :: f32.[pos.x + wrap_width, pos.y]
                marker_max :: f32.[pos.x + wrap_width + 10, pos.y + imgui.get_text_line_height(g)]
                imgui.push_text_wrap_pos(g, imgui.get_cursor_pos(g).x + wrap_width)
                if n == 0 {
                    imgui.text(
                        g,
                        "The lazy dog is a good dog. This paragraph should fit within %{.0} pixels. Testing a 1 character word. The quick brown fox jumps over the lazy dog.",
                        wrap_width
                    )
                }
                else {
                    imgui.text(g, "aaaaaaaa bbbbbbbb, c cccccccc,dddddddd. d eeeeeeee   ffffffff. gggggggg!hhhhhhhh")
                }

                // Draw actual text bounding box, following by marker of our expected limit (should not overlap!)
                imgui.draw_list_add_rect(
                    draw_list,
                    imgui.get_item_rect_min(g),
                    imgui.get_item_rect_max(g),
                    imgui.im_col32(255, 255, 0, 255)
                )
                imgui.draw_list_add_rect_filled(draw_list, marker_min, marker_max, imgui.im_col32(255, 0, 255, 255))
                imgui.pop_text_wrap_pos(g)
            }

            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "UTF-8 Text") {
            imgui_demo_marker(g, 4002, "Widgets/Text/UTF-8 Text")
            /*
             * UTF-8 test with Japanese characters
             * (Needs a suitable font? Try "Google Noto" or "Arial Unicode". See docs/FONTS.md for details.)
             * - From C++11 you can use the u8"my text" syntax to encode literal strings as UTF-8
             * - For earlier compilers, you may be able to encode your sources as UTF-8 (e.g. in Visual Studio, you
             *   can save your source files as 'UTF-8 without signature').
             * - FOR THIS DEMO FILE ONLY, BECAUSE WE WANT TO SUPPORT OLD COMPILERS, WE ARE *NOT* INCLUDING RAW UTF-8
             *   CHARACTERS IN THIS SOURCE FILE. Instead we are encoding a few strings with hexadecimal constants.
             *   Don't do this in your application! Please use u8"text in any language" in your application!
             * Note that character values are preserved even by InputText() if the font cannot be displayed,
             * so you can safely copy & paste garbled characters into another application.
             */
            imgui.text_wrapped(
                g,
                "CJK text will only appear if the font was loaded with the appropriate CJK character ranges. "
                    + "Call io.Fonts->AddFontFromFileTTF() manually to load extra character ranges. "
                    + "Read docs/FONTS.md for details."
            )
            imgui.text(g, "Hiragana: \u{304B}\u{304D}\u{304F}\u{3051}\u{3053} (kakikukeko)")
            imgui.text(g, "Kanjis: \u{65E5}\u{672C}\u{8A9E} (nihongo)")
            /*
             * static char buf[32] = u8"NIHONGO"; // <- this is how you would write it with C++11, using real kanjis
             * Until Widgets: InputText is ported
             */
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "UTF-8 input", state.buf[..])
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }
}
