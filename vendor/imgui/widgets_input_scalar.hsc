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

// We don't use strchr() because our strings are usually very short and often start with '%'
im_parse_format_find_start :: fn(format : string) -> string {
    not_ported("ImParseFormatFindStart isn't ported")
}

im_parse_format_find_end :: fn(format : string) -> string {
    not_ported("ImParseFormatFindEnd isn't ported")
}

/*
 * Extract the format out of a format string with leading or trailing decorations
 * fmt = "blah blah"  -> return ""
 * fmt = "%.3f"       -> return fmt
 * fmt = "hello %.3f" -> return fmt + 6
 * fmt = "%.3f hello" -> return buf written with "%.3f"
 */
im_parse_format_trim_decorations :: fn(format : string, buf : u8[]) -> string {
    not_ported("ImParseFormatTrimDecorations isn't ported")
}

/*
 * Sanitize format
 * - Zero terminate so extra characters after format (e.g. "%f123") don't confuse atof/atoi
 * - stb_sprintf.h supports several new modifiers which format numbers in a way that also makes them incompatible
 *   atof/atoi.
 */
im_parse_format_sanitize_for_printing :: fn(fmt_in : string, fmt_out : u8[]) {
    not_ported("ImParseFormatSanitizeForPrinting isn't ported")
}

/*
 * - For scanning we need to remove all width and precision fields and flags "%+3.7f" -> "%f". BUT don't strip types
 *   like "%I64d" which includes digits. ! "%07I64d" -> "%I64d"
 */
im_parse_format_sanitize_for_scanning :: fn(fmt_in : string, fmt_out : u8[]) -> string {
    not_ported("ImParseFormatSanitizeForScanning isn't ported")
}

im_atoi :: fn[TYPE](src : string, output : ptr[mut TYPE]) -> string {
    not_ported("ImAtoi isn't ported")
}

/*
 * Parse display precision back from the display format string
 * FIXME: This is still used by some navigation code path to infer a minimum tweak step, but we should aim to rework
 * widgets so it isn't needed.
 */
im_parse_format_precision :: fn(format : string, default_value : i32) -> i32 {
    not_ported("ImParseFormatPrecision isn't ported")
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
