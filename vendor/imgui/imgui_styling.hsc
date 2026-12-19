package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section STYLING
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_STYLING_PORTED :: false

// [SECTION] STYLING

get_style :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiStyle] {
    not_ported("GetStyle isn't ported")
}

/** GetColorU32: a style colour, faded by the style's alpha. */
get_color_u32 :: fn(g : ptr[ImGuiContext], col : ImGuiCol, alpha_mul : f32 = 1.0) -> u32 {
    c := g.style.colors[cast[usize](col)]
    c.w *= g.style.alpha * alpha_mul
    return color_convert_float4_to_u32(c)
}

get_color_u32_vec4 :: fn(g : ptr[mut ImGuiContext], col : ImVec4) -> u32 {
    not_ported("GetColorU32 isn't ported")
}

get_style_color_vec4 :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol) -> ImVec4 {
    not_ported("GetStyleColorVec4 isn't ported")
}

get_color_u32_u32 :: fn(g : ptr[mut ImGuiContext], col : u32, alpha_mul : f32) -> u32 {
    not_ported("GetColorU32 isn't ported")
}

/*
 * FIXME: This may incur a round-trip (if the end user got their data from a float4) but eventually we aim to store the
 * in-flight colors as ImU32
 */
push_style_color_u32 :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol, col : u32) {
    not_ported("PushStyleColor isn't ported")
}

push_style_color :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol, col : ImVec4) {
    not_ported("PushStyleColor isn't ported")
}

pop_style_color :: fn(g : ptr[mut ImGuiContext], count : i32) {
    not_ported("PopStyleColor isn't ported")
}

// Upstream's static: static const ImGuiCol GWindowDockStyleColors[ImGuiWindowDockStyleCol_COUNT] =

// Upstream's static: static const ImGuiStyleVarInfo GStyleVarsInfo[] =

get_style_var_info :: fn(idx : ImGuiStyleVar) -> ptr[ImGuiStyleVarInfo]? {
    not_ported("GetStyleVarInfo isn't ported")
}

push_style_var_float :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val : f32) {
    not_ported("PushStyleVar isn't ported")
}

push_style_var_x :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val_x : f32) {
    not_ported("PushStyleVarX isn't ported")
}

push_style_var_y :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val_y : f32) {
    not_ported("PushStyleVarY isn't ported")
}

push_style_var :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val : ImVec2) {
    not_ported("PushStyleVar isn't ported")
}

pop_style_var :: fn(g : ptr[mut ImGuiContext], count : i32) {
    not_ported("PopStyleVar isn't ported")
}

get_style_color_name :: fn(idx : ImGuiCol) -> string {
    not_ported("GetStyleColorName isn't ported")
}
