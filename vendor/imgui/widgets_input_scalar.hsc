package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: InputScalar, InputFloat, InputInt, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_INPUT_SCALAR_PORTED :: false

// [SECTION] Widgets: InputScalar, InputFloat, InputInt, etc.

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
temp_input_text :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    label : string,
    buf : u8[],
    flags : ImGuiInputTextFlags,
    callback : ImGuiInputTextCallback,
    user_data : rawptr
) -> bool {
    not_ported("TempInputText isn't ported")
}

/*
 * Note that Drag/Slider functions are only forwarding the min/max values clamping values if the
 * ImGuiSliderFlags_AlwaysClamp flag is set! This is intended: this way we allow Ctrl+Click manual input to set a value
 * out of bounds, for maximum flexibility. However this may not be ideal for all uses, as some user code may break on
 * out of bound values.
 */
temp_input_scalar :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    label : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    format : string,
    p_clamp_min : rawptr,
    p_clamp_max : rawptr
) -> bool {
    not_ported("TempInputScalar isn't ported")
}

set_next_item_ref_val :: fn(g : ptr[mut ImGuiContext], data_type : ImGuiDataType, p_data : rawptr) {
    not_ported("SetNextItemRefVal isn't ported")
}

/*
 * Note: p_data, p_step, p_step_fast are _pointers_ to a memory address holding the data. For an Input widget, p_step
 * and p_step_fast are optional. Read code of e.g. InputFloat(), InputInt() etc. or examples in 'Demo->Widgets->Data
 * Types' to understand how to use this function directly.
 */
input_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    p_step : rawptr,
    p_step_fast : rawptr,
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputScalar isn't ported")
}

input_scalar_n :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    components : i32,
    p_step : rawptr,
    p_step_fast : rawptr,
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputScalarN isn't ported")
}

input_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32],
    step : f32,
    step_fast : f32,
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputFloat isn't ported")
}

input_float2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[2]],
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputFloat2 isn't ported")
}

input_float3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[3]],
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputFloat3 isn't ported")
}

input_float4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[4]],
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputFloat4 isn't ported")
}

input_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32],
    step : i32,
    step_fast : i32,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputInt isn't ported")
}

input_int2 :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut i32[2]], flags : ImGuiInputTextFlags) -> bool {
    not_ported("InputInt2 isn't ported")
}

input_int3 :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut i32[3]], flags : ImGuiInputTextFlags) -> bool {
    not_ported("InputInt3 isn't ported")
}

input_int4 :: fn(g : ptr[mut ImGuiContext], label : string, v : ptr[mut i32[4]], flags : ImGuiInputTextFlags) -> bool {
    not_ported("InputInt4 isn't ported")
}

input_double :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f64],
    step : f64,
    step_fast : f64,
    format : string,
    flags : ImGuiInputTextFlags
) -> bool {
    not_ported("InputDouble isn't ported")
}
