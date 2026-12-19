package imgui

import strings from "std:strings"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Text, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_TEXT_PORTED :: true

// [SECTION] Widgets: Text, etc.

/**
 * TextEx: text as it is, "##" included, as an item; wrapped at the window's text wrap position when one is set. Text
 * longer than 2000 bytes that isn't wrapped is clipped a line at a time, measuring only the lines it must.
 *
 * @param flags ImGuiTextFlags_NoWidthForLargeClippedText to leave the lines clipped away out of long text's width.
 */
text_ex :: fn(g : ptr[mut ImGuiContext], text : string, flags : ImGuiTextFlags = ImGuiTextFlags_None) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    // Upstream accepts null ranges and works out the length; a string has both
    bytes :: string_bytes(text)

    text_pos :: f32.[window.dc.cursor_pos.x, window.dc.cursor_pos.y + window.dc.curr_line_text_base_offset]
    wrap_pos_x :: window.dc.text_wrap_pos
    wrap_enabled :: wrap_pos_x >= 0
    if bytes.count <= 2000 || wrap_enabled {
        // Common case
        wrap_width :: if wrap_enabled { calc_wrap_width_for_pos(g, window.dc.cursor_pos, wrap_pos_x) } else { 0.0 }
        text_size :: calc_text_size(g, text, false, wrap_width)

        bb :: ImRect.{text_pos, text_pos + text_size}
        item_size(g, text_size, 0)
        if !item_add(g, bb, 0) {
            return void
        }

        // Render (we don't hide text after ## in this end-user function)
        render_text_wrapped(g, bb.min, text, wrap_width)
    }
    else {
        /*
         * Long text!
         * Perform manual coarse clipping to optimize for long multi-line text
         * - From this point we will only compute the width of lines that are visible. Optimization only available when
         *   word-wrapping is disabled.
         * - We also don't vertically center the text within the line's full height, which is unlikely to matter because
         *   we are likely the biggest and only item on the line.
         * - We use memchr(), pay attention that well optimized versions of those str/mem functions are much faster than
         *   a casually written loop.
         */
        line := cast[usize](0)
        line_height :: get_text_line_height(g)
        text_size := f32.[0, 0]

        // Lines to skip (can't skip when logging text)
        pos := text_pos
        if !g.log_enabled {
            lines_skippable :: cast[i32]((window.clip_rect.min.y - text_pos.y) / line_height)
            if lines_skippable > 0 {
                lines_skipped := cast[i32](0)
                loop {
                    line_text, line_end :: text_line_at(bytes, line)
                    if (flags & ImGuiTextFlags_NoWidthForLargeClippedText) == 0 {
                        text_size.x = max(text_size.x, calc_text_size(g, line_text).x)
                    }
                    line = line_end + 1
                    lines_skipped += 1
                }
                while line < bytes.count && lines_skipped < lines_skippable
                pos.y += cast[f32](lines_skipped) * line_height
            }
        }

        // Lines to render
        if line < bytes.count {
            line_rect := ImRect.{pos, pos + f32.[FLT_MAX, line_height]}
            loop {
                if is_clipped_ex(g, line_rect, 0) {
                    break
                }

                line_text, line_end :: text_line_at(bytes, line)
                text_size.x = max(text_size.x, calc_text_size(g, line_text).x)
                render_text(g, pos, line_text, false)
                line = line_end + 1
                line_rect.min.y += line_height
                line_rect.max.y += line_height
                pos.y += line_height
            }
            while line < bytes.count

            // Count remaining lines
            lines_skipped := cast[i32](0)
            loop {
                line_text, line_end :: text_line_at(bytes, line)
                if (flags & ImGuiTextFlags_NoWidthForLargeClippedText) == 0 {
                    text_size.x = max(text_size.x, calc_text_size(g, line_text).x)
                }
                line = line_end + 1
                lines_skipped += 1
            }
            while line < bytes.count
            pos.y += cast[f32](lines_skipped) * line_height
        }
        text_size.y = (pos - text_pos).y

        bb :: ImRect.{text_pos, text_pos + text_size}
        item_size(g, text_size, 0)
        _ = item_add(g, bb, 0)
    }
}

/**
 * The line of text starting at a byte, up to the next '\n' (upstream's ImMemchr) or the text's end, and where it ends:
 * the index of that '\n', or the text's count.
 */
text_line_at :: fn(bytes : u8[], line : usize) -> (text : string, end : usize) {
    line_end :: strings.find(string_of_bytes(bytes), "\n", line) or_else bytes.count
    // Bounds: find's result is past line and within the text
    if line > line_end || line_end > bytes.count {
        return "", bytes.count
    }
    return string_of_bytes(bytes[line..<line_end]), line_end
}

/*
 * Note that all functions taking format strings in the API may be passed ("%s", text) or ("%.*s", text_len, text),
 * which will automatically bypass the formatter.
 */
/** TextUnformatted: text as it is, "##" included, with no formatting; the same as text(g, "%", text). */
text_unformatted :: fn(g : ptr[mut ImGuiContext], text : string) {
    text_ex(g, text, ImGuiTextFlags_NoWidthForLargeClippedText)
}

/**
 * Text, and TextV: formatted text, "##" included, as an item.
 *
 * @param format_string A format string (format_strings.md), a % for each of args; "%" with one string shows it as is,
 *     unformatted.
 */
text :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    formatted :: im_format_string_to_temp_buffer(g, format_string, args)
    text_ex(g, formatted, ImGuiTextFlags_NoWidthForLargeClippedText)
}

/** TextColored, and TextColoredV: text(), in col rather than the style's text colour. */
text_colored :: fn(g : ptr[mut ImGuiContext], col : ImVec4, format_string : string, args : any...) {
    push_style_color(g, .Text, col)
    text(g, format_string, args)
    pop_style_color(g)
}

/** TextDisabled, and TextDisabledV: text(), in the style's disabled text colour. */
text_disabled :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    push_style_color(g, .Text, g.style.colors[cast[usize](ImGuiCol.TextDisabled)])
    text(g, format_string, args)
    pop_style_color(g)
}

/**
 * TextWrapped, and TextWrappedV: text(), wrapped at the window's right edge, or at the text wrap position already
 * pushed if there's one.
 */
text_wrapped :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    // Keep existing wrap position if one is already set
    need_backup :: current_window_must(g).dc.text_wrap_pos < 0
    if need_backup {
        push_text_wrap_pos(g, 0)
    }
    text(g, format_string, args)
    if need_backup {
        pop_text_wrap_pos(g)
    }
}

/*
 * align_x: 0.0f = left, 0.5f = center, 1.0f = right.
 * width < 0.0f (e.g. -FLT_MIN): shortcut for get_content_region_avail().x
 * FIXME-WIP: Works but API is likely to be reworked. This is designed for 1 item on the line. (#7024, #9455)
 */
/**
 * TextAligned, and TextAlignedV: one line of formatted text aligned in a width, cut with an ellipsis when it doesn't
 * fit, its whole text then shown in a tooltip when hovered.
 *
 * @param align_x 0 at the left, 0.5 centred, 1 at the right.
 * @param width In pixels; below 0 for that far from the right of the available region, as calc_item_size has it.
 */
text_aligned :: fn(g : ptr[mut ImGuiContext], align_x : f32, width : f32, format_string : string, args : any...) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    formatted :: im_format_string_to_temp_buffer(g, format_string, args)
    text_size :: calc_text_size(g, formatted)

    size :: calc_item_size(g, f32.[width, 0], 0, text_size.y)
    pos := f32.[window.dc.cursor_pos.x, window.dc.cursor_pos.y + window.dc.curr_line_text_base_offset]
    pos_max :: f32.[pos.x + size.x, window.clip_rect.max.y]

    window.dc.cursor_max_pos.x = max(window.dc.cursor_max_pos.x, pos.x + text_size.x)
    window.dc.ideal_max_pos.x = max(window.dc.ideal_max_pos.x, pos.x + text_size.x)
    backup_max_pos :: window.dc.cursor_max_pos
    item_size(g, size)
    is_visible :: item_add(g, ImRect.{pos, pos + size}, 0)
    /*
     * Cancel out extending content to 'size' to use 'text_size' allowing auto-resize to function with align_x > 0.0f
     */
    window.dc.cursor_max_pos.x = backup_max_pos.x
    if !is_visible {
        return void
    }

    if align_x > 0 && text_size.x < size.x {
        pos.x += im_trunc((size.x - text_size.x) * align_x)
    }
    render_text_ellipsis(g, window.draw_list, pos, pos_max, pos_max.x, formatted, &text_size)

    if size.x < text_size.x
        && is_item_hovered(
            g,
            ImGuiHoveredFlags_NoNavOverride | ImGuiHoveredFlags_AllowWhenDisabled | ImGuiHoveredFlags_ForTooltip
        ) {
        set_tooltip(g, "%", formatted)
    }
}

// Add a label+text combo aligned to other label+value widgets
/**
 * LabelText, and LabelTextV: formatted text in a frame's place, the item width wide, and a label after it, as other
 * labelled widgets are laid out.
 *
 * @param label Shown after the value, up to any "##".
 */
label_text :: fn(g : ptr[mut ImGuiContext], label : string, format_string : string, args : any...) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    style :: &g.style
    w :: calc_item_width(g)

    value_text :: im_format_string_to_temp_buffer(g, format_string, args)
    value_size :: calc_text_size(g, value_text, false)
    label_bytes :: string_bytes(label)
    label_shown :: string_of_bytes(label_bytes[0..<find_rendered_text_end(label_bytes)])
    label_size :: calc_text_size(g, label_shown, false)

    pos :: window.dc.cursor_pos
    value_bb :: ImRect.{pos, pos + f32.[w, value_size.y + style.frame_padding.y * 2]}
    total_bb :: ImRect.{
        pos,
        pos
            + f32.[
                w + (if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0.0 }),
                max(value_size.y, label_size.y) + style.frame_padding.y * 2
            ]
    }
    item_size_rect(g, total_bb, style.frame_padding.y)
    if !item_add(g, total_bb, 0) {
        return void
    }

    // Render
    render_text_clipped(g, value_bb.min + style.frame_padding, value_bb.max, value_text, &value_size, f32.[0, 0])
    if label_size.x > 0 {
        render_text(
            g,
            f32.[value_bb.max.x + style.item_inner_spacing.x, value_bb.min.y + style.frame_padding.y],
            label_shown,
            false
        )
    }
}

// Text with a little bullet aligned to the typical tree node.
/** BulletText, and BulletTextV: formatted text after a bullet, lined up with tree nodes' labels. */
bullet_text :: fn(g : ptr[mut ImGuiContext], format_string : string, args : any...) {
    window :: get_current_window(g)
    if window.skip_items {
        return void
    }

    style :: &g.style

    formatted :: im_format_string_to_temp_buffer(g, format_string, args)
    label_size :: calc_text_size(g, formatted, false)
    // Empty text doesn't add padding
    total_size :: f32.[
        g.font_size + (if label_size.x > 0 { label_size.x + style.frame_padding.x * 2 } else { 0.0 }),
        label_size.y
    ]
    pos := window.dc.cursor_pos
    pos.y += window.dc.curr_line_text_base_offset
    item_size(g, total_size, 0)
    bb :: ImRect.{pos, pos + total_size}
    if !item_add(g, bb, 0) {
        return void
    }

    // Render
    text_col :: get_color_u32(g, .Text)
    render_bullet(
        window.draw_list,
        bb.min + f32.[style.frame_padding.x + g.font_size * 0.5, g.font_size * 0.5],
        text_col
    )
    render_text(g, bb.min + f32.[g.font_size + style.frame_padding.x * 2, 0], formatted, false)
}
