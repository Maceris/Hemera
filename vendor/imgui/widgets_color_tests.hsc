package imgui

import testing from "std:testing"

/*
 * Tests of the Widgets: ColorEdit, ColorPicker, ColorButton section, upstream's behavior as the expectation. Each frame
 * draws one color widget in a window "Colors", 300 by 300 at (20, 20).
 */

/** Which color widget a frame of run_color_frame draws. */
ColorWidget :: enum {
    Button,
    Picker,
    Edit,
}

/** What a color frame draws, and what it did. */
ColorFrame :: struct {
    widget : ColorWidget,
    col : ImVec4,
    flags : ImGuiColorEditFlags,
    /** The button's size, for ColorWidget.Button */
    size : ImVec2,
    /** The item width set before the widget, for ColorWidget.Picker */
    width : f32,
    /** Whether the widget returned true this frame */
    result : bool,
    /** Where the widget started, the cursor before it */
    pos : ImVec2,
    /** The window's draw list's vertex count before and after the widget */
    vtx_before : usize,
    vtx_after : usize,
    rect : ImRect,
}

/** A frame with the mouse at mouse, its left button down or not, and the frame's widget drawn in "Colors". */
run_color_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut ColorFrame], mouse : ImVec2, down : bool) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 300])
    _ = begin(g, "Colors")
    window :: get_current_window(g)
    frame.pos = window.dc.cursor_pos
    frame.vtx_before = window.draw_list.vtx_buffer.count
    match frame.widget {
        case .Button => {
            frame.result = color_button(g, "##swatch", frame.col, frame.flags, frame.size)
        }
        case .Picker => {
            set_next_item_width(g, frame.width)
            frame.result = color_picker4(g, "##picker", &frame.col, frame.flags, null)
        }
        case .Edit => {
            frame.result = color_edit4(g, "Color", &frame.col, frame.flags)
        }
    }
    frame.vtx_after = window.draw_list.vtx_buffer.count
    frame.rect = g.last_item_data.rect
    end(g)
    render(g)
}

/** A click at mouse over three frames: hovered, pressed, let go. */
click_color_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut ColorFrame], mouse : ImVec2) {
    run_color_frame(g, frame, mouse, false)
    run_color_frame(g, frame, mouse, true)
}

COLOR_NOWHERE :: f32.[600, 400]

/** Whether some vertex of the window's draw list from frame's widget has the color col. */
color_frame_drew :: fn(g : ptr[mut ImGuiContext], frame : ptr[ColorFrame], col : u32) -> bool {
    match find_window_by_id(g, im_hash_str("Colors", 0)) {
        case Some(window) => {
            vtx :: window.draw_list.vtx_buffer[..]
            for v, i in vtx {
                if i >= frame.vtx_before && i < frame.vtx_after && v.col == col {
                    return true
                }
            }
        }
        case None => {}
    }
    return false
}

/** Whether each of a color's first three components is within 0.001 of what's expected. */
expect_rgb :: fn(t : ptr[mut testing.T], col : ImVec4, expected : ImVec4, message : string) -> bool {
    return testing.expect(
        t,
        abs(col.x - expected.x) < 0.001 && abs(col.y - expected.y) < 0.001 && abs(col.z - expected.z) < 0.001,
        message
    )
}

color_edit_options_come_from_the_config_where_flags_have_none #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // A group of options the flags name stays; one they don't comes from the config, or the defaults if it has none
    cfg :: ImGuiColorEditFlags_DisplayHSV | ImGuiColorEditFlags_Float
    testing.expect_eq(
        t,
        color_edit_options_or_default(cfg, ImGuiColorEditFlags_DisplayMask_),
        ImGuiColorEditFlags_DisplayHSV,
        "the config's display"
    )
    testing.expect_eq(
        t,
        color_edit_options_or_default(cfg, ImGuiColorEditFlags_DataTypeMask_),
        ImGuiColorEditFlags_Float,
        "the config's data type"
    )
    testing.expect_eq(
        t,
        color_edit_options_or_default(cfg, ImGuiColorEditFlags_PickerMask_),
        ImGuiColorEditFlags_PickerHueBar,
        "the default picker, which the config has none of"
    )
    testing.expect_eq(
        t,
        color_edit_options_or_default(cfg, ImGuiColorEditFlags_InputMask_),
        ImGuiColorEditFlags_InputRGB,
        "the default input"
    )
    io := ImGuiIO.{}
    testing.expect_eq(
        t,
        io.config_color_edit_flags,
        ImGuiColorEditFlags_DefaultOptions_,
        "io's config starts as the defaults"
    )
    return .Ok
}

color_edit_reads_hex_as_scanf_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    i := i32.[0, 0, 0, 0xFF]
    color_edit_scan_hex(string_bytes("FF8000"), &i, 4)
    testing.expect(t, i[0] == 0xFF && i[1] == 0x80 && i[2] == 0 && i[3] == 0xFF, "3 read, alpha kept")
    j := i32.[0, 0, 0, 0]
    color_edit_scan_hex(string_bytes(" a1 b2c3d4e5"), &j, 4)
    testing.expect(
        t,
        j[0] == 0xA1 && j[1] == 0xB2 && j[2] == 0xC3 && j[3] == 0xD4,
        "blanks skipped, 4 read, the rest not"
    )
    k := i32.[1, 2, 3, 4]
    color_edit_scan_hex(string_bytes("1x"), &k, 3)
    testing.expect(t, k[0] == 1 && k[1] == 2 && k[2] == 3, "stopping at the first that isn't hex")
    return .Ok
}

color_button_draws_and_reports_a_click #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := ColorFrame.{
        widget = .Button,
        col = f32.[1, 0, 0, 1],
        flags = ImGuiColorEditFlags_NoTooltip | ImGuiColorEditFlags_NoDragDrop,
        size = f32.[40, 20],
    }
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    testing.expect(t, !frame.result, "not clicked")
    testing.expect_eq(t, frame.rect.max - frame.rect.min, f32.[40, 20], "its size")
    testing.expect(t, color_frame_drew(g, &frame, im_col32(255, 0, 0, 255)), "filled with its color")
    testing.expect(t, color_frame_drew(g, &frame, get_color_u32(g, .FrameBg)), "a border of the frame color")

    centre :: (frame.rect.min + frame.rect.max) * 0.5
    run_color_frame(g, &frame, centre, false)
    testing.expect(t, !frame.result, "hovering doesn't click")
    run_color_frame(g, &frame, centre, true)
    testing.expect(t, !frame.result, "nor does holding")
    run_color_frame(g, &frame, centre, false)
    testing.expect(t, frame.result, "letting go over it does")

    // A frame height square for a size of 0; an HSV color shown as RGB
    frame.size = f32.[0, 0]
    frame.col = f32.[1.0 / 3.0, 1, 1, 1]
    frame.flags |= ImGuiColorEditFlags_InputHSV
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    testing.expect_eq(t, frame.rect.max - frame.rect.min, f32.[get_frame_height(g), get_frame_height(g)], "square")
    testing.expect(t, color_frame_drew(g, &frame, im_col32(0, 255, 0, 255)), "hue a third of the way round is green")
    return .Ok
}

/** The SV square's size, and the hue bar's left, for a picker frame.width wide without an alpha bar. */
picker_layout :: fn(g : ptr[mut ImGuiContext], frame : ptr[ColorFrame]) -> (sv : f32, bar0_x : f32) {
    bars_width :: get_frame_height(g)
    sv :: max(bars_width, frame.width - (bars_width + g.style.item_inner_spacing.x))
    return sv, frame.pos.x + sv + g.style.item_inner_spacing.x
}

/** A picker of red, NoAlpha, with no options, side preview or inputs, 200 wide, its picker type from flags. */
red_picker :: fn(flags : ImGuiColorEditFlags) -> ColorFrame {
    return ColorFrame.{
        widget = .Picker,
        col = f32.[1, 0, 0, 1],
        flags = flags
            | ImGuiColorEditFlags_NoAlpha
            | ImGuiColorEditFlags_NoOptions
            | ImGuiColorEditFlags_NoSidePreview
            | ImGuiColorEditFlags_NoInputs,
        width = 200,
    }
}

color_picker_sets_saturation_and_value_from_the_square #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !WIDGETS_MAIN_PORTED {
        return testing.skip(t, "InvisibleButton isn't ported")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := red_picker(ImGuiColorEditFlags_PickerHueBar)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    testing.expect(t, frame.vtx_after > frame.vtx_before, "it's drawn")
    sv, _ :: picker_layout(g, &frame)

    /*
     * Across is saturation, 0 to 1 over the square's size less a pixel, down is value, 1 to 0; red's hue, 0, stays.
     * The mouse is at whole pixels, as io_add_mouse_pos_event floors it.
     */
    off :: f32.[43, 86]
    click_color_frame(g, &frame, frame.pos + off)
    testing.expect(t, frame.result, "the color changed")
    s :: off.x / (sv - 1)
    v :: 1 - off.y / (sv - 1)
    expected := f32.[0, 0, 0, 1]
    color_convert_hsv_to_rgb(0, s, v, &expected.x, &expected.y, &expected.z)
    expect_rgb(t, frame.col, expected, "that saturation and value as RGB")
    testing.expect(t, expected.x == v && expected.y == v * (1 - s), "a red: value, then less by the saturation")
    testing.expect_eq(t, g.color_edit_saved_hue, 0, "the hue kept")
    testing.expect_eq(t, g.color_edit_saved_sat, s, "and the saturation")
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    testing.expect(t, !frame.result, "let go, nothing changes")
    return .Ok
}

color_picker_sets_hue_from_the_bar #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !WIDGETS_MAIN_PORTED {
        return testing.skip(t, "InvisibleButton isn't ported")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := red_picker(ImGuiColorEditFlags_PickerHueBar)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    sv, bar0_x :: picker_layout(g, &frame)

    // Down the bar is hue, 0 to 1 over the square's size less a pixel; about a third is about green
    off_y :: 58.0
    click_color_frame(g, &frame, f32.[im_floor(bar0_x + get_frame_height(g) * 0.5), frame.pos.y + off_y])
    testing.expect(t, frame.result, "the color changed")
    expected := f32.[0, 0, 0, 1]
    color_convert_hsv_to_rgb(off_y / (sv - 1), 1, 1, &expected.x, &expected.y, &expected.z)
    expect_rgb(t, frame.col, expected, "that hue at full saturation and value")
    testing.expect(t, frame.col.x == 0 && frame.col.y == 1 && frame.col.z < 0.1, "nearly green")
    return .Ok
}

color_picker_type_comes_from_the_config_unless_flags_name_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !WIDGETS_MAIN_PORTED {
        return testing.skip(t, "InvisibleButton isn't ported")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_color_edit_flags = (ImGuiColorEditFlags_DefaultOptions_ & ~ImGuiColorEditFlags_PickerMask_)
        | ImGuiColorEditFlags_PickerHueWheel
    frame := red_picker(0)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    sv, _ :: picker_layout(g, &frame)

    // The wheel's ring straight below its centre is a quarter turn: hue 0.25
    bars_width :: get_frame_height(g)
    wheel_center :: frame.pos + f32.[(sv + bars_width) * 0.5, sv * 0.5]
    on_ring :: wheel_center + f32.[0, sv * 0.46]
    click_color_frame(g, &frame, on_ring)
    testing.expect(t, frame.result, "the wheel's hue changed it")
    expect_rgb(t, frame.col, f32.[0.5, 1, 0, 1], "hue 0.25 at full saturation and value")
    run_color_frame(g, &frame, COLOR_NOWHERE, false)

    // The same point is in the SV square when the flags ask for the bar
    bar := red_picker(ImGuiColorEditFlags_PickerHueBar)
    run_color_frame(g, &bar, COLOR_NOWHERE, false)
    click_color_frame(g, &bar, on_ring)
    testing.expect(t, bar.result, "the square changed it")
    s :: (on_ring.x - bar.pos.x) / (sv - 1)
    v :: 1 - (on_ring.y - bar.pos.y) / (sv - 1)
    expect_rgb(t, bar.col, f32.[v, v * (1 - s), v * (1 - s), 1], "that saturation and value of red")
    return .Ok
}

color_edit_opens_its_picker_from_its_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    if !(WIDGETS_MAIN_PORTED
        && IMGUI_POPUPS_PORTED
        && WIDGETS_DRAG_PORTED
        && WIDGETS_DATA_TYPE_PORTED
        && WIDGETS_TEXT_PORTED
        && WIDGETS_LAYOUT_PORTED
        && WIDGETS_SELECTABLE_PORTED
        && IMGUI_TOOLTIPS_PORTED) {
        return testing.skip(t, "needs Main, Popups, Drag, Data Type, Text, Layout, Selectable and Tooltips")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := ColorFrame.{widget = .Edit, col = f32.[0.25, 0.5, 0.75, 1]}
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    window :: find_window_by_id(g, im_hash_str("Colors", 0)) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    // The button's to the right of the inputs, a frame height square, before the label
    width :: calc_text_size(g, "Color", true).x + g.style.item_inner_spacing.x + get_frame_height(g) * 0.5
    button :: f32.[frame.rect.max.x - width, frame.rect.min.y + get_frame_height(g) * 0.5]
    click_color_frame(g, &frame, button)
    run_color_frame(g, &frame, button, false)
    run_color_frame(g, &frame, COLOR_NOWHERE, false)
    picker :: window_get_id(g, window, "Color")
    testing.expect(t, is_popup_open_id(g, im_hash_str("picker", picker), ImGuiPopupFlags_None), "the picker opened")
    testing.expect_eq(t, g.color_picker_ref, f32.[0.25, 0.5, 0.75, 1], "with the color as it was")
    return .Ok
}
