package imgui

import testing from "std:testing"

/*
 * Tests of MAIN CODE's windows: Begin and End, child windows, the window setters, collapsing and resizing, upstream's
 * behavior as the expectation. Each runs frames of tests.hsc's UiFixture.
 */

/** A frame with the mouse where asked: a window "W", at (20, 20) the first time, holding a line of text. */
run_window_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool) -> ptr[mut ImGuiWindow] {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    _ = begin(g, "W")
    text_unformatted(g, "Hello, Hemera")
    window :: get_current_window(g)
    end(g)
    render(g)
    return window
}

/** Where nothing is: no window there, and no item. */
NOWHERE :: f32.[600, 400]

finds_windows_by_name_and_id #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    testing.expect(t, find_window_by_name(g, "W") == window, "by its name")
    testing.expect(t, find_window_by_id(g, im_hash_str("W", 0)) == window, "by its name's hash")
    testing.expect(t, find_window_by_name(g, "X") == null, "not a window never begun")
    testing.expect_eq(t, window.id, im_hash_str("W", 0), "its ID is its name's hash")
    testing.expect_eq(t, g.windows.count, 2, "one window, and the implicit \"Debug##Default\" new_frame begins")
    testing.expect_eq(t, g.current_window_stack.count, 0, "none begun after the frame")
    testing.expect(t, g.current_window == null, "so none current")
    return .Ok
}

a_new_window_is_hidden_for_its_first_frame_and_then_fits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    first :: run_window_frame(g, NOWHERE, false)
    testing.expect(t, first.hidden, "hidden while it measures")
    draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    testing.expect_eq(t, draw_data.cmd_lists.count, 0, "so not drawn")

    second :: run_window_frame(g, NOWHERE, false)
    testing.expect(t, !second.hidden && second.active, "then shown")
    text_width :: calc_text_size(g, "Hello, Hemera").x
    testing.expect_eq(
        t,
        second.size.x,
        im_trunc(text_width + g.style.window_padding.x * 2),
        "as wide as its text and padding"
    )
    testing.expect(t, second.title_bar_height > 0 && second.size.y > second.title_bar_height, "a title bar and more")
    return .Ok
}

window_setters_move_and_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    _ = run_window_frame(g, NOWHERE, false)

    set_window_pos_str(g, "W", f32.[100.7, 50.2])
    testing.expect(t, window.pos.x == 100 && window.pos.y == 50, "set_window_pos moves it, truncated")
    set_window_size_str(g, "W", f32.[200, 150])
    testing.expect(t, window.size_full.x == 200 && window.size_full.y == 150, "set_window_size sizes it")
    _ = run_window_frame(g, NOWHERE, false)
    testing.expect(t, window.pos.x == 100 && window.pos.y == 50, "FirstUseEver doesn't put it back")
    testing.expect(t, window.size.x == 200 && window.size.y == 150, "and it keeps the size")

    // Once is spent by any setting of the position, as FirstUseEver's
    set_window_pos_window(g, window, f32.[10, 10], ImGuiCond.Once)
    testing.expect(t, window.pos.x == 100 && window.pos.y == 50, "Once doesn't apply after the position was set")
    set_window_pos_window(g, window, f32.[10, 10])
    testing.expect(t, window.pos.x == 10 && window.pos.y == 10, "with no condition it always does")

    // Inside the window, the current-window forms
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    set_next_window_size(g, f32.[180, 120])
    _ = begin(g, "W")
    testing.expect(t, get_window_width(g) == 180 && get_window_height(g) == 120, "set_next_window_size sizes it")
    testing.expect(t, get_window_pos(g).x == 10, "get_window_pos is where it is")
    testing.expect(t, !is_window_collapsed(g) && !is_window_appearing(g), "neither collapsed nor appearing")
    end(g)
    render(g)
    return .Ok
}

child_windows_sit_at_the_cursor_and_take_its_room #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    child : ptr[mut ImGuiWindow]? = null
    parent : ptr[mut ImGuiWindow]? = null
    cursor_before : ImVec2
    cursor_after : ImVec2
    for frame in 0..<3 {
        g.io.mouse_pos = NOWHERE
        new_frame(g)
        set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
        set_next_window_size(g, f32.[300, 200])
        _ = begin(g, "Parent")
        parent = get_current_window(g)
        cursor_before = get_current_window(g).dc.cursor_pos
        if begin_child(g, "child", f32.[100, 50], ImGuiChildFlags_Borders) {
            child = get_current_window(g)
            text_unformatted(g, "inside")
        }
        end_child(g)
        cursor_after = get_current_window(g).dc.cursor_pos
        end(g)
        render(g)
    }
    c :: child or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the child was begun")
        }
    p :: parent or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the parent was begun")
        }
    testing.expect(t, c.parent_window == p && c.root_window == p, "its parent and root are the window it's in")
    testing.expect(t, (c.flags & ImGuiWindowFlags_ChildWindow) != 0, "it's a child window")
    testing.expect(t, c.pos.x == cursor_before.x && c.pos.y == cursor_before.y, "where the parent's cursor was")
    testing.expect(t, c.size.x == 100 && c.size.y == 50, "the size asked")
    testing.expect_eq(
        t,
        cursor_after.y,
        cursor_before.y + 50 + g.style.item_spacing.y,
        "the parent's cursor moved below it"
    )
    testing.expect(t, find_window_by_name(g, window_name(c)) == c, "found by its name, built from its parent's")
    testing.expect(t, p.dc.child_windows.count == 1, "its parent lists it")
    return .Ok
}

collapses_by_its_collapse_button #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    _ = run_window_frame(g, NOWHERE, false)
    expanded_height :: window.size.y

    // The collapse button is at the title bar's left, inside the frame padding, a font size square
    button :: window.pos + g.style.frame_padding + f32.[g.font_size, g.font_size] * 0.5
    _ = run_window_frame(g, button, false)
    _ = run_window_frame(g, button, true)
    _ = run_window_frame(g, button, false)
    _ = run_window_frame(g, NOWHERE, false)
    testing.expect(t, window.collapsed, "a click collapses it")
    testing.expect_eq(t, window.size.y, window.title_bar_height, "to its title bar")

    _ = run_window_frame(g, button, false)
    _ = run_window_frame(g, button, true)
    _ = run_window_frame(g, button, false)
    _ = run_window_frame(g, NOWHERE, false)
    testing.expect(t, !window.collapsed, "another opens it")
    testing.expect_eq(t, window.size.y, expanded_height, "to the height it had")

    set_window_collapsed_window(window, true)
    _ = run_window_frame(g, NOWHERE, false)
    testing.expect(t, window.collapsed, "set_window_collapsed collapses it at its next Begin")
    return .Ok
}

resizes_by_its_corner_grip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    _ = run_window_frame(g, NOWHERE, false)
    size_before :: window.size_full

    // The bottom right grip (handle 7, corner 0), just inside the corner
    corner :: window.pos + window.size - f32.[3, 3]
    _ = run_window_frame(g, corner, false)
    _ = run_window_frame(g, corner, true)
    testing.expect_eq(t, g.active_id, get_window_resize_handle_id(window, 7), "holding the grip makes it active")
    _ = run_window_frame(g, corner + f32.[40, 30], true)
    _ = run_window_frame(g, corner + f32.[40, 30], false)
    testing.expect(
        t,
        window.size_full.x == size_before.x + 40 && window.size_full.y == size_before.y + 30,
        "dragged larger"
    )
    testing.note(t, "size before %, after %, click offset %", size_before, window.size_full, g.active_id_click_offset)
    testing.expect(t, window.auto_fit_frames_x <= 0 && window.auto_fit_frames_y <= 0, "and no longer fitted")
    return .Ok
}

reading_the_window_after_begin_leaves_the_title_bar_hovered #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    _ = run_window_frame(g, NOWHERE, false)
    title_bar :: window.pos + f32.[30, 5]
    _ = run_window_frame(g, title_bar, false)

    // Upstream's getters read g.CurrentWindow, so they leave WriteAccessed alone, which IsItemHovered reads
    g.io.mouse_pos = title_bar
    new_frame(g)
    _ = begin(g, "W")
    _ = get_scroll_y(g)
    _ = get_cursor_pos(g)
    _ = get_id(g, "x")
    testing.expect(t, !window.write_accessed, "reading the window doesn't mark it written")
    testing.expect(t, is_item_hovered(g), "so the title bar is still the hovered item")
    end(g)
    render(g)
    return .Ok
}

an_empty_child_and_resize_grips_leave_no_nav_layer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    // No title bar, whose collapse button is a Menu layer item upstream too
    _ = begin(g, "W", null, ImGuiWindowFlags_NoTitleBar)
    window :: get_current_window(g)
    testing.expect_eq(t, window.dc.nav_layers_active_mask_next, 0, "resize grips are added with NoNav")
    _ = begin_child(g, "child", f32.[50, 50])
    end_child(g)
    testing.expect_eq(t, window.dc.nav_layers_active_mask_next, 0, "and so is an empty child, in its parent")
    testing.expect(t, (g.last_item_data.item_flags & ImGuiItemFlags_NoNav) != 0, "which it says")
    end(g)
    render(g)
    return .Ok
}

a_window_renamed_shorter_reads_its_new_name #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    window :: run_window_frame(g, NOWHERE, false)
    testing.expect_eq(t, window_name(window), "W", "its name")
    window.name = im_strdupcpy(g, window.name, null, "A longer name")
    window.name = im_strdupcpy(g, window.name, null, "Short")
    testing.expect_eq(t, window_name(window), "Short", "up to the first 0, as strlen reads it")
    return .Ok
}
