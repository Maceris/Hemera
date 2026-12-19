package imgui

import math from "std:math"
import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Data Type and Data Formatting Helpers, upstream's behavior as the expectation: each data
 * type's formatting, arithmetic that stops at the type's limits, clamping, comparing, and reading typed text back.
 */

/** A value of a data type written with a format, into buf: the text, a view of buf. */
formatted :: fn[T](buf : mut u8[], data_type : ImGuiDataType, value : T, format : string) -> string {
    v := value
    count :: data_type_format_string(buf, data_type, &v, format)
    return string_of_bytes(buf[0..<min(cast[usize](count), buf.count)])
}

formats_each_data_type_as_its_own_type #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    buf : u8[64]
    testing.expect_eq(t, formatted(buf, .S8, IM_S8_MIN, "%"), "-128", "S8's least")
    testing.expect_eq(t, formatted(buf, .U8, IM_U8_MAX, "%"), "255", "U8's most")
    testing.expect_eq(t, formatted(buf, .S16, IM_S16_MIN, "%"), "-32768", "S16's least")
    testing.expect_eq(t, formatted(buf, .U16, IM_U16_MAX, "%"), "65535", "U16's most")
    testing.expect_eq(t, formatted(buf, .S32, cast[i32](-5), "%"), "-5", "S32 signed")
    testing.expect_eq(t, formatted(buf, .U32, IM_U32_MAX, "%"), "4294967295", "U32 unsigned")
    testing.expect_eq(t, formatted(buf, .S64, IM_S64_MIN, "%"), "-9223372036854775808", "S64's least")
    testing.expect_eq(t, formatted(buf, .U64, IM_U64_MAX, "%"), "18446744073709551615", "U64's most")
    testing.expect_eq(t, formatted(buf, .Float, cast[f32](1.5), "%{.3}"), "1.500", "a float's default format")
    testing.expect_eq(t, formatted(buf, .Double, cast[f64](0.25), "%{.6}"), "0.250000", "a double's")
    testing.expect_eq(t, formatted(buf, .S32, cast[i32](42), "x = % units"), "x = 42 units", "text around the value")
    testing.expect_eq(t, formatted(buf, .U8, cast[u8](255), "%{02X}"), "FF", "a kind")
    testing.expect_eq(t, data_type_get_info(.Float).print_fmt, "%{.3}", "the float's default print format")
    testing.expect_eq(t, data_type_get_info(.S64).size, 8, "S64 is 8 bytes")
    testing.expect_eq(t, data_type_get_info(.U16).name, "U16", "and named")

    // Cut short to the buffer, less its terminator
    value : i32 = 12345
    small : u8[4]
    testing.expect_eq(t, data_type_format_string(small, .S32, &value, "%"), 3, "three of five digits fit")
    testing.expect_eq(t, string_of_bytes(small[0..<3]), "123", "the first three")
    testing.expect_eq(t, small[3], 0, "then the terminator")
    return .Ok
}

/** op applied to two values of a data type. */
applied :: fn[T](data_type : ImGuiDataType, op : u8, a : T, b : T) -> T {
    lhs := a
    rhs := b
    output : T = 0
    data_type_apply_op(data_type, op, &output, &lhs, &rhs)
    return output
}

applies_ops_stopping_at_each_types_limits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(t, applied(.S8, '+', cast[i8](120), cast[i8](10)), IM_S8_MAX, "S8 stops at 127")
    testing.expect_eq(t, applied(.S8, '-', cast[i8](-120), cast[i8](10)), IM_S8_MIN, "and -128")
    testing.expect_eq(t, applied(.S8, '+', cast[i8](-120), cast[i8](-10)), IM_S8_MIN, "adding a negative too")
    testing.expect_eq(t, applied(.U8, '+', cast[u8](250), cast[u8](10)), IM_U8_MAX, "U8 at 255")
    testing.expect_eq(t, applied(.U8, '-', cast[u8](5), cast[u8](10)), IM_U8_MIN, "and 0")
    testing.expect_eq(t, applied(.S16, '+', cast[i16](32000), cast[i16](1000)), IM_S16_MAX, "S16")
    testing.expect_eq(t, applied(.U16, '-', cast[u16](1), cast[u16](2)), IM_U16_MIN, "U16")
    testing.expect_eq(t, applied(.S32, '+', IM_S32_MAX, cast[i32](1)), IM_S32_MAX, "S32")
    testing.expect_eq(t, applied(.S32, '-', IM_S32_MIN, cast[i32](1)), IM_S32_MIN, "S32's least")
    testing.expect_eq(t, applied(.U32, '+', IM_U32_MAX, cast[u32](1)), IM_U32_MAX, "U32")
    testing.expect_eq(t, applied(.S64, '-', IM_S64_MIN, cast[i64](5)), IM_S64_MIN, "S64")
    testing.expect_eq(t, applied(.U64, '+', IM_U64_MAX, cast[u64](1)), IM_U64_MAX, "U64")
    testing.expect_eq(t, applied(.U64, '-', cast[u64](3), cast[u64](1)), 2, "within the limits, the difference")
    testing.expect_eq(t, applied(.S32, '+', cast[i32](-7), cast[i32](3)), -4, "and the sum")
    testing.expect_eq(t, applied(.Float, '+', cast[f32](1.5), cast[f32](2)), 3.5, "floats")
    testing.expect_eq(t, applied(.Double, '-', cast[f64](1.5), cast[f64](2)), -0.5, "doubles")
    return .Ok
}

clamps_and_compares_each_data_type #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    low : i32 = 0
    high : i32 = 10
    v : i32 = 5
    testing.expect(t, !data_type_clamp(.S32, &v, &low, &high), "5 is within 0..10")
    v = -1
    testing.expect(t, data_type_clamp(.S32, &v, &low, &high) && v == 0, "-1 to 0")
    v = 11
    testing.expect(t, data_type_clamp(.S32, &v, &low, &high) && v == 10, "11 to 10")
    v = -100
    testing.expect(t, !data_type_clamp(.S32, &v, null, &high) && v == -100, "no least, so not clamped below")

    byte : u8 = 200
    byte_max : u8 = 100
    testing.expect(t, data_type_clamp(.U8, &byte, null, &byte_max) && byte == 100, "U8 to its most")

    f : f32 = 2.5
    f_low : f32 = 0
    f_high : f32 = 1
    testing.expect(t, data_type_clamp(.Float, &f, &f_low, &f_high) && f == 1, "a float")

    big : u64 = IM_U64_MAX
    small : u64 = 1
    testing.expect_eq(t, data_type_compare(.U64, &big, &small), 1, "U64's most is above 1, unsigned")
    testing.expect_eq(t, data_type_compare(.U64, &small, &big), -1, "and 1 below it")
    s_low : i8 = -1
    s_high : i8 = 1
    testing.expect_eq(t, data_type_compare(.S8, &s_low, &s_high), -1, "S8 signed")
    testing.expect_eq(t, data_type_compare(.S8, &s_low, &s_low), 0, "equal")
    d : f64 = 0.5
    testing.expect_eq(t, data_type_compare(.Double, &d, &d), 0, "doubles")

    g :: new_helpers_context()
    defer free_helpers_context(g)
    zero : f32 = 0
    one : i16 = 1
    testing.expect(t, data_type_is_zero(g, .Float, &zero), "0.0 is zero")
    testing.expect(t, !data_type_is_zero(g, .S16, &one), "1 isn't")
    return .Ok
}

reads_typed_text_into_each_data_type #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    v : i32 = 0
    testing.expect(t, data_type_apply_from_text("  42", .S32, &v, "%"), "changed")
    testing.expect_eq(t, v, 42, "past the blanks")
    testing.expect(t, !data_type_apply_from_text("42", .S32, &v, "%"), "the same value isn't a change")
    testing.expect(t, !data_type_apply_from_text("abc", .S32, &v, "%") && v == 42, "not a number")
    testing.expect(t, data_type_apply_from_text("-7 apples", .S32, &v, "%") && v == -7, "what follows is ignored")
    empty_value : i32 = 9
    testing.expect(t, data_type_apply_from_text("   ", .S32, &v, "%", &empty_value) && v == 9, "empty takes its value")
    testing.expect(t, !data_type_apply_from_text("", .S32, &v, "%"), "or stays without one")

    byte : u8 = 0
    testing.expect(t, data_type_apply_from_text("300", .U8, &byte, "%") && byte == 255, "U8 clamped to 255")
    testing.expect(t, data_type_apply_from_text("-3", .U8, &byte, "%") && byte == 0, "and to 0")
    short : i16 = 0
    testing.expect(t, data_type_apply_from_text("-40000", .S16, &short, "%") && short == IM_S16_MIN, "S16 too")
    testing.expect(t, data_type_apply_from_text("ff", .U8, &byte, "%{02x}") && byte == 255, "hexadecimal by the kind")
    hex : u32 = 0
    testing.expect(t, data_type_apply_from_text("0x1F", .U32, &hex, "%{X}") && hex == 31, "with its 0x")
    wide : i64 = 0
    testing.expect(
        t,
        data_type_apply_from_text("-9223372036854775808", .S64, &wide, "%") && wide == IM_S64_MIN,
        "S64's least"
    )

    f : f32 = 0
    testing.expect(
        t,
        data_type_apply_from_text("3.25xyz", .Float, &f, "%{.1}") && f == 3.25,
        "a float, whatever the precision"
    )
    testing.expect(t, data_type_apply_from_text("1e2", .Float, &f, "%{.3}") && f == 100, "with an exponent")
    d : f64 = 0
    testing.expect(t, data_type_apply_from_text("-.5", .Double, &d, "%") && d == -0.5, "a double")
    testing.expect(t, !data_type_apply_from_text(".", .Double, &d, "%") && d == -0.5, "a point alone isn't one")
    return .Ok
}

rounds_floats_to_what_their_format_shows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_eq(
        t,
        round_scalar_with_format_t("%{.2}", .Float, cast[f32](1.23456)),
        cast[f32](1.23),
        "two decimals"
    )
    testing.expect_eq(t, round_scalar_with_format_t("%{.0} deg", .Float, cast[f32](1.6)), cast[f32](2), "none")
    testing.expect_eq(t, round_scalar_with_format_t("x=%{.1}", .Double, cast[f64](-0.26)), -0.3, "one, a double")
    testing.expect_eq(t, round_scalar_with_format_t("%{>8.1}", .Float, cast[f32](2.26)), cast[f32](2.3), "padded")
    testing.expect_eq(t, round_scalar_with_format_t("%{*>8.2}", .Float, cast[f32](1.254)), cast[f32](1.25), "filled")
    testing.expect_eq(t, round_scalar_with_format_t("%{_^9}", .Float, cast[f32](1.254)), cast[f32](1.254), "unrounded")
    inf :: round_scalar_with_format_t("%{.3}", .Float, cast[f32](1e30) * cast[f32](1e30))
    testing.expect(t, math.is_infinite(inf) && inf > 0, "infinity reads back")
    nan :: round_scalar_with_format_t("%{.3}", .Double, cast[f64](0) / cast[f64](0))
    testing.expect(t, math.is_nan(nan), "and NaN")
    testing.expect_eq(
        t,
        round_scalar_with_format_t("no value", .Float, cast[f32](1.23456)),
        cast[f32](1.23456),
        "no value shown"
    )
    testing.expect_eq(
        t,
        round_scalar_with_format_t("100%%", .Float, cast[f32](1.23456)),
        cast[f32](1.23456),
        "nor a %%"
    )

    testing.expect_eq(t, get_minimum_step_at_decimal_precision(0), 1, "whole numbers step by 1")
    testing.expect_eq(t, get_minimum_step_at_decimal_precision(3), cast[f32](0.001), "three decimals by 0.001")
    testing.expect_eq(t, get_minimum_step_at_decimal_precision(-1), FLT_MIN, "an unknown precision by FLT_MIN")
    expect_near(t, get_minimum_step_at_decimal_precision(12) * 1e12, 1, "past the table, a power of ten")
    return .Ok
}
