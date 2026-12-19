package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: DragScalar, DragFloat, DragInt, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_DRAG_PORTED :: false

// [SECTION] Widgets: DragScalar, DragFloat, DragInt, etc.

drag_behavior_t :: fn[TYPE, SIGNEDTYPE, FLOATTYPE](
    g : ptr[mut ImGuiContext],
    data_type : ImGuiDataType,
    v : ptr[mut TYPE],
    v_speed : f32,
    v_min : TYPE,
    v_max : TYPE,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragBehaviorT isn't ported")
}

shortcuts_for_cancel :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> bool {
    not_ported("ShortcutsForCancel isn't ported")
}

drag_behavior :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    data_type : ImGuiDataType,
    p_v : rawptr,
    v_speed : f32,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragBehavior isn't ported")
}

// Only clamp Ctrl+Click input when ImGuiSliderFlags_ClampOnInput is set (generally via ImGuiSliderFlags_AlwaysClamp)
temp_input_is_clamp_enabled :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiSliderFlags,
    data_type : ImGuiDataType,
    p_min : rawptr,
    p_max : rawptr
) -> bool {
    not_ported("TempInputIsClampEnabled isn't ported")
}

/*
 * Note: p_data, p_min and p_max are _pointers_ to a memory address holding the data. For a Drag widget, p_min and p_max
 * are optional. Read code of e.g. DragFloat(), DragInt() etc. or examples in 'Demo->Widgets->Data Types' to understand
 * how to use this function directly.
 */
drag_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    v_speed : f32,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragScalar isn't ported")
}

drag_scalar_n :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    components : i32,
    v_speed : f32,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragScalarN isn't ported")
}

drag_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32],
    v_speed : f32,
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragFloat isn't ported")
}

drag_float2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[2]],
    v_speed : f32,
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragFloat2 isn't ported")
}

drag_float3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[3]],
    v_speed : f32,
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragFloat3 isn't ported")
}

drag_float4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[4]],
    v_speed : f32,
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragFloat4 isn't ported")
}

// NB: You likely want to specify the ImGuiSliderFlags_AlwaysClamp when using this.
drag_float_range2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v_current_min : ptr[mut f32],
    v_current_max : ptr[mut f32],
    v_speed : f32,
    v_min : f32,
    v_max : f32,
    format : string,
    format_max : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragFloatRange2 isn't ported")
}

// NB: v_speed is float to allow adjusting the drag speed with more precision
drag_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32],
    v_speed : f32,
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragInt isn't ported")
}

drag_int2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[2]],
    v_speed : f32,
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragInt2 isn't ported")
}

drag_int3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[3]],
    v_speed : f32,
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragInt3 isn't ported")
}

drag_int4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[4]],
    v_speed : f32,
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragInt4 isn't ported")
}

// NB: You likely want to specify the ImGuiSliderFlags_AlwaysClamp when using this.
drag_int_range2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v_current_min : ptr[mut i32],
    v_current_max : ptr[mut i32],
    v_speed : f32,
    v_min : i32,
    v_max : i32,
    format : string,
    format_max : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("DragIntRange2 isn't ported")
}
