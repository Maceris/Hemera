package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: SliderScalar, SliderFloat, SliderInt, etc.
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_SLIDER_PORTED :: false

// [SECTION] Widgets: SliderScalar, SliderFloat, SliderInt, etc.

scale_ratio_from_value_t :: fn[TYPE, SIGNEDTYPE, FLOATTYPE](
    data_type : ImGuiDataType,
    v : TYPE,
    v_min : TYPE,
    v_max : TYPE,
    logarithmic_zero_epsilon : f32,
    zero_deadzone_halfsize : f32
) -> f32 {
    not_ported("ScaleRatioFromValueT isn't ported")
}

scale_value_from_ratio_t :: fn[TYPE, SIGNEDTYPE, FLOATTYPE](
    data_type : ImGuiDataType,
    t : f32,
    v_min : TYPE,
    v_max : TYPE,
    logarithmic_zero_epsilon : f32,
    zero_deadzone_halfsize : f32
) -> TYPE {
    not_ported("ScaleValueFromRatioT isn't ported")
}

slider_behavior_t :: fn[TYPE, SIGNEDTYPE, FLOATTYPE](
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    data_type : ImGuiDataType,
    v : ptr[mut TYPE],
    v_min : TYPE,
    v_max : TYPE,
    format : string,
    flags : ImGuiSliderFlags,
    out_grab_bb : ptr[mut ImRect]
) -> bool {
    not_ported("SliderBehaviorT isn't ported")
}

/*
 * For 32-bit and larger types, slider bounds are limited to half the natural type range.
 * So e.g. an integer Slider between INT_MAX-10 and INT_MAX will fail, but an integer Slider between INT_MAX/2-10 and
 * INT_MAX/2 will be ok. It would be possible to lift that limitation with some work but it doesn't seem to be worth it
 * for sliders.
 */
slider_behavior :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    data_type : ImGuiDataType,
    p_v : rawptr,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags,
    out_grab_bb : ptr[mut ImRect]
) -> bool {
    not_ported("SliderBehavior isn't ported")
}

/*
 * Note: p_data, p_min and p_max are _pointers_ to a memory address holding the data. For a slider, they are all
 * required. Read code of e.g. SliderFloat(), SliderInt() etc. or examples in 'Demo->Widgets->Data Types' to understand
 * how to use this function directly.
 */
slider_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : rawptr,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderScalar isn't ported")
}

// Add multiple sliders on 1 line for compact edition of multiple components
slider_scalar_n :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    v : rawptr,
    components : i32,
    v_min : rawptr,
    v_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderScalarN isn't ported")
}

slider_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32],
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderFloat isn't ported")
}

slider_float2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[2]],
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderFloat2 isn't ported")
}

slider_float3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[3]],
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderFloat3 isn't ported")
}

slider_float4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[4]],
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderFloat4 isn't ported")
}

slider_angle :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v_rad : ptr[mut f32],
    v_degrees_min : f32,
    v_degrees_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderAngle isn't ported")
}

slider_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32],
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderInt isn't ported")
}

slider_int2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[2]],
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderInt2 isn't ported")
}

slider_int3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[3]],
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderInt3 isn't ported")
}

slider_int4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[4]],
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("SliderInt4 isn't ported")
}

v_slider_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size : ImVec2,
    data_type : ImGuiDataType,
    p_data : rawptr,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("VSliderScalar isn't ported")
}

v_slider_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size : ImVec2,
    v : ptr[mut f32],
    v_min : f32,
    v_max : f32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("VSliderFloat isn't ported")
}

v_slider_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size : ImVec2,
    v : ptr[mut i32],
    v_min : i32,
    v_max : i32,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    not_ported("VSliderInt isn't ported")
}
