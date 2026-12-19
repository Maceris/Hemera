package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Data Type and Data Formatting Helpers [Internal]
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_DATA_TYPE_PORTED :: false

// [SECTION] Data Type and Data Formatting Helpers [Internal]

// Upstream's static: static const ImU32 GDefaultRgbaColorMarkers[4] =

// Upstream's static: static const ImGuiDataTypeInfo GDataTypeInfo[] =

data_type_get_info :: fn(data_type : ImGuiDataType) -> ptr[ImGuiDataTypeInfo]? {
    not_ported("DataTypeGetInfo isn't ported")
}

data_type_format_string :: fn(buf : u8[], data_type : ImGuiDataType, p_data : rawptr, format : string) -> i32 {
    not_ported("DataTypeFormatString isn't ported")
}

data_type_apply_op :: fn(data_type : ImGuiDataType, op : i32, output : rawptr, arg1 : rawptr, arg2 : rawptr) {
    not_ported("DataTypeApplyOp isn't ported")
}

/*
 * User can input math operators (e.g. +100) to edit a numerical values.
 * NB: This is _not_ a full expression evaluator. We should probably add one and replace this dumb mess..
 */
data_type_apply_from_text :: fn(
    buf : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    format : string,
    p_data_when_empty : rawptr
) -> bool {
    not_ported("DataTypeApplyFromText isn't ported")
}

data_type_compare_t :: fn[T](lhs : ptr[T], rhs : ptr[T]) -> i32 {
    not_ported("DataTypeCompareT isn't ported")
}

data_type_compare :: fn(data_type : ImGuiDataType, arg_1 : rawptr, arg_2 : rawptr) -> i32 {
    not_ported("DataTypeCompare isn't ported")
}

data_type_clamp_t :: fn[T](v : ptr[mut T], v_min : ptr[T], v_max : ptr[T]) -> bool {
    not_ported("DataTypeClampT isn't ported")
}

data_type_clamp :: fn(data_type : ImGuiDataType, p_data : rawptr, p_min : rawptr, p_max : rawptr) -> bool {
    not_ported("DataTypeClamp isn't ported")
}

data_type_is_zero :: fn(g : ptr[mut ImGuiContext], data_type : ImGuiDataType, p_data : rawptr) -> bool {
    not_ported("DataTypeIsZero isn't ported")
}

get_minimum_step_at_decimal_precision :: fn(decimal_precision : i32) -> f32 {
    not_ported("GetMinimumStepAtDecimalPrecision isn't ported")
}

round_scalar_with_format_t :: fn[TYPE](format : string, data_type : ImGuiDataType, v : TYPE) -> TYPE {
    not_ported("RoundScalarWithFormatT isn't ported")
}
