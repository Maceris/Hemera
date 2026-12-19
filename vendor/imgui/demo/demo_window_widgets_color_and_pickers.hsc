package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsColorAndPickers().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_COLOR_AND_PICKERS_PORTED :: true

// [SECTION] DemoWindowWidgetsColorAndPickers()

/** DemoWindowWidgetsColorAndPickers's statics. */
DemoWindowWidgetsColorAndPickersState :: struct {
    color              : imgui.ImVec4              = f32.[114.0 / 255.0, 144.0 / 255.0, 154.0 / 255.0, 200.0 / 255.0],
    base_flags         : imgui.ImGuiColorEditFlags = imgui.ImGuiColorEditFlags_None,
    saved_palette_init : bool                      = true,
    saved_palette      : imgui.ImVec4[32],
    backup_color       : imgui.ImVec4,
    no_border          : bool                      = false,
    ref_color          : bool                      = false,
    ref_color_v        : imgui.ImVec4              = f32.[1.0, 0.0, 1.0, 0.5],
    picker_mode        : i32                       = 0,
    display_mode       : i32                       = 0,
    color_picker_flags : imgui.ImGuiColorEditFlags = imgui.ImGuiColorEditFlags_AlphaBar,
    /** Stored as HSV! */
    color_hsv : imgui.ImVec4 = f32.[0.23, 1.0, 1.0, 1.0],
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_color_and_pickers_state :: fn(state : ptr[mut DemoWindowWidgetsColorAndPickersState]) {}

demo_window_widgets_color_and_pickers :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsColorAndPickersState]
) {
    if imgui.tree_node(g, "Color/Picker Widgets") {
        imgui_demo_marker(g, 1272, "Widgets/Color")

        imgui.separator_text(g, "Options")
        _ = imgui.checkbox_flags(g, "ImGuiColorEditFlags_NoAlpha", &state.base_flags, imgui.ImGuiColorEditFlags_NoAlpha)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_AlphaOpaque",
            &state.base_flags,
            imgui.ImGuiColorEditFlags_AlphaOpaque
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_AlphaNoBg",
            &state.base_flags,
            imgui.ImGuiColorEditFlags_AlphaNoBg
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_AlphaPreviewHalf",
            &state.base_flags,
            imgui.ImGuiColorEditFlags_AlphaPreviewHalf
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_NoOptions",
            &state.base_flags,
            imgui.ImGuiColorEditFlags_NoOptions
        )
        imgui.same_line(g)
        help_marker(g, "Right-click on the individual color widget to show options.")
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_NoDragDrop",
            &state.base_flags,
            imgui.ImGuiColorEditFlags_NoDragDrop
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_NoColorMarkers",
            &state.base_flags,
            imgui.ImGuiColorEditFlags_NoColorMarkers
        )
        _ = imgui.checkbox_flags(g, "ImGuiColorEditFlags_HDR", &state.base_flags, imgui.ImGuiColorEditFlags_HDR)
        imgui.same_line(g)
        help_marker(g, "Currently all this does is to lift the 0..1 limits on dragging widgets.")

        base_flags :: state.base_flags

        imgui_demo_marker(g, 1286, "Widgets/Color/ColorEdit")
        imgui.separator_text(g, "Inline color editor")
        imgui.text(g, "Color widget:")
        imgui.same_line(g)
        help_marker(
            g,
            "Click on the color square to open a color picker.\n"
                + "Ctrl+Click on individual component to input value.\n"
        )
        _ = imgui.color_edit3(g, "MyColor##1", cast[ptr[mut f32[3]]](&state.color), base_flags)

        imgui_demo_marker(g, 1294, "Widgets/Color/ColorEdit (HSV, with Alpha)")
        imgui.text(g, "Color widget HSV with Alpha:")
        _ = imgui.color_edit4(g, "MyColor##2", &state.color, imgui.ImGuiColorEditFlags_DisplayHSV | base_flags)

        imgui_demo_marker(g, 1298, "Widgets/Color/ColorEdit (float display)")
        imgui.text(g, "Color widget with Float Display:")
        _ = imgui.color_edit4(g, "MyColor##2f", &state.color, imgui.ImGuiColorEditFlags_Float | base_flags)

        imgui_demo_marker(g, 1302, "Widgets/Color/ColorButton (with Picker)")
        imgui.text(g, "Color button with Picker:")
        imgui.same_line(g)
        help_marker(
            g,
            "With the ImGuiColorEditFlags_NoInputs flag you can hide all the slider/text inputs.\n"
                + "With the ImGuiColorEditFlags_NoLabel flag you can pass a non-empty label which will only "
                + "be used for the tooltip and picker popup."
        )
        _ = imgui.color_edit4(
            g,
            "MyColor##3",
            &state.color,
            imgui.ImGuiColorEditFlags_NoInputs | imgui.ImGuiColorEditFlags_NoLabel | base_flags
        )

        imgui_demo_marker(g, 1310, "Widgets/Color/ColorButton (with custom Picker popup)")
        imgui.text(g, "Color button with Custom Picker Popup:")

        // Generate a default palette. The palette will persist and can be edited.
        if state.saved_palette_init {
            for n in 0..<state.saved_palette.count {
                entry :: &state.saved_palette[n]
                imgui.color_convert_hsv_to_rgb(cast[f32](n) / 31.0, 0.8, 0.8, &entry[0], &entry[1], &entry[2])
                // Alpha
                entry[3] = 1.0
            }
            state.saved_palette_init = false
        }

        open_popup := imgui.color_button(g, "MyColor##3b", state.color, base_flags)
        imgui.same_line(g, 0, imgui.get_style(g).item_inner_spacing.x)
        open_popup |= imgui.button(g, "Palette")
        if open_popup {
            _ = imgui.open_popup(g, "mypicker")
            state.backup_color = state.color
        }
        ref_sz :: imgui.get_frame_height(g)
        if imgui.begin_popup(g, "mypicker") {
            imgui.text(g, "MY CUSTOM COLOR PICKER WITH AN AMAZING PALETTE!")
            imgui.separator(g)
            _ = imgui.color_picker4(
                g,
                "##picker",
                &state.color,
                base_flags | imgui.ImGuiColorEditFlags_NoSidePreview | imgui.ImGuiColorEditFlags_NoSmallPreview
            )
            imgui.same_line(g)

            color_button_sz :: f32.[ref_sz * 3.0, ref_sz * 2.0]
            // Lock X position
            imgui.begin_group(g)
            imgui.text(g, "Current")
            _ = imgui.color_button(
                g,
                "##current",
                state.color,
                imgui.ImGuiColorEditFlags_NoPicker | imgui.ImGuiColorEditFlags_AlphaPreviewHalf,
                color_button_sz
            )
            imgui.text(g, "Previous")
            if imgui.color_button(
                g,
                "##previous",
                state.backup_color,
                imgui.ImGuiColorEditFlags_NoPicker | imgui.ImGuiColorEditFlags_AlphaPreviewHalf,
                color_button_sz
            ) {
                state.color = state.backup_color
            }
            imgui.separator(g)
            imgui.text(g, "Palette")
            for n in 0..<state.saved_palette.count {
                imgui.push_id_int(g, cast[i32](n))
                if (n % 8) != 0 {
                    imgui.same_line(g, 0.0, imgui.get_style(g).item_spacing.y)
                }

                palette_button_flags :: imgui.ImGuiColorEditFlags_NoAlpha
                    | imgui.ImGuiColorEditFlags_NoPicker
                    | imgui.ImGuiColorEditFlags_NoTooltip
                entry :: state.saved_palette[n]
                if imgui.color_button(g, "##palette", entry, palette_button_flags) {
                    // Preserve alpha!
                    state.color = f32.[entry[0], entry[1], entry[2], state.color[3]]
                }

                /*
                 * Allow user to drop colors into each palette entry. Note that ColorButton() is already a
                 * drag source by default, unless specifying the ImGuiColorEditFlags_NoDragDrop flag.
                 */
                // Until Drag and Drop is ported
                if imgui.IMGUI_DRAG_AND_DROP_PORTED && imgui.begin_drag_drop_target(g) {
                    match imgui.accept_drag_drop_payload(g, imgui.IMGUI_PAYLOAD_TYPE_COLOR_3F, 0) {
                        case Some(payload) => {
                            data :: cast[ptr[f32[3]]](payload.data)
                            for c in 0..<3 {
                                state.saved_palette[n][c] = data[c]
                            }
                        }
                        case None => {}
                    }
                    match imgui.accept_drag_drop_payload(g, imgui.IMGUI_PAYLOAD_TYPE_COLOR_4F, 0) {
                        case Some(payload) => {
                            data :: cast[ptr[f32[4]]](payload.data)
                            state.saved_palette[n] = data^
                        }
                        case None => {}
                    }
                    imgui.end_drag_drop_target(g)
                }

                imgui.pop_id(g)
            }
            imgui.end_group(g)
            imgui.end_popup(g)
        }

        imgui_demo_marker(g, 1380, "Widgets/Color/ColorButton (simple)")
        imgui.text(g, "Color button only:")
        color_button_sz :: f32.[ref_sz * 2.0, ref_sz * 2.0]
        _ = imgui.checkbox(g, "ImGuiColorEditFlags_NoBorder", &state.no_border)
        _ = imgui.color_button(
            g,
            "MyColor##3c",
            state.color,
            base_flags | (if state.no_border { imgui.ImGuiColorEditFlags_NoBorder } else { 0 }),
            color_button_sz
        )

        imgui_demo_marker(g, 1387, "Widgets/Color/ColorPicker")
        imgui.separator_text(g, "Color picker")

        imgui.push_id(g, "Color picker")
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_NoAlpha",
            &state.color_picker_flags,
            imgui.ImGuiColorEditFlags_NoAlpha
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_AlphaBar",
            &state.color_picker_flags,
            imgui.ImGuiColorEditFlags_AlphaBar
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_NoSidePreview",
            &state.color_picker_flags,
            imgui.ImGuiColorEditFlags_NoSidePreview
        )
        if (state.color_picker_flags & imgui.ImGuiColorEditFlags_NoSidePreview) != 0 {
            imgui.same_line(g)
            _ = imgui.checkbox(g, "With Ref Color", &state.ref_color)
            if state.ref_color {
                imgui.same_line(g)
                _ = imgui.color_edit4(
                    g,
                    "##RefColor",
                    &state.ref_color_v,
                    imgui.ImGuiColorEditFlags_NoInputs | base_flags
                )
            }
        }
        _ = imgui.checkbox_flags(
            g,
            "ImGuiColorEditFlags_PickerNoRotate",
            &state.color_picker_flags,
            imgui.ImGuiColorEditFlags_PickerNoRotate
        )

        _ = imgui.combo(
            g,
            "Picker Mode",
            &state.picker_mode,
            "Auto/Current\0ImGuiColorEditFlags_PickerHueBar\0ImGuiColorEditFlags_PickerHueWheel\0"
        )
        imgui.same_line(g)
        help_marker(g, "When not specified explicitly, user can right-click the picker to change mode.")

        _ = imgui.combo(
            g,
            "Display Mode",
            &state.display_mode,
            "Auto/Current\0ImGuiColorEditFlags_NoInputs\0ImGuiColorEditFlags_DisplayRGB\0ImGuiColorEditFlags_DisplayHSV\0ImGuiColorEditFlags_DisplayHex\0"
        )
        imgui.same_line(g)
        help_marker(
            g,
            "ColorEdit defaults to displaying RGB inputs if you don't specify a display mode, "
                + "but the user can change it with a right-click on those inputs.\n\nColorPicker defaults to displaying RGB+HSV+Hex "
                + "if you don't specify a display mode.\n\nYou can change the defaults using io.ConfigColorEditFlags."
        )

        flags := base_flags | state.color_picker_flags
        if state.picker_mode == 1 {
            flags |= imgui.ImGuiColorEditFlags_PickerHueBar
        }
        if state.picker_mode == 2 {
            flags |= imgui.ImGuiColorEditFlags_PickerHueWheel
        }
        if state.display_mode == 1 {
            // Disable all RGB/HSV/Hex displays
            flags |= imgui.ImGuiColorEditFlags_NoInputs
        }
        if state.display_mode == 2 {
            // Override display mode
            flags |= imgui.ImGuiColorEditFlags_DisplayRGB
        }
        if state.display_mode == 3 {
            flags |= imgui.ImGuiColorEditFlags_DisplayHSV
        }
        if state.display_mode == 4 {
            flags |= imgui.ImGuiColorEditFlags_DisplayHex
        }
        ref_col : ptr[f32[4]]? = if state.ref_color { &state.ref_color_v } else { null }
        _ = imgui.color_picker4(g, "MyColor##4", &state.color, flags, ref_col)

        imgui.text(g, "Set defaults in code:")
        imgui.same_line(g)
        help_marker(
            g,
            "io.ConfigColorEditFlags is designed to allow you to set boot-time default.\n"
                + "We don't have Push/Pop functions because you can force options on a per-widget basis if needed, "
                + "and the user can change non-forced ones with the options menu.\nWe don't have a getter to avoid "
                + "encouraging you to persistently save values that aren't forward-compatible."
        )
        if imgui.button(g, "Overwrite default: Uint8 + HSV + Hue Bar", f32.[-imgui.FLT_MIN, 0.0]) {
            imgui.get_io(
                g
            ).config_color_edit_flags = imgui.ImGuiColorEditFlags_Uint8
                | imgui.ImGuiColorEditFlags_DisplayHSV
                | imgui.ImGuiColorEditFlags_PickerHueBar
        }
        if imgui.button(g, "Overwrite default: Float + HDR + Hue Wheel", f32.[-imgui.FLT_MIN, 0.0]) {
            imgui.get_io(
                g
            ).config_color_edit_flags = imgui.ImGuiColorEditFlags_Float
                | imgui.ImGuiColorEditFlags_HDR
                | imgui.ImGuiColorEditFlags_PickerHueWheel
        }

        /*
         * Always display a small version of both types of pickers
         * (that's in order to make it more visible in the demo to people who are skimming quickly through it)
         */
        imgui.text(g, "Both types:")
        w :: (imgui.get_content_region_avail(g).x - imgui.get_style(g).item_spacing.y) * 0.40
        imgui.set_next_item_width(g, w)
        _ = imgui.color_picker3(
            g,
            "##MyColor##5",
            cast[ptr[mut f32[3]]](&state.color),
            imgui.ImGuiColorEditFlags_PickerHueBar
                | imgui.ImGuiColorEditFlags_NoSidePreview
                | imgui.ImGuiColorEditFlags_NoInputs
                | imgui.ImGuiColorEditFlags_NoAlpha
        )
        imgui.same_line(g)
        imgui.set_next_item_width(g, w)
        _ = imgui.color_picker3(
            g,
            "##MyColor##6",
            cast[ptr[mut f32[3]]](&state.color),
            imgui.ImGuiColorEditFlags_PickerHueWheel
                | imgui.ImGuiColorEditFlags_NoSidePreview
                | imgui.ImGuiColorEditFlags_NoInputs
                | imgui.ImGuiColorEditFlags_NoAlpha
        )
        imgui.pop_id(g)

        // HSV encoded support (to avoid RGB<>HSV round trips and singularities when S==0 or V==0)
        imgui.spacing(g)
        imgui.text(g, "HSV encoded colors")
        imgui.same_line(g)
        help_marker(
            g,
            "By default, colors are given to ColorEdit and ColorPicker in RGB, but ImGuiColorEditFlags_InputHSV "
                + "allows you to store colors as HSV and pass them to ColorEdit and ColorPicker as HSV. This comes with the "
                + "added benefit that you can manipulate hue values with the picker even when saturation or value are zero."
        )
        imgui.text(g, "Color widget with InputHSV:")
        _ = imgui.color_edit4(
            g,
            "HSV shown as RGB##1",
            &state.color_hsv,
            imgui.ImGuiColorEditFlags_DisplayRGB | imgui.ImGuiColorEditFlags_InputHSV | imgui.ImGuiColorEditFlags_Float
        )
        _ = imgui.color_edit4(
            g,
            "HSV shown as HSV##1",
            &state.color_hsv,
            imgui.ImGuiColorEditFlags_DisplayHSV | imgui.ImGuiColorEditFlags_InputHSV | imgui.ImGuiColorEditFlags_Float
        )
        _ = imgui.drag_float4(g, "Raw HSV values", &state.color_hsv, 0.01, 0.0, 1.0)

        imgui.tree_pop(g)
    }
}
