package imgui

import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: Selectable: its span, its highlight and its press, upstream's behavior as the
 * expectation. Each runs frames of test_fixtures.hsc's UiFixture.
 */

/** What a selectable frame saw: whether "Item" was pressed, and its rectangle. */
SelectableFrame :: struct {
    pressed      : bool,
    rect         : ImRect,
    status_flags : ImGuiItemStatusFlags,
    cursor_pos   : ImVec2,
    work_max_x   : f32,
    window       : ptr[mut ImGuiWindow]?,
}

/** A frame of a window "W" at (20, 20), 300 by 200, holding a selectable "Item" over p_selected. */
run_selectable_frame :: fn(
    g : ptr[mut ImGuiContext],
    mouse : ImVec2,
    down : bool,
    p_selected : ptr[mut bool]
) -> SelectableFrame {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "W")
    window :: get_current_window(g)
    seen := SelectableFrame.{window = window}
    seen.cursor_pos = window.dc.cursor_pos
    seen.work_max_x = window.work_rect.max.x
    seen.pressed = selectable_bool_ptr(g, "Item", p_selected)
    seen.rect = g.last_item_data.rect
    seen.status_flags = g.last_item_data.status_flags
    end(g)
    render(g)
    return seen
}

/** Whether a window's draw list has a vertex of a colour. */
draws_color :: fn(window : ptr[mut ImGuiWindow]?, col : u32) -> bool {
    match window {
        case Some(it) => {
            for vtx in it.draw_list.vtx_buffer {
                if vtx.col == col {
                    return true
                }
            }
            return false
        }
        case None => {
            return false
        }
    }
}

selectable_spans_the_line_and_toggles_on_a_click #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    selected := false
    _ = run_selectable_frame(g, NOWHERE, false, &selected)
    seen :: run_selectable_frame(g, NOWHERE, false, &selected)

    // Its box is the rest of the line, grown by half the item spacing each side so the next one touches it
    spacing_l :: im_trunc(g.style.item_spacing.x * 0.5)
    spacing_u :: im_trunc(g.style.item_spacing.y * 0.5)
    testing.expect_eq(t, seen.rect.min.x, seen.cursor_pos.x - spacing_l, "from the cursor, less half the spacing")
    testing.expect_eq(
        t,
        seen.rect.max.x,
        seen.work_max_x + (g.style.item_spacing.x - spacing_l),
        "to the work rectangle's right, and the rest of the spacing"
    )
    testing.expect_eq(t, seen.rect.min.y, seen.cursor_pos.y - spacing_u, "above by half the spacing")
    testing.expect_eq(
        t,
        seen.rect.max.y,
        seen.cursor_pos.y + g.font_size + (g.style.item_spacing.y - spacing_u),
        "a line high and the rest below"
    )
    testing.expect(t, !draws_color(seen.window, get_color_u32(g, .Header)), "not highlighted, unselected")
    testing.expect(t, !draws_color(seen.window, get_color_u32(g, .HeaderHovered)), "nor hovered")

    // Hovered, it's highlighted across its whole box
    middle :: f32.[(seen.rect.min.x + seen.rect.max.x) * 0.5, (seen.rect.min.y + seen.rect.max.y) * 0.5]
    hovered :: run_selectable_frame(g, middle, false, &selected)
    testing.expect(t, !hovered.pressed, "hovering doesn't press it")
    testing.expect(t, draws_color(hovered.window, get_color_u32(g, .HeaderHovered)), "highlighted when hovered")

    // Pressed when the click is let go over it, and the bool form flips its selection
    held :: run_selectable_frame(g, middle, true, &selected)
    testing.expect(t, !held.pressed, "not pressed while held")
    testing.expect(t, draws_color(held.window, get_color_u32(g, .HeaderActive)), "drawn active while held")
    released :: run_selectable_frame(g, middle, false, &selected)
    testing.expect(t, released.pressed, "pressed when let go")
    testing.expect(t, selected, "and selected")
    testing.expect(t, (released.status_flags & ImGuiItemStatusFlags_Edited) != 0, "marked edited")

    // Selected, it's drawn so when the mouse is away
    away :: run_selectable_frame(g, NOWHERE, false, &selected)
    testing.expect(t, !away.pressed, "not pressed again")
    testing.expect(t, draws_color(away.window, get_color_u32(g, .Header)), "highlighted as selected")
    return .Ok
}

selectable_takes_an_explicit_size_and_no_padding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame in 0..<2 {
        g.io.mouse_pos = NOWHERE
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
        set_next_window_size(g, f32.[300, 200])
        _ = begin(g, "W")
        window :: get_current_window(g)
        pos :: window.dc.cursor_pos
        _ = selectable(g, "Sized", false, ImGuiSelectableFlags_NoPadWithHalfSpacing, f32.[50, 30])
        rect :: g.last_item_data.rect
        if frame == 1 {
            testing.expect(t, rect.min.x == pos.x && rect.min.y == pos.y, "at the cursor, unpadded")
            testing.expect(t, rect.max.x == pos.x + 50 && rect.max.y == pos.y + 30, "the size asked")
            testing.expect_eq(t, window.dc.cursor_pos.y, pos.y + 30 + g.style.item_spacing.y, "and laid out so")
        }
        end(g)
        render(g)
    }
    return .Ok
}
