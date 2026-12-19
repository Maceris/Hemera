package imgui

import linear_algebra as linalg from "std:linear_algebra"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: ListBox
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_LIST_BOX_PORTED :: true

// [SECTION] Widgets: ListBox

/*
 * - BeginListBox()
 * - EndListBox()
 * - ListBox()
 */

/*
 * This is essentially a thin wrapper around BeginChild/EndChild with the ImGuiChildFlags_FrameStyle flag for stylistic
 * changes + displaying a label.
 * This handles some subtleties with capturing info from the label.
 * If you don't need a label you can pretty much directly use ImGui::BeginChild() with ImGuiChildFlags_FrameStyle.
 * Tip: To have a list filling the entire window width, use size.x = -FLT_MIN and pass a non-visible label e.g.
 * "##empty"
 * Tip: If your vertical size is calculated from an item count (e.g. 10 * item_height) consider adding a fractional part
 * to facilitate seeing scrolling boundaries (e.g. 10.5f * item_height).
 */
/**
 * BeginListBox: a framed child window to submit a list's items into, with the label at its right.
 *
 * @param label Shown up to any "##", at its right, and its ID.
 * @param size_arg Its size: 0 across for the item width, 0 down for about 7.25 lines; below 0 for that far from the
 *     window's right or bottom.
 * @return Whether it's visible: only then are the items submitted and end_list_box called.
 */
begin_list_box :: fn(g : ptr[mut ImGuiContext], label : string, size_arg : ImVec2 = f32.[0, 0]) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: get_id(g, label)
    label_size :: calc_text_size(g, label, true)

    /*
     * Size default to hold ~7.25 items.
     * Fractional number of items helps seeing that we can scroll down/up without looking at scrollbar.
     */
    size :: im_trunc_vec2(
        calc_item_size(
            g,
            size_arg,
            calc_item_width(g),
            get_text_line_height_with_spacing(g) * 7.25 + style.frame_padding.y * 2
        )
    )
    frame_size :: f32.[size.x, max(size.y, label_size.y)]
    frame_bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + frame_size}
    bb :: ImRect.{
        frame_bb.min,
        frame_bb.max + f32.[if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0 }, 0]
    }
    next_item_data_clear_flags(&g.next_item_data)

    if !is_rect_visible_vec2(g, bb.min, bb.max) {
        item_size(g, rect_get_size(&bb), style.frame_padding.y)
        _ = item_add(g, bb, 0, &frame_bb)
        // We behave like Begin() and need to consume those values
        next_window_data_clear_flags(&g.next_window_data)
        return false
    }

    // FIXME-OPT: We could omit the BeginGroup() if label_size.x == 0.0f but would need to omit the EndGroup() as well.
    begin_group(g)
    if label_size.x > 0 {
        label_pos :: f32.[frame_bb.max.x + style.item_inner_spacing.x, frame_bb.min.y + style.frame_padding.y]
        render_text(g, label_pos, label)
        window.dc.cursor_max_pos = linalg.maximum(window.dc.cursor_max_pos, label_pos + label_size)
        align_text_to_frame_padding(g)
    }

    _ = begin_child_id(g, id, rect_get_size(&frame_bb), ImGuiChildFlags_FrameStyle)
    return true
}

/** EndListBox: the list box begin_list_box began ended; only when it returned true. */
end_list_box :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    assert(
        (window.flags & ImGuiWindowFlags_ChildWindow) != 0,
        "Mismatched BeginListBox/EndListBox calls. Did you test the return value of BeginListBox?"
    )

    end_child(g)
    // This is only required to be able to do IsItemXXX query on the whole ListBox including label
    end_group(g)
}

/**
 * ListBox(items): a list box of strings, one selected.
 *
 * @param current_item The selected item's index, set to the one clicked.
 * @param items The items' labels.
 * @param height_items How many items high it is; below 0 for as many as there are, up to 7.
 * @return Whether the selection changed this frame.
 */
list_box :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    items : string[],
    height_items : i32 = -1
) -> bool {
    items_data := ComboItemsArray.{items}
    value_changed :: list_box_fn(
        g,
        label,
        current_item,
        items_array_getter,
        cast[rawptr](&items_data),
        cast[i32](items.count),
        height_items
    )
    return value_changed
}

/*
 * This is merely a helper around BeginListBox(), EndListBox().
 * Considering using those directly to submit custom data or store selection differently.
 */
/**
 * ListBox(getter): a list box of the items a getter gives, one selected.
 *
 * @param current_item The selected item's index, set to the one clicked.
 * @param getter An item's label, from user_data and its index; null shows "*Unknown item*".
 * @param items_count How many items there are.
 * @param height_in_items_arg How many items high it is; below 0 for as many as there are, up to 7.
 * @return Whether the selection changed this frame.
 */
list_box_fn :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    current_item : ptr[mut i32],
    getter : (fn(user_data : rawptr, idx : i32) -> string?),
    user_data : rawptr,
    items_count : i32,
    height_in_items_arg : i32 = -1
) -> bool {
    // Calculate size from "height_in_items"
    height_in_items :: if height_in_items_arg < 0 { min(items_count, 7) } else { height_in_items_arg }
    height_in_items_f :: cast[f32](height_in_items) + 0.25
    size :: f32.[0, im_trunc(get_text_line_height_with_spacing(g) * height_in_items_f + g.style.frame_padding.y * 2)]

    if !begin_list_box(g, label, size) {
        return false
    }

    /*
     * Assume all items have even height (= 1 line of text). If you need items of different height,
     * you can create a custom version of ListBox() in your code without using the clipper.
     */
    value_changed := false
    clipper := ImGuiListClipper.{}
    // We know exactly our line height here so we pass it as a minor optimization, but generally you don't need to.
    list_clipper_begin(g, &clipper, items_count, get_text_line_height_with_spacing(g))
    list_clipper_include_item_by_index(&clipper, current_item^)
    loop {
        for i in clipper.display_start..<clipper.display_end {
            item_text :: getter(user_data, i) or_else "*Unknown item*"

            push_id_int(g, i)
            item_selected :: i == current_item^
            if selectable(g, item_text, item_selected) {
                current_item^ = i
                value_changed = true
            }
            if item_selected {
                // Until Keyboard/Gamepad Navigation is ported (SetItemDefaultFocus applies a nav init result)
                if IMGUI_NAVIGATION_PORTED {
                    set_item_default_focus(g)
                }
            }
            pop_id(g)
        }
    }
    while list_clipper_step(g, &clipper)
    end_list_box(g)

    if value_changed {
        mark_item_edited(g, g.last_item_data.id)
    }

    return value_changed
}
