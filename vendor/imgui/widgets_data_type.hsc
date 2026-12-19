package imgui

import intrinsics from "base:intrinsics"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Data Type and Data Formatting Helpers [Internal], and the data limits at the top of
 * imgui_widgets.cpp that its widgets point at.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_DATA_TYPE_PORTED :: true

// Data (imgui_widgets.cpp's, before its first section)

/**
 * Multiplier for the default value of io.mouse_drag_threshold to make drag_float/drag_int react faster to mouse
 * drags.
 */
DRAG_MOUSE_THRESHOLD_FACTOR : f32 : 0.50

// Those MIN/MAX values are not define because we need to point to them
IM_S8_MIN  : i8  : -128
IM_S8_MAX  : i8  : 127
IM_U8_MIN  : u8  : 0
IM_U8_MAX  : u8  : 0xFF
IM_S16_MIN : i16 : -32768
IM_S16_MAX : i16 : 32767
IM_U16_MIN : u16 : 0
IM_U16_MAX : u16 : 0xFFFF
/** (-2147483647 - 1), (0x80000000) */
IM_S32_MIN : i32 : INT_MIN
/** (2147483647), (0x7FFFFFFF) */
IM_S32_MAX : i32 : INT_MAX
IM_U32_MIN : u32 : 0
/** (0xFFFFFFFF) */
IM_U32_MAX : u32 : UINT_MAX
/** (-9223372036854775807ll - 1ll) */
IM_S64_MIN : i64 : -0x7FFF_FFFF_FFFF_FFFF - 1
/** (9223372036854775807ll) */
IM_S64_MAX : i64 : 0x7FFF_FFFF_FFFF_FFFF
IM_U64_MIN : u64 : 0
/** (0xFFFFFFFFFFFFFFFFull) */
IM_U64_MAX : u64 : 0xFFFF_FFFF_FFFF_FFFF

/** C's DBL_MAX, which DragBehavior's unbounded doubles use. */
DBL_MAX : f64 : 1.7976931348623157e308

/**
 * The SIGNEDTYPE upstream's DragBehavior and SliderBehavior give their templates for a TYPE: what a step is added in.
 * The port's own, so the templates' other parameters are derived from TYPE.
 *
 * @param T i32, u32, i64, u64, f32 or f64.
 * @return i32 for i32 and u32, i64 for i64 and u64, T itself for a float.
 */
scalar_signed_type_of :: fn(T : type) -> type {
    if T == u32 {
        return i32
    }
    if T == u64 {
        return i64
    }
    return T
}

/**
 * The FLOATTYPE upstream's DragBehavior and SliderBehavior give their templates for a TYPE: what a ratio is worked in.
 * The port's own.
 *
 * @param T i32, u32, i64, u64, f32 or f64.
 * @return f64 for the 64-bit types, f32 for the rest.
 */
scalar_float_type_of :: fn(T : type) -> type {
    if T == i64 || T == u64 || T == f64 {
        return f64
    }
    return f32
}

// [SECTION] Data Type and Data Formatting Helpers [Internal]

GDefaultRgbaColorMarkers :: u32.[
    im_col32(240, 20, 20, 255),
    im_col32(20, 240, 20, 255),
    im_col32(20, 20, 240, 255),
    im_col32(140, 140, 140, 255)
]

/*
 * Upstream's formats are printf's, "%d", "%.3f", "%lld"; these are Hemera's (README, Writing the Code), where a value's
 * own type says how it's written: "%" for each integer, "%{.3}" for a float, and "%{.6}" for a double, as "%f" writes
 * six decimals. The scan formats are read by data_type_apply_from_text's own scanning, where "%" reads a number.
 */
GDataTypeInfo :: ImGuiDataTypeInfo.[
    ImGuiDataTypeInfo.{size_of(i8), "S8", "%", "%"}, // ImGuiDataType_S8
    ImGuiDataTypeInfo.{size_of(u8), "U8", "%", "%"},
    ImGuiDataTypeInfo.{size_of(i16), "S16", "%", "%"}, // ImGuiDataType_S16
    ImGuiDataTypeInfo.{size_of(u16), "U16", "%", "%"},
    ImGuiDataTypeInfo.{size_of(i32), "S32", "%", "%"}, // ImGuiDataType_S32
    ImGuiDataTypeInfo.{size_of(u32), "U32", "%", "%"},
    ImGuiDataTypeInfo.{size_of(i64), "S64", "%", "%"}, // ImGuiDataType_S64
    ImGuiDataTypeInfo.{size_of(u64), "U64", "%", "%"},
    // ImGuiDataType_Float (float are promoted to double in va_arg)
    ImGuiDataTypeInfo.{size_of(f32), "float", "%{.3}", "%"},
    /*
     * Upstream's "%f" has no precision for ImParseFormatPrecision, so a double's default format counts as 3 decimals
     * there (the drag's keyboard step, the logarithmic sliders' zero epsilon), and as 6 here.
     */
    ImGuiDataTypeInfo.{size_of(f64), "double", "%{.6}", "%"}, // ImGuiDataType_Double
    ImGuiDataTypeInfo.{size_of(bool), "bool", "%", "%"}, // ImGuiDataType_Bool
    ImGuiDataTypeInfo.{0, "char*", "%", "%"} // ImGuiDataType_String
]
#assert GDataTypeInfo.count == ImGuiDataType_COUNT

/**
 * DataTypeGetInfo: a data type's size, name and default formats.
 *
 * @param data_type One of the ImGuiDataType_COUNT public types, S8 to String; the private Pointer and ID assert.
 * @return Its entry, by value: upstream gives a pointer into its table, which a constant can't hand out here.
 */
data_type_get_info :: fn(data_type : ImGuiDataType) -> ImGuiDataTypeInfo {
    index :: cast[usize](data_type)
    assert(index < ImGuiDataType_COUNT, "DataTypeGetInfo: not one of the public data types")
    // Bounds: the assert above doesn't prove the index for the checks
    return GDataTypeInfo[min(index, ImGuiDataType_COUNT - 1)]
}

/**
 * DataTypeFormatString: a value of a data type written with a format.
 *
 * @param buf Where the text is written, cut to buf.count - 1 bytes and zero-terminated; upstream's buffer and size.
 * @param data_type S8 to Double; anything else asserts and writes nothing.
 * @param p_data The value, of data_type.
 * @param format A format in Hemera's syntax with one placeholder for the value, or none to show only its text.
 * @return The bytes written, before the terminator.
 */
data_type_format_string :: fn(buf : mut u8[], data_type : ImGuiDataType, p_data : rawptr, format : string) -> i32 {
    if buf.count == 0 {
        return 0
    }
    text := text_buffer.make(buf[0..<buf.count - 1])
    /*
     * Upstream: signedness doesn't matter when pushing integer arguments, as printf's "%d" and "%u" read them. Here a
     * value's own type says how it's written, so each is passed as its type.
     */
    if data_type == .S32 {
        text_buffer.append_format(&text, format, cast[ptr[i32]](p_data)^)
    }
    else if data_type == .U32 {
        text_buffer.append_format(&text, format, cast[ptr[u32]](p_data)^)
    }
    else if data_type == .S64 {
        text_buffer.append_format(&text, format, cast[ptr[i64]](p_data)^)
    }
    else if data_type == .U64 {
        text_buffer.append_format(&text, format, cast[ptr[u64]](p_data)^)
    }
    else if data_type == .Float {
        text_buffer.append_format(&text, format, cast[ptr[f32]](p_data)^)
    }
    else if data_type == .Double {
        text_buffer.append_format(&text, format, cast[ptr[f64]](p_data)^)
    }
    else if data_type == .S8 {
        text_buffer.append_format(&text, format, cast[ptr[i8]](p_data)^)
    }
    else if data_type == .U8 {
        text_buffer.append_format(&text, format, cast[ptr[u8]](p_data)^)
    }
    else if data_type == .S16 {
        text_buffer.append_format(&text, format, cast[ptr[i16]](p_data)^)
    }
    else if data_type == .U16 {
        text_buffer.append_format(&text, format, cast[ptr[u16]](p_data)^)
    }
    else {
        assert(false, "DataTypeFormatString: not a scalar data type")
    }
    count :: min(text.count, buf.count - 1)
    buf[count] = 0
    return cast[i32](count)
}

/**
 * DataTypeApplyOp: output = arg1 + arg2, or arg1 - arg2, of a data type; integers stop at their type's limits rather
 * than overflowing.
 *
 * @param data_type S8 to Double.
 * @param op '+' or '-'; upstream's int, a byte here so a character literal is one.
 * @param output Where the result goes, of data_type; it may be arg1 or arg2.
 */
data_type_apply_op :: fn(data_type : ImGuiDataType, op : u8, output : mut rawptr, arg1 : rawptr, arg2 : rawptr) {
    assert(op == '+' || op == '-', "DataTypeApplyOp: op is '+' or '-'")
    match data_type {
        case .S8 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_S8_MIN, IM_S8_MAX)
            return void
        }
        case .U8 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_U8_MIN, IM_U8_MAX)
            return void
        }
        case .S16 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_S16_MIN, IM_S16_MAX)
            return void
        }
        case .U16 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_U16_MIN, IM_U16_MAX)
            return void
        }
        case .S32 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_S32_MIN, IM_S32_MAX)
            return void
        }
        case .U32 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_U32_MIN, IM_U32_MAX)
            return void
        }
        case .S64 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_S64_MIN, IM_S64_MAX)
            return void
        }
        case .U64 => {
            data_type_apply_op_t(op, output, arg1, arg2, IM_U64_MIN, IM_U64_MAX)
            return void
        }
        case .Float => {
            if op == '+' {
                cast[ptr[mut f32]](output)^ = cast[ptr[f32]](arg1)^ + cast[ptr[f32]](arg2)^
            }
            if op == '-' {
                cast[ptr[mut f32]](output)^ = cast[ptr[f32]](arg1)^ - cast[ptr[f32]](arg2)^
            }
            return void
        }
        case .Double => {
            if op == '+' {
                cast[ptr[mut f64]](output)^ = cast[ptr[f64]](arg1)^ + cast[ptr[f64]](arg2)^
            }
            if op == '-' {
                cast[ptr[mut f64]](output)^ = cast[ptr[f64]](arg1)^ - cast[ptr[f64]](arg2)^
            }
            return void
        }
        case _ => {}
    }
    assert(false, "DataTypeApplyOp: not a scalar data type")
}

/** One integer case of DataTypeApplyOp's switch, which upstream writes out for each type. The port's own. */
data_type_apply_op_t :: fn[T](op : u8, output : mut rawptr, arg1 : rawptr, arg2 : rawptr, mn : T, mx : T) {
    if op == '+' {
        cast[ptr[mut T]](output)^ = im_add_clamp_overflow(cast[ptr[T]](arg1)^, cast[ptr[T]](arg2)^, mn, mx)
    }
    if op == '-' {
        cast[ptr[mut T]](output)^ = im_sub_clamp_overflow(cast[ptr[T]](arg1)^, cast[ptr[T]](arg2)^, mn, mx)
    }
}

/*
 * User can input math operators (e.g. +100) to edit a numerical values.
 * NB: This is _not_ a full expression evaluator. We should probably add one and replace this dumb mess..
 */
/**
 * DataTypeApplyFromText: a value of a data type read from text a user typed.
 *
 * @param buf The text: blanks, then a number as scanf reads one, with anything after it ignored.
 * @param data_type S8 to Double.
 * @param p_data The value, of data_type: set to what's read, an integer smaller than 32 bits clamped to its type.
 * @param format The format the value is shown with, a placeholder alone: its kind ("%{x}") says how an integer is
 *     read. Floats and doubles are read as decimals whatever it says.
 * @param p_data_when_empty What p_data is set to when buf is only blanks; null to leave it.
 * @return Whether p_data changed.
 */
data_type_apply_from_text :: fn(
    buf : string,
    data_type : ImGuiDataType,
    p_data : mut rawptr,
    format : string,
    p_data_when_empty : rawptr = null
) -> bool {
    // Copy the value in an opaque buffer so we can compare at the end of the function if it changed at all.
    type_info :: data_type_get_info(data_type)
    data_backup : ImGuiDataTypeStorage
    intrinsics.mem_copy(cast[mut rawptr](&data_backup), p_data, type_info.size)

    at : usize = 0
    loop {
        at += 1
    }
    while im_char_is_blank_a(str_char_at(buf, at))
    if str_char_at(buf, at) == 0 {
        if p_data_when_empty != null {
            intrinsics.mem_copy(p_data, p_data_when_empty, type_info.size)
            return !data_type_storage_equals(&data_backup, p_data, type_info.size)
        }
        return false
    }
    text :: buf[min(at, buf.count)..]

    /*
     * Sanitize format
     * - For float/double we have to ignore format with precision (e.g. "%.2f") because sscanf doesn't take them in,
     *   so force them into %f and %lf
     */
    format_sanitized : u8[32]
    scan_format := format
    if data_type == .Float || data_type == .Double {
        scan_format = type_info.scan_fmt
    }
    else {
        scan_format = im_parse_format_sanitize_for_scanning(format, format_sanitized)
        if str_char_at(scan_format, 0) == 0 {
            // Format doesn't want us to show the number currently, but we still need to parse the resulting input
            scan_format = type_info.scan_fmt
        }
    }

    // Small types need a 32-bit buffer to receive the result from scanf()
    v32 : i32 = 0
    target :: if type_info.size >= 4 { p_data } else { cast[mut rawptr](&v32) }
    if !data_type_scan(text, scan_format, if type_info.size >= 4 { data_type } else { ImGuiDataType.S32 }, target) {
        return false
    }
    if type_info.size < 4 {
        if data_type == .S8 {
            cast[ptr[mut i8]](p_data)^ = cast[i8](clamp(v32, cast[i32](IM_S8_MIN), cast[i32](IM_S8_MAX)))
        }
        else if data_type == .U8 {
            cast[ptr[mut u8]](p_data)^ = cast[u8](clamp(v32, cast[i32](IM_U8_MIN), cast[i32](IM_U8_MAX)))
        }
        else if data_type == .S16 {
            cast[ptr[mut i16]](p_data)^ = cast[i16](clamp(v32, cast[i32](IM_S16_MIN), cast[i32](IM_S16_MAX)))
        }
        else if data_type == .U16 {
            cast[ptr[mut u16]](p_data)^ = cast[u16](clamp(v32, cast[i32](IM_U16_MIN), cast[i32](IM_U16_MAX)))
        }
        else {
            assert(false, "DataTypeApplyFromText: not a scalar data type")
        }
    }

    return !data_type_storage_equals(&data_backup, p_data, type_info.size)
}

/** Whether size bytes at p_data are the backup's: upstream's memcmp. The port's own. */
data_type_storage_equals :: fn(backup : ptr[ImGuiDataTypeStorage], p_data : rawptr, size : usize) -> bool {
    bytes :: cast[ptr[u8[8]]](p_data)
    for i in 0..<min(size, cast[usize](8)) {
        if backup.data[i] != bytes^[i] {
            return false
        }
    }
    return true
}

/**
 * What upstream's sscanf does for DataTypeApplyFromText: a number read from the start of a text, as scanf's "%d",
 * "%u", "%x", "%f" and "%lf" read one. The port's own.
 *
 * @param text The text, from its first character that isn't blank.
 * @param scan_format "%", or "%{x}" (or "%{X}", "%{b}", "%{o}", "%{d}") for an integer in that base.
 * @param data_type S32 to Double: what's written to target. An integer wraps to its type, as scanf's does.
 * @param target The value, of data_type.
 * @return Whether a number was read; target is left alone when not.
 */
data_type_scan :: fn(text : string, scan_format : string, data_type : ImGuiDataType, target : mut rawptr) -> bool {
    if data_type == .Float || data_type == .Double {
        // The longest start of text that reads as a float: a sign, digits with a point, and an exponent
        at : usize = 0
        if str_char_at(text, at) == '+' || str_char_at(text, at) == '-' {
            at += 1
        }
        digits : usize = 0
        loop {
            at += 1
            digits += 1
        }
        while is_ascii_digit(str_char_at(text, at))
        if str_char_at(text, at) == '.' {
            at += 1
            loop {
                at += 1
                digits += 1
            }
            while is_ascii_digit(str_char_at(text, at))
        }
        if digits == 0 {
            // scanf's "%f" and atof also read "inf" and "nan", either case, which a value that's either writes
            word :: text[min(at, text.count)..]
            if im_strnicmp(word, "inf", 3) != 0 && im_strnicmp(word, "nan", 3) != 0 {
                return false
            }
            at += 3
        }
        else if str_char_at(text, at) == 'e' || str_char_at(text, at) == 'E' {
            exponent_at := at + 1
            if str_char_at(text, exponent_at) == '+' || str_char_at(text, exponent_at) == '-' {
                exponent_at += 1
            }
            if is_ascii_digit(str_char_at(text, exponent_at)) {
                at = exponent_at
                loop {
                    at += 1
                }
                while is_ascii_digit(str_char_at(text, at))
            }
        }
        number :: text[0..<min(at, text.count)]
        if data_type == .Float {
            cast[ptr[mut f32]](target)^ = math.parse[f32](number) or_return false
        }
        else {
            cast[ptr[mut f64]](target)^ = math.parse[f64](number) or_return false
        }
        return true
    }

    kind :: format_options_kind(scan_format)
    base : u64 = if kind == 'x' || kind == 'X' { 16 } else if kind == 'b' { 2 } else if kind == 'o' { 8 } else { 10 }
    at : usize = 0
    negative := false
    if str_char_at(text, at) == '+' || str_char_at(text, at) == '-' {
        negative = str_char_at(text, at) == '-'
        at += 1
    }
    // scanf's "%x" takes a "0x" before the digits
    if base == 16
        && str_char_at(text, at) == '0'
        && (str_char_at(text, at + 1) == 'x' || str_char_at(text, at + 1) == 'X')
        && scan_digit_value(str_char_at(text, at + 2)) < 16 {
        at += 2
    }
    if scan_digit_value(str_char_at(text, at)) >= base {
        return false
    }
    value : u64 = 0
    loop {
        value = value * base + scan_digit_value(str_char_at(text, at))
        at += 1
    }
    while scan_digit_value(str_char_at(text, at)) < base
    if negative {
        value = 0 - value
    }
    if data_type == .S32 || data_type == .U32 {
        cast[ptr[mut u32]](target)^ = cast[u32](value & 0xFFFF_FFFF)
    }
    else {
        cast[ptr[mut u64]](target)^ = value
    }
    return true
}

/** Whether c is '0' to '9'. The port's own. */
is_ascii_digit :: fn(c : u8) -> bool {
    return c >= '0' && c <= '9'
}

/** A digit's value in bases up to 16, either case; 99 for anything else. The port's own. */
scan_digit_value :: fn(c : u8) -> u64 {
    if c >= '0' && c <= '9' {
        return cast[u64](c - '0')
    }
    if c >= 'a' && c <= 'f' {
        return cast[u64](c - 'a') + 10
    }
    if c >= 'A' && c <= 'F' {
        return cast[u64](c - 'A') + 10
    }
    return 99
}

/** DataTypeCompareT: -1, 0 or +1 as lhs is below, at or above rhs. */
data_type_compare_t :: fn[T](lhs : ptr[T], rhs : ptr[T]) -> i32 {
    if lhs^ < rhs^ {
        return -1
    }
    if lhs^ > rhs^ {
        return +1
    }
    return 0
}

/**
 * DataTypeCompare: -1, 0 or +1 as arg_1 is below, at or above arg_2.
 *
 * @param data_type S8 to Double; anything else asserts and gives 0.
 */
data_type_compare :: fn(data_type : ImGuiDataType, arg_1 : rawptr, arg_2 : rawptr) -> i32 {
    match data_type {
        case .S8 => return data_type_compare_t(cast[ptr[i8]](arg_1), cast[ptr[i8]](arg_2))
        case .U8 => return data_type_compare_t(cast[ptr[u8]](arg_1), cast[ptr[u8]](arg_2))
        case .S16 => return data_type_compare_t(cast[ptr[i16]](arg_1), cast[ptr[i16]](arg_2))
        case .U16 => return data_type_compare_t(cast[ptr[u16]](arg_1), cast[ptr[u16]](arg_2))
        case .S32 => return data_type_compare_t(cast[ptr[i32]](arg_1), cast[ptr[i32]](arg_2))
        case .U32 => return data_type_compare_t(cast[ptr[u32]](arg_1), cast[ptr[u32]](arg_2))
        case .S64 => return data_type_compare_t(cast[ptr[i64]](arg_1), cast[ptr[i64]](arg_2))
        case .U64 => return data_type_compare_t(cast[ptr[u64]](arg_1), cast[ptr[u64]](arg_2))
        case .Float => return data_type_compare_t(cast[ptr[f32]](arg_1), cast[ptr[f32]](arg_2))
        case .Double => return data_type_compare_t(cast[ptr[f64]](arg_1), cast[ptr[f64]](arg_2))
        case _ => {}
    }
    assert(false, "DataTypeCompare: not a scalar data type")
    return 0
}

/**
 * DataTypeClampT: Clamp, both sides are optional, return true if modified
 *
 * @param v_min The lowest v may be; null for no lowest.
 * @param v_max The highest v may be; null for no highest.
 */
data_type_clamp_t :: fn[T](v : ptr[mut T], v_min : ptr[T]?, v_max : ptr[T]?) -> bool {
    match v_min {
        case Some(lowest) => {
            if v^ < lowest^ {
                v^ = lowest^
                return true
            }
        }
        case None => {}
    }
    match v_max {
        case Some(highest) => {
            if v^ > highest^ {
                v^ = highest^
                return true
            }
        }
        case None => {}
    }
    return false
}

/**
 * DataTypeClamp: a value of a data type clamped between optional limits.
 *
 * @param data_type S8 to Double; anything else asserts and gives false.
 * @param p_data The value, of data_type.
 * @param p_min The lowest it may be, of data_type; null for no lowest.
 * @param p_max The highest it may be, of data_type; null for no highest.
 * @return Whether it was changed.
 */
data_type_clamp :: fn(data_type : ImGuiDataType, p_data : mut rawptr, p_min : rawptr, p_max : rawptr) -> bool {
    match data_type {
        case .S8 => return data_type_clamp_t(
            cast[ptr[mut i8]](p_data),
            optional_ptr[i8](p_min),
            optional_ptr[i8](p_max)
        )
        case .U8 => return data_type_clamp_t(
            cast[ptr[mut u8]](p_data),
            optional_ptr[u8](p_min),
            optional_ptr[u8](p_max)
        )
        case .S16 => return data_type_clamp_t(
            cast[ptr[mut i16]](p_data),
            optional_ptr[i16](p_min),
            optional_ptr[i16](p_max)
        )
        case .U16 => return data_type_clamp_t(
            cast[ptr[mut u16]](p_data),
            optional_ptr[u16](p_min),
            optional_ptr[u16](p_max)
        )
        case .S32 => return data_type_clamp_t(
            cast[ptr[mut i32]](p_data),
            optional_ptr[i32](p_min),
            optional_ptr[i32](p_max)
        )
        case .U32 => return data_type_clamp_t(
            cast[ptr[mut u32]](p_data),
            optional_ptr[u32](p_min),
            optional_ptr[u32](p_max)
        )
        case .S64 => return data_type_clamp_t(
            cast[ptr[mut i64]](p_data),
            optional_ptr[i64](p_min),
            optional_ptr[i64](p_max)
        )
        case .U64 => return data_type_clamp_t(
            cast[ptr[mut u64]](p_data),
            optional_ptr[u64](p_min),
            optional_ptr[u64](p_max)
        )
        case .Float => return data_type_clamp_t(
            cast[ptr[mut f32]](p_data),
            optional_ptr[f32](p_min),
            optional_ptr[f32](p_max)
        )
        case .Double => return data_type_clamp_t(
            cast[ptr[mut f64]](p_data),
            optional_ptr[f64](p_min),
            optional_ptr[f64](p_max)
        )
        case _ => {}
    }
    assert(false, "DataTypeClamp: not a scalar data type")
    return false
}

/** A raw pointer that may be null as a typed one, none for null: upstream's cast of a void*. The port's own. */
optional_ptr :: fn[T](p : rawptr) -> ptr[T]? {
    if p == null {
        return null
    }
    return cast[ptr[T]](p)
}

/**
 * DataTypeIsZero: whether a value of a data type is 0.
 *
 * @param data_type S8 to Double.
 */
data_type_is_zero :: fn(g : ptr[mut ImGuiContext], data_type : ImGuiDataType, p_data : rawptr) -> bool {
    return data_type_compare(data_type, p_data, cast[rawptr](&g.data_type_zero_value)) == 0
}

/**
 * GetMinimumStepAtDecimalPrecision: the step of a value's last decimal shown.
 *
 * @param decimal_precision How many decimals are shown; below 0 for a format whose precision isn't known.
 * @return 10 to the -decimal_precision; FLT_MIN below 0.
 */
get_minimum_step_at_decimal_precision :: fn(decimal_precision : i32) -> f32 {
    min_steps :: f32.[1.0, 0.1, 0.01, 0.001, 0.0001, 0.00001, 0.000001, 0.0000001, 0.00000001, 0.000000001]
    if decimal_precision < 0 {
        return FLT_MIN
    }
    return if cast[usize](decimal_precision) < min_steps.count {
        min_steps[cast[usize](decimal_precision)]
    }
    else {
        math.power(cast[f32](10.0), cast[f32](-decimal_precision))
    }
}

/**
 * RoundScalarWithFormatT: a float or double rounded to what a format shows of it.
 *
 * @param format A format with text around its placeholder or not.
 * @param data_type Float or Double, as TYPE is.
 * @param v The value.
 * @return v written with the format's placeholder and read back; v itself when the format shows no value.
 */
round_scalar_with_format_t :: fn[TYPE](format : string, data_type : ImGuiDataType, v : TYPE) -> TYPE {
    assert(data_type == .Float || data_type == .Double, "RoundScalarWithFormatT: for floats and doubles")
    fmt_start :: im_parse_format_find_start(format)
    // Don't apply if the value is not visible in the format string
    if str_char_at(fmt_start, 0) != '%' || str_char_at(fmt_start, 1) == '%' {
        return v
    }

    /*
     * Sanitize format
     * Upstream: printf pads only with spaces or zeros, which ImAtof reads past; Hemera's fill (as in "%{*>8.2}")
     * wouldn't read back, so the value is written with the placeholder's precision and kind alone (".2", ".3e", "g"),
     * which are all the rounding depends on. The precision is after the options' last '.', since a fill can be one.
     */
    options :: format_options(
        fmt_start[0..<fmt_start.count - min(im_parse_format_find_end(fmt_start).count, fmt_start.count)]
    )
    kind :: str_char_at(options, options.count - min(options.count, 1))
    scientific :: kind == 'e' || kind == 'E' || kind == 'g' || kind == 'G'
    dot := options.count
    for c, index in options {
        if c == '.' {
            dot = index
        }
    }
    fmt_buf : u8[16]
    fmt_text := text_buffer.make(fmt_buf)
    if dot < options.count {
        text_buffer.append_format(&fmt_text, "%%{%}", options[dot..])
    }
    else if scientific {
        text_buffer.append_format(&fmt_text, "%%{%}", options[options.count - min(options.count, 1)..])
    }
    else {
        text_buffer.append(&fmt_text, "%")
    }
    fmt :: text_buffer.as_string(&fmt_text)

    // Format value with our rounding, and read back
    v_str : u8[64]
    text := text_buffer.make(v_str)
    text_buffer.append_format(&text, fmt, v)
    written :: text_buffer.as_string(&text)
    p : usize = 0
    loop {
        p += 1
    }
    while str_char_at(written, p) == ' '
    // Upstream's ImAtof: atof reads what it can and gives 0 for nothing
    result : TYPE = 0
    _ = data_type_scan(written[min(p, written.count)..], "%", data_type, cast[mut rawptr](&result))
    return result
}
