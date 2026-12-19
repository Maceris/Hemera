package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section STYLING.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_STYLING_PORTED :: true

// [SECTION] STYLING

/** GetStyle: the context's style, to read or change; good for as long as the context is. */
get_style :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiStyle] {
    return &g.style
}

/**
 * GetColorU32(ImGuiCol): a style colour packed, its alpha times the style's alpha and alpha_mul.
 *
 * @param alpha_mul 0 to 1.
 */
get_color_u32 :: fn(g : ptr[ImGuiContext], idx : ImGuiCol, alpha_mul : f32 = 1.0) -> u32 {
    style :: &g.style
    c := style.colors[cast[usize](idx)]
    c.w *= style.alpha * alpha_mul
    return color_convert_float4_to_u32(c)
}

/** GetColorU32(ImVec4): a colour packed, its alpha times the style's alpha. */
get_color_u32_vec4 :: fn(g : ptr[ImGuiContext], col : ImVec4) -> u32 {
    style :: &g.style
    c := col
    c.w *= style.alpha
    return color_convert_float4_to_u32(c)
}

/** GetStyleColorVec4: a style colour as it's stored, without the style's alpha applied. */
get_style_color_vec4 :: fn(g : ptr[ImGuiContext], idx : ImGuiCol) -> ImVec4 {
    style :: &g.style
    return style.colors[cast[usize](idx)]
}

/**
 * GetColorU32(ImU32): a packed colour, its alpha times the style's alpha and alpha_mul; as given when that's 1 or
 * more.
 *
 * @param alpha_mul 0 to 1.
 */
get_color_u32_u32 :: fn(g : ptr[ImGuiContext], col : u32, alpha_mul : f32 = 1.0) -> u32 {
    style :: &g.style
    alpha := alpha_mul * style.alpha
    if alpha >= 1 {
        return col
    }
    a := (col & IM_COL32_A_MASK) >> IM_COL32_A_SHIFT
    a = cast[u32](cast[f32](a) * alpha) // We don't need to clamp 0..255 because alpha is in 0..1 range.
    return (col & ~cast[u32](IM_COL32_A_MASK)) | (a << IM_COL32_A_SHIFT)
}

/*
 * FIXME: This may incur a round-trip (if the end user got their data from a float4) but eventually we aim to store the
 * in-flight colors as ImU32
 */
/** PushStyleColor(idx, ImU32): a style colour replaced until PopStyleColor, unless the debug tools flash it. */
push_style_color_u32 :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol, col : u32) {
    backup :: ImGuiColorMod.{col = idx, backup_value = g.style.colors[cast[usize](idx)]}
    array_add(&g.color_stack, backup)
    if g.debug_flash_style_color_idx != idx {
        g.style.colors[cast[usize](idx)] = color_convert_u32_to_float4(col)
    }
}

/** PushStyleColor(idx, ImVec4): a style colour replaced until PopStyleColor, unless the debug tools flash it. */
push_style_color :: fn(g : ptr[mut ImGuiContext], idx : ImGuiCol, col : ImVec4) {
    backup :: ImGuiColorMod.{col = idx, backup_value = g.style.colors[cast[usize](idx)]}
    array_add(&g.color_stack, backup)
    if g.debug_flash_style_color_idx != idx {
        g.style.colors[cast[usize](idx)] = col
    }
}

/**
 * PopStyleColor: the last colours PushStyleColor replaced put back.
 *
 * @param count How many; more than were pushed is an error (ErrorLog), and pops them all.
 */
pop_style_color :: fn(g : ptr[mut ImGuiContext], count : i32 = 1) {
    remaining := count
    if cast[i32](g.color_stack.count) < remaining {
        if error_log(g, "Calling PopStyleColor() too many times!") {
            assert(false, "Calling PopStyleColor() too many times!")
        }
        remaining = cast[i32](g.color_stack.count)
    }
    loop {
        backup :: runtime.pop(&g.color_stack)
        g.style.colors[cast[usize](backup.col)] = backup.backup_value
        remaining -= 1
    }
    while remaining > 0
}

/** GWindowDockStyleColors: the style colours a docked window's tab keeps, in ImGuiWindowDockStyleCol's order. */
GWindowDockStyleColors :: ImGuiCol[ImGuiWindowDockStyleCol_COUNT].[
    .Text,
    .TabHovered,
    .Tab,
    .TabSelected,
    .TabSelectedOverline,
    .TabDimmed,
    .TabDimmedSelected,
    .TabDimmedSelectedOverline,
    .UnsavedMarker
]

/** GStyleVarsInfo: each ImGuiStyleVar's field of ImGuiStyle, in the enum's order. */
/*
 * Hemera: offset_of in a package-level constant is "Undeclared name", so the table is made in a function, at compile
 * time
 */
GStyleVarsInfo :: #run style_vars_info()

/** The table GStyleVarsInfo holds, worked out by #run. */
style_vars_info :: fn() -> ImGuiStyleVarInfo[ImGuiStyleVar_COUNT] {
    return ImGuiStyleVarInfo[ImGuiStyleVar_COUNT].[
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, alpha))}, // ImGuiStyleVar_Alpha
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, disabled_alpha))}, // ImGuiStyleVar_DisabledAlpha
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, window_padding))}, // ImGuiStyleVar_WindowPadding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, window_rounding))}, // ImGuiStyleVar_WindowRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, window_border_size))}, // ImGuiStyleVar_WindowBorderSize
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, window_min_size))}, // ImGuiStyleVar_WindowMinSize
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, window_title_align))}, // ImGuiStyleVar_WindowTitleAlign
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, child_rounding))}, // ImGuiStyleVar_ChildRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, child_border_size))}, // ImGuiStyleVar_ChildBorderSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, popup_rounding))}, // ImGuiStyleVar_PopupRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, popup_border_size))}, // ImGuiStyleVar_PopupBorderSize
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, frame_padding))}, // ImGuiStyleVar_FramePadding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, frame_rounding))}, // ImGuiStyleVar_FrameRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, frame_border_size))}, // ImGuiStyleVar_FrameBorderSize
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, item_spacing))}, // ImGuiStyleVar_ItemSpacing
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, item_inner_spacing))}, // ImGuiStyleVar_ItemInnerSpacing
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, indent_spacing))}, // ImGuiStyleVar_IndentSpacing
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, cell_padding))}, // ImGuiStyleVar_CellPadding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, scrollbar_size))}, // ImGuiStyleVar_ScrollbarSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, scrollbar_rounding))}, // ImGuiStyleVar_ScrollbarRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, scrollbar_padding))}, // ImGuiStyleVar_ScrollbarPadding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, grab_min_size))}, // ImGuiStyleVar_GrabMinSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, grab_rounding))}, // ImGuiStyleVar_GrabRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, image_rounding))}, // ImGuiStyleVar_ImageRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, image_border_size))}, // ImGuiStyleVar_ImageBorderSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tab_rounding))}, // ImGuiStyleVar_TabRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tab_border_size))}, // ImGuiStyleVar_TabBorderSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tab_min_width_base))}, // ImGuiStyleVar_TabMinWidthBase
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tab_min_width_shrink))}, // ImGuiStyleVar_TabMinWidthShrink
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tab_bar_border_size))}, // ImGuiStyleVar_TabBarBorderSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tab_bar_overline_size))}, // ImGuiStyleVar_TabBarOverlineSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, table_angled_headers_angle))}, // ImGuiStyleVar_TableAngledHeadersAngle
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, table_angled_headers_text_align))}, // ImGuiStyleVar_TableAngledHeadersTextAlign
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tree_lines_size))}, // ImGuiStyleVar_TreeLinesSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, tree_lines_rounding))}, // ImGuiStyleVar_TreeLinesRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, menu_item_rounding))}, // ImGuiStyleVar_MenuItemRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, selectable_rounding))}, // ImGuiStyleVar_SelectableRounding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, drag_drop_target_rounding))}, // ImGuiStyleVar_DragDropTargetRounding
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, button_text_align))}, // ImGuiStyleVar_ButtonTextAlign
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, selectable_text_align))}, // ImGuiStyleVar_SelectableTextAlign
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, separator_size))}, // ImGuiStyleVar_SeparatorSize
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, separator_text_border_size))}, // ImGuiStyleVar_SeparatorTextBorderSize
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, separator_text_align))}, // ImGuiStyleVar_SeparatorTextAlign
        ImGuiStyleVarInfo.{2, .Float, cast[u32](offset_of(ImGuiStyle, separator_text_padding))}, // ImGuiStyleVar_SeparatorTextPadding
        ImGuiStyleVarInfo.{1, .Float, cast[u32](offset_of(ImGuiStyle, docking_separator_size))} // ImGuiStyleVar_DockingSeparatorSize
    ]
}

// Upstream returns a pointer into GStyleVarsInfo; a constant here has no address that outlives the call, so a copy.
/** GetStyleVarInfo: where a style variable is in ImGuiStyle, and its type. */
get_style_var_info :: fn(idx : ImGuiStyleVar) -> ImGuiStyleVarInfo {
    assert(cast[u32](idx) < ImGuiStyleVar_COUNT, "a style variable")
    return GStyleVarsInfo[cast[usize](idx)]
}

/**
 * PushStyleVar(idx, float): a float style variable replaced until PopStyleVar; an error (ErrorLog) for an ImVec2 one.
 */
push_style_var_float :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val : f32) {
    var_info :: get_style_var_info(idx)
    if !(var_info.data_type == .Float && var_info.count == 1) {
        if error_log(g, "Calling PushStyleVar() variant with wrong type!") {
            assert(false, "Calling PushStyleVar() variant with wrong type!")
        }
        return void
    }
    pvar :: cast[ptr[mut f32]](style_var_info_get_var_ptr(&var_info, &g.style))
    array_add(&g.style_var_stack, ImGuiStyleMod.{var_idx = idx, union_ = .{backup_float = f32.[pvar^, 0]}})
    pvar^ = val
}

/** PushStyleVarX: an ImVec2 style variable's x replaced until PopStyleVar; an error (ErrorLog) for a float one. */
push_style_var_x :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val_x : f32) {
    var_info :: get_style_var_info(idx)
    if !(var_info.data_type == .Float && var_info.count == 2) {
        if error_log(g, "Calling PushStyleVar() variant with wrong type!") {
            assert(false, "Calling PushStyleVar() variant with wrong type!")
        }
        return void
    }
    pvar :: cast[ptr[mut ImVec2]](style_var_info_get_var_ptr(&var_info, &g.style))
    array_add(&g.style_var_stack, ImGuiStyleMod.{var_idx = idx, union_ = .{backup_float = pvar^}})
    pvar.x = val_x
}

/** PushStyleVarY: an ImVec2 style variable's y replaced until PopStyleVar; an error (ErrorLog) for a float one. */
push_style_var_y :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val_y : f32) {
    var_info :: get_style_var_info(idx)
    if !(var_info.data_type == .Float && var_info.count == 2) {
        if error_log(g, "Calling PushStyleVar() variant with wrong type!") {
            assert(false, "Calling PushStyleVar() variant with wrong type!")
        }
        return void
    }
    pvar :: cast[ptr[mut ImVec2]](style_var_info_get_var_ptr(&var_info, &g.style))
    array_add(&g.style_var_stack, ImGuiStyleMod.{var_idx = idx, union_ = .{backup_float = pvar^}})
    pvar.y = val_y
}

/**
 * PushStyleVar(idx, ImVec2): an ImVec2 style variable replaced until PopStyleVar; an error (ErrorLog) for a float one.
 */
push_style_var :: fn(g : ptr[mut ImGuiContext], idx : ImGuiStyleVar, val : ImVec2) {
    var_info :: get_style_var_info(idx)
    if !(var_info.data_type == .Float && var_info.count == 2) {
        if error_log(g, "Calling PushStyleVar() variant with wrong type!") {
            assert(false, "Calling PushStyleVar() variant with wrong type!")
        }
        return void
    }
    pvar :: cast[ptr[mut ImVec2]](style_var_info_get_var_ptr(&var_info, &g.style))
    array_add(&g.style_var_stack, ImGuiStyleMod.{var_idx = idx, union_ = .{backup_float = pvar^}})
    pvar^ = val
}

/**
 * PopStyleVar: the last style variables PushStyleVar replaced put back.
 *
 * @param count How many; more than were pushed is an error (ErrorLog), and pops them all.
 */
pop_style_var :: fn(g : ptr[mut ImGuiContext], count : i32 = 1) {
    remaining := count
    if cast[i32](g.style_var_stack.count) < remaining {
        if error_log(g, "Calling PopStyleVar() too many times!") {
            assert(false, "Calling PopStyleVar() too many times!")
        }
        remaining = cast[i32](g.style_var_stack.count)
    }
    loop {
        /*
         * We avoid a generic memcpy(data, &backup.Backup.., GDataTypeSize[info->Type] * info->Count), the overhead in
         * Debug is not worth it.
         */
        backup :: runtime.pop(&g.style_var_stack)
        var_info :: get_style_var_info(backup.var_idx)
        data :: cast[ptr[mut f32[2]]](style_var_info_get_var_ptr(&var_info, &g.style))
        if var_info.data_type == .Float && var_info.count == 1 {
            data[0] = backup.backup_float[0]
        }
        else if var_info.data_type == .Float && var_info.count == 2 {
            data[0] = backup.backup_float[0]
            data[1] = backup.backup_float[1]
        }
        remaining -= 1
    }
    while remaining > 0
}

/** GetStyleColorName: a style colour's name, as ImGuiCol's member is spelled, "Text" for .Text. */
get_style_color_name :: fn(idx : ImGuiCol) -> string {
    // Create switch-case from enum with regexp: ImGuiCol_{.*}, --> case ImGuiCol_\1: return "\1";
    match idx {
        case .Text => {
            return "Text"
        }
        case .TextDisabled => {
            return "TextDisabled"
        }
        case .WindowBg => {
            return "WindowBg"
        }
        case .ChildBg => {
            return "ChildBg"
        }
        case .PopupBg => {
            return "PopupBg"
        }
        case .Border => {
            return "Border"
        }
        case .BorderShadow => {
            return "BorderShadow"
        }
        case .FrameBg => {
            return "FrameBg"
        }
        case .FrameBgHovered => {
            return "FrameBgHovered"
        }
        case .FrameBgActive => {
            return "FrameBgActive"
        }
        case .TitleBg => {
            return "TitleBg"
        }
        case .TitleBgActive => {
            return "TitleBgActive"
        }
        case .TitleBgCollapsed => {
            return "TitleBgCollapsed"
        }
        case .MenuBarBg => {
            return "MenuBarBg"
        }
        case .ScrollbarBg => {
            return "ScrollbarBg"
        }
        case .ScrollbarGrab => {
            return "ScrollbarGrab"
        }
        case .ScrollbarGrabHovered => {
            return "ScrollbarGrabHovered"
        }
        case .ScrollbarGrabActive => {
            return "ScrollbarGrabActive"
        }
        case .CheckMark => {
            return "CheckMark"
        }
        case .CheckboxSelectedBg => {
            return "CheckboxSelectedBg"
        }
        case .SliderGrab => {
            return "SliderGrab"
        }
        case .SliderGrabActive => {
            return "SliderGrabActive"
        }
        case .Button => {
            return "Button"
        }
        case .ButtonHovered => {
            return "ButtonHovered"
        }
        case .ButtonActive => {
            return "ButtonActive"
        }
        case .Header => {
            return "Header"
        }
        case .HeaderHovered => {
            return "HeaderHovered"
        }
        case .HeaderActive => {
            return "HeaderActive"
        }
        case .Separator => {
            return "Separator"
        }
        case .SeparatorHovered => {
            return "SeparatorHovered"
        }
        case .SeparatorActive => {
            return "SeparatorActive"
        }
        case .ResizeGrip => {
            return "ResizeGrip"
        }
        case .ResizeGripHovered => {
            return "ResizeGripHovered"
        }
        case .ResizeGripActive => {
            return "ResizeGripActive"
        }
        case .InputTextCursor => {
            return "InputTextCursor"
        }
        case .TabHovered => {
            return "TabHovered"
        }
        case .Tab => {
            return "Tab"
        }
        case .TabSelected => {
            return "TabSelected"
        }
        case .TabSelectedOverline => {
            return "TabSelectedOverline"
        }
        case .TabDimmed => {
            return "TabDimmed"
        }
        case .TabDimmedSelected => {
            return "TabDimmedSelected"
        }
        case .TabDimmedSelectedOverline => {
            return "TabDimmedSelectedOverline"
        }
        case .DockingPreview => {
            return "DockingPreview"
        }
        case .DockingEmptyBg => {
            return "DockingEmptyBg"
        }
        case .PlotLines => {
            return "PlotLines"
        }
        case .PlotLinesHovered => {
            return "PlotLinesHovered"
        }
        case .PlotHistogram => {
            return "PlotHistogram"
        }
        case .PlotHistogramHovered => {
            return "PlotHistogramHovered"
        }
        case .TableHeaderBg => {
            return "TableHeaderBg"
        }
        case .TableBorderStrong => {
            return "TableBorderStrong"
        }
        case .TableBorderLight => {
            return "TableBorderLight"
        }
        case .TableRowBg => {
            return "TableRowBg"
        }
        case .TableRowBgAlt => {
            return "TableRowBgAlt"
        }
        case .TextLink => {
            return "TextLink"
        }
        case .TextSelectedBg => {
            return "TextSelectedBg"
        }
        case .TreeLines => {
            return "TreeLines"
        }
        case .DragDropTarget => {
            return "DragDropTarget"
        }
        case .DragDropTargetBg => {
            return "DragDropTargetBg"
        }
        case .UnsavedMarker => {
            return "UnsavedMarker"
        }
        case .NavCursor => {
            return "NavCursor"
        }
        case .NavWindowingHighlight => {
            return "NavWindowingHighlight"
        }
        case .NavWindowingDimBg => {
            return "NavWindowingDimBg"
        }
        case .ModalWindowDimBg => {
            return "ModalWindowDimBg"
        }
    }
}
