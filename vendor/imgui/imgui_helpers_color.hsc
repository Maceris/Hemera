package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section MISC HELPERS/UTILITIES (Color functions)
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_HELPERS_COLOR_PORTED :: true

/*
 * [SECTION] MISC HELPERS/UTILITIES (Color functions)
 * Note: The Convert functions are early design which are not consistent with other API.
 */

/**
 * ImAlphaBlendColors: col_b over col_a by col_b's alpha, opaque.
 *
 * @return Each of red, green and blue from col_a's toward col_b's by col_b's alpha over 255, truncated; alpha 0xFF.
 */
im_alpha_blend_colors :: fn(col_a : u32, col_b : u32) -> u32 {
    t :: cast[f32]((col_b >> IM_COL32_A_SHIFT) & 0xFF) / 255.0
    r :: im_lerp_int(cast[i32]((col_a >> IM_COL32_R_SHIFT) & 0xFF), cast[i32]((col_b >> IM_COL32_R_SHIFT) & 0xFF), t)
    g :: im_lerp_int(cast[i32]((col_a >> IM_COL32_G_SHIFT) & 0xFF), cast[i32]((col_b >> IM_COL32_G_SHIFT) & 0xFF), t)
    b :: im_lerp_int(cast[i32]((col_a >> IM_COL32_B_SHIFT) & 0xFF), cast[i32]((col_b >> IM_COL32_B_SHIFT) & 0xFF), t)
    return im_col32(cast[u32](r), cast[u32](g), cast[u32](b), 0xFF)
}

/** Upstream's ImLerp(int, int, float): a toward b by t, truncated toward zero. The port's own. */
im_lerp_int :: fn(a : i32, b : i32, t : f32) -> i32 {
    return cast[i32](cast[f32](a) + cast[f32](b - a) * t)
}

/** ImGui::ColorConvertU32ToFloat4: each channel's byte over 255, red first. */
color_convert_u32_to_float4 :: fn(in_ : u32) -> ImVec4 {
    s :: 1.0 / 255.0
    return f32.[
        cast[f32]((in_ >> IM_COL32_R_SHIFT) & 0xFF) * s,
        cast[f32]((in_ >> IM_COL32_G_SHIFT) & 0xFF) * s,
        cast[f32]((in_ >> IM_COL32_B_SHIFT) & 0xFF) * s,
        cast[f32]((in_ >> IM_COL32_A_SHIFT) & 0xFF) * s
    ]
}

/** ImGui::ColorConvertFloat4ToU32: each channel from 0 to 1, saturated, then rounded. */
color_convert_float4_to_u32 :: fn(c : ImVec4) -> u32 {
    return im_col32(im_f32_to_int8_sat(c.r), im_f32_to_int8_sat(c.g), im_f32_to_int8_sat(c.b), im_f32_to_int8_sat(c.a))
}

/*
 * Convert rgb floats ([0-1],[0-1],[0-1]) to hsv floats ([0-1],[0-1],[0-1]), from Foley & van Dam p592
 * Optimized http://lolengine.net/blog/2013/01/13/fast-rgb-to-hsv
 */
/** ImGui::ColorConvertRGBtoHSV; upstream's float& out parameters are pointers. */
color_convert_rgb_to_hsv :: fn(
    r_in : f32,
    g_in : f32,
    b_in : f32,
    out_h : ptr[mut f32],
    out_s : ptr[mut f32],
    out_v : ptr[mut f32]
) {
    r := r_in
    g := g_in
    b := b_in
    K : f32 = 0.0
    if g < b {
        kept :: g
        g = b
        b = kept
        K = -1.0
    }
    if r < g {
        kept :: r
        r = g
        g = kept
        K = -2.0 / 6.0 - K
    }

    chroma :: r - (if g < b { g } else { b })
    out_h^ = abs(K + (g - b) / (6.0 * chroma + 1e-20))
    out_s^ = chroma / (r + 1e-20)
    out_v^ = r
}

/*
 * Convert hsv floats ([0-1],[0-1],[0-1]) to rgb floats ([0-1],[0-1],[0-1]), from Foley & van Dam p593
 * also http://en.wikipedia.org/wiki/HSL_and_HSV
 */
/** ImGui::ColorConvertHSVtoRGB; upstream's float& out parameters are pointers. */
color_convert_hsv_to_rgb :: fn(
    h_in : f32,
    s : f32,
    v : f32,
    out_r : ptr[mut f32],
    out_g : ptr[mut f32],
    out_b : ptr[mut f32]
) {
    if s == 0.0 {
        // gray
        out_r^ = v
        out_g^ = v
        out_b^ = v
        return void
    }

    h :: im_mod(h_in, 1.0) / (60.0 / 360.0)
    i :: cast[i32](h)
    f :: h - cast[f32](i)
    p :: v * (1.0 - s)
    q :: v * (1.0 - s * f)
    t :: v * (1.0 - s * (1.0 - f))

    switch i {
        case 0:
            out_r^ = v
            out_g^ = t
            out_b^ = p
        case 1:
            out_r^ = q
            out_g^ = v
            out_b^ = p
        case 2:
            out_r^ = p
            out_g^ = v
            out_b^ = t
        case 3:
            out_r^ = p
            out_g^ = q
            out_b^ = v
        case 4:
            out_r^ = t
            out_g^ = p
            out_b^ = v
        case _:
            out_r^ = v
            out_g^ = p
            out_b^ = q
    }
}
