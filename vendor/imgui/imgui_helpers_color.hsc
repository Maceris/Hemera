package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (Color functions)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_COLOR_PORTED :: false

// [SECTION] MISC HELPERS/UTILITIES (Color functions)

im_alpha_blend_colors :: fn(col_a : u32, col_b : u32) -> u32 {
    not_ported("ImAlphaBlendColors isn't ported")
}

color_convert_u32_to_float4 :: fn(in_ : u32) -> ImVec4 {
    not_ported("ColorConvertU32ToFloat4 isn't ported")
}

/** ImGui::ColorConvertFloat4ToU32: each channel from 0 to 1, saturated, then rounded. */
color_convert_float4_to_u32 :: fn(c : ImVec4) -> u32 {
    return im_col32(im_f32_to_int8_sat(c.r), im_f32_to_int8_sat(c.g), im_f32_to_int8_sat(c.b), im_f32_to_int8_sat(c.a))
}

/*
 * Convert rgb floats ([0-1],[0-1],[0-1]) to hsv floats ([0-1],[0-1],[0-1]), from Foley & van Dam p592
 * Optimized http://lolengine.net/blog/2013/01/13/fast-rgb-to-hsv
 */
color_convert_rg_bto_hsv :: fn(
    r : f32,
    g : f32,
    b : f32,
    out_h : ptr[mut f32],
    out_s : ptr[mut f32],
    out_v : ptr[mut f32]
) {
    not_ported("ColorConvertRGBtoHSV isn't ported")
}

/*
 * Convert hsv floats ([0-1],[0-1],[0-1]) to rgb floats ([0-1],[0-1],[0-1]), from Foley & van Dam p593
 * also http://en.wikipedia.org/wiki/HSL_and_HSV
 */
color_convert_hs_vto_rgb :: fn(
    h : f32,
    s : f32,
    v : f32,
    out_r : ptr[mut f32],
    out_g : ptr[mut f32],
    out_b : ptr[mut f32]
) {
    not_ported("ColorConvertHSVtoRGB isn't ported")
}
