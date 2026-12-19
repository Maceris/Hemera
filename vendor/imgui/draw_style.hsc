package imgui

import linear_algebra from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui_draw.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_draw.cpp's section Style functions
 * : its functions.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
DRAW_STYLE_PORTED :: true

// [SECTION] Style functions

/**
 * StyleColorsDark: the dark colours, the default, into a style's colors.
 *
 * @param dst The style; its other fields are left as they are.
 */
style_colors_dark :: fn(dst : ptr[mut ImGuiStyle]) {
    // Upstream: a null dst means the current context's style; callers pass it here
    colors :: &dst.colors

    colors[cast[usize](ImGuiCol.Text)] = f32.[1.00, 1.00, 1.00, 1.00]
    colors[cast[usize](ImGuiCol.TextDisabled)] = f32.[0.58, 0.58, 0.58, 1.00]
    colors[cast[usize](ImGuiCol.WindowBg)] = f32.[0.15, 0.15, 0.15, 1.00]
    colors[cast[usize](ImGuiCol.ChildBg)] = f32.[0.17, 0.17, 0.17, 0.00]
    colors[cast[usize](ImGuiCol.PopupBg)] = f32.[0.14, 0.14, 0.14, 0.94]
    colors[cast[usize](ImGuiCol.Border)] = f32.[0.43, 0.43, 0.50, 0.50]
    colors[cast[usize](ImGuiCol.BorderShadow)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.FrameBg)] = f32.[0.10, 0.10, 0.10, 1.00]
    colors[cast[usize](ImGuiCol.FrameBgHovered)] = f32.[0.19, 0.25, 0.31, 1.00]
    colors[cast[usize](ImGuiCol.FrameBgActive)] = f32.[0.21, 0.33, 0.47, 1.00]
    colors[cast[usize](ImGuiCol.TitleBg)] = f32.[0.04, 0.04, 0.04, 1.00]
    colors[cast[usize](ImGuiCol.TitleBgActive)] = f32.[0.16, 0.29, 0.48, 1.00]
    colors[cast[usize](ImGuiCol.TitleBgCollapsed)] = f32.[0.00, 0.00, 0.00, 0.51]
    colors[cast[usize](ImGuiCol.MenuBarBg)] = f32.[0.14, 0.14, 0.14, 1.00]
    colors[cast[usize](ImGuiCol.ScrollbarBg)] = f32.[0.02, 0.02, 0.02, 0.53]
    colors[cast[usize](ImGuiCol.ScrollbarGrab)] = f32.[0.31, 0.31, 0.31, 1.00]
    colors[cast[usize](ImGuiCol.ScrollbarGrabHovered)] = f32.[0.41, 0.41, 0.41, 1.00]
    colors[cast[usize](ImGuiCol.ScrollbarGrabActive)] = f32.[0.51, 0.51, 0.51, 1.00]
    colors[cast[usize](ImGuiCol.CheckMark)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.CheckboxSelectedBg)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.FrameBg)],
        colors[cast[usize](ImGuiCol.FrameBgHovered)],
        0.65
    )
    colors[cast[usize](ImGuiCol.SliderGrab)] = f32.[0.24, 0.52, 0.88, 1.00]
    colors[cast[usize](ImGuiCol.SliderGrabActive)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.Button)] = f32.[0.26, 0.59, 0.98, 0.40]
    colors[cast[usize](ImGuiCol.ButtonHovered)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.ButtonActive)] = f32.[0.06, 0.53, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.Header)] = f32.[0.26, 0.59, 0.98, 0.31]
    colors[cast[usize](ImGuiCol.HeaderHovered)] = f32.[0.26, 0.59, 0.98, 0.80]
    colors[cast[usize](ImGuiCol.HeaderActive)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.Separator)] = colors[cast[usize](ImGuiCol.Border)]
    colors[cast[usize](ImGuiCol.SeparatorHovered)] = f32.[0.10, 0.40, 0.75, 0.78]
    colors[cast[usize](ImGuiCol.SeparatorActive)] = f32.[0.10, 0.40, 0.75, 1.00]
    colors[cast[usize](ImGuiCol.ResizeGrip)] = f32.[0.26, 0.59, 0.98, 0.20]
    colors[cast[usize](ImGuiCol.ResizeGripHovered)] = f32.[0.26, 0.59, 0.98, 0.67]
    colors[cast[usize](ImGuiCol.ResizeGripActive)] = f32.[0.26, 0.59, 0.98, 0.95]
    colors[cast[usize](ImGuiCol.InputTextCursor)] = colors[cast[usize](ImGuiCol.Text)]
    colors[cast[usize](ImGuiCol.TabHovered)] = colors[cast[usize](ImGuiCol.HeaderHovered)]
    colors[cast[usize](ImGuiCol.Tab)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.Header)],
        colors[cast[usize](ImGuiCol.TitleBgActive)],
        0.80
    )
    colors[cast[usize](ImGuiCol.TabSelected)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.HeaderActive)],
        colors[cast[usize](ImGuiCol.TitleBgActive)],
        0.60
    )
    colors[cast[usize](ImGuiCol.TabSelectedOverline)] = colors[cast[usize](ImGuiCol.HeaderActive)]
    colors[cast[usize](ImGuiCol.TabDimmed)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.Tab)],
        colors[cast[usize](ImGuiCol.TitleBg)],
        0.80
    )
    colors[cast[usize](ImGuiCol.TabDimmedSelected)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.TabSelected)],
        colors[cast[usize](ImGuiCol.TitleBg)],
        0.40
    )
    colors[cast[usize](ImGuiCol.TabDimmedSelectedOverline)] = f32.[0.50, 0.50, 0.50, 0.00]
    colors[cast[usize](ImGuiCol.DockingPreview)] = colors[cast[usize](ImGuiCol.HeaderActive)] * f32.[1.0, 1.0, 1.0, 0.7]
    colors[cast[usize](ImGuiCol.DockingEmptyBg)] = f32.[0.10, 0.10, 0.10, 1.00]
    colors[cast[usize](ImGuiCol.PlotLines)] = f32.[0.61, 0.61, 0.61, 1.00]
    colors[cast[usize](ImGuiCol.PlotLinesHovered)] = f32.[1.00, 0.43, 0.35, 1.00]
    colors[cast[usize](ImGuiCol.PlotHistogram)] = f32.[0.90, 0.70, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.PlotHistogramHovered)] = f32.[1.00, 0.60, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.TableHeaderBg)] = f32.[0.28, 0.28, 0.29, 1.00]
    colors[cast[usize](ImGuiCol.TableBorderStrong)] = f32.[0.40, 0.40, 0.45, 1.00] // Prefer using Alpha=1.0 here
    colors[cast[usize](ImGuiCol.TableBorderLight)] = f32.[0.32, 0.32, 0.34, 1.00] // Prefer using Alpha=1.0 here
    colors[cast[usize](ImGuiCol.TableRowBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.TableRowBgAlt)] = f32.[1.00, 1.00, 1.00, 0.06]
    colors[cast[usize](ImGuiCol.TextLink)] = colors[cast[usize](ImGuiCol.HeaderActive)]
    colors[cast[usize](ImGuiCol.TextSelectedBg)] = f32.[0.26, 0.59, 0.98, 0.35]
    colors[cast[usize](ImGuiCol.TreeLines)] = colors[cast[usize](ImGuiCol.Border)]
    colors[cast[usize](ImGuiCol.DragDropTarget)] = f32.[1.00, 1.00, 0.00, 0.90]
    colors[cast[usize](ImGuiCol.DragDropTargetBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.UnsavedMarker)] = f32.[1.00, 1.00, 1.00, 1.00]
    colors[cast[usize](ImGuiCol.NavCursor)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.NavWindowingHighlight)] = f32.[1.00, 1.00, 1.00, 0.70]
    colors[cast[usize](ImGuiCol.NavWindowingDimBg)] = f32.[0.80, 0.80, 0.80, 0.20]
    colors[cast[usize](ImGuiCol.ModalWindowDimBg)] = f32.[0.80, 0.80, 0.80, 0.35]
}

/**
 * StyleColorsClassic: the classic colours into a style's colors.
 *
 * @param dst The style; its other fields are left as they are.
 */
style_colors_classic :: fn(dst : ptr[mut ImGuiStyle]) {
    // Upstream: a null dst means the current context's style; callers pass it here
    colors :: &dst.colors

    colors[cast[usize](ImGuiCol.Text)] = f32.[0.90, 0.90, 0.90, 1.00]
    colors[cast[usize](ImGuiCol.TextDisabled)] = f32.[0.60, 0.60, 0.60, 1.00]
    colors[cast[usize](ImGuiCol.WindowBg)] = f32.[0.00, 0.00, 0.00, 0.85]
    colors[cast[usize](ImGuiCol.ChildBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.PopupBg)] = f32.[0.11, 0.11, 0.14, 0.92]
    colors[cast[usize](ImGuiCol.Border)] = f32.[0.50, 0.50, 0.50, 0.50]
    colors[cast[usize](ImGuiCol.BorderShadow)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.FrameBg)] = f32.[0.43, 0.43, 0.43, 0.39]
    colors[cast[usize](ImGuiCol.FrameBgHovered)] = f32.[0.47, 0.47, 0.69, 0.40]
    colors[cast[usize](ImGuiCol.FrameBgActive)] = f32.[0.42, 0.41, 0.64, 0.69]
    colors[cast[usize](ImGuiCol.TitleBg)] = f32.[0.27, 0.27, 0.54, 0.83]
    colors[cast[usize](ImGuiCol.TitleBgActive)] = f32.[0.32, 0.32, 0.63, 0.87]
    colors[cast[usize](ImGuiCol.TitleBgCollapsed)] = f32.[0.40, 0.40, 0.80, 0.20]
    colors[cast[usize](ImGuiCol.MenuBarBg)] = f32.[0.40, 0.40, 0.55, 0.80]
    colors[cast[usize](ImGuiCol.ScrollbarBg)] = f32.[0.20, 0.25, 0.30, 0.60]
    colors[cast[usize](ImGuiCol.ScrollbarGrab)] = f32.[0.40, 0.40, 0.80, 0.30]
    colors[cast[usize](ImGuiCol.ScrollbarGrabHovered)] = f32.[0.40, 0.40, 0.80, 0.40]
    colors[cast[usize](ImGuiCol.ScrollbarGrabActive)] = f32.[0.41, 0.39, 0.80, 0.60]
    colors[cast[usize](ImGuiCol.CheckMark)] = f32.[0.90, 0.90, 0.90, 0.50]
    colors[cast[usize](ImGuiCol.CheckboxSelectedBg)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.FrameBg)],
        colors[cast[usize](ImGuiCol.FrameBgActive)],
        0.65
    )
    colors[cast[usize](ImGuiCol.SliderGrab)] = f32.[1.00, 1.00, 1.00, 0.30]
    colors[cast[usize](ImGuiCol.SliderGrabActive)] = f32.[0.41, 0.39, 0.80, 0.60]
    colors[cast[usize](ImGuiCol.Button)] = f32.[0.35, 0.40, 0.61, 0.62]
    colors[cast[usize](ImGuiCol.ButtonHovered)] = f32.[0.40, 0.48, 0.71, 0.79]
    colors[cast[usize](ImGuiCol.ButtonActive)] = f32.[0.46, 0.54, 0.80, 1.00]
    colors[cast[usize](ImGuiCol.Header)] = f32.[0.40, 0.40, 0.90, 0.45]
    colors[cast[usize](ImGuiCol.HeaderHovered)] = f32.[0.45, 0.45, 0.90, 0.80]
    colors[cast[usize](ImGuiCol.HeaderActive)] = f32.[0.53, 0.53, 0.87, 0.80]
    colors[cast[usize](ImGuiCol.Separator)] = f32.[0.50, 0.50, 0.50, 0.60]
    colors[cast[usize](ImGuiCol.SeparatorHovered)] = f32.[0.60, 0.60, 0.70, 1.00]
    colors[cast[usize](ImGuiCol.SeparatorActive)] = f32.[0.70, 0.70, 0.90, 1.00]
    colors[cast[usize](ImGuiCol.ResizeGrip)] = f32.[1.00, 1.00, 1.00, 0.10]
    colors[cast[usize](ImGuiCol.ResizeGripHovered)] = f32.[0.78, 0.82, 1.00, 0.60]
    colors[cast[usize](ImGuiCol.ResizeGripActive)] = f32.[0.78, 0.82, 1.00, 0.90]
    colors[cast[usize](ImGuiCol.InputTextCursor)] = colors[cast[usize](ImGuiCol.Text)]
    colors[cast[usize](ImGuiCol.TabHovered)] = colors[cast[usize](ImGuiCol.HeaderHovered)]
    colors[cast[usize](ImGuiCol.Tab)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.Header)],
        colors[cast[usize](ImGuiCol.TitleBgActive)],
        0.80
    )
    colors[cast[usize](ImGuiCol.TabSelected)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.HeaderActive)],
        colors[cast[usize](ImGuiCol.TitleBgActive)],
        0.60
    )
    colors[cast[usize](ImGuiCol.TabSelectedOverline)] = colors[cast[usize](ImGuiCol.HeaderActive)]
    colors[cast[usize](ImGuiCol.TabDimmed)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.Tab)],
        colors[cast[usize](ImGuiCol.TitleBg)],
        0.80
    )
    colors[cast[usize](ImGuiCol.TabDimmedSelected)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.TabSelected)],
        colors[cast[usize](ImGuiCol.TitleBg)],
        0.40
    )
    colors[cast[usize](ImGuiCol.TabDimmedSelectedOverline)] = f32.[0.53, 0.53, 0.87, 0.00]
    colors[cast[usize](ImGuiCol.DockingPreview)] = colors[cast[usize](ImGuiCol.Header)] * f32.[1.0, 1.0, 1.0, 0.7]
    colors[cast[usize](ImGuiCol.DockingEmptyBg)] = f32.[0.20, 0.20, 0.20, 1.00]
    colors[cast[usize](ImGuiCol.PlotLines)] = f32.[1.00, 1.00, 1.00, 1.00]
    colors[cast[usize](ImGuiCol.PlotLinesHovered)] = f32.[0.90, 0.70, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.PlotHistogram)] = f32.[0.90, 0.70, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.PlotHistogramHovered)] = f32.[1.00, 0.60, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.TableHeaderBg)] = f32.[0.27, 0.27, 0.38, 1.00]
    colors[cast[usize](ImGuiCol.TableBorderStrong)] = f32.[0.31, 0.31, 0.45, 1.00] // Prefer using Alpha=1.0 here
    colors[cast[usize](ImGuiCol.TableBorderLight)] = f32.[0.26, 0.26, 0.28, 1.00] // Prefer using Alpha=1.0 here
    colors[cast[usize](ImGuiCol.TableRowBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.TableRowBgAlt)] = f32.[1.00, 1.00, 1.00, 0.07]
    colors[cast[usize](ImGuiCol.TextLink)] = colors[cast[usize](ImGuiCol.HeaderActive)]
    colors[cast[usize](ImGuiCol.TextSelectedBg)] = f32.[0.00, 0.00, 1.00, 0.35]
    colors[cast[usize](ImGuiCol.TreeLines)] = colors[cast[usize](ImGuiCol.Border)]
    colors[cast[usize](ImGuiCol.DragDropTarget)] = f32.[1.00, 1.00, 0.00, 0.90]
    colors[cast[usize](ImGuiCol.DragDropTargetBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.UnsavedMarker)] = f32.[0.90, 0.90, 0.90, 1.00]
    colors[cast[usize](ImGuiCol.NavCursor)] = colors[cast[usize](ImGuiCol.HeaderHovered)]
    colors[cast[usize](ImGuiCol.NavWindowingHighlight)] = f32.[1.00, 1.00, 1.00, 0.70]
    colors[cast[usize](ImGuiCol.NavWindowingDimBg)] = f32.[0.80, 0.80, 0.80, 0.20]
    colors[cast[usize](ImGuiCol.ModalWindowDimBg)] = f32.[0.20, 0.20, 0.20, 0.35]
}

// Those light colors are better suited with a thicker font than the default one + FrameBorder
/**
 * StyleColorsLight: the light colours into a style's colors.
 *
 * @param dst The style; its other fields are left as they are.
 */
style_colors_light :: fn(dst : ptr[mut ImGuiStyle]) {
    // Upstream: a null dst means the current context's style; callers pass it here
    colors :: &dst.colors

    colors[cast[usize](ImGuiCol.Text)] = f32.[0.00, 0.00, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.TextDisabled)] = f32.[0.60, 0.60, 0.60, 1.00]
    colors[cast[usize](ImGuiCol.WindowBg)] = f32.[0.94, 0.94, 0.94, 1.00]
    colors[cast[usize](ImGuiCol.ChildBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.PopupBg)] = f32.[1.00, 1.00, 1.00, 0.98]
    colors[cast[usize](ImGuiCol.Border)] = f32.[0.00, 0.00, 0.00, 0.30]
    colors[cast[usize](ImGuiCol.BorderShadow)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.FrameBg)] = f32.[1.00, 1.00, 1.00, 1.00]
    colors[cast[usize](ImGuiCol.FrameBgHovered)] = f32.[0.26, 0.59, 0.98, 0.40]
    colors[cast[usize](ImGuiCol.FrameBgActive)] = f32.[0.26, 0.59, 0.98, 0.67]
    colors[cast[usize](ImGuiCol.TitleBg)] = f32.[0.82, 0.82, 0.82, 1.00]
    colors[cast[usize](ImGuiCol.TitleBgActive)] = f32.[1.00, 1.00, 1.00, 1.00]
    colors[cast[usize](ImGuiCol.TitleBgCollapsed)] = f32.[1.00, 1.00, 1.00, 0.43]
    colors[cast[usize](ImGuiCol.MenuBarBg)] = f32.[0.86, 0.86, 0.86, 1.00]
    colors[cast[usize](ImGuiCol.ScrollbarBg)] = f32.[0.98, 0.98, 0.98, 0.53]
    colors[cast[usize](ImGuiCol.ScrollbarGrab)] = f32.[0.69, 0.69, 0.69, 0.80]
    colors[cast[usize](ImGuiCol.ScrollbarGrabHovered)] = f32.[0.49, 0.49, 0.49, 0.80]
    colors[cast[usize](ImGuiCol.ScrollbarGrabActive)] = f32.[0.49, 0.49, 0.49, 1.00]
    colors[cast[usize](ImGuiCol.CheckMark)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.CheckboxSelectedBg)] = f32.[0.95, 0.97, 1.00, 1.00]
    colors[cast[usize](ImGuiCol.SliderGrab)] = f32.[0.26, 0.59, 0.98, 0.78]
    colors[cast[usize](ImGuiCol.SliderGrabActive)] = f32.[0.46, 0.54, 0.80, 0.60]
    colors[cast[usize](ImGuiCol.Button)] = f32.[0.26, 0.59, 0.98, 0.40]
    colors[cast[usize](ImGuiCol.ButtonHovered)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.ButtonActive)] = f32.[0.06, 0.53, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.Header)] = f32.[0.26, 0.59, 0.98, 0.31]
    colors[cast[usize](ImGuiCol.HeaderHovered)] = f32.[0.26, 0.59, 0.98, 0.80]
    colors[cast[usize](ImGuiCol.HeaderActive)] = f32.[0.26, 0.59, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.Separator)] = f32.[0.39, 0.39, 0.39, 0.62]
    colors[cast[usize](ImGuiCol.SeparatorHovered)] = f32.[0.14, 0.44, 0.80, 0.78]
    colors[cast[usize](ImGuiCol.SeparatorActive)] = f32.[0.14, 0.44, 0.80, 1.00]
    colors[cast[usize](ImGuiCol.ResizeGrip)] = f32.[0.35, 0.35, 0.35, 0.17]
    colors[cast[usize](ImGuiCol.ResizeGripHovered)] = f32.[0.26, 0.59, 0.98, 0.67]
    colors[cast[usize](ImGuiCol.ResizeGripActive)] = f32.[0.26, 0.59, 0.98, 0.95]
    colors[cast[usize](ImGuiCol.InputTextCursor)] = colors[cast[usize](ImGuiCol.Text)]
    colors[cast[usize](ImGuiCol.TabHovered)] = colors[cast[usize](ImGuiCol.HeaderHovered)]
    colors[cast[usize](ImGuiCol.Tab)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.Header)],
        colors[cast[usize](ImGuiCol.TitleBgActive)],
        0.90
    )
    colors[cast[usize](ImGuiCol.TabSelected)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.HeaderActive)],
        colors[cast[usize](ImGuiCol.TitleBgActive)],
        0.60
    )
    colors[cast[usize](ImGuiCol.TabSelectedOverline)] = colors[cast[usize](ImGuiCol.HeaderActive)]
    colors[cast[usize](ImGuiCol.TabDimmed)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.Tab)],
        colors[cast[usize](ImGuiCol.TitleBg)],
        0.80
    )
    colors[cast[usize](ImGuiCol.TabDimmedSelected)] = linear_algebra.lerp(
        colors[cast[usize](ImGuiCol.TabSelected)],
        colors[cast[usize](ImGuiCol.TitleBg)],
        0.40
    )
    colors[cast[usize](ImGuiCol.TabDimmedSelectedOverline)] = f32.[0.26, 0.59, 1.00, 0.00]
    colors[cast[usize](ImGuiCol.DockingPreview)] = colors[cast[usize](ImGuiCol.Header)] * f32.[1.0, 1.0, 1.0, 0.7]
    colors[cast[usize](ImGuiCol.DockingEmptyBg)] = f32.[0.68, 0.69, 0.73, 1.00]
    colors[cast[usize](ImGuiCol.PlotLines)] = f32.[0.39, 0.39, 0.39, 1.00]
    colors[cast[usize](ImGuiCol.PlotLinesHovered)] = f32.[1.00, 0.43, 0.35, 1.00]
    colors[cast[usize](ImGuiCol.PlotHistogram)] = f32.[0.90, 0.70, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.PlotHistogramHovered)] = f32.[1.00, 0.45, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.TableHeaderBg)] = f32.[0.78, 0.87, 0.98, 1.00]
    colors[cast[usize](ImGuiCol.TableBorderStrong)] = f32.[0.57, 0.57, 0.64, 1.00] // Prefer using Alpha=1.0 here
    colors[cast[usize](ImGuiCol.TableBorderLight)] = f32.[0.68, 0.68, 0.74, 1.00] // Prefer using Alpha=1.0 here
    colors[cast[usize](ImGuiCol.TableRowBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.TableRowBgAlt)] = f32.[0.30, 0.30, 0.30, 0.09]
    colors[cast[usize](ImGuiCol.TextLink)] = colors[cast[usize](ImGuiCol.HeaderActive)]
    colors[cast[usize](ImGuiCol.TextSelectedBg)] = f32.[0.26, 0.59, 0.98, 0.35]
    colors[cast[usize](ImGuiCol.TreeLines)] = colors[cast[usize](ImGuiCol.Border)]
    colors[cast[usize](ImGuiCol.DragDropTarget)] = f32.[0.26, 0.59, 0.98, 0.95]
    colors[cast[usize](ImGuiCol.DragDropTargetBg)] = f32.[0.00, 0.00, 0.00, 0.00]
    colors[cast[usize](ImGuiCol.UnsavedMarker)] = f32.[0.00, 0.00, 0.00, 1.00]
    colors[cast[usize](ImGuiCol.NavCursor)] = colors[cast[usize](ImGuiCol.HeaderHovered)]
    colors[cast[usize](ImGuiCol.NavWindowingHighlight)] = f32.[0.70, 0.70, 0.70, 0.70]
    colors[cast[usize](ImGuiCol.NavWindowingDimBg)] = f32.[0.20, 0.20, 0.20, 0.20]
    colors[cast[usize](ImGuiCol.ModalWindowDimBg)] = f32.[0.20, 0.20, 0.20, 0.35]
}
