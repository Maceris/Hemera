package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp: Text and Button so far.
 */

// [SECTION] Widgets: Text, etc.

/**
 * TextUnformatted: a line of text, as is; text after "##" is shown, as upstream's shows it. Text, which formats its
 * values into it first, isn't ported yet.
 */
text_unformatted :: fn(g : ptr[mut ImGuiContext], line : string) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }
    bytes :: string_bytes(line)
    text_pos :: window.dc.cursor_pos + f32.[0, window.dc.curr_line_text_base_offset]
    size :: font_calc_text_size_a(g.atlas, g.font_size, bytes)
    text_size :: f32.[im_trunc(size.x + 0.99999), size.y]
    bb :: ImRect.{text_pos, text_pos + text_size}
    item_size(g, text_size, 0)
    if !item_add(g, bb, 0) {
        return void
    }
    draw_list_add_text_font(&window.draw_list, g.atlas, g.font_size, bb.min, get_color_u32(g, .Text), bytes)
}

// [SECTION] Widgets: Main

/** What ButtonBehavior says. */
ButtonState :: struct {
    pressed : bool,
    hovered : bool,
    held : bool,
}

/**
 * ButtonBehavior, for the left mouse button and its default, ImGuiButtonFlags_PressedOnClickRelease: held from a
 * click on it, pressed when let go over it.
 *
 * Upstream gives hovered and held through out-pointers; a struct does here.
 */
button_behavior :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> ButtonState {
    window :: get_current_window(g)
    state := ButtonState.{hovered = item_hoverable(g, bb, id)}
    if state.hovered && g.io.mouse_clicked[0] {
        set_active_id(g, id, window)
        focus_window(g, window)
    }
    if g.active_id == id {
        if g.io.mouse_down[0] {
            state.held = true
        }
        else {
            if state.hovered && g.io.mouse_released[0] {
                state.pressed = true
            }
            clear_active_id(g)
        }
    }
    return state
}

/**
 * Button: a framed label that's pressed by a click let go over it.
 *
 * @param label Shown, up to any "##", and its ID within the window.
 * @param size_arg 0 for each side to fit the label, below 0 for that far from the window's right or bottom.
 * @return Whether it was pressed this frame.
 */
button :: fn(g : ptr[mut ImGuiContext], label : string, size_arg : ImVec2 = f32.[0, 0]) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }
    style :: &g.style
    id :: window_get_id(window, label)
    label_size :: calc_text_size(g, label, true)
    pos := window.dc.cursor_pos
    if window.dc.curr_line_text_base_offset > style.frame_padding.y {
        pos.y += window.dc.curr_line_text_base_offset - style.frame_padding.y
    }
    size :: calc_item_size(
        g,
        size_arg,
        label_size.x + style.frame_padding.x * 2,
        label_size.y + style.frame_padding.y * 2
    )
    bb :: ImRect.{pos, pos + size}
    item_size(g, size, style.frame_padding.y)
    if !item_add(g, bb, id) {
        return false
    }
    state :: button_behavior(g, bb, id)
    col :: get_color_u32(
        g,
        if state.held && state.hovered {
            ImGuiCol.ButtonActive
        }
        else if state.hovered {
            ImGuiCol.ButtonHovered
        }
        else {
            ImGuiCol.Button
        }
    )
    render_frame(g, bb.min, bb.max, col, true, style.frame_rounding)
    render_text_clipped(
        g,
        bb.min + style.frame_padding,
        bb.max - style.frame_padding,
        label,
        style.button_text_align,
        bb
    )
    return state.pressed
}
