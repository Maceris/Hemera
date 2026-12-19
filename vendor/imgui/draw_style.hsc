package imgui

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section Style functions
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_STYLE_PORTED :: false

// [SECTION] Style functions

/** StyleColorsDark, for the colours the spike uses. */
style_colors_dark :: fn(style : ptr[mut ImGuiStyle]) {
    style.colors[cast[usize](ImGuiCol.Text)] = f32.[1.00, 1.00, 1.00, 1.00]
    style.colors[cast[usize](ImGuiCol.WindowBg)] = f32.[0.15, 0.15, 0.15, 1.00]
    style.colors[cast[usize](ImGuiCol.Border)] = f32.[0.43, 0.43, 0.50, 0.50]
    style.colors[cast[usize](ImGuiCol.BorderShadow)] = f32.[0.00, 0.00, 0.00, 0.00]
    style.colors[cast[usize](ImGuiCol.TitleBg)] = f32.[0.04, 0.04, 0.04, 1.00]
    style.colors[cast[usize](ImGuiCol.TitleBgActive)] = f32.[0.16, 0.29, 0.48, 1.00]
    style.colors[cast[usize](ImGuiCol.TitleBgCollapsed)] = f32.[0.00, 0.00, 0.00, 0.51]
    style.colors[cast[usize](ImGuiCol.Button)] = f32.[0.26, 0.59, 0.98, 0.40]
    style.colors[cast[usize](ImGuiCol.ButtonHovered)] = f32.[0.26, 0.59, 0.98, 1.00]
    style.colors[cast[usize](ImGuiCol.ButtonActive)] = f32.[0.06, 0.53, 0.98, 1.00]
}

style_colors_classic :: fn(g : ptr[mut ImGuiContext], dst : ptr[mut ImGuiStyle]) {
    not_ported("StyleColorsClassic isn't ported")
}

// Those light colors are better suited with a thicker font than the default one + FrameBorder
style_colors_light :: fn(g : ptr[mut ImGuiContext], dst : ptr[mut ImGuiStyle]) {
    not_ported("StyleColorsLight isn't ported")
}
