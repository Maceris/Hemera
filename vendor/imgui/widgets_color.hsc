package imgui

import runtime from "base:runtime"
import linear_algebra as linalg from "std:linear_algebra"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: ColorEdit, ColorPicker, ColorButton, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_COLOR_PORTED :: true

// [SECTION] Widgets: ColorEdit, ColorPicker, ColorButton, etc.

/*
 * - ColorEdit3()
 * - ColorEdit4()
 * - ColorPicker3()
 * - RenderColorRectWithAlphaCheckerboard() [Internal]
 * - ColorPicker4()
 * - ColorButton()
 * - ColorTooltip() [Internal]
 * - ColorEditOptionsPopup() [Internal]
 * - ColorPickerOptionsPopup() [Internal]
 */

/**
 * ColorEdit3: color_edit4 for a color without alpha.
 *
 * @param col Red, green and blue from 0 to 1 (above 1 too with ImGuiColorEditFlags_HDR); or hue, saturation and value
 *     with ImGuiColorEditFlags_InputHSV. Written when edited.
 * @return Whether col was changed this frame.
 */
color_edit3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[3]],
    flags : ImGuiColorEditFlags = 0
) -> bool {
    /*
     * Upstream passes its 3 floats on as ColorEdit4's 4, which reads only 3 with ImGuiColorEditFlags_NoAlpha; a pointer
     * to 3 can't be one to 4 here, so they're copied in and out.
     */
    col4 := f32.[col[0], col[1], col[2], 1.0]
    changed :: color_edit4(g, label, &col4, flags | ImGuiColorEditFlags_NoAlpha)
    col[0] = col4[0]
    col[1] = col4[1]
    col[2] = col4[2]
    return changed
}

/** ColorEditRestoreH: h set to the hue saved for the current color edit, when col is the color it was saved with. */
color_edit_restore_h :: fn(g : ptr[mut ImGuiContext], col : ptr[f32[4]], h : ptr[mut f32]) {
    assert(g.color_edit_current_id != 0, "inside a color edit")
    if g.color_edit_saved_id != g.color_edit_current_id
        || g.color_edit_saved_color != color_convert_float4_to_u32(f32.[col[0], col[1], col[2], 0]) {
        return void
    }
    h^ = g.color_edit_saved_hue
}

/*
 * ColorEdit supports RGB and HSV inputs. In case of RGB input resulting color may have undefined hue and/or saturation.
 * Since widget displays both RGB and HSV values we must preserve hue and saturation to prevent these values resetting.
 */
/**
 * ColorEditRestoreHS: h and s set back to the hue and saturation saved for the current color edit where col's
 * conversion lost them, when col is the color they were saved with.
 */
color_edit_restore_hs :: fn(
    g : ptr[mut ImGuiContext],
    col : ptr[f32[4]],
    h : ptr[mut f32],
    s : ptr[mut f32],
    v : ptr[mut f32]
) {
    assert(g.color_edit_current_id != 0, "inside a color edit")
    if g.color_edit_saved_id != g.color_edit_current_id
        || g.color_edit_saved_color != color_convert_float4_to_u32(f32.[col[0], col[1], col[2], 0]) {
        return void
    }

    /*
     * When S == 0, H is undefined.
     * When H == 1 it wraps around to 0.
     */
    if s^ == 0.0 || (h^ == 0.0 && g.color_edit_saved_hue == 1) {
        h^ = g.color_edit_saved_hue
    }

    // When V == 0, S is undefined.
    if v^ == 0.0 {
        s^ = g.color_edit_saved_sat
    }
}

/** The drags' IDs, one to a component; upstream's static ids. */
COLOR_EDIT_IDS :: string.["##X", "##Y", "##Z", "##W"]

// Hemera: an array literal of arrays (string[4][3].[...]) doesn't parse, so the 2D tables are flattened, 4 to a row
/**
 * The drags' formats as integers, 4 to a row: short, long for RGBA, long for HSVA; upstream's static
 * fmt_table_int[3][4].
 */
COLOR_EDIT_FMT_TABLE_INT :: string.[
    "%{3}", "%{3}", "%{3}", "%{3}", // Short display
    "R:%{3}", "G:%{3}", "B:%{3}", "A:%{3}", // Long display for RGBA
    "H:%{3}", "S:%{3}", "V:%{3}", "A:%{3}" // Long display for HSVA
]

/** The drags' formats as floats, as COLOR_EDIT_FMT_TABLE_INT; upstream's static fmt_table_float[3][4]. */
COLOR_EDIT_FMT_TABLE_FLOAT :: string.[
    "%{.3}", "%{.3}", "%{.3}", "%{.3}", // Short display
    "R:%{.3}", "G:%{.3}", "B:%{.3}", "A:%{.3}", // Long display for RGBA
    "H:%{.3}", "S:%{.3}", "V:%{.3}", "A:%{.3}" // Long display for HSVA
]

/*
 * Edit colors components (each component in 0.0f..1.0f range).
 * See enum ImGuiColorEditFlags_ for available options. e.g. Only access 3 floats if ImGuiColorEditFlags_NoAlpha flag is
 * set. With typical options: Left-click on color square to open color picker. Right-click to open option menu.
 * Ctrl+Click over input fields to edit them and TAB to go to next item.
 */
/**
 * ColorEdit4: a color's components as drags (or a hex field), with a color button that opens a picker.
 *
 * @param label Shown after it, up to any "##", and its ID within the window.
 * @param col Red, green, blue and alpha from 0 to 1 (above 1 too with ImGuiColorEditFlags_HDR); hue, saturation and
 *     value in the first 3 with ImGuiColorEditFlags_InputHSV. Only the first 3 are read or written with
 *     ImGuiColorEditFlags_NoAlpha.
 * @param flags_arg ImGuiColorEditFlags_*; the display, data type, picker and input options not given come from
 *     io.config_color_edit_flags.
 * @return Whether col was changed this frame.
 */
color_edit4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[4]],
    flags_arg : ImGuiColorEditFlags = 0
) -> bool {
    flags := flags_arg
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    square_sz :: get_frame_height(g)
    label_bytes :: string_bytes(label)
    label_display_end :: find_rendered_text_end(label_bytes)
    label_display :: string_of_bytes(label_bytes[0..<label_display_end])
    w_full := calc_item_width(g)
    next_item_data_clear_flags(&g.next_item_data)

    begin_group(g)
    push_id(g, label)
    set_current_color_edit_id :: g.color_edit_current_id == 0
    if set_current_color_edit_id {
        g.color_edit_current_id = runtime.peek(window.id_stack[..])
    }

    // If we're not showing any slider there's no point in doing any HSV conversions
    flags_untouched :: flags
    if (flags & ImGuiColorEditFlags_NoInputs) != 0 {
        flags = (flags & ~ImGuiColorEditFlags_DisplayMask_)
            | ImGuiColorEditFlags_DisplayRGB
            | ImGuiColorEditFlags_NoOptions
    }

    // Context menu: display and modify options (before defaults are applied)
    if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
        color_edit_options_popup(g, col, flags)
    }

    // Apply stored/default options
    flags_cfg :: g.io.config_color_edit_flags
    if (flags & ImGuiColorEditFlags_DisplayMask_) == 0 {
        flags |= color_edit_options_or_default(flags_cfg, ImGuiColorEditFlags_DisplayMask_)
    }
    if (flags & ImGuiColorEditFlags_DataTypeMask_) == 0 {
        flags |= color_edit_options_or_default(flags_cfg, ImGuiColorEditFlags_DataTypeMask_)
    }
    if (flags & ImGuiColorEditFlags_PickerMask_) == 0 {
        flags |= color_edit_options_or_default(flags_cfg, ImGuiColorEditFlags_PickerMask_)
    }
    if (flags & ImGuiColorEditFlags_InputMask_) == 0 {
        flags |= color_edit_options_or_default(flags_cfg, ImGuiColorEditFlags_InputMask_)
    }
    flags |= flags_cfg
        & ~(ImGuiColorEditFlags_DisplayMask_
            | ImGuiColorEditFlags_DataTypeMask_
            | ImGuiColorEditFlags_PickerMask_
            | ImGuiColorEditFlags_InputMask_)

    alpha :: (flags & ImGuiColorEditFlags_NoAlpha) == 0
    hdr :: (flags & ImGuiColorEditFlags_HDR) != 0
    components : i32 : if alpha { 4 } else { 3 }
    w_button :: if (flags & ImGuiColorEditFlags_NoSmallPreview) != 0 {
        0.0
    }
    else {
        square_sz + style.item_inner_spacing.x
    }
    w_inputs :: max(w_full - w_button, 1.0)
    w_full = w_inputs + w_button

    // Convert to the formats we need
    f := f32.[col[0], col[1], col[2], if alpha { col[3] } else { 1.0 }]
    if (flags & ImGuiColorEditFlags_InputHSV) != 0 && (flags & ImGuiColorEditFlags_DisplayRGB) != 0 {
        color_convert_hsv_to_rgb(f[0], f[1], f[2], &f[0], &f[1], &f[2])
    }
    else if (flags & ImGuiColorEditFlags_InputRGB) != 0 && (flags & ImGuiColorEditFlags_DisplayHSV) != 0 {
        // Hue is lost when converting from grayscale rgb (saturation=0). Restore it.
        color_convert_rgb_to_hsv(f[0], f[1], f[2], &f[0], &f[1], &f[2])
        color_edit_restore_hs(g, col, &f[0], &f[1], &f[2])
    }
    i := i32.[
        im_f32_to_int8_unbound(f[0]),
        im_f32_to_int8_unbound(f[1]),
        im_f32_to_int8_unbound(f[2]),
        im_f32_to_int8_unbound(f[3])
    ]

    value_changed := false
    value_changed_as_float := false

    pos :: window.dc.cursor_pos
    inputs_offset_x :: if style.color_button_position == .Left { w_button } else { 0.0 }
    window.dc.cursor_pos.x = pos.x + inputs_offset_x

    if (flags & (ImGuiColorEditFlags_DisplayRGB | ImGuiColorEditFlags_DisplayHSV)) != 0
        && (flags & ImGuiColorEditFlags_NoInputs) == 0 {
        // RGB/HSV 0..255 Sliders
        w_items :: w_inputs - style.item_inner_spacing.x * cast[f32](components - 1)
        w_per_component :: im_trunc(w_items / cast[f32](components))
        draw_color_marker :: (flags & (ImGuiColorEditFlags_DisplayHSV | ImGuiColorEditFlags_NoColorMarkers)) == 0

        hide_prefix :: draw_color_marker
            || w_per_component
                <= calc_text_size(g, if (flags & ImGuiColorEditFlags_Float) != 0 { "M:0.000" } else { "M:000" }).x
        fmt_idx :: if hide_prefix { 0 } else if (flags & ImGuiColorEditFlags_DisplayHSV) != 0 { 2 } else { 1 }
        drag_flags :: if draw_color_marker { ImGuiSliderFlags_ColorMarkers } else { ImGuiSliderFlags_None }

        prev_split : f32 = 0.0
        for n in 0..<components {
            if n > 0 {
                same_line(g, 0, style.item_inner_spacing.x)
            }
            next_split :: im_trunc(w_items * cast[f32](n + 1) / cast[f32](components))
            set_next_item_width(g, max(next_split - prev_split, 1.0))
            prev_split = next_split
            if draw_color_marker {
                set_next_item_color_marker(g, GDefaultRgbaColorMarkers[n])
            }

            /*
             * FIXME: When ImGuiColorEditFlags_HDR flag is passed HS values snap in weird ways when SV values go below
             * 0.
             */
            if (flags & ImGuiColorEditFlags_Float) != 0 {
                value_changed |= drag_float(
                    g,
                    COLOR_EDIT_IDS[n],
                    &f[n],
                    1.0 / 255.0,
                    0.0,
                    if hdr { 0.0 } else { 1.0 },
                    COLOR_EDIT_FMT_TABLE_FLOAT[fmt_idx * 4 + n],
                    drag_flags
                )
                value_changed_as_float |= value_changed
            }
            else {
                value_changed |= drag_int(
                    g,
                    COLOR_EDIT_IDS[n],
                    &i[n],
                    1.0,
                    0,
                    if hdr { 0 } else { 255 },
                    COLOR_EDIT_FMT_TABLE_INT[fmt_idx * 4 + n],
                    drag_flags
                )
            }
            if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
                _ = open_popup_on_item_click(g, "context", ImGuiPopupFlags_MouseButtonRight)
            }
        }
    }
    else if (flags & ImGuiColorEditFlags_DisplayHex) != 0 && (flags & ImGuiColorEditFlags_NoInputs) == 0 {
        // RGB Hexadecimal Input
        buf : u8[64]
        formatted := text_buffer.make(buf[..])
        if alpha {
            text_buffer.append_format(
                &formatted,
                "#%{02X}%{02X}%{02X}%{02X}",
                base.clamp(i[0], 0, 255),
                base.clamp(i[1], 0, 255),
                base.clamp(i[2], 0, 255),
                base.clamp(i[3], 0, 255)
            )
        }
        else {
            text_buffer.append_format(
                &formatted,
                "#%{02X}%{02X}%{02X}",
                base.clamp(i[0], 0, 255),
                base.clamp(i[1], 0, 255),
                base.clamp(i[2], 0, 255)
            )
        }
        set_next_item_width(g, w_inputs)
        // Until Widgets: InputText is ported
        if WIDGETS_INPUT_TEXT_PORTED {
            if input_text(g, "##Text", buf[..], ImGuiInputTextFlags_CharsUppercase, null, null) {
                value_changed = true
                p := cast[usize](0)
                loop {
                    p += 1
                }
                while p < buf.count && (buf[p] == '#' || im_char_is_blank_a(buf[p]))
                i[0] = 0
                i[1] = 0
                i[2] = 0
                i[3] = 0xFF // alpha default to 255 is not parsed by scanf (e.g. inputting #FFFFFF omitting alpha)
                color_edit_scan_hex(buf[p..], &i, if alpha { 4 } else { 3 })
            }
        }
        if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
            _ = open_popup_on_item_click(g, "context", ImGuiPopupFlags_MouseButtonRight)
        }
    }

    picker_active_window : ptr[mut ImGuiWindow]? = null
    if (flags & ImGuiColorEditFlags_NoSmallPreview) == 0 {
        button_offset_x :: if (flags & ImGuiColorEditFlags_NoInputs) != 0 || style.color_button_position == .Left {
            0.0
        }
        else {
            w_inputs + style.item_inner_spacing.x
        }
        window.dc.cursor_pos = f32.[pos.x + button_offset_x, pos.y]

        col_v4 :: f32.[col[0], col[1], col[2], if alpha { col[3] } else { 1.0 }]
        if color_button(g, "##ColorButton", col_v4, flags, f32.[0, 0]) {
            if (flags & ImGuiColorEditFlags_NoPicker) == 0 {
                // Store current color and open a picker
                g.color_picker_ref = col_v4
                _ = open_popup(g, "picker", ImGuiPopupFlags_None)
                set_next_window_pos(g, rect_get_bl(&g.last_item_data.rect) + f32.[0.0, style.item_spacing.y])
            }
        }
        if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
            _ = open_popup_on_item_click(g, "context", ImGuiPopupFlags_MouseButtonRight)
        }

        if begin_popup(g, "picker", ImGuiWindowFlags_None) {
            popup_window :: current_window_must(g)
            if popup_window.begin_count == 1 {
                picker_active_window = popup_window
                if label_display_end != 0 {
                    text_ex(g, label_display, ImGuiTextFlags_None)
                    spacing(g)
                }
                picker_flags_to_forward :: ImGuiColorEditFlags_DataTypeMask_
                    | ImGuiColorEditFlags_PickerMask_
                    | ImGuiColorEditFlags_InputMask_
                    | ImGuiColorEditFlags_HDR
                    | ImGuiColorEditFlags_NoAlpha
                    | ImGuiColorEditFlags_AlphaBar
                picker_flags :: (flags_untouched & picker_flags_to_forward)
                    | ImGuiColorEditFlags_DisplayMask_
                    | ImGuiColorEditFlags_NoLabel
                    | ImGuiColorEditFlags_AlphaPreviewHalf
                set_next_item_width(g, square_sz * 12.0) // Use 256 + bar sizes?
                push_item_flag(g, ImGuiItemFlags_MixedValue, false)
                value_changed |= color_picker4(g, "##picker", col, picker_flags, &g.color_picker_ref)
                pop_item_flag(g)
            }
            end_popup(g)
        }
    }

    if label_display_end != 0 && (flags & ImGuiColorEditFlags_NoLabel) == 0 {
        /*
         * Position not necessarily next to last submitted button (e.g. if style.ColorButtonPosition == ImGuiDir_Left),
         * but we need to use SameLine() to setup baseline correctly. Might want to refactor SameLine() to simplify
         * this.
         */
        same_line(g, 0.0, style.item_inner_spacing.x)
        label_offset_x :: if (flags & ImGuiColorEditFlags_NoInputs) != 0 {
            w_button
        }
        else {
            w_full + style.item_inner_spacing.x
        }
        window.dc.cursor_pos.x = pos.x + label_offset_x
        text_ex(g, label_display, ImGuiTextFlags_None)
    }

    // Convert back
    if value_changed && picker_active_window == null {
        if !value_changed_as_float {
            for n in 0..<4 {
                f[n] = cast[f32](i[n]) / 255.0
            }
        }
        if (flags & ImGuiColorEditFlags_DisplayHSV) != 0 && (flags & ImGuiColorEditFlags_InputRGB) != 0 {
            g.color_edit_saved_hue = f[0]
            g.color_edit_saved_sat = f[1]
            color_convert_hsv_to_rgb(f[0], f[1], f[2], &f[0], &f[1], &f[2])
            g.color_edit_saved_id = g.color_edit_current_id
            g.color_edit_saved_color = color_convert_float4_to_u32(f32.[f[0], f[1], f[2], 0])
        }
        if (flags & ImGuiColorEditFlags_DisplayRGB) != 0 && (flags & ImGuiColorEditFlags_InputHSV) != 0 {
            color_convert_rgb_to_hsv(f[0], f[1], f[2], &f[0], &f[1], &f[2])
        }

        col[0] = f[0]
        col[1] = f[1]
        col[2] = f[2]
        if alpha {
            col[3] = f[3]
        }
    }

    if set_current_color_edit_id {
        g.color_edit_current_id = 0
    }
    pop_id(g)
    end_group(g)

    // Until Drag and Drop is ported
    if IMGUI_DRAG_AND_DROP_PORTED {
        /*
         * Drag and Drop Target
         * NB: The flag test is merely an optional micro-optimization, BeginDragDropTarget() does the same test.
         */
        if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HoveredRect) != 0
            && (g.last_item_data.item_flags & ImGuiItemFlags_ReadOnly) == 0
            && (flags & ImGuiColorEditFlags_NoDragDrop) == 0
            && begin_drag_drop_target(g) {
            accepted_drag_drop := false
            match accept_drag_drop_payload(g, IMGUI_PAYLOAD_TYPE_COLOR_3F, ImGuiDragDropFlags_None) {
                case Some(payload) => {
                    color_edit_copy_payload(col, payload, 3) // Preserve alpha if any
                    value_changed = true
                    accepted_drag_drop = true
                }
                case None => {}
            }
            match accept_drag_drop_payload(g, IMGUI_PAYLOAD_TYPE_COLOR_4F, ImGuiDragDropFlags_None) {
                case Some(payload) => {
                    color_edit_copy_payload(col, payload, components)
                    value_changed = true
                    accepted_drag_drop = true
                }
                case None => {}
            }

            // Drag-drop payloads are always RGB
            if accepted_drag_drop && (flags & ImGuiColorEditFlags_InputHSV) != 0 {
                color_convert_rgb_to_hsv(col[0], col[1], col[2], &col[0], &col[1], &col[2])
            }
            end_drag_drop_target(g)
        }
    }

    // When picker is being actively used, use its active id so IsItemActive() will function on ColorEdit4().
    match picker_active_window {
        case Some(picker_window) => {
            if g.active_id != 0 && is_window(g.active_id_window, picker_window) {
                g.last_item_data.id = g.active_id
            }
        }
        case None => {}
    }

    if value_changed && g.last_item_data.id != 0 {
        // In case of ID collision, the second EndGroup() won't catch g.ActiveId
        mark_item_edited(g, g.last_item_data.id)
    }

    return value_changed
}

/**
 * Upstream's `(flags_cfg & mask) ? flags_cfg : ImGuiColorEditFlags_DefaultOptions_) & mask`: the options in mask from
 * flags_cfg, or the defaults' when it has none.
 */
color_edit_options_or_default :: fn(
    flags_cfg : ImGuiColorEditFlags,
    mask : ImGuiColorEditFlags
) -> ImGuiColorEditFlags {
    return (if (flags_cfg & mask) != 0 { flags_cfg } else { ImGuiColorEditFlags_DefaultOptions_ }) & mask
}

/**
 * Upstream's sscanf(p, "%02X%02X%02X%02X", ...): up to count components, each up to 2 hex digits after any blanks,
 * stopping at the first that has none; the components not read keep their values.
 *
 * Upstream's %X also takes a sign or a "0x" before the digits; this doesn't.
 */
color_edit_scan_hex :: fn(text : u8[], out : ptr[mut i32[4]], count : i32) {
    p := cast[usize](0)
    for n in 0..<4 {
        if cast[i32](n) >= count {
            return void
        }
        loop {
            p += 1
        }
        while p < text.count && im_char_is_blank_a(text[p])
        value : i32 = 0
        digits := 0
        loop {
            digit :: color_edit_hex_digit(text[p])
            if digit < 0 {
                break
            }
            value = value * 16 + digit
            digits += 1
            p += 1
        }
        while digits < 2 && p < text.count
        if digits == 0 {
            return void
        }
        out[n] = value
    }
}

/** A hexadecimal digit's value, 0 to 15, or -1 for a byte that isn't one. */
color_edit_hex_digit :: fn(c : u8) -> i32 {
    if c >= '0' && c <= '9' {
        return cast[i32](c - '0')
    }
    if c >= 'a' && c <= 'f' {
        return cast[i32](c - 'a') + 10
    }
    if c >= 'A' && c <= 'F' {
        return cast[i32](c - 'A') + 10
    }
    return -1
}

/** Upstream's memcpy of a color payload's floats into col: its first count. */
color_edit_copy_payload :: fn(col : ptr[mut f32[4]], payload : ptr[ImGuiPayload], count : i32) {
    data :: cast[ptr[f32[4]]](payload.data)
    for n in 0..<4 {
        if cast[i32](n) >= count {
            break
        }
        col[n] = data[n]
    }
}

/**
 * ColorPicker3: color_picker4 for a color without alpha.
 *
 * @param col Red, green and blue from 0 to 1; or hue, saturation and value with ImGuiColorEditFlags_InputHSV.
 *     Written when picked.
 * @return Whether col was changed this frame.
 */
color_picker3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[3]],
    flags : ImGuiColorEditFlags = 0
) -> bool {
    col4 := f32.[col[0], col[1], col[2], 1.0]
    if !color_picker4(g, label, &col4, flags | ImGuiColorEditFlags_NoAlpha, null) {
        return false
    }
    col[0] = col4[0]
    col[1] = col4[1]
    col[2] = col4[2]
    return true
}

/*
 * Helper for RenderArrowsForVerticalBar(). 'pos' is position of the arrow tip. half_sz.x is length from base to tip.
 * half_sz.y is length on each side.
 */
render_arrow_pointing_at :: fn(
    draw_list : ptr[mut ImDrawList],
    p : ImVec2,
    half_sz : ImVec2,
    direction : ImGuiDir,
    col : u32
) {
    if direction == .Left {
        draw_list_add_triangle_filled(
            draw_list,
            f32.[p.x + half_sz.x, p.y - half_sz.y],
            f32.[p.x + half_sz.x, p.y + half_sz.y],
            p,
            col
        )
    }
    if direction == .Right {
        draw_list_add_triangle_filled(
            draw_list,
            f32.[p.x - half_sz.x, p.y + half_sz.y],
            f32.[p.x - half_sz.x, p.y - half_sz.y],
            p,
            col
        )
    }
    /*
     * if (direction == ImGuiDir_Up)  { draw_list->AddTriangleFilled(ImVec2(p.x + half_sz.x, p.y + half_sz.y),
     * ImVec2(p.x - half_sz.x, p.y + half_sz.y), p, col); }
     * if (direction == ImGuiDir_Down){ draw_list->AddTriangleFilled(ImVec2(p.x - half_sz.x, p.y - half_sz.y),
     * ImVec2(p.x + half_sz.x, p.y - half_sz.y), p, col); }
     */
}

// Helper for ColorPicker4()
render_arrows_for_vertical_bar :: fn(
    draw_list : ptr[mut ImDrawList],
    p : ImVec2,
    half_sz : ImVec2,
    bar_w : f32,
    alpha : f32
) {
    alpha8 :: im_f32_to_int8_sat(alpha)
    render_arrow_pointing_at(
        draw_list,
        f32.[p.x + half_sz.x + 1, p.y],
        f32.[half_sz.x + 2, half_sz.y + 1],
        .Right,
        im_col32(0, 0, 0, alpha8)
    )
    render_arrow_pointing_at(draw_list, f32.[p.x + half_sz.x, p.y], half_sz, .Right, im_col32(255, 255, 255, alpha8))
    render_arrow_pointing_at(
        draw_list,
        f32.[p.x + bar_w - half_sz.x - 1, p.y],
        f32.[half_sz.x + 2, half_sz.y + 1],
        .Left,
        im_col32(0, 0, 0, alpha8)
    )
    render_arrow_pointing_at(
        draw_list,
        f32.[p.x + bar_w - half_sz.x, p.y],
        half_sz,
        .Left,
        im_col32(255, 255, 255, alpha8)
    )
}

/*
 * Note: ColorPicker4() only accesses 3 floats if ImGuiColorEditFlags_NoAlpha flag is set.
 * (In C++ the 'float col[4]' notation for a function argument is equivalent to 'float* col', we only specify a size to
 * facilitate understanding of the code.) FIXME: we adjust the big color square height based on item width, which may
 * cause a flickering feedback loop (if automatic height makes a vertical scrollbar appear, affecting automatic width..)
 * FIXME: this is trying to be aware of style.Alpha but not fully correct. Also, the color wheel will have overlapping
 * glitches with (style.Alpha < 1.0)
 */
/**
 * ColorPicker4: a saturation/value square with a hue bar (or a hue wheel with a saturation/value triangle), an alpha
 * bar, previews and the components' edits.
 *
 * @param label Shown beside it, up to any "##", and its ID within the window.
 * @param col As color_edit4's.
 * @param flags_arg ImGuiColorEditFlags_*; the picker and input options not given come from io.config_color_edit_flags.
 * @param ref_col The color shown as "Original", which a click sets col back to; null for none.
 * @return Whether col was changed this frame.
 */
color_picker4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    col : ptr[mut f32[4]],
    flags_arg : ImGuiColorEditFlags = 0,
    ref_col : ptr[f32[4]]? = null
) -> bool {
    flags := flags_arg
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    draw_list :: window.draw_list
    style :: &g.style
    io :: &g.io

    width :: calc_item_width(g)
    is_readonly :: ((g.next_item_data.item_flags_set | g.current_item_flags) & ImGuiItemFlags_ReadOnly) != 0
    next_item_data_clear_flags(&g.next_item_data)

    backup_alpha :: g.style.alpha
    // Intentionally not check ItemFlagsSet
    is_disabled :: (g.current_item_flags & ImGuiItemFlags_Disabled) != 0 && g.disabled_stack_size > 0
    if is_disabled {
        g.style.alpha = g.disabled_alpha_backup // Cancel out effect of BeginDisabled() for color swatches.
    }

    push_id(g, label)
    set_current_color_edit_id :: g.color_edit_current_id == 0
    if set_current_color_edit_id {
        g.color_edit_current_id = runtime.peek(window.id_stack[..])
    }
    begin_group(g)

    if (flags & ImGuiColorEditFlags_NoSidePreview) == 0 {
        flags |= ImGuiColorEditFlags_NoSmallPreview
    }

    // Context menu: display and store options.
    if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
        color_picker_options_popup(g, col, flags)
    }

    // Apply stored/default options
    if (flags & ImGuiColorEditFlags_PickerMask_) == 0 {
        flags |= color_edit_options_or_default(g.io.config_color_edit_flags, ImGuiColorEditFlags_PickerMask_)
    }
    if (flags & ImGuiColorEditFlags_InputMask_) == 0 {
        flags |= color_edit_options_or_default(g.io.config_color_edit_flags, ImGuiColorEditFlags_InputMask_)
    }
    if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
        flags |= g.io.config_color_edit_flags & ImGuiColorEditFlags_AlphaBar
    }

    // Setup
    components : i32 : if (flags & ImGuiColorEditFlags_NoAlpha) != 0 { 3 } else { 4 }
    alpha_bar :: (flags & ImGuiColorEditFlags_AlphaBar) != 0 && (flags & ImGuiColorEditFlags_NoAlpha) == 0
    picker_pos :: window.dc.cursor_pos
    square_sz :: get_frame_height(g)
    bars_width :: square_sz // Arbitrary smallish width of Hue/Alpha picking bars
    // Saturation/Value picking box
    sv_picker_size :: max(
        bars_width * 1,
        width - (if alpha_bar { 2.0 } else { 1.0 }) * (bars_width + style.item_inner_spacing.x)
    )
    bar0_pos_x :: picker_pos.x + sv_picker_size + style.item_inner_spacing.x
    bar1_pos_x :: bar0_pos_x + bars_width + style.item_inner_spacing.x
    bars_triangles_half_sz :: im_trunc(bars_width * 0.20)

    backup_initial_col :: col^

    wheel_thickness :: sv_picker_size * 0.08
    wheel_r_outer :: sv_picker_size * 0.50
    wheel_r_inner :: wheel_r_outer - wheel_thickness
    wheel_center :: f32.[picker_pos.x + (sv_picker_size + bars_width) * 0.5, picker_pos.y + sv_picker_size * 0.5]

    /*
     * Note: the triangle is displayed rotated with triangle_pa pointing to Hue, but most coordinates stays unrotated
     * for logic.
     */
    triangle_rotate :: (flags & ImGuiColorEditFlags_PickerNoRotate) == 0
    triangle_r :: wheel_r_inner - cast[f32](cast[i32](sv_picker_size * 0.027))
    // Hue point.
    triangle_pa :: if triangle_rotate { f32.[triangle_r, 0.0] } else { f32.[triangle_r * 0.866, triangle_r * 0.5] }
    // Black point.
    triangle_pb :: if triangle_rotate { f32.[triangle_r * -0.5, triangle_r * -0.866] } else { f32.[0.0, -triangle_r] }
    // White point.
    triangle_pc :: if triangle_rotate {
        f32.[triangle_r * -0.5, triangle_r * 0.866]
    }
    else {
        f32.[triangle_r * -0.866, triangle_r * 0.5]
    }

    H := col[0]
    S := col[1]
    V := col[2]
    R := col[0]
    G := col[1]
    B := col[2]
    if (flags & ImGuiColorEditFlags_InputRGB) != 0 {
        // Hue is lost when converting from grayscale rgb (saturation=0). Restore it.
        color_convert_rgb_to_hsv(R, G, B, &H, &S, &V)
        color_edit_restore_hs(g, col, &H, &S, &V)
    }
    else if (flags & ImGuiColorEditFlags_InputHSV) != 0 {
        color_convert_hsv_to_rgb(H, S, V, &R, &G, &B)
    }

    value_changed := false
    value_changed_h := false
    value_changed_sv := false

    push_item_flag(g, ImGuiItemFlags_NoNav, true)
    if (flags & ImGuiColorEditFlags_PickerHueWheel) != 0 {
        // Hue wheel + SV triangle logic
        _ = invisible_button(
            g,
            "hsv",
            f32.[sv_picker_size + style.item_inner_spacing.x + bars_width, sv_picker_size],
            ImGuiButtonFlags_None
        )
        if is_item_active(g) && !is_readonly {
            initial_off :: g.io.mouse_clicked_pos[0] - wheel_center
            current_off :: g.io.mouse_pos - wheel_center
            initial_dist2 :: im_length_sqr(initial_off)
            if initial_dist2 >= (wheel_r_inner - 1) * (wheel_r_inner - 1)
                && initial_dist2 <= (wheel_r_outer + 1) * (wheel_r_outer + 1) {
                // Interactive with Hue wheel
                H = math.atan2(current_off.y, current_off.x) / IM_PI * 0.5
                if H < 0.0 {
                    H += 1.0
                }
                value_changed = true
                value_changed_h = true
            }
            cos_hue_angle :: if triangle_rotate { math.cos(-H * 2.0 * IM_PI) } else { 1.0 }
            sin_hue_angle :: if triangle_rotate { math.sin(-H * 2.0 * IM_PI) } else { 0.0 }
            if im_triangle_contains_point(
                triangle_pa,
                triangle_pb,
                triangle_pc,
                im_rotate(initial_off, cos_hue_angle, sin_hue_angle)
            ) {
                // Interacting with SV triangle
                current_off_unrotated := im_rotate(current_off, cos_hue_angle, sin_hue_angle)
                if !im_triangle_contains_point(triangle_pa, triangle_pb, triangle_pc, current_off_unrotated) {
                    current_off_unrotated = im_triangle_closest_point(
                        triangle_pa,
                        triangle_pb,
                        triangle_pc,
                        current_off_unrotated
                    )
                }
                uu : f32 = 0.0
                vv : f32 = 0.0
                ww : f32 = 0.0
                im_triangle_barycentric_coords(
                    triangle_pa,
                    triangle_pb,
                    triangle_pc,
                    current_off_unrotated,
                    &uu,
                    &vv,
                    &ww
                )
                V = base.clamp(1.0 - vv, 0.0001, 1.0)
                S = base.clamp(uu / V, 0.0001, 1.0)
                value_changed = true
                value_changed_sv = true
            }
        }
        if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
            _ = open_popup_on_item_click(g, "context", ImGuiPopupFlags_MouseButtonRight)
        }
    }
    else if (flags & ImGuiColorEditFlags_PickerHueBar) != 0 {
        // SV rectangle logic
        _ = invisible_button(g, "sv", f32.[sv_picker_size, sv_picker_size], ImGuiButtonFlags_None)
        if is_item_active(g) && !is_readonly {
            S = im_saturate((io.mouse_pos.x - picker_pos.x) / (sv_picker_size - 1))
            V = 1.0 - im_saturate((io.mouse_pos.y - picker_pos.y) / (sv_picker_size - 1))
            // Greatly reduces hue jitter and reset to 0 when hue == 255 and color is rapidly modified using SV square.
            color_edit_restore_h(g, col, &H)
            value_changed = true
            value_changed_sv = true
        }
        if (flags & ImGuiColorEditFlags_NoOptions) == 0 {
            _ = open_popup_on_item_click(g, "context", ImGuiPopupFlags_MouseButtonRight)
        }

        // Hue bar logic
        set_cursor_screen_pos(g, f32.[bar0_pos_x, picker_pos.y])
        _ = invisible_button(g, "hue", f32.[bars_width, sv_picker_size], ImGuiButtonFlags_None)
        if is_item_active(g) && !is_readonly {
            H = im_saturate((io.mouse_pos.y - picker_pos.y) / (sv_picker_size - 1))
            value_changed = true
            value_changed_h = true
        }
    }

    // Alpha bar logic
    if alpha_bar {
        set_cursor_screen_pos(g, f32.[bar1_pos_x, picker_pos.y])
        _ = invisible_button(g, "alpha", f32.[bars_width, sv_picker_size], ImGuiButtonFlags_None)
        if is_item_active(g) {
            col[3] = 1.0 - im_saturate((io.mouse_pos.y - picker_pos.y) / (sv_picker_size - 1))
            value_changed = true
        }
    }
    pop_item_flag(g) // ImGuiItemFlags_NoNav

    if (flags & ImGuiColorEditFlags_NoSidePreview) == 0 {
        same_line(g, 0, style.item_inner_spacing.x)
        begin_group(g)
    }

    if (flags & ImGuiColorEditFlags_NoLabel) == 0 {
        label_bytes :: string_bytes(label)
        label_display_end :: find_rendered_text_end(label_bytes)
        if label_display_end != 0 {
            if (flags & ImGuiColorEditFlags_NoSidePreview) != 0 {
                same_line(g, 0, style.item_inner_spacing.x)
            }
            text_ex(g, string_of_bytes(label_bytes[0..<label_display_end]), ImGuiTextFlags_None)
        }
    }

    if (flags & ImGuiColorEditFlags_NoSidePreview) == 0 {
        push_item_flag(g, ImGuiItemFlags_NoNavDefaultFocus, true)
        push_item_flag(g, ImGuiItemFlags_MixedValue, false)
        col_v4 :: f32.[col[0], col[1], col[2], if (flags & ImGuiColorEditFlags_NoAlpha) != 0 { 1.0 } else { col[3] }]
        if (flags & ImGuiColorEditFlags_NoLabel) != 0 {
            text(g, "Current")
        }

        sub_flags_to_forward :: ImGuiColorEditFlags_InputMask_
            | ImGuiColorEditFlags_HDR
            | ImGuiColorEditFlags_AlphaMask_
            | ImGuiColorEditFlags_NoTooltip
        _ = color_button(g, "##current", col_v4, flags & sub_flags_to_forward, f32.[square_sz * 3, square_sz * 2])
        match ref_col {
            case Some(ref) => {
                text(g, "Original")
                ref_col_v4 :: f32.[
                    ref[0],
                    ref[1],
                    ref[2],
                    if (flags & ImGuiColorEditFlags_NoAlpha) != 0 { 1.0 } else { ref[3] }
                ]
                if color_button(
                    g,
                    "##original",
                    ref_col_v4,
                    flags & sub_flags_to_forward,
                    f32.[square_sz * 3, square_sz * 2]
                ) {
                    for n in 0..<4 {
                        if cast[i32](n) < components {
                            col[n] = ref[n]
                        }
                    }
                    value_changed = true
                }
            }
            case None => {}
        }
        pop_item_flag(g)
        pop_item_flag(g)
        end_group(g)
    }

    // Convert back color to RGB
    if value_changed_h || value_changed_sv {
        if (flags & ImGuiColorEditFlags_InputRGB) != 0 {
            color_convert_hsv_to_rgb(H, S, V, &col[0], &col[1], &col[2])
            g.color_edit_saved_hue = H
            g.color_edit_saved_sat = S
            g.color_edit_saved_id = g.color_edit_current_id
            g.color_edit_saved_color = color_convert_float4_to_u32(f32.[col[0], col[1], col[2], 0])
        }
        else if (flags & ImGuiColorEditFlags_InputHSV) != 0 {
            col[0] = H
            col[1] = S
            col[2] = V
        }
    }

    // R,G,B and H,S,V slider color editor
    value_changed_fix_hue_wrap := false
    if (flags & ImGuiColorEditFlags_NoInputs) == 0 {
        push_item_width(g, (if alpha_bar { bar1_pos_x } else { bar0_pos_x }) + bars_width - picker_pos.x)
        sub_flags_to_forward :: ImGuiColorEditFlags_DataTypeMask_
            | ImGuiColorEditFlags_InputMask_
            | ImGuiColorEditFlags_HDR
            | ImGuiColorEditFlags_AlphaMask_
            | ImGuiColorEditFlags_NoOptions
            | ImGuiColorEditFlags_NoTooltip
            | ImGuiColorEditFlags_NoSmallPreview
        sub_flags :: (flags & sub_flags_to_forward) | ImGuiColorEditFlags_NoPicker
        if (flags & ImGuiColorEditFlags_DisplayRGB) != 0 || (flags & ImGuiColorEditFlags_DisplayMask_) == 0 {
            if color_edit4(g, "##rgb", col, sub_flags | ImGuiColorEditFlags_DisplayRGB) {
                /*
                 * FIXME: Hackily differentiating using the DragInt (ActiveId != 0 && !ActiveIdAllowOverlap) vs. using
                 * the InputText or DropTarget. For the later we don't want to run the hue-wrap canceling code. If you
                 * are well versed in HSV picker please provide your input! (See #2050)
                 */
                value_changed_fix_hue_wrap = g.active_id != 0 && !g.active_id_allow_overlap
                value_changed = true
            }
        }
        if (flags & ImGuiColorEditFlags_DisplayHSV) != 0 || (flags & ImGuiColorEditFlags_DisplayMask_) == 0 {
            value_changed |= color_edit4(g, "##hsv", col, sub_flags | ImGuiColorEditFlags_DisplayHSV)
        }
        if (flags & ImGuiColorEditFlags_DisplayHex) != 0 || (flags & ImGuiColorEditFlags_DisplayMask_) == 0 {
            value_changed |= color_edit4(g, "##hex", col, sub_flags | ImGuiColorEditFlags_DisplayHex)
        }
        pop_item_width(g)
    }

    // Try to cancel hue wrap (after ColorEdit4 call), if any
    if value_changed_fix_hue_wrap && (flags & ImGuiColorEditFlags_InputRGB) != 0 {
        new_H : f32 = 0.0
        new_S : f32 = 0.0
        new_V : f32 = 0.0
        color_convert_rgb_to_hsv(col[0], col[1], col[2], &new_H, &new_S, &new_V)
        if new_H <= 0 && H > 0 {
            if new_V <= 0 && V != new_V {
                color_convert_hsv_to_rgb(H, S, if new_V <= 0 { V * 0.5 } else { new_V }, &col[0], &col[1], &col[2])
            }
            else if new_S <= 0 {
                color_convert_hsv_to_rgb(H, if new_S <= 0 { S * 0.5 } else { new_S }, new_V, &col[0], &col[1], &col[2])
            }
        }
    }

    if value_changed {
        if (flags & ImGuiColorEditFlags_InputRGB) != 0 {
            R = col[0]
            G = col[1]
            B = col[2]
            color_convert_rgb_to_hsv(R, G, B, &H, &S, &V)
            color_edit_restore_hs(g, col, &H, &S, &V) // Fix local Hue as display below will use it immediately.
        }
        else if (flags & ImGuiColorEditFlags_InputHSV) != 0 {
            H = col[0]
            S = col[1]
            V = col[2]
            color_convert_hsv_to_rgb(H, S, V, &R, &G, &B)
        }
    }

    style_alpha8 :: im_f32_to_int8_sat(style.alpha)
    col_black :: im_col32(0, 0, 0, style_alpha8)
    col_white :: im_col32(255, 255, 255, style_alpha8)
    col_midgrey :: im_col32(128, 128, 128, style_alpha8)
    col_hues :: u32.[
        im_col32(255, 0, 0, style_alpha8),
        im_col32(255, 255, 0, style_alpha8),
        im_col32(0, 255, 0, style_alpha8),
        im_col32(0, 255, 255, style_alpha8),
        im_col32(0, 0, 255, style_alpha8),
        im_col32(255, 0, 255, style_alpha8),
        im_col32(255, 0, 0, style_alpha8)
    ]

    hue_color_f := f32.[1, 1, 1, style.alpha]
    color_convert_hsv_to_rgb(H, 1, 1, &hue_color_f.x, &hue_color_f.y, &hue_color_f.z)
    hue_color32 :: color_convert_float4_to_u32(hue_color_f)
    // Important: this is still including the main rendering/style alpha!!
    user_col32_striped_of_alpha :: color_convert_float4_to_u32(f32.[R, G, B, style.alpha])

    sv_cursor_pos := f32.[0, 0]

    if (flags & ImGuiColorEditFlags_PickerHueWheel) != 0 {
        // Render Hue Wheel
        aeps :: 0.5 / wheel_r_outer // Half a pixel arc length in radians (2pi cancels out).
        segment_per_arc :: max(cast[i32](4), cast[i32](wheel_r_outer) / 12)
        for n in 0..<6 {
            a0 :: cast[f32](n) / 6.0 * 2.0 * IM_PI - aeps
            a1 :: (cast[f32](n) + 1.0) / 6.0 * 2.0 * IM_PI + aeps
            vert_start_idx :: cast[i32](draw_list.vtx_buffer.count)
            draw_list_path_arc_to(
                draw_list,
                wheel_center,
                (wheel_r_inner + wheel_r_outer) * 0.5,
                a0,
                a1,
                segment_per_arc
            )
            draw_list_path_stroke(draw_list, col_white, wheel_thickness)
            vert_end_idx :: cast[i32](draw_list.vtx_buffer.count)

            // Paint colors over existing vertices
            gradient_p0 :: f32.[
                wheel_center.x + math.cos(a0) * wheel_r_inner,
                wheel_center.y + math.sin(a0) * wheel_r_inner
            ]
            gradient_p1 :: f32.[
                wheel_center.x + math.cos(a1) * wheel_r_inner,
                wheel_center.y + math.sin(a1) * wheel_r_inner
            ]
            shade_verts_linear_color_gradient_keep_alpha(
                draw_list,
                vert_start_idx,
                vert_end_idx,
                gradient_p0,
                gradient_p1,
                col_hues[n],
                col_hues[n + 1]
            )
        }

        // Render Cursor + preview on Hue Wheel
        cos_hue_angle := math.cos(H * 2.0 * IM_PI)
        sin_hue_angle := math.sin(H * 2.0 * IM_PI)
        hue_cursor_pos :: f32.[
            wheel_center.x + cos_hue_angle * (wheel_r_inner + wheel_r_outer) * 0.5,
            wheel_center.y + sin_hue_angle * (wheel_r_inner + wheel_r_outer) * 0.5
        ]
        hue_cursor_rad :: if value_changed_h { wheel_thickness * 0.65 } else { wheel_thickness * 0.55 }
        // Lock segment count so the +1 one matches others.
        hue_cursor_segments :: draw_list_calc_circle_auto_segment_count(draw_list, hue_cursor_rad)
        draw_list_add_circle_filled(draw_list, hue_cursor_pos, hue_cursor_rad, hue_color32, hue_cursor_segments)
        draw_list_add_circle(draw_list, hue_cursor_pos, hue_cursor_rad + 1, col_midgrey, hue_cursor_segments)
        draw_list_add_circle(draw_list, hue_cursor_pos, hue_cursor_rad, col_white, hue_cursor_segments)
        if triangle_rotate == false {
            cos_hue_angle = 1.0
            sin_hue_angle = 0.0
        }

        // Render SV triangle (rotated according to hue)
        tra :: wheel_center + im_rotate(triangle_pa, cos_hue_angle, sin_hue_angle)
        trb :: wheel_center + im_rotate(triangle_pb, cos_hue_angle, sin_hue_angle)
        trc :: wheel_center + im_rotate(triangle_pc, cos_hue_angle, sin_hue_angle)
        uv_white :: get_font_tex_uv_white_pixel(g)
        draw_list_prim_reserve(draw_list, 3, 3)
        draw_list_prim_vtx(draw_list, tra, uv_white, hue_color32)
        draw_list_prim_vtx(draw_list, trb, uv_white, col_black)
        draw_list_prim_vtx(draw_list, trc, uv_white, col_white)
        draw_list_add_triangle(draw_list, tra, trb, trc, col_midgrey, 1.5)
        sv_cursor_pos = linalg.lerp(linalg.lerp(trc, tra, im_saturate(S)), trb, im_saturate(1 - V))
    }
    else if (flags & ImGuiColorEditFlags_PickerHueBar) != 0 {
        // Render SV Square
        sv_max :: picker_pos + f32.[sv_picker_size, sv_picker_size]
        draw_list_add_rect_filled_multi_color(
            draw_list,
            picker_pos,
            sv_max,
            col_white,
            hue_color32,
            hue_color32,
            col_white
        )
        draw_list_add_rect_filled_multi_color(draw_list, picker_pos, sv_max, 0, 0, col_black, col_black)
        render_frame_border(g, picker_pos, sv_max, 0.0)
        // Sneakily prevent the circle to stick out too much
        sv_cursor_pos.x = base.clamp(
            im_round(picker_pos.x + im_saturate(S) * sv_picker_size),
            picker_pos.x + 2,
            picker_pos.x + sv_picker_size - 2
        )
        sv_cursor_pos.y = base.clamp(
            im_round(picker_pos.y + im_saturate(1 - V) * sv_picker_size),
            picker_pos.y + 2,
            picker_pos.y + sv_picker_size - 2
        )

        // Render Hue Bar
        for i in 0..<6 {
            draw_list_add_rect_filled_multi_color(
                draw_list,
                f32.[bar0_pos_x, picker_pos.y + cast[f32](i) * (sv_picker_size / 6)],
                f32.[bar0_pos_x + bars_width, picker_pos.y + cast[f32](i + 1) * (sv_picker_size / 6)],
                col_hues[i],
                col_hues[i],
                col_hues[i + 1],
                col_hues[i + 1]
            )
        }
        bar0_line_y :: im_round(picker_pos.y + H * sv_picker_size)
        render_frame_border(
            g,
            f32.[bar0_pos_x, picker_pos.y],
            f32.[bar0_pos_x + bars_width, picker_pos.y + sv_picker_size],
            0.0
        )
        render_arrows_for_vertical_bar(
            draw_list,
            f32.[bar0_pos_x - 1, bar0_line_y],
            f32.[bars_triangles_half_sz + 1, bars_triangles_half_sz],
            bars_width + 2.0,
            style.alpha
        )
    }

    /*
     * Render cursor/preview circle (clamp S/V within 0..1 range because floating points colors may lead HSV values to
     * be out of range)
     */
    sv_cursor_rad :: if value_changed_sv { wheel_thickness * 0.55 } else { wheel_thickness * 0.40 }
    // Lock segment count so the +1 one matches others.
    sv_cursor_segments :: draw_list_calc_circle_auto_segment_count(draw_list, sv_cursor_rad)
    draw_list_add_circle_filled(
        draw_list,
        sv_cursor_pos,
        sv_cursor_rad,
        user_col32_striped_of_alpha,
        sv_cursor_segments
    )
    draw_list_add_circle(draw_list, sv_cursor_pos, sv_cursor_rad + 1, col_midgrey, sv_cursor_segments)
    draw_list_add_circle(draw_list, sv_cursor_pos, sv_cursor_rad, col_white, sv_cursor_segments)

    // Render alpha bar
    if alpha_bar {
        alpha :: im_saturate(col[3])
        bar1_bb :: ImRect.{f32.[bar1_pos_x, picker_pos.y], f32.[bar1_pos_x + bars_width, picker_pos.y + sv_picker_size]}
        render_color_rect_with_alpha_checkerboard(
            draw_list,
            bar1_bb.min,
            bar1_bb.max,
            im_col32(0, 0, 0, 0),
            style.alpha,
            rect_get_width(&bar1_bb) / 2.0,
            f32.[0.0, 0.0]
        )
        draw_list_add_rect_filled_multi_color(
            draw_list,
            bar1_bb.min,
            bar1_bb.max,
            user_col32_striped_of_alpha,
            user_col32_striped_of_alpha,
            user_col32_striped_of_alpha & ~IM_COL32_A_MASK,
            user_col32_striped_of_alpha & ~IM_COL32_A_MASK
        )
        bar1_line_y :: im_round(picker_pos.y + (1.0 - alpha) * sv_picker_size)
        render_frame_border(g, bar1_bb.min, bar1_bb.max, 0.0)
        render_arrows_for_vertical_bar(
            draw_list,
            f32.[bar1_pos_x - 1, bar1_line_y],
            f32.[bars_triangles_half_sz + 1, bars_triangles_half_sz],
            bars_width + 2.0,
            style.alpha
        )
    }

    end_group(g)

    if value_changed && color_components_equal(&backup_initial_col, col, components) {
        value_changed = false
    }
    if value_changed && g.last_item_data.id != 0 {
        // In case of ID collision, the second EndGroup() won't catch g.ActiveId
        mark_item_edited(g, g.last_item_data.id)
    }

    if set_current_color_edit_id {
        g.color_edit_current_id = 0
    }
    pop_id(g)

    if is_disabled {
        g.style.alpha = backup_alpha
    }

    return value_changed
}

/** Upstream's memcmp of two colors' first count floats: whether they're the same. */
color_components_equal :: fn(a : ptr[f32[4]], b : ptr[f32[4]], count : i32) -> bool {
    for n in 0..<4 {
        if cast[i32](n) < count && a[n] != b[n] {
            return false
        }
    }
    return true
}

/*
 * A little color square. Return true when clicked.
 * FIXME: May want to display/ignore the alpha component in the color display? Yet show it in the tooltip.
 * 'desc_id' is not called 'label' because we don't display it next to the button, but only in the tooltip.
 * Note that 'col' may be encoded in HSV if ImGuiColorEditFlags_InputHSV is set.
 */
/**
 * ColorButton: a square of a color, with a tooltip of its values when hovered.
 *
 * @param desc_id Its ID within the window, and the tooltip's title up to any "##"; not shown beside it.
 * @param col Red, green, blue and alpha from 0 to 1; hue, saturation and value with ImGuiColorEditFlags_InputHSV.
 * @param flags_arg ImGuiColorEditFlags_*: the alpha options, ImGuiColorEditFlags_NoTooltip, _NoDragDrop, _NoBorder and
 *     _InputHSV are read.
 * @param size_arg Its size; 0 on a side for the frame height.
 * @return Whether it was clicked this frame.
 */
color_button :: fn(
    g : ptr[mut ImGuiContext],
    desc_id : string,
    col : ImVec4,
    flags_arg : ImGuiColorEditFlags = 0,
    size_arg : ImVec2 = f32.[0, 0]
) -> bool {
    flags := flags_arg
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    id :: window_get_id(g, window, desc_id)
    default_size :: get_frame_height(g)
    size :: f32.[
        if size_arg.x == 0.0 { default_size } else { size_arg.x },
        if size_arg.y == 0.0 { default_size } else { size_arg.y }
    ]
    bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + size}
    item_size_rect(g, bb, if size.y >= default_size { g.style.frame_padding.y } else { 0.0 })
    if !item_add(g, bb, id) {
        return false
    }

    state :: button_behavior(g, bb, id)
    hovered :: state.hovered
    pressed :: state.pressed

    if (flags & (ImGuiColorEditFlags_NoAlpha | ImGuiColorEditFlags_AlphaOpaque)) != 0 {
        flags &= ~(ImGuiColorEditFlags_AlphaNoBg | ImGuiColorEditFlags_AlphaPreviewHalf)
    }

    col_rgb := col
    if (flags & ImGuiColorEditFlags_InputHSV) != 0 {
        color_convert_hsv_to_rgb(col_rgb.x, col_rgb.y, col_rgb.z, &col_rgb.x, &col_rgb.y, &col_rgb.z)
    }

    col_rgb_without_alpha :: f32.[col_rgb.x, col_rgb.y, col_rgb.z, 1.0]
    grid_step :: min(size.x, size.y) / 2.99
    rounding :: min(g.style.frame_rounding, grid_step * 0.5)
    is_mixed :: (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0

    backup_alpha :: g.style.alpha
    // Intentionally not use LastItemData.ItemFlags here.
    is_disabled :: (g.current_item_flags & ImGuiItemFlags_Disabled) != 0 && g.disabled_stack_size > 0
    if is_disabled {
        g.style.alpha = g.disabled_alpha_backup // Cancel out effect of BeginDisabled() for color swatches.
    }
    if is_mixed {
        draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, get_color_u32(g, .FrameBg), rounding)
        push_style_color(g, .Text, g.style.colors[cast[usize](ImGuiCol_TextMixedValue)])
        match g.mixed_value_label {
            case Some(mixed_value_label) => {
                render_text_clipped(
                    g,
                    f32.[bb.min.x, bb.min.y + g.style.frame_padding.y],
                    bb.max,
                    mixed_value_label,
                    null,
                    f32.[0.5, 0.0]
                )
            }
            case None => {}
        }
        pop_style_color(g)
    }
    else if (flags & ImGuiColorEditFlags_AlphaPreviewHalf) != 0 && col_rgb.w < 1.0 {
        mid_x :: im_round((bb.min.x + bb.max.x) * 0.5)
        if (flags & ImGuiColorEditFlags_AlphaNoBg) == 0 {
            render_color_rect_with_alpha_checkerboard(
                window.draw_list,
                f32.[bb.min.x + grid_step, bb.min.y],
                bb.max,
                color_convert_float4_to_u32(col_rgb),
                g.style.alpha,
                grid_step,
                f32.[-grid_step, 0.0],
                rounding,
                ImDrawFlags_RoundRight
            )
        }
        else {
            draw_list_add_rect_filled(
                window.draw_list,
                f32.[bb.min.x + grid_step, bb.min.y],
                bb.max,
                get_color_u32_vec4(g, col_rgb),
                rounding,
                ImDrawFlags_RoundRight
            )
        }
        draw_list_add_rect_filled(
            window.draw_list,
            bb.min,
            f32.[mid_x, bb.max.y],
            get_color_u32_vec4(g, col_rgb_without_alpha),
            rounding,
            ImDrawFlags_RoundLeft
        )
    }
    else {
        /*
         * Because GetColorU32() multiplies by the global style Alpha and we don't want to display a checkerboard if the
         * source code had no alpha
         */
        col_source :: if (flags & ImGuiColorEditFlags_AlphaOpaque) != 0 { col_rgb_without_alpha } else { col_rgb }
        if col_source.w < 1.0 && (flags & ImGuiColorEditFlags_AlphaNoBg) == 0 {
            render_color_rect_with_alpha_checkerboard(
                window.draw_list,
                bb.min,
                bb.max,
                color_convert_float4_to_u32(col_source),
                g.style.alpha,
                grid_step,
                f32.[0.0, 0.0],
                rounding
            )
        }
        else {
            draw_list_add_rect_filled(window.draw_list, bb.min, bb.max, get_color_u32_vec4(g, col_source), rounding)
        }
    }
    if is_disabled {
        g.style.alpha = backup_alpha
    }
    render_nav_cursor(g, bb, id)
    if (flags & ImGuiColorEditFlags_NoBorder) == 0 {
        if g.style.frame_border_size > 0.0 {
            render_frame_border(g, bb.min, bb.max, rounding)
        }
        else {
            // Color buttons are often in need of some sort of border // FIXME-DPI
            draw_list_add_rect(
                window.draw_list,
                bb.min,
                bb.max,
                get_color_u32(g, .FrameBg),
                rounding,
                1.0 * cast[f32](cast[i32](g.style.main_scale))
            )
        }
    }

    // Until Drag and Drop is ported
    if IMGUI_DRAG_AND_DROP_PORTED {
        /*
         * Drag and Drop Source
         * NB: The ActiveId test is merely an optional micro-optimization, BeginDragDropSource() does the same test.
         */
        if g.active_id == id
            && (flags & ImGuiColorEditFlags_NoDragDrop) == 0
            && begin_drag_drop_source(g, ImGuiDragDropFlags_None) {
            if (flags & ImGuiColorEditFlags_NoAlpha) != 0 {
                _ = set_drag_drop_payload(g, IMGUI_PAYLOAD_TYPE_COLOR_3F, &col_rgb, size_of(f32) * 3, .Once)
            }
            else {
                _ = set_drag_drop_payload(g, IMGUI_PAYLOAD_TYPE_COLOR_4F, &col_rgb, size_of(f32) * 4, .Once)
            }
            push_item_flag(g, ImGuiItemFlags_MixedValue, false)
            _ = color_button(g, desc_id, col, flags, f32.[0, 0])
            pop_item_flag(g)
            same_line(g)
            text_ex(g, "Color", ImGuiTextFlags_None)
            end_drag_drop_source(g)
        }
    }

    // Tooltip
    if (flags & ImGuiColorEditFlags_NoTooltip) == 0 && hovered && is_item_hovered(g, ImGuiHoveredFlags_ForTooltip) {
        col_values := col
        color_tooltip(
            g,
            desc_id,
            &col_values,
            flags & (ImGuiColorEditFlags_InputMask_ | ImGuiColorEditFlags_AlphaMask_)
        )
    }

    return pressed
}

/*
 * Upstream's SetColorEditOptions is obsolete (IMGUI_DISABLE_OBSOLETE_FUNCTIONS leaves it out), so it isn't ported:
 * io.config_color_edit_flags is set directly (README, What Isn't Ported).
 */

// Note: only access 3 floats if ImGuiColorEditFlags_NoAlpha flag is set.
/**
 * ColorTooltip: a tooltip of a color: its title, a preview, and its values.
 *
 * @param text_arg The title, up to any "##"; "" for none.
 * @param col As color_edit4's; only the first 3 are read with ImGuiColorEditFlags_NoAlpha.
 * @param flags The input and alpha options of ImGuiColorEditFlags_*.
 */
color_tooltip :: fn(g : ptr[mut ImGuiContext], text_arg : string, col : ptr[f32[4]], flags : ImGuiColorEditFlags) {
    if !begin_tooltip_ex(g, ImGuiTooltipFlags_OverridePrevious, ImGuiWindowFlags_None) {
        return void
    }
    text_bytes :: string_bytes(text_arg)
    text_end :: find_rendered_text_end(text_bytes)
    if text_end > 0 {
        text_ex(g, string_of_bytes(text_bytes[0..<text_end]), ImGuiTextFlags_None)
        separator(g)
    }

    sz :: f32.[g.font_size * 3 + g.style.frame_padding.y * 2, g.font_size * 3 + g.style.frame_padding.y * 2]
    no_alpha :: (flags & ImGuiColorEditFlags_NoAlpha) != 0
    cf :: f32.[col[0], col[1], col[2], if no_alpha { 1.0 } else { col[3] }]
    cr :: im_f32_to_int8_sat(col[0])
    cg :: im_f32_to_int8_sat(col[1])
    cb :: im_f32_to_int8_sat(col[2])
    ca :: if no_alpha { 255 } else { im_f32_to_int8_sat(col[3]) }
    flags_to_forward :: ImGuiColorEditFlags_InputMask_ | ImGuiColorEditFlags_AlphaMask_
    push_item_flag(g, ImGuiItemFlags_MixedValue, false)
    _ = color_button(g, "##preview", cf, (flags & flags_to_forward) | ImGuiColorEditFlags_NoTooltip, sz)
    pop_item_flag(g)
    same_line(g)
    if (flags & ImGuiColorEditFlags_InputRGB) != 0 || (flags & ImGuiColorEditFlags_InputMask_) == 0 {
        if no_alpha {
            text(
                g,
                "#%{02X}%{02X}%{02X}\nR: %, G: %, B: %\n(%{.3}, %{.3}, %{.3})",
                cr,
                cg,
                cb,
                cr,
                cg,
                cb,
                col[0],
                col[1],
                col[2]
            )
        }
        else {
            text(
                g,
                "#%{02X}%{02X}%{02X}%{02X}\nR:%, G:%, B:%, A:%\n(%{.3}, %{.3}, %{.3}, %{.3})",
                cr,
                cg,
                cb,
                ca,
                cr,
                cg,
                cb,
                ca,
                col[0],
                col[1],
                col[2],
                col[3]
            )
        }
    }
    else if (flags & ImGuiColorEditFlags_InputHSV) != 0 {
        if no_alpha {
            text(g, "H: %{.3}, S: %{.3}, V: %{.3}", col[0], col[1], col[2])
        }
        else {
            text(g, "H: %{.3}, S: %{.3}, V: %{.3}, A: %{.3}", col[0], col[1], col[2], col[3])
        }
    }
    end_tooltip(g)
}

/**
 * ColorEditOptionsPopup: the "context" popup of a color edit, when open: radio buttons for the display and data type
 * options flags leaves free, written to io.config_color_edit_flags, and the color to copy in several forms.
 *
 * @param col The color, as color_edit4's.
 */
color_edit_options_popup :: fn(g : ptr[mut ImGuiContext], col : ptr[f32[4]], flags : ImGuiColorEditFlags) {
    allow_opt_inputs :: (flags & ImGuiColorEditFlags_DisplayMask_) == 0
    allow_opt_datatype :: (flags & ImGuiColorEditFlags_DataTypeMask_) == 0
    if (!allow_opt_inputs && !allow_opt_datatype) || !begin_popup(g, "context", ImGuiWindowFlags_None) {
        return void
    }

    push_item_flag(g, ImGuiItemFlags_NoMarkEdited, true)
    opts := g.io.config_color_edit_flags
    if allow_opt_inputs {
        if radio_button_bool(g, "RGB", (opts & ImGuiColorEditFlags_DisplayRGB) != 0) {
            opts = (opts & ~ImGuiColorEditFlags_DisplayMask_) | ImGuiColorEditFlags_DisplayRGB
        }
        if radio_button_bool(g, "HSV", (opts & ImGuiColorEditFlags_DisplayHSV) != 0) {
            opts = (opts & ~ImGuiColorEditFlags_DisplayMask_) | ImGuiColorEditFlags_DisplayHSV
        }
        if radio_button_bool(g, "Hex", (opts & ImGuiColorEditFlags_DisplayHex) != 0) {
            opts = (opts & ~ImGuiColorEditFlags_DisplayMask_) | ImGuiColorEditFlags_DisplayHex
        }
    }
    if allow_opt_datatype {
        if allow_opt_inputs {
            separator(g)
        }
        if radio_button_bool(g, "0..255", (opts & ImGuiColorEditFlags_Uint8) != 0) {
            opts = (opts & ~ImGuiColorEditFlags_DataTypeMask_) | ImGuiColorEditFlags_Uint8
        }
        if radio_button_bool(g, "0.00..1.00", (opts & ImGuiColorEditFlags_Float) != 0) {
            opts = (opts & ~ImGuiColorEditFlags_DataTypeMask_) | ImGuiColorEditFlags_Float
        }
    }

    if allow_opt_inputs || allow_opt_datatype {
        separator(g)
    }
    if button(g, "Copy as..", f32.[-1, 0]) {
        _ = open_popup(g, "Copy", ImGuiPopupFlags_None)
    }
    if begin_popup(g, "Copy", ImGuiWindowFlags_None) {
        no_alpha :: (flags & ImGuiColorEditFlags_NoAlpha) != 0
        cr :: im_f32_to_int8_sat(col[0])
        cg :: im_f32_to_int8_sat(col[1])
        cb :: im_f32_to_int8_sat(col[2])
        ca :: if no_alpha { 255 } else { im_f32_to_int8_sat(col[3]) }
        buf : u8[64]
        color_edit_copy_as(
            g,
            &buf,
            "(%{.3}f, %{.3}f, %{.3}f, %{.3}f)",
            col[0],
            col[1],
            col[2],
            if no_alpha { 1.0 } else { col[3] }
        )
        color_edit_copy_as(g, &buf, "(%,%,%,%)", cr, cg, cb, ca)
        color_edit_copy_as(g, &buf, "#%{02X}%{02X}%{02X}", cr, cg, cb)
        if !no_alpha {
            color_edit_copy_as(g, &buf, "#%{02X}%{02X}%{02X}%{02X}", cr, cg, cb, ca)
        }
        end_popup(g)
    }

    g.io.config_color_edit_flags = opts
    pop_item_flag(g)
    end_popup(g)
}

/**
 * Upstream's ImFormatString into buf, then `if (Selectable(buf)) SetClipboardText(buf);`: a selectable of the
 * formatted text that copies it to the clipboard when clicked.
 */
color_edit_copy_as :: fn(g : ptr[mut ImGuiContext], buf : ptr[mut u8[64]], format_string : string, args : any...) {
    formatted := text_buffer.make(buf[..])
    text_buffer.append_format(&formatted, format_string, args)
    shown :: string_of_bytes(buf[0..<min(formatted.count, buf.count)])
    if selectable(g, shown, false, ImGuiSelectableFlags_None, f32.[0, 0]) {
        set_clipboard_text(g, shown)
    }
}

/**
 * ColorPickerOptionsPopup: the "context" popup of a color picker, when open: a preview of each picker type to choose
 * one, and an alpha bar checkbox, both written to io.config_color_edit_flags when flags leaves them free.
 *
 * @param ref_col The color the previews show, as color_edit4's.
 */
color_picker_options_popup :: fn(g : ptr[mut ImGuiContext], ref_col : ptr[f32[4]], flags : ImGuiColorEditFlags) {
    allow_opt_picker :: (flags & ImGuiColorEditFlags_PickerMask_) == 0
    allow_opt_alpha_bar :: (flags & ImGuiColorEditFlags_NoAlpha) == 0 && (flags & ImGuiColorEditFlags_AlphaBar) == 0
    if (!allow_opt_picker && !allow_opt_alpha_bar) || !begin_popup(g, "context", ImGuiWindowFlags_None) {
        return void
    }

    push_item_flag(g, ImGuiItemFlags_NoMarkEdited, true)
    if allow_opt_picker {
        // FIXME: Picker size copied from main picker function
        picker_size :: f32.[
            g.font_size * 8,
            max(g.font_size * 8 - (get_frame_height(g) + g.style.item_inner_spacing.x), 1.0)
        ]
        push_item_width(g, picker_size.x)
        for picker_type in 0..<2 {
            // Draw small/thumbnail version of each picker type (over an invisible button for selection)
            if picker_type > 0 {
                separator(g)
            }
            push_id_int(g, cast[i32](picker_type))
            picker_flags := ImGuiColorEditFlags_NoInputs
                | ImGuiColorEditFlags_NoOptions
                | ImGuiColorEditFlags_NoLabel
                | ImGuiColorEditFlags_NoSidePreview
                | (flags & ImGuiColorEditFlags_NoAlpha)
            if picker_type == 0 {
                picker_flags |= ImGuiColorEditFlags_PickerHueBar
            }
            if picker_type == 1 {
                picker_flags |= ImGuiColorEditFlags_PickerHueWheel
            }
            backup_pos :: get_cursor_screen_pos(g)
            // By default, Selectable() is closing popup
            if selectable(g, "##selectable", false, ImGuiSelectableFlags_None, picker_size) {
                g.io.config_color_edit_flags = (g.io.config_color_edit_flags & ~ImGuiColorEditFlags_PickerMask_)
                    | (picker_flags & ImGuiColorEditFlags_PickerMask_)
            }
            set_cursor_screen_pos(g, backup_pos)
            previewing_ref_col : ImVec4
            for n in 0..<(if (picker_flags & ImGuiColorEditFlags_NoAlpha) != 0 { 3 } else { 4 }) {
                previewing_ref_col[n] = ref_col[n]
            }
            _ = color_picker4(g, "##previewing_picker", &previewing_ref_col, picker_flags, null)
            pop_id(g)
        }
        pop_item_width(g)
    }
    if allow_opt_alpha_bar {
        if allow_opt_picker {
            separator(g)
        }
        _ = checkbox_flags_t(g, "Alpha Bar", &g.io.config_color_edit_flags, ImGuiColorEditFlags_AlphaBar)
    }
    pop_item_flag(g)
    end_popup(g)
}
