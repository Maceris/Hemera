package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsBasic().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_BASIC_PORTED :: true

// [SECTION] DemoWindowWidgetsBasic()

DEMO_WINDOW_WIDGETS_BASIC_STR0 :: #run text_buffer_of(128, "Hello, world!")

/** DemoWindowWidgetsBasic's statics. */
DemoWindowWidgetsBasicState :: struct {
    clicked : i32  = 0,
    check   : bool = true,
    e       : i32  = 0,
    counter : i32  = 0,

    // Inputs
    str0  : u8[128] = DEMO_WINDOW_WIDGETS_BASIC_STR0,
    str1  : u8[128],
    i0    : i32     = 123,
    f0    : f32     = 0.001,
    d0    : f64     = 999999.00000001,
    f1    : f32     = 1.e10,
    vec4a : f32[4]  = f32.[0.10, 0.20, 0.30, 0.44],

    // Drags
    i1 : i32 = 50,
    i2 : i32 = 42,
    i3 : i32 = 128,
    /** Upstream: f1, a second static of that name, in the Drags block */
    drag_f1 : f32 = 1.00,
    f2 : f32 = 0.0067,

    // Sliders
    /** Upstream: i1, a second static of that name, in the Sliders block */
    slider_i1 : i32 = 0,
    /** Upstream: f1, a third static of that name, in the Sliders block */
    slider_f1 : f32 = 0.123,
    /** Upstream: f2, a second static of that name, in the Sliders block */
    slider_f2 : f32 = 0.0,
    angle : f32 = 0.0,
    elem : i32 = 0,

    // Selectors/Pickers
    col1 : f32[3] = f32.[1.0, 0.0, 0.2],
    col2 : f32[4] = f32.[0.4, 0.7, 0.0, 0.5],
    /** Upstream: item_current, in the Combo block */
    item_current : i32 = 0,
    /** Upstream: item_current, a second static of that name, in the ListBox block */
    list_box_item_current : i32 = 1,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_basic_state :: fn(state : ptr[mut DemoWindowWidgetsBasicState]) {}

demo_window_widgets_basic :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowWidgetsBasicState]) {
    if imgui.tree_node(g, "Basic") {
        imgui_demo_marker(g, 1003, "Widgets/Basic")
        imgui.separator_text(g, "General")

        imgui_demo_marker(g, 1006, "Widgets/Basic/Button")
        if imgui.button(g, "Button") {
            state.clicked += 1
        }
        if (state.clicked & 1) != 0 {
            imgui.same_line(g)
            imgui.text(g, "Thanks for clicking me!")
        }

        imgui_demo_marker(g, 1016, "Widgets/Basic/Checkbox")
        _ = imgui.checkbox(g, "checkbox", &state.check)

        imgui_demo_marker(g, 1020, "Widgets/Basic/RadioButton")
        _ = imgui.radio_button(g, "radio a", &state.e, 0)
        imgui.same_line(g)
        _ = imgui.radio_button(g, "radio b", &state.e, 1)
        imgui.same_line(g)
        _ = imgui.radio_button(g, "radio c", &state.e, 2)

        imgui.align_text_to_frame_padding(g)
        _ = imgui.text_link_open_url(g, "Hyperlink", "https://github.com/ocornut/imgui/wiki/Error-Handling")

        // Color buttons, demonstrate using PushID() to add unique identifier in the ID stack, and changing style.
        imgui_demo_marker(g, 1030, "Widgets/Basic/Buttons (Colored)")
        for i in 0..<7 {
            if i > 0 {
                imgui.same_line(g)
            }
            imgui.push_id_int(g, cast[i32](i))
            hue :: cast[f32](i) / 7.0
            imgui.push_style_color(g, imgui.ImGuiCol.Button, imgui.color_hsv(hue, 0.6, 0.6).value)
            imgui.push_style_color(g, imgui.ImGuiCol.ButtonHovered, imgui.color_hsv(hue, 0.7, 0.7).value)
            imgui.push_style_color(g, imgui.ImGuiCol.ButtonActive, imgui.color_hsv(hue, 0.8, 0.8).value)
            imgui.push_style_color(g, imgui.ImGuiCol.Text, f32.[1.0, 1.0, 1.0, 1.0])
            _ = imgui.button(g, "Click")
            imgui.pop_style_color(g, 4)
            imgui.pop_id(g)
        }

        /*
         * Use AlignTextToFramePadding() to align text baseline to the baseline of framed widgets elements
         * (otherwise a Text+SameLine+Button sequence will have the text a little too high by default!)
         * See 'Demo->Layout->Text Baseline Alignment' for details.
         */
        imgui.align_text_to_frame_padding(g)
        imgui.text(g, "Hold to repeat:")
        imgui.same_line(g)

        // Arrow buttons with Repeater
        imgui_demo_marker(g, 1053, "Widgets/Basic/Buttons (Repeating)")
        spacing :: imgui.get_style(g).item_inner_spacing.x
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_ButtonRepeat, true)
        if imgui.arrow_button(g, "##left", imgui.ImGuiDir.Left) {
            state.counter -= 1
        }
        imgui.same_line(g, 0.0, spacing)
        if imgui.arrow_button(g, "##right", imgui.ImGuiDir.Right) {
            state.counter += 1
        }
        imgui.pop_item_flag(g)
        imgui.same_line(g)
        imgui.text(g, "%", state.counter)

        _ = imgui.button(g, "Tooltip")
        imgui.set_item_tooltip(g, "I am a tooltip")

        imgui.label_text(g, "label", "Value")

        imgui.separator_text(g, "Inputs")

        {
            /*
             * If you want to use InputText() with std::string or any custom dynamic string type:
             * - For std::string: use the wrapper in misc/cpp/imgui_stdlib.h/.cpp
             * - Otherwise, see the 'Dear ImGui Demo->Widgets->Text Input->Resize Callback' for using
             *   ImGuiInputTextFlags_CallbackResize.
             */
            imgui_demo_marker(g, 1075, "Widgets/Basic/InputText")
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "input text", state.str0[..])
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.same_line(g)
            help_marker(
                g,
                "USER:\n"
                    + "Hold Shift or use mouse to select text.\n"
                    + "Ctrl+Left/Right to word jump.\n"
                    + "Ctrl+A or Double-Click to select all.\n"
                    + "Ctrl+X,Ctrl+C,Ctrl+V for clipboard.\n"
                    + "Ctrl+Z to undo, Ctrl+Y/Ctrl+Shift+Z to redo.\n"
                    + "Escape to revert.\n\n"
                    + "PROGRAMMER:\n"
                    + "You can use the ImGuiInputTextFlags_CallbackResize facility if you need to wire InputText() "
                    + "to a dynamic string type. See misc/cpp/imgui_stdlib.h for an example (this is not demonstrated "
                    + "in imgui_demo.cpp)."
            )

            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text_with_hint(g, "input text (w/ hint)", "enter text here", state.str1[..])
            }

            imgui_demo_marker(g, 1094, "Widgets/Basic/InputInt, InputFloat")
            // Until Widgets: InputScalar, InputFloat, InputInt, etc. is ported
            if imgui.WIDGETS_INPUT_SCALAR_PORTED {
                _ = imgui.input_int(g, "input int", &state.i0, 1, 100, 0)

                _ = imgui.input_float(g, "input float", &state.f0, 0.01, 1.0, "%{.3}", 0)

                _ = imgui.input_double(g, "input double", &state.d0, 0.01, 1.0, "%{.8}", 0)

                _ = imgui.input_float(g, "input scientific", &state.f1, 0.0, 0.0, "%{e}", 0)
            }
            else {
                imgui.text_disabled(g, "(InputInt, InputFloat and InputDouble aren't ported yet)")
            }
            imgui.same_line(g)
            help_marker(
                g,
                "You can input value using the scientific notation,\n" + "  e.g. \"1e+8\" becomes \"100000000\"."
            )

            // Until Widgets: InputScalar, InputFloat, InputInt, etc. is ported
            if imgui.WIDGETS_INPUT_SCALAR_PORTED {
                _ = imgui.input_float3(g, "input float3", cast[ptr[mut f32[3]]](&state.vec4a), "%{.3}", 0)
            }
        }

        imgui.separator_text(g, "Drags")

        {
            imgui_demo_marker(g, 1117, "Widgets/Basic/DragInt, DragFloat")
            _ = imgui.drag_int(g, "drag int", &state.i1, 1)
            imgui.same_line(g)
            help_marker(
                g,
                "Click and drag to edit value.\n"
                    + "Hold Shift/Alt for faster/slower edit.\n"
                    + "Double-Click or Ctrl+Click to input value."
            )
            _ = imgui.drag_int(g, "drag int 0..100", &state.i2, 1, 0, 100, "%%%", imgui.ImGuiSliderFlags_AlwaysClamp)
            _ = imgui.drag_int(
                g,
                "drag int wrap 100..200",
                &state.i3,
                1,
                100,
                200,
                "%",
                imgui.ImGuiSliderFlags_WrapAround
            )

            _ = imgui.drag_float(g, "drag float", &state.drag_f1, 0.005)
            _ = imgui.drag_float(g, "drag small float", &state.f2, 0.0001, 0.0, 0.0, "%{.6} ns")
            // ImGui::DragFloat("drag wrap -1..1", &f3, 0.005f, -1.0f, 1.0f, NULL, ImGuiSliderFlags_WrapAround);
        }

        imgui.separator_text(g, "Sliders")

        {
            imgui_demo_marker(g, 1136, "Widgets/Basic/SliderInt, SliderFloat")
            _ = imgui.slider_int(g, "slider int", &state.slider_i1, -1, 3)
            imgui.same_line(g)
            help_marker(g, "Ctrl+Click to input value.")

            _ = imgui.slider_float(g, "slider float", &state.slider_f1, 0.0, 1.0, "ratio = %{.3}")
            _ = imgui.slider_float(
                g,
                "slider float (log)",
                &state.slider_f2,
                -10.0,
                10.0,
                "%{.4}",
                imgui.ImGuiSliderFlags_Logarithmic
            )

            imgui_demo_marker(g, 1145, "Widgets/Basic/SliderAngle")
            _ = imgui.slider_angle(g, "slider angle", &state.angle)

            /*
             * Using the format string to display a name instead of an integer.
             * Here we completely omit '%d' from the format string, so it'll only display a name.
             * This technique can also be used with DragInt().
             */
            imgui_demo_marker(g, 1152, "Widgets/Basic/Slider (enum)")
            // enum Element { Element_Fire, Element_Earth, Element_Air, Element_Water, Element_COUNT };
            Element_COUNT :: 4
            elems_names :: string.["Fire", "Earth", "Air", "Water"]
            elem :: state.elem
            elem_name :: if elem >= 0 && elem < Element_COUNT { elems_names[cast[usize](elem)] } else { "Unknown" }
            // Use ImGuiSliderFlags_NoInput flag to disable Ctrl+Click here.
            _ = imgui.slider_int(g, "slider enum", &state.elem, 0, Element_COUNT - 1, elem_name)
            imgui.same_line(g)
            help_marker(g, "Using the format string parameter to display a name instead of the underlying integer.")
        }

        imgui.separator_text(g, "Selectors/Pickers")

        {
            imgui_demo_marker(g, 1164, "Widgets/Basic/ColorEdit3, ColorEdit4")
            _ = imgui.color_edit3(g, "color 1", &state.col1)
            imgui.same_line(g)
            help_marker(
                g,
                "Click on the color square to open a color picker.\n"
                    + "Click and hold to use drag and drop.\n"
                    + "Right-Click on the color square to show options.\n"
                    + "Ctrl+Click on individual component to input value.\n"
            )

            _ = imgui.color_edit4(g, "color 2", &state.col2)
        }

        {
            /*
             * Using the _simplified_ one-liner Combo() api here
             * See "Combo" section for examples of how to use the more flexible BeginCombo()/EndCombo() api.
             */
            imgui_demo_marker(g, 1180, "Widgets/Basic/Combo")
            items :: string.[
                "AAAA",
                "BBBB",
                "CCCC",
                "DDDD",
                "EEEE",
                "FFFF",
                "GGGG",
                "HHHH",
                "IIIIIII",
                "JJJJ",
                "KKKKKKK"
            ]
            _ = imgui.combo_str_array(g, "combo", &state.item_current, items[..])
            imgui.same_line(g)
            help_marker(
                g,
                "Using the simplified one-liner Combo API here.\n"
                    + "Refer to the \"Combo\" section below for an explanation of how to use the more flexible and general BeginCombo/EndCombo API."
            )
        }

        {
            /*
             * Using the _simplified_ one-liner ListBox() api here
             * See "List boxes" section for examples of how to use the more flexible BeginListBox()/EndListBox() api.
             */
            imgui_demo_marker(g, 1192, "Widgets/Basic/ListBox")
            items :: string.[
                "Apple",
                "Banana",
                "Cherry",
                "Kiwi",
                "Mango",
                "Orange",
                "Pineapple",
                "Strawberry",
                "Watermelon"
            ]
            _ = imgui.list_box(g, "listbox", &state.list_box_item_current, items[..], 4)
            imgui.same_line(g)
            help_marker(
                g,
                "Using the simplified one-liner ListBox API here.\n"
                    + "Refer to the \"List boxes\" section below for an explanation of how to use the more flexible and general BeginListBox/EndListBox API."
            )
        }

        /*
         * Testing ImGuiOnceUponAFrame helper.
         * static ImGuiOnceUponAFrame once;
         * for (int i = 0; i < 5; i++)
         *     if (once)
         *         ImGui::Text("This will be displayed only once.");
         */

        imgui.tree_pop(g)
    }
}
