package imgui

import intrinsics from "base:intrinsics"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: InputScalar, InputFloat, InputInt, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_INPUT_SCALAR_PORTED :: true

// [SECTION] Widgets: InputScalar, InputFloat, InputInt, etc.

/*
 * - ImParseFormatFindStart() [Internal]
 * - ImParseFormatFindEnd() [Internal]
 * - ImParseFormatTrimDecorations() [Internal]
 * - ImParseFormatSanitizeForPrinting() [Internal]
 * - ImParseFormatSanitizeForScanning() [Internal]
 * - ImParseFormatPrecision() [Internal]
 * - TempInputText() [Internal]
 * - TempInputScalar() [Internal]
 * - InputScalar()
 * - InputScalarN()
 * - InputFloat()
 * - InputFloat2()
 * - InputFloat3()
 * - InputFloat4()
 * - InputInt()
 * - InputInt2()
 * - InputInt3()
 * - InputInt4()
 * - InputDouble()
 */

/*
 * The format helpers below read Hemera's format strings (docs/format_strings.md), not printf's (README, Writing the
 * Code): a placeholder is '%', then a value's number if it has one, then options in braces if it has them, as in
 * "%", "%2" and "%{08.3x}". Upstream's results that point into a format are the rest of it from there, as in
 * imgui_helpers_string.hsc.
 */

/**
 * We don't use strchr() because our strings are usually very short and often start with '%'
 *
 * @return The rest of format from its first placeholder: a '%' that isn't half of "%%". The empty rest at its end when
 *     it has none.
 */
im_parse_format_find_start :: fn(format : string) -> string {
    at : usize = 0
    loop {
        c :: format[at]
        if c == '%' && str_char_at(format, at + 1) != '%' {
            return format[at..]
        }
        else if c == '%' {
            at += 1
        }
        at += 1
    }
    while at < format.count && str_char_at(format, at) != 0
    return format[min(at, format.count)..]
}

/**
 * ImParseFormatFindEnd: where the placeholder format starts with ends.
 *
 * @param format A format from its placeholder's '%', as im_parse_format_find_start gives it.
 * @return The rest of format after the placeholder: past its value number and its options' '}'. All of format when it
 *     doesn't start with '%'; the empty rest at its end for options with no '}'.
 */
im_parse_format_find_end :: fn(format : string) -> string {
    if str_char_at(format, 0) != '%' {
        return format
    }
    at : usize = 1
    loop {
        at += 1
    }
    while at < format.count && format[at] >= '0' && format[at] <= '9'
    if str_char_at(format, at) == '{' {
        match im_strchr_range(format[min(at, format.count)..], '}') {
            case Some(rest) => return rest[min(cast[usize](1), rest.count)..]
            case None => return format[format.count..]
        }
    }
    return format[min(at, format.count)..]
}

/**
 * Extract the format out of a format string with leading or trailing decorations
 * fmt = "blah blah"    -> return ""
 * fmt = "%{.3}"        -> return fmt
 * fmt = "hello %{.3}"  -> return fmt + 6
 * fmt = "%{.3} hello"  -> return buf written with "%{.3}"
 *
 * @param buf Where a placeholder with text after it is copied, cut to buf.count - 1 bytes and zero-terminated;
 *     upstream's buffer and size, a writable view here.
 * @return The placeholder alone: the rest of format, or the text written to buf.
 */
im_parse_format_trim_decorations :: fn(format : string, buf : mut u8[]) -> string {
    fmt_start :: im_parse_format_find_start(format)
    if str_char_at(fmt_start, 0) != '%' {
        return ""
    }
    fmt_end :: im_parse_format_find_end(fmt_start)
    // If we only have leading decoration, we don't need to copy the data.
    if str_char_at(fmt_end, 0) == 0 {
        return fmt_start
    }
    len :: fmt_start.count - fmt_end.count
    count :: min(len + 1, buf.count)
    im_strncpy(buf, fmt_start, count)
    return string_of_bytes(buf[0..<max(count, 1) - 1])
}

/**
 * Sanitize format
 * - Zero terminate so extra characters after format (e.g. "%f123") don't confuse atof/atoi
 * - stb_sprintf.h supports several new modifiers which format numbers in a way that also makes them incompatible
 *   atof/atoi.
 * Hemera's options have no such modifiers, so the placeholder is copied as it is.
 *
 * @param fmt_in A format from its placeholder's '%'.
 * @param fmt_out Where the placeholder is written, zero-terminated; upstream's buffer and size, a writable view here.
 * @return The placeholder, as written to fmt_out; upstream returns nothing.
 */
im_parse_format_sanitize_for_printing :: fn(fmt_in : string, fmt_out : mut u8[]) -> string {
    fmt_end :: im_parse_format_find_end(fmt_in)
    len :: fmt_in.count - fmt_end.count
    // Format is too long, let us know if this happens to you!
    assert(len + 1 < fmt_out.count, "ImParseFormatSanitizeForPrinting: fmt_out is too small")
    count :: min(len + 1, fmt_out.count)
    im_strncpy(fmt_out, fmt_in, count)
    return string_of_bytes(fmt_out[0..<max(count, 1) - 1])
}

/**
 * For scanning we need to remove all width and precision fields and flags: "%{+3.7}" -> "%", "%{08x}" -> "%{x}".
 *
 * @param fmt_in A format from its placeholder's '%'.
 * @param fmt_out Where the placeholder is written without its value number and options other than its kind,
 *     zero-terminated; upstream's buffer and size, a writable view here.
 * @return The text written to fmt_out.
 */
im_parse_format_sanitize_for_scanning :: fn(fmt_in : string, fmt_out : mut u8[]) -> string {
    fmt_end :: im_parse_format_find_end(fmt_in)
    len :: fmt_in.count - fmt_end.count
    // Format is too long, let us know if this happens to you!
    assert(len + 1 < fmt_out.count, "ImParseFormatSanitizeForScanning: fmt_out is too small")
    out := format_out_of(fmt_out)
    if len != 0 {
        kind :: format_options_kind(fmt_in[0..<min(len, fmt_in.count)])
        if kind != 0 {
            format_out_put(&out, "%{")
            format_out_put_byte(&out, kind)
            format_out_put(&out, "}")
        }
        else {
            format_out_put(&out, "%")
        }
    }
    if out.count < fmt_out.count {
        fmt_out[out.count] = 0
    }
    return string_of_bytes(fmt_out[0..<min(out.count, fmt_out.count)])
}

/** A view's room as a text buffer of the port's own: written from its start, cut at its last byte. */
FormatOut :: struct #scoped {
    bytes : mut u8[],
    count : usize,
}

format_out_of :: fn(bytes : mut u8[]) -> FormatOut {
    return FormatOut.{bytes = bytes, count = 0}
}

format_out_put_byte :: fn(out : ptr[mut FormatOut], c : u8) {
    // The last byte is left for the zero terminator
    bytes :: out.bytes
    at :: out.count
    if at < bytes.count && at + 1 < bytes.count {
        bytes[at] = c
        out.count = at + 1
    }
}

format_out_put :: fn(out : ptr[mut FormatOut], text : string) {
    for c in text {
        format_out_put_byte(out, cast[u8](c))
    }
}

/**
 * Where a placeholder's options are, and its kind: the port's own reading of Hemera's options.
 *
 * @param placeholder A placeholder alone, '%' to its end.
 * @return The kind's letter, 'd', 'x', 'X', 'b' or 'o'; 0 when it has none.
 */
format_options_kind :: fn(placeholder : string) -> u8 {
    options :: format_options(placeholder)
    if options.count == 0 {
        return 0
    }
    last :: cast[u8](options[options.count - 1])
    return if last == 'd' || last == 'x' || last == 'X' || last == 'b' || last == 'o' { last } else { 0 }
}

/**
 * A placeholder's options, between its braces. The port's own.
 *
 * @return The text in the braces; "" for a placeholder without them.
 */
format_options :: fn(placeholder : string) -> string {
    open :: im_strchr_range(placeholder, '{') or_return ""
    inside :: open[min(cast[usize](1), open.count)..]
    close :: im_strchr_range(inside, '}') or_else inside[inside.count..]
    return inside[0..<inside.count - min(close.count, inside.count)]
}

/**
 * ImAtoi: a decimal integer from the start of a text.
 *
 * @param src The text: a '-', then a '+', each optional, then digits. Upstream's order, so "+-1" isn't read.
 * @param output Set to the value, 0 with no digits; negated for '-', wrapping as upstream's does for an unsigned TYPE.
 * @return The rest of src after the digits.
 */
im_atoi :: fn[TYPE](src : string, output : ptr[mut TYPE]) -> string {
    at : usize = 0
    negative := false
    if str_char_at(src, at) == '-' {
        negative = true
        at += 1
    }
    if str_char_at(src, at) == '+' {
        at += 1
    }
    v : TYPE = 0
    loop {
        v = (v * 10) + cast[TYPE](str_char_at(src, at) - '0')
        at += 1
    }
    while str_char_at(src, at) >= '0' && str_char_at(src, at) <= '9'
    output^ = if negative { 0 - v } else { v }
    return src[min(at, src.count)..]
}

/**
 * Parse display precision back from the display format string
 * FIXME: This is still used by some navigation code path to infer a minimum tweak step, but we should aim to rework
 * widgets so it isn't needed.
 *
 * @param format A format string with text around its placeholder or not.
 * @param default_value What's given back for a placeholder without a precision, with one outside 0 to 99, or with
 *     no placeholder.
 * @return The precision, the digits after '.' in the placeholder's options: 3 for "%{.3}" and "%{>8.3}"; -1, for
 *     the most, with scientific notation ("%{.3e}") or general without a precision ("%{g}").
 */
im_parse_format_precision :: fn(format : string, default_value : i32) -> i32 {
    fmt :: im_parse_format_find_start(format)
    if str_char_at(fmt, 0) != '%' {
        return default_value
    }
    options :: format_options(fmt[0..<fmt.count - min(im_parse_format_find_end(fmt).count, fmt.count)])
    // [[fill]align][+][#][0][width][.precision][kind]
    at : usize = 0
    if format_is_align(str_char_at(options, 1)) {
        at = 2
    }
    else if format_is_align(str_char_at(options, 0)) {
        at = 1
    }
    // Upstream skips only the width's digits, so a flag before them ("%+.2f") gives the default; this reads past them
    loop {
        at += 1
    }
    while str_char_at(options, at) == '+' || str_char_at(options, at) == '#'
    loop {
        at += 1
    }
    while str_char_at(options, at) >= '0' && str_char_at(options, at) <= '9'
    precision : i32 = 0
    has_precision :: str_char_at(options, at) == '.'
    rest := options[min(at, options.count)..]
    if has_precision {
        rest = im_atoi(options[min(at + 1, options.count)..], &precision)
        if precision < 0 || precision > 99 {
            precision = default_value
        }
    }
    kind :: str_char_at(rest, 0)
    // Maximum precision with scientific notation
    if kind == 'e' || kind == 'E' {
        return -1
    }
    if (kind == 'g' || kind == 'G') && !has_precision {
        return -1
    }
    return if has_precision { precision } else { default_value }
}

/** Whether c is one of Hemera's alignments, '<', '>' or '^'. The port's own. */
format_is_align :: fn(c : u8) -> bool {
    return c == '<' || c == '>' || c == '^'
}

/*
 * Create text input in place of another active widget (e.g. used when doing a Ctrl+Click on drag/slider widgets)
 * - This must be submitted right after the item it is overlaying.
 * FIXME: Facilitate using this in variety of other situations.
 */
/**
 * @param buf The text edited, zero-terminated within it; upstream's buffer and size.
 * @return Whether the text was changed this frame.
 */
temp_input_text :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    label : string,
    buf : mut u8[],
    flags : ImGuiInputTextFlags = 0,
    callback : ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    /*
     * On the first frame, g.TempInputTextId == 0, then on subsequent frames it becomes == id.
     * We clear ActiveID on the first frame to allow the InputText() taking it back.
     */
    window :: current_window_must(g)

    is_deactivated :: g.input_text_deactivated_state.id == id
    is_active :: g.temp_input_id == id
    if !is_active && !is_deactivated {
        clear_active_id(g)
    }

    backup_pos :: window.dc.cursor_pos
    window.dc.cursor_pos = bb.min
    // Using ImGuiInputTextFlags_MergedItem above will skip ItemAdd() so we poke here.
    g.last_item_data.item_flags |= ImGuiItemFlags_AllowDuplicateId
    value_changed :: input_text_ex(
        g,
        label,
        null,
        buf,
        rect_get_size(&bb),
        flags | ImGuiInputTextFlags_TempInput | ImGuiInputTextFlags_AutoSelectAll,
        callback,
        user_data
    )
    // Not done because of ImGuiInputTextFlags_TempInput
    keep_alive_id(g, id)
    if !is_active && !is_deactivated {
        // First frame we started displaying the InputText widget, we expect it to take the active id.
        assert(g.active_id == id, "TempInputText: the text input didn't take the active ID")
        g.temp_input_id = g.active_id
    }
    if is_active && g.active_id != id {
        g.temp_input_id = 0
    }
    window.dc.cursor_pos = backup_pos
    return value_changed
}

/*
 * Note that Drag/Slider functions are only forwarding the min/max values clamping values if the
 * ImGuiSliderFlags_AlwaysClamp flag is set! This is intended: this way we allow Ctrl+Click manual input to set a value
 * out of bounds, for maximum flexibility. However this may not be ideal for all uses, as some user code may break on
 * out of bound values.
 */
/**
 * @param p_data The value, of data_type, changed to what's typed.
 * @param format_in How the value is shown, in Hemera's format syntax; its placeholder alone is used.
 * @param p_clamp_min_in The lowest the value is set to, of data_type; null for no bound.
 * @param p_clamp_max_in The highest, as p_clamp_min_in.
 * @return Whether the value changed.
 */
temp_input_scalar :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    label : string,
    data_type : ImGuiDataType,
    p_data : mut rawptr,
    format_in : string,
    p_clamp_min_in : rawptr = null,
    p_clamp_max_in : rawptr = null
) -> bool {
    /*
     * FIXME: May need to clarify display behavior if format doesn't contain %.
     * "%d" -> "%d" / "There are %d items" -> "%d" / "items" -> "%d" (fallback). Also see #6405
     */
    type_info :: data_type_get_info(data_type)
    fmt_buf : u8[32]
    data_buf : u8[32]
    format := im_parse_format_trim_decorations(format_in, fmt_buf)
    if str_char_at(format, 0) == 0 {
        format = type_info.print_fmt
    }
    _ = data_type_format_string(data_buf, data_type, p_data, format)
    im_str_trim_blanks(data_buf)

    flags :: ImGuiInputTextFlags_AutoSelectAll | ImGuiInputTextFlags_LocalizeDecimalPoint
    /*
     * Because TempInputText() uses ImGuiInputTextFlags_MergedItem it doesn't submit a new item, so we poke
     * LastItemData.
     */
    g.last_item_data.item_flags |= ImGuiItemFlags_NoMarkEdited
    g.last_item_data.item_flags = if (g.last_item_data.item_flags & ImGuiItemFlags_LiveEditOnInputScalar) != 0 {
        g.last_item_data.item_flags | ImGuiItemFlags_LiveEditOnInputText
    }
    else {
        g.last_item_data.item_flags & ~ImGuiItemFlags_LiveEditOnInputText
    }
    if !temp_input_text(g, bb, id, label, data_buf, flags) {
        return false
    }

    // Backup old value
    data_type_size :: type_info.size
    data_backup : ImGuiDataTypeStorage
    intrinsics.mem_copy(cast[mut rawptr](&data_backup), p_data, data_type_size)

    // Apply new value (or operations) then clamp
    _ = data_type_apply_from_text(text_before_zero(data_buf), data_type, p_data, format, null)
    p_clamp_min := p_clamp_min_in
    p_clamp_max := p_clamp_max_in
    if p_clamp_min != null || p_clamp_max != null {
        if p_clamp_min != null && p_clamp_max != null && data_type_compare(data_type, p_clamp_min, p_clamp_max) > 0 {
            swapped :: p_clamp_min
            p_clamp_min = p_clamp_max
            p_clamp_max = swapped
        }
        _ = data_type_clamp(data_type, p_data, p_clamp_min, p_clamp_max)
    }

    // Only mark as edited if new value is different
    g.last_item_data.item_flags &= ~ImGuiItemFlags_NoMarkEdited
    value_changed := !data_type_storage_equals(&data_backup, p_data, data_type_size)
    if (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0 {
        value_changed |= input_scalar_mixed_value_changed(g)
    }

    if value_changed {
        mark_item_edited(g, id)
    }
    return value_changed
}

/**
 * Whether an item showing a mixed value was edited or validated: upstream's shared lines of TempInputScalar and
 * InputScalar. The port's own.
 */
input_scalar_mixed_value_changed :: fn(g : ptr[mut ImGuiContext]) -> bool {
    state :: get_input_text_state(g, g.last_item_data.id) or_return false
    if (g.last_item_data.item_flags & ImGuiItemFlags_LiveEditOnInputScalar) != 0 {
        return state.edited_this_frame || state.validated_this_frame
    }
    return state.validated_this_frame
}

/**
 * @param p_data The value of data_type the next item, as InputScalar with ImGuiInputTextFlags_DisplayEmptyRefVal, shows
 *     as empty; copied.
 */
set_next_item_ref_val :: fn(g : ptr[mut ImGuiContext], data_type : ImGuiDataType, p_data : rawptr) {
    g.next_item_data.has_flags |= ImGuiNextItemDataFlags_HasRefVal
    intrinsics.mem_copy(cast[mut rawptr](&g.next_item_data.ref_val), p_data, data_type_get_info(data_type).size)
}

/*
 * Note: p_data, p_step, p_step_fast are _pointers_ to a memory address holding the data. For an Input widget, p_step
 * and p_step_fast are optional. Read code of e.g. InputFloat(), InputInt() etc. or examples in 'Demo->Widgets->Data
 * Types' to understand how to use this function directly.
 */
/**
 * @param p_data The value, of data_type.
 * @param p_step What the - and + buttons step the value by, of data_type; null for no buttons.
 * @param p_step_fast What they step it by with Ctrl held, of data_type; null for p_step.
 * @param format_in How the value is shown, in Hemera's format syntax; null for the type's default.
 * @return Whether the value changed (with ImGuiInputTextFlags_EnterReturnsTrue: whether Enter was pressed or a button
 *     clicked).
 */
input_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : mut rawptr,
    p_step : rawptr = null,
    p_step_fast : rawptr = null,
    format_in : string? = null,
    flags_in : ImGuiInputTextFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    /*
     * IM_ASSERT((flags & ImGuiInputTextFlags_EnterReturnsTrue) == 0); // Not supported by InputScalar(). Please open an
     * issue if you this would be useful to you. Otherwise use IsItemDeactivatedAfterEdit()!
     */

    format :: format_in or_else data_type_get_info(data_type).print_fmt

    p_data_default :: if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasRefVal) != 0 {
        cast[rawptr](&g.io.ctx.next_item_data.ref_val)
    }
    else {
        cast[rawptr](&g.io.ctx.data_type_zero_value)
    }

    flags := flags_in
    buf : u8[64]
    if (flags & ImGuiInputTextFlags_DisplayEmptyRefVal) != 0
        && data_type_compare(data_type, p_data, p_data_default) == 0 {
        buf[0] = 0
    }
    else {
        _ = data_type_format_string(buf, data_type, p_data, format)
    }

    /*
     * Disable the MarkItemEdited() call in InputText but keep ImGuiItemStatusFlags_Edited.
     * We call MarkItemEdited() ourselves by comparing the actual data rather than the string.
     */
    g.next_item_data.item_flags_set |= ImGuiItemFlags_NoMarkEdited
    flags |= ImGuiInputTextFlags_AutoSelectAll | ImGuiInputTextFlags_LocalizeDecimalPoint

    has_step_buttons :: p_step != null
    button_size :: if has_step_buttons { get_frame_height(g) } else { 0.0 }
    ret : bool
    if has_step_buttons {
        /*
         * With Step Buttons
         * The only purpose of the group here is to allow the caller to query item data e.g. IsItemActive()
         */
        begin_group(g)
        push_id(g, label)
        set_next_item_width(g, max(cast[f32](1), calc_item_width(g) - (button_size + style.item_inner_spacing.x) * 2))
        // PushID(label) + "" gives us the expected ID from outside point of view
        ret = input_text(g, "", buf, flags)
        imgui_test_engine_item_info(
            g,
            g.last_item_data.id,
            label,
            g.last_item_data.status_flags | ImGuiItemStatusFlags_Inputable
        )
    }
    else {
        // Without Step Buttons
        ret = input_text(g, label, buf, flags)
    }

    // Apply
    value_changed := false
    p_data_when_empty :: if (flags & ImGuiInputTextFlags_ParseEmptyRefVal) != 0 { p_data_default } else { null }
    if (g.last_item_data.item_flags & ImGuiItemFlags_LiveEditOnInputScalar) != 0 {
        // We would be using 'ret' if ImGuiInputTextFlags_EnterReturnsTrue was not involved.
        input_edited :: (g.last_item_data.status_flags & ImGuiItemStatusFlags_EditedInternal) != 0
        if input_edited {
            value_changed = data_type_apply_from_text(
                text_before_zero(buf),
                data_type,
                p_data,
                format,
                p_data_when_empty
            )
        }
    }
    else {
        // g.LastItemData.StatusFlags &= ~ImGuiItemStatusFlags_Edited;
        if g.deactivated_item_data.id == g.last_item_data.id {
            /*
             * g.DeactivatedItemData.HasBeenEditedBefore = false; // Will be set below by MarkItemEdited()
             * if (IsItemDeactivated()) // Should be unnecessary
             */
            value_changed = data_type_apply_from_text(
                text_before_zero(buf),
                data_type,
                p_data,
                format,
                p_data_when_empty
            )
        }
    }
    if (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0 {
        value_changed |= input_scalar_mixed_value_changed(g)
    }

    // Step buttons
    if has_step_buttons {
        backup_frame_padding :: style.frame_padding
        style.frame_padding.x = style.frame_padding.y
        if (flags & ImGuiInputTextFlags_ReadOnly) != 0 {
            begin_disabled(g)
        }
        push_item_flag(g, ImGuiItemFlags_ButtonRepeat, true)
        step :: if g.io.key_ctrl && p_step_fast != null { p_step_fast } else { p_step }
        same_line(g, 0, style.item_inner_spacing.x)
        if button_ex(g, "-", f32.[button_size, button_size]) {
            data_type_apply_op(data_type, '-', p_data, p_data, step)
            value_changed = true
            ret = true
        }
        same_line(g, 0, style.item_inner_spacing.x)
        if button_ex(g, "+", f32.[button_size, button_size]) {
            data_type_apply_op(data_type, '+', p_data, p_data, step)
            value_changed = true
            ret = true
        }
        pop_item_flag(g)
        if (flags & ImGuiInputTextFlags_ReadOnly) != 0 {
            end_disabled(g)
        }

        label_end :: find_rendered_text_end(string_bytes(label))
        if label_end != 0 {
            same_line(g, 0, style.item_inner_spacing.x)
            text_ex(g, label[0..<min(label_end, label.count)])
        }
        style.frame_padding = backup_frame_padding

        pop_id(g)
        end_group(g)
    }

    g.last_item_data.item_flags &= ~ImGuiItemFlags_NoMarkEdited
    if value_changed {
        mark_item_edited(g, g.last_item_data.id)
    }

    if (flags & ImGuiInputTextFlags_EnterReturnsTrue) != 0 {
        return ret
    }
    return value_changed
}

/**
 * @param p_data_in components values of data_type, one after another.
 * @param p_step As input_scalar's, for each.
 * @param p_step_fast As input_scalar's, for each.
 * @param format As input_scalar's.
 * @return Whether any value changed.
 */
input_scalar_n :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data_in : mut rawptr,
    components : i32,
    p_step : rawptr = null,
    p_step_fast : rawptr = null,
    format : string? = null,
    flags : ImGuiInputTextFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    p_data := p_data_in
    value_changed := false
    begin_group(g)
    push_id(g, label)
    push_multi_items_widths(g, components, calc_item_width(g))
    type_size :: data_type_get_info(data_type).size
    for i in 0..<components {
        push_id_int(g, i)
        if i > 0 {
            same_line(g, 0, g.style.item_inner_spacing.x)
        }
        value_changed |= input_scalar(g, "", data_type, p_data, p_step, p_step_fast, format, flags)
        pop_id(g)
        pop_item_width(g)
        p_data = p_data + type_size
    }
    pop_id(g)

    label_end :: find_rendered_text_end(string_bytes(label))
    if label_end != 0 {
        same_line(g, 0.0, g.style.item_inner_spacing.x)
        text_ex(g, label[0..<min(label_end, label.count)])
    }

    end_group(g)
    return value_changed
}

/**
 * @param step_in What the - and + buttons step the value by; 0 for no buttons.
 * @param step_fast_in What they step it by with Ctrl held; 0 for step_in.
 * @param format How it's shown, in Hemera's format syntax: "%{.3}" for three decimals.
 */
input_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32],
    step_in : f32 = 0.0,
    step_fast_in : f32 = 0.0,
    format : string = "%{.3}",
    flags : ImGuiInputTextFlags = 0
) -> bool {
    step := step_in
    step_fast := step_fast_in
    return input_scalar(
        g,
        label,
        .Float,
        v,
        if step > 0.0 { cast[rawptr](&step) } else { null },
        if step_fast > 0.0 { cast[rawptr](&step_fast) } else { null },
        format,
        flags
    )
}

input_float2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[2]],
    format : string = "%{.3}",
    flags : ImGuiInputTextFlags = 0
) -> bool {
    return input_scalar_n(g, label, .Float, v, 2, null, null, format, flags)
}

input_float3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[3]],
    format : string = "%{.3}",
    flags : ImGuiInputTextFlags = 0
) -> bool {
    return input_scalar_n(g, label, .Float, v, 3, null, null, format, flags)
}

input_float4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[4]],
    format : string = "%{.3}",
    flags : ImGuiInputTextFlags = 0
) -> bool {
    return input_scalar_n(g, label, .Float, v, 4, null, null, format, flags)
}

/**
 * @param step_in What the - and + buttons step the value by; 0 for no buttons.
 * @param step_fast_in What they step it by with Ctrl held; 0 for step_in.
 */
input_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32],
    step_in : i32 = 1,
    step_fast_in : i32 = 100,
    flags : ImGuiInputTextFlags = 0
) -> bool {
    /*
     * Hexadecimal input provided as a convenience but the flag name is awkward. Typically you'd use InputText() to
     * parse your own data, if you want to handle prefixes.
     */
    format :: if (flags & ImGuiInputTextFlags_CharsHexadecimal) != 0 { "%{08X}" } else { "%" }
    step := step_in
    step_fast := step_fast_in
    return input_scalar(
        g,
        label,
        .S32,
        v,
        if step > 0 { cast[rawptr](&step) } else { null },
        if step_fast > 0 { cast[rawptr](&step_fast) } else { null },
        format,
        flags
    )
}

input_int2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[2]],
    flags : ImGuiInputTextFlags = 0
) -> bool {
    return input_scalar_n(g, label, .S32, v, 2, null, null, "%", flags)
}

input_int3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[3]],
    flags : ImGuiInputTextFlags = 0
) -> bool {
    return input_scalar_n(g, label, .S32, v, 3, null, null, "%", flags)
}

input_int4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[4]],
    flags : ImGuiInputTextFlags = 0
) -> bool {
    return input_scalar_n(g, label, .S32, v, 4, null, null, "%", flags)
}

/**
 * @param step_in What the - and + buttons step the value by; 0 for no buttons.
 * @param step_fast_in What they step it by with Ctrl held; 0 for step_in.
 * @param format How it's shown, in Hemera's format syntax: "%{.6}" for six decimals.
 */
input_double :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f64],
    step_in : f64 = 0.0,
    step_fast_in : f64 = 0.0,
    format : string = "%{.6}",
    flags : ImGuiInputTextFlags = 0
) -> bool {
    step := step_in
    step_fast := step_fast_in
    return input_scalar(
        g,
        label,
        .Double,
        v,
        if step > 0.0 { cast[rawptr](&step) } else { null },
        if step_fast > 0.0 { cast[rawptr](&step_fast) } else { null },
        format,
        flags
    )
}
