package imgui

import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section TOOLTIPS.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_TOOLTIPS_PORTED :: true

// [SECTION] TOOLTIPS

begin_tooltip :: fn(g : ptr[mut ImGuiContext]) -> bool {
    return begin_tooltip_ex(g, ImGuiTooltipFlags_None, ImGuiWindowFlags_None)
}

begin_item_tooltip :: fn(g : ptr[mut ImGuiContext]) -> bool {
    if !is_item_hovered(g, ImGuiHoveredFlags_ForTooltip) {
        return false
    }
    return begin_tooltip_ex(g, ImGuiTooltipFlags_None, ImGuiWindowFlags_None)
}

begin_tooltip_ex :: fn(
    g : ptr[mut ImGuiContext],
    tooltip_flags_in : ImGuiTooltipFlags,
    extra_window_flags : ImGuiWindowFlags
) -> bool {
    tooltip_flags := tooltip_flags_in

    is_dragdrop_tooltip :: g.drag_drop_within_source || g.drag_drop_within_target
    if is_dragdrop_tooltip {
        /*
         * Drag and Drop tooltips are positioning differently than other tooltips:
         * - offset visibility to increase visibility around mouse.
         * - never clamp within outer viewport boundary.
         * We call SetNextWindowPos() to enforce position and disable clamping.
         * See FindBestWindowPosForPopup() for positioning logic of other tooltips (not drag and drop ones).
         * ImVec2 tooltip_pos = g.IO.MousePos - g.ActiveIdClickOffset - g.Style.WindowPadding;
         */
        is_touchscreen :: g.io.mouse_source == .TouchScreen
        if (g.next_window_data.has_flags & ImGuiNextWindowDataFlags_HasPos) == 0 {
            tooltip_pos :: if is_touchscreen {
                g.io.mouse_pos + TOOLTIP_DEFAULT_OFFSET_TOUCH * g.style.mouse_cursor_scale
            }
            else {
                g.io.mouse_pos + TOOLTIP_DEFAULT_OFFSET_MOUSE * g.style.mouse_cursor_scale
            }
            tooltip_pivot :: if is_touchscreen { TOOLTIP_DEFAULT_PIVOT_TOUCH } else { f32.[0.0, 0.0] }
            set_next_window_pos(g, tooltip_pos, .None, tooltip_pivot)
        }

        set_next_window_bg_alpha(g, g.style.colors[cast[usize](ImGuiCol.PopupBg)].w * 0.60)
        /*
         * PushStyleVar(ImGuiStyleVar_Alpha, g.Style.Alpha * 0.60f); // This would be nice but e.g ColorButton with
         * checkerboard has issue with transparent colors :(
         */
        tooltip_flags |= ImGuiTooltipFlags_OverridePrevious
    }

    /*
     * Hide previous tooltip from being displayed. We can't easily "reset" the content of a window so we create a new
     * one.
     */
    if (tooltip_flags & ImGuiTooltipFlags_OverridePrevious) != 0 {
        match g.tooltip_previous_window {
            case Some(previous) => {
                if previous.active && !is_window_in_begin_stack(g, previous) {
                    // IMGUI_DEBUG_LOG("[tooltip] '%s' already active, using +1 for this frame\n", window_name);
                    set_window_hidden_and_skip_items_for_current_frame(previous)
                    g.tooltip_override_count += 1
                }
            }
            case None => {}
        }
    }

    window_name_bytes : u8[32]
    window_name := text_buffer.make(window_name_bytes[..])
    if is_dragdrop_tooltip {
        text_buffer.append_format(&window_name, "##Tooltip_DragDrop_%{02}", g.tooltip_override_count)
    }
    else {
        text_buffer.append_format(&window_name, "##Tooltip_%{02}", g.tooltip_override_count)
    }
    flags :: ImGuiWindowFlags_Tooltip
        | ImGuiWindowFlags_NoInputs
        | ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoMove
        | ImGuiWindowFlags_NoResize
        | ImGuiWindowFlags_NoSavedSettings
        | ImGuiWindowFlags_AlwaysAutoResize
        | ImGuiWindowFlags_NoDocking
    _ = begin(g, text_buffer.as_string(&window_name), null, flags | extra_window_flags)
    /*
     * 2023-03-09: Added bool return value to the API, but currently always returning true.
     * If this ever returns false we need to update BeginDragDropSource() accordingly.
     * if (!ret)
     * End();
     * return ret;
     */
    return true
}

end_tooltip :: fn(g : ptr[mut ImGuiContext]) {
    // Mismatched BeginTooltip()/EndTooltip() calls
    assert(
        (current_window_must(g).flags & ImGuiWindowFlags_Tooltip) != 0,
        "Mismatched BeginTooltip()/EndTooltip() calls"
    )
    end(g)
}

set_tooltip :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if !begin_tooltip_ex(g, ImGuiTooltipFlags_OverridePrevious, ImGuiWindowFlags_None) {
        return void
    }
    text(g, format_string, args)
    end_tooltip(g)
}

/*
 * Shortcut to use 'style.HoverFlagsForTooltipMouse' or 'style.HoverFlagsForTooltipNav'.
 * Defaults to == ImGuiHoveredFlags_Stationary | ImGuiHoveredFlags_DelayShort when using the mouse.
 */
set_item_tooltip :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    if is_item_hovered(g, ImGuiHoveredFlags_ForTooltip) {
        set_tooltip(g, format_string, args)
    }
}
