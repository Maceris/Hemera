package imgui

import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: TreeNode, CollapsingHeader, etc.: opening by a click and through
 * set_next_item_open, the open state in the window's storage, tree_push and tree_pop, and CollapsingHeader's close
 * button, upstream's behavior as the expectation. Each runs frames of test_fixtures.hsc's UiFixture.
 */

/** What a tree frame saw of the node: whether it was open, its rectangle and ID, and its child's cursor. */
TreeFrame :: struct {
    open : bool,
    rect : ImRect,
    id : ImGuiID,
    /** Where the child line was put, inside the node when it's open */
    child_pos : ImVec2,
    /** The window's tree depth inside the node */
    child_depth : i32,
    /** The window's tree depth after tree_pop */
    depth_after : i32,
    window : ptr[mut ImGuiWindow]?,
}

/** What a tree frame does before its node: nothing, or a set_next_item_open. */
TreeFrameSetup :: struct {
    set_open : bool,
    open_val : bool,
    open_cond : ImGuiCond,
}

/** A frame of a window "W" at (20, 20), 300 by 200, holding a tree node "Node" with a line of text inside. */
run_tree_frame :: fn(
    g : ptr[mut ImGuiContext],
    mouse : ImVec2,
    down : bool,
    setup : TreeFrameSetup = TreeFrameSetup.{}
) -> TreeFrame {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "W")
    seen := TreeFrame.{}
    window :: get_current_window(g)
    seen.window = window
    if setup.set_open {
        set_next_item_open(g, setup.open_val, setup.open_cond)
    }
    seen.open = tree_node(g, "Node")
    seen.rect = g.last_item_data.rect
    seen.id = g.last_item_data.id
    if seen.open {
        seen.child_pos = window.dc.cursor_pos
        seen.child_depth = window.dc.tree_depth
        text_unformatted(g, "child")
        tree_pop(g)
    }
    seen.depth_after = window.dc.tree_depth
    end(g)
    render(g)
    return seen
}

/** The node's open state as the window's storage has it: -1 when nothing's stored. */
stored_open :: fn(seen : TreeFrame) -> i32 {
    match seen.window {
        case Some(window) => {
            return storage_get_int(&window.state_storage, seen.id, -1)
        }
        case None => {
            return -2
        }
    }
}

tree_node_opens_on_a_click_and_stores_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = run_tree_frame(g, NOWHERE, false)
    closed :: run_tree_frame(g, NOWHERE, false)
    testing.expect(t, !closed.open, "closed at first")
    testing.expect_eq(t, stored_open(closed), -1, "and nothing stored until it's clicked")
    window :: closed.window or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window was begun")
        }
    testing.expect_eq(t, closed.id, im_hash_str("Node", window.id), "its ID is its label's in the window")

    // On the label, past the arrow: toggled when the click is let go, as PressedOnClickRelease is
    label_point :: f32.[closed.rect.min.x + g.font_size * 3, (closed.rect.min.y + closed.rect.max.y) * 0.5]
    pressing :: run_tree_frame(g, label_point, true)
    testing.expect(t, !pressing.open, "not yet while held")
    released :: run_tree_frame(g, label_point, false)
    testing.expect(t, released.open, "opened when let go over it")
    testing.expect_eq(t, stored_open(released), 1, "and stored open under its ID")
    testing.expect(t, (g.last_item_data.status_flags & ImGuiItemStatusFlags_ToggledOpen) == 0, "the text after isn't")

    still :: run_tree_frame(g, NOWHERE, false)
    testing.expect(t, still.open, "it stays open")

    _ = run_tree_frame(g, label_point, true)
    closed_again :: run_tree_frame(g, label_point, false)
    testing.expect(t, !closed_again.open, "a second click closes it")
    testing.expect_eq(t, stored_open(closed_again), 0, "and stores it closed")
    return .Ok
}

tree_node_open_pushes_an_indented_level #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = run_tree_frame(g, NOWHERE, false)
    seen :: run_tree_frame(g, NOWHERE, false, TreeFrameSetup.{set_open = true, open_val = true})
    testing.expect(t, seen.open, "set_next_item_open opened it")
    testing.expect_eq(t, seen.child_depth, 1, "a level deeper inside")
    testing.expect_eq(t, seen.depth_after, 0, "and back after tree_pop")
    testing.expect_eq(t, seen.child_pos.x, seen.rect.min.x + g.style.indent_spacing, "its child indented")
    return .Ok
}

set_next_item_open_conditions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = run_tree_frame(g, NOWHERE, false)

    // Once (and FirstUseEver) only when nothing's stored yet
    once :: run_tree_frame(g, NOWHERE, false, TreeFrameSetup.{set_open = true, open_val = true, open_cond = .Once})
    testing.expect(t, once.open, "Once opens it when nothing's stored")
    testing.expect_eq(t, stored_open(once), 1, "and stores it")
    again :: run_tree_frame(g, NOWHERE, false, TreeFrameSetup.{set_open = true, open_val = false, open_cond = .Once})
    testing.expect(t, again.open, "Once doesn't close it once something's stored")

    // None is Always
    always :: run_tree_frame(g, NOWHERE, false, TreeFrameSetup.{set_open = true, open_val = false})
    testing.expect(t, !always.open, "no condition always applies")
    testing.expect_eq(t, stored_open(always), 0, "and stores it")
    left :: run_tree_frame(g, NOWHERE, false)
    testing.expect(t, !left.open, "it stays as set")
    return .Ok
}

tree_push_and_tree_pop_indent_and_push_an_id #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    _ = begin(g, "W")
    window :: get_current_window(g)
    x0 :: window.dc.cursor_pos.x
    ids0 :: window.id_stack.count
    tree_push(g, "sub")
    testing.expect_eq(t, window.dc.cursor_pos.x, x0 + g.style.indent_spacing, "tree_push indents")
    testing.expect_eq(t, window.dc.tree_depth, 1, "a level deeper")
    testing.expect_eq(t, window.id_stack.count, ids0 + 1, "with its ID pushed")
    inner_id :: get_id(g, "x")
    tree_pop(g)
    testing.expect_eq(t, window.dc.cursor_pos.x, x0, "tree_pop unindents")
    testing.expect_eq(t, window.dc.tree_depth, 0, "back to the top")
    testing.expect_eq(t, window.id_stack.count, ids0, "its ID popped")
    testing.expect(t, get_id(g, "x") != inner_id, "IDs inside were in its scope")
    testing.expect_eq(t, get_tree_node_to_label_spacing(g), g.font_size + g.style.frame_padding.x * 2, "label spacing")
    end(g)
    render(g)
    return .Ok
}

/** What a collapsing header frame saw: whether it was open, its rectangle, and whether it's still visible. */
HeaderFrame :: struct {
    open : bool,
    rect : ImRect,
    cursor_x_after : f32,
}

/** A frame of "W" holding a collapsing header "Header" with a close button over visible. */
run_header_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool, visible : ptr[mut bool]) -> HeaderFrame {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "W")
    seen := HeaderFrame.{}
    seen.open = collapsing_header_bool_ptr(g, "Header", visible)
    seen.rect = g.last_item_data.rect
    seen.cursor_x_after = get_current_window(g).dc.cursor_pos.x
    end(g)
    render(g)
    return seen
}

collapsing_header_opens_without_pushing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    visible := true
    _ = run_header_frame(g, NOWHERE, false, &visible)
    header :: run_header_frame(g, NOWHERE, false, &visible)
    testing.expect(t, !header.open, "closed at first")
    window :: find_window_by_name(g, "W") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window was begun")
        }
    testing.expect_eq(t, header.rect.max.x, window.work_rect.max.x, "framed headers span the work rectangle")

    // A click on its middle opens it, and pushes nothing
    middle :: f32.[(header.rect.min.x + header.rect.max.x) * 0.5, (header.rect.min.y + header.rect.max.y) * 0.5]
    // A frame hovering it first: with a close button it allows overlap, so it's hovered from the frame after
    _ = run_header_frame(g, middle, false, &visible)
    _ = run_header_frame(g, middle, true, &visible)
    opened :: run_header_frame(g, middle, false, &visible)
    testing.expect(t, opened.open, "a click opens it")
    testing.expect_eq(t, opened.cursor_x_after, header.rect.min.x, "and it doesn't indent")
    testing.expect(t, visible, "still visible")

    // A plain one is closed at first, open with DefaultOpen
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    _ = begin(g, "W")
    testing.expect(t, !collapsing_header(g, "Plain"), "closed at first")
    testing.expect(t, collapsing_header(g, "Open", ImGuiTreeNodeFlags_DefaultOpen), "DefaultOpen opens it")
    end(g)
    render(g)
    return .Ok
}

collapsing_header_close_button_hides_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // The button over the header needs ButtonBehavior's AllowOverlap, which the spike's doesn't have
    if !WIDGETS_MAIN_PORTED {
        return testing.skip(t, "needs Widgets: Main's ButtonBehavior")
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    visible := true
    _ = run_header_frame(g, NOWHERE, false, &visible)
    header :: run_header_frame(g, NOWHERE, false, &visible)

    // The close button, a font-size square at its right inside the frame padding
    button_x :: header.rect.max.x - g.style.frame_padding.x - g.font_size
    close_point :: f32.[button_x + g.font_size * 0.5, header.rect.min.y + g.style.frame_padding.y + g.font_size * 0.5]
    _ = run_header_frame(g, close_point, true, &visible)
    _ = run_header_frame(g, close_point, false, &visible)
    testing.expect(t, !visible, "the close button cleared p_visible")
    gone :: run_header_frame(g, NOWHERE, false, &visible)
    testing.expect(t, !gone.open, "and it isn't shown")

    return .Ok
}
