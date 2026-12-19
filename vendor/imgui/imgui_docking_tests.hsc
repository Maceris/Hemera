package imgui

import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"

/*
 * Tests of the DOCKING section, upstream's behavior as the expectation: windows docked by the DockBuilder API into a
 * DockSpace, a window docked into another by dragging its title bar onto a drop target, undocking, and dock nodes
 * written to .ini text and read back. Each runs frames of test_fixtures.hsc's UiFixture with docking enabled.
 */

/** Where no window is in the docking tests' frames. */
DOCK_NOWHERE :: f32.[630, 470]

/** A fixture with docking enabled (io.config_flags' ImGuiConfigFlags_DockingEnable). */
new_docking_ui :: fn() -> ptr[mut UiFixture] {
    ui :: new_ui()
    ui.g.io.config_flags |= ImGuiConfigFlags_DockingEnable
    return ui
}

/** The dockspace the dockspace frames submit, in their host window. */
DockSpaceLayout :: struct {
    dockspace_id : ImGuiID,
    left_id : ImGuiID,
    right_id : ImGuiID,
}

/**
 * A frame with a window "Host" at (10, 10), 500 by 300, holding a dockspace, and windows "A" and "B" after it. With
 * build, the dockspace is first made by the DockBuilder API, split in two along X, "A" docked left and "B" right.
 */
dockspace_frame :: fn(g : ptr[mut ImGuiContext], layout : ptr[mut DockSpaceLayout], build : bool) {
    g.io.mouse_pos = DOCK_NOWHERE
    new_frame(g)
    set_next_window_pos(g, f32.[10, 10], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[500, 300], ImGuiCond.FirstUseEver)
    _ = begin(g, "Host")
    layout.dockspace_id = get_id(g, "MyDockSpace")
    if build {
        _ = dock_builder_add_node(g, layout.dockspace_id, ImGuiDockNodeFlags_DockSpace)
        dock_builder_set_node_size(g, layout.dockspace_id, f32.[480, 260])
        layout.left_id = dock_builder_split_node(g, layout.dockspace_id, .Left, 0.40, null, &layout.right_id)
        dock_builder_dock_window(g, "A", layout.left_id)
        dock_builder_dock_window(g, "B", layout.right_id)
        dock_builder_finish(g, layout.dockspace_id)
    }
    _ = dock_space(g, layout.dockspace_id)
    end(g)
    _ = begin(g, "A")
    text_unformatted(g, "A's text")
    end(g)
    _ = begin(g, "B")
    text_unformatted(g, "B's text")
    end(g)
    render(g)
}

/** A window by name, or the test failed. */
dock_test_window :: fn(t : ptr[mut testing.T], g : ptr[mut ImGuiContext], name : string) -> ptr[mut ImGuiWindow]? {
    match find_window_by_name(g, name) {
        case Some(it) => return it
        case None => {
            testing.expect(t, false, "the window exists")
            return null
        }
    }
}

docks_windows_into_a_dockspace_with_the_dock_builder #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_docking_ui()
    defer free_ui(ui)
    g :: ui.g
    layout := DockSpaceLayout.{}
    dockspace_frame(g, &layout, true)
    for frame_n in 0..<3 {
        dockspace_frame(g, &layout, false)
    }

    root :: dock_builder_get_node(g, layout.dockspace_id) or_else compute[ptr[mut ImGuiDockNode]] {
            return testing.require(t, false, "the dockspace's node")
        }
    testing.expect(t, dock_node_is_dock_space(root) && dock_node_is_root_node(root), "a dockspace, at its tree's root")
    testing.expect(t, dock_node_is_split_node(root) && root.split_axis == .X, "split along X")
    testing.expect(t, layout.left_id != 0 && layout.right_id != 0 && layout.left_id != layout.right_id, "in two nodes")
    testing.expect(t, root.child_nodes[0] == dock_builder_get_node(g, layout.left_id), "the left one first")
    testing.expect(t, root.child_nodes[1] == dock_builder_get_node(g, layout.right_id), "the right one second")

    a :: dock_test_window(t, g, "A") or_return .Ok
    b :: dock_test_window(t, g, "B") or_return .Ok
    host :: dock_test_window(t, g, "Host") or_return .Ok
    testing.expect(t, a.dock_is_active && b.dock_is_active, "both windows docked")
    testing.expect_eq(t, a.dock_id, layout.left_id, "A into the left node")
    testing.expect_eq(t, b.dock_id, layout.right_id, "B into the right node")
    a_node :: a.dock_node or_else compute[ptr[mut ImGuiDockNode]] {
            return testing.require(t, false, "A's node")
        }
    testing.expect(t, dock_node_get_root_node(a_node) == root, "in the dockspace's tree")
    testing.expect(t, (a.flags & ImGuiWindowFlags_ChildWindow) != 0, "a docked window is a child of its host")
    testing.expect(t, a.pos.x < b.pos.x && a.pos.y == b.pos.y, "A left of B, side by side")
    testing.expect(t, a.size.x < b.size.x, "A takes 40% of the width")
    host_rect :: window_rect(host)
    testing.expect(
        t,
        rect_contains_rect(&host_rect, window_rect(a)) && rect_contains_rect(&host_rect, window_rect(b)),
        "both within the dockspace's window"
    )
    testing.expect(
        t,
        a.pos.x == root.pos.x && b.pos.x + b.size.x == root.pos.x + root.size.x,
        "filling the dockspace from edge to edge"
    )
    return .Ok
}

/** A frame with floating windows "A" at (20, 20) and "B" at (300, 60), each 200 by 150, and the mouse as asked. */
floating_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool) {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[200, 150], ImGuiCond.FirstUseEver)
    _ = begin(g, "A")
    text_unformatted(g, "A's text")
    end(g)
    set_next_window_pos(g, f32.[300, 60], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[200, 150], ImGuiCond.FirstUseEver)
    _ = begin(g, "B")
    text_unformatted(g, "B's text")
    end(g)
    render(g)
}

/** A drag of the mouse, button held, from one point to another over steps frames, let go over two more. */
drag_frames :: fn(g : ptr[mut ImGuiContext], from : ImVec2, to : ImVec2, steps : i32) {
    floating_frame(g, from, false)
    floating_frame(g, from, true)
    for step in 1..=steps {
        floating_frame(g, from + (to - from) * (cast[f32](step) / cast[f32](steps)), true)
    }
    floating_frame(g, to, true)
    floating_frame(g, to, false)
    floating_frame(g, to, false)
}

docks_a_window_dragged_by_its_title_bar_onto_another #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_docking_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame_n in 0..<3 {
        floating_frame(g, DOCK_NOWHERE, false)
    }
    a :: dock_test_window(t, g, "A") or_return .Ok
    b :: dock_test_window(t, g, "B") or_return .Ok
    testing.expect(t, a.dock_node == null && b.dock_node == null, "floating to start with")

    // A's title bar, let go on the drop target in B's middle (docking as a tab)
    grab :: a.pos + f32.[40, a.title_bar_height * 0.5]
    b_center :: b.pos + b.size * 0.5
    drag_frames(g, grab, b_center, 8)

    a_node :: a.dock_node or_else compute[ptr[mut ImGuiDockNode]] {
            return testing.require(t, false, "A docked")
        }
    testing.expect(t, b.dock_node == a_node, "into B's node")
    testing.expect_eq(t, a_node.windows.count, 2, "the node holds both")
    testing.expect(t, dock_node_is_leaf_node(a_node) && dock_node_is_floating_node(a_node), "a floating leaf node")
    host_window :: a_node.host_window or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the node's host window")
        }
    testing.expect(t, host_window.pos.x == 300 && host_window.pos.y == 60, "hosted where B was")
    testing.expect(t, a.dock_is_active && b.dock_is_active, "both active in it")
    tab_bar :: a_node.tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "its tab bar")
        }
    testing.expect_eq(t, tab_bar.tabs.count, 2, "a tab each")
    testing.expect(t, a_node.visible_window == a, "the dropped window selected")
    return .Ok
}

docks_a_window_dragged_onto_a_side_drop_target_into_a_split #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_docking_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame_n in 0..<3 {
        floating_frame(g, DOCK_NOWHERE, false)
    }
    a :: dock_test_window(t, g, "A") or_return .Ok
    b :: dock_test_window(t, g, "B") or_return .Ok

    // The drop targets are a cross in the middle of B; the one right of the middle splits B with A on the right
    b_center :: b.pos + b.size * 0.5
    right_rect := ImRect.{}
    _ = dock_node_calc_drop_rects_and_test_mouse_pos(g, window_rect(b), .Right, &right_rect, false, null)
    right_target :: rect_get_center(&right_rect)
    testing.expect(
        t,
        right_target.x > b_center.x && right_target.y == b_center.y,
        "the right target right of B's middle"
    )

    drag_frames(g, a.pos + f32.[40, a.title_bar_height * 0.5], right_target, 8)

    a_node :: a.dock_node or_else compute[ptr[mut ImGuiDockNode]] {
            return testing.require(t, false, "A docked")
        }
    b_node :: b.dock_node or_else compute[ptr[mut ImGuiDockNode]] {
            return testing.require(t, false, "B docked")
        }
    testing.expect(t, a_node != b_node, "each in a node of its own")
    root :: dock_node_get_root_node(a_node)
    testing.expect(t, dock_node_get_root_node(b_node) == root && root.split_axis == .X, "split along X")
    testing.expect(t, root.child_nodes[0] == b_node && root.child_nodes[1] == a_node, "B left, A right")
    testing.expect(t, a.pos.x > b.pos.x, "A to the right of B")
    return .Ok
}

undocks_a_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_docking_ui()
    defer free_ui(ui)
    g :: ui.g
    layout := DockSpaceLayout.{}
    dockspace_frame(g, &layout, true)
    dockspace_frame(g, &layout, false)
    a :: dock_test_window(t, g, "A") or_return .Ok
    b :: dock_test_window(t, g, "B") or_return .Ok
    testing.expect(t, a.dock_is_active, "docked to start with")

    dock_context_queue_undock_window(g, a)
    dockspace_frame(g, &layout, false)
    dockspace_frame(g, &layout, false)
    testing.expect(t, a.dock_node == null && a.dock_id == 0, "A out of its node, its dock ID cleared")
    testing.expect(t, !a.dock_is_active && (a.flags & ImGuiWindowFlags_ChildWindow) == 0, "a floating window again")
    /*
     * The emptied left node isn't the central one (the split left that to the right node, which inherited the
     * dockspace's), so it's removed, and its sibling merged back into the dockspace's node with B
     */
    testing.expect(t, dock_builder_get_node(g, layout.left_id) == null, "the emptied left node removed")
    testing.expect(t, dock_builder_get_node(g, layout.right_id) == null, "the right one merged into its parent")
    testing.expect(t, b.dock_is_active && b.dock_id == layout.dockspace_id, "B docked in the dockspace's node now")

    // dock_builder_dock_window with node 0 undocks too, from the window's next Begin
    dock_builder_dock_window(g, "B", 0)
    dockspace_frame(g, &layout, false)
    dockspace_frame(g, &layout, false)
    testing.expect(t, b.dock_node == null && !b.dock_is_active, "B undocked by the builder")
    return .Ok
}

round_trips_dock_nodes_through_ini_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    first :: new_docking_ui()
    layout := DockSpaceLayout.{}
    dockspace_frame(first.g, &layout, true)
    for frame_n in 0..<3 {
        dockspace_frame(first.g, &layout, false)
    }
    saved :: strings.clone(save_ini_settings_to_memory(first.g)) or_else compute[string] {
            free_ui(first)
            return testing.require(t, false, "a copy of the text")
        }
    defer free_string(saved)
    free_ui(first)

    testing.expect(t, strings.contains(saved, "[Docking][Data]\n"), "a docking section")
    host_id :: im_hash_str("Host", 0)
    testing.expect(t, strings.contains(saved, "DockSpace "), "the dockspace's line")
    testing.expect(t, strings.contains(saved, " Split=X"), "split along X")
    testing.expect(t, strings.contains(saved, " CentralNode=1"), "a central node")
    window_line_buf : u8[64]
    expect_contains_format(t, saved, window_line_buf[..], " Window=0x%{08X}", host_id, "in the host window")
    expect_contains_format(t, saved, window_line_buf[..], " ID=0x%{08X}", layout.dockspace_id, "the dockspace's ID")
    expect_contains_format(t, saved, window_line_buf[..], " Parent=0x%{08X}", layout.dockspace_id, "nodes under it")
    expect_contains_format(t, saved, window_line_buf[..], "DockId=0x%{08X},", layout.left_id, "A's dock ID kept")
    expect_contains_format(t, saved, window_line_buf[..], "DockId=0x%{08X},", layout.right_id, "B's dock ID kept")

    second :: new_docking_ui()
    defer free_ui(second)
    g :: second.g
    load_ini_settings_from_memory(g, saved)
    testing.expect_eq(t, g.dock_context.nodes_settings.count, 3, "three nodes read")
    root :: dock_builder_get_node(g, layout.dockspace_id) or_else compute[ptr[mut ImGuiDockNode]] {
            return testing.require(t, false, "the dockspace's node built from the settings")
        }
    testing.expect(t, dock_node_is_split_node(root) && root.split_axis == .X, "split along X again")

    // The dockspace and windows submitted as before, without the builder
    second_layout := DockSpaceLayout.{}
    for frame_n in 0..<3 {
        dockspace_frame(g, &second_layout, false)
    }
    testing.expect_eq(t, second_layout.dockspace_id, layout.dockspace_id, "the same dockspace")
    a :: dock_test_window(t, g, "A") or_return .Ok
    b :: dock_test_window(t, g, "B") or_return .Ok
    testing.expect(t, a.dock_is_active && a.dock_id == layout.left_id, "A docked left again")
    testing.expect(t, b.dock_is_active && b.dock_id == layout.right_id, "B docked right again")
    testing.expect(t, a.pos.x < b.pos.x, "side by side")
    testing.expect_eq(t, save_ini_settings_to_memory(g), saved, "and saving again writes the same text")
    return .Ok
}

/** A check that a text contains another, formatted into a buffer. */
expect_contains_format :: fn(
    t : ptr[mut testing.T],
    text : string,
    buf : mut u8[],
    format_string : string,
    id : ImGuiID,
    message : string
) {
    tb := text_buffer.make(buf)
    text_buffer.append_format(&tb, format_string, id)
    testing.expect(t, strings.contains(text, string_of_bytes(buf[0..<min(tb.count, buf.count)])), message)
}

reads_dock_node_lines_as_upstream_s_sscanf #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_docking_ui()
    defer free_ui(ui)
    g :: ui.g
    // A frame first: with no window yet, applying the settings would prune these nodes, which no window refers to
    floating_frame(g, DOCK_NOWHERE, false)
    load_ini_settings_from_memory(
        g,
        "[Docking][Data]\n"
            + "DockSpace     ID=0x00000010 Window=0x00000020 Pos=8,9 Size=300,200 Split=Y Selected=0x00000033\n"
            + "  DockNode   ID=0x00000011 Parent=0x00000010 SizeRef=300,80 HiddenTabBar=1 NoCloseButton=1\n"
            + "  DockNode   ID=0x00000012 Parent=0x00000010 SizeRef=300,118 CentralNode=1\n"
            + "DockNode ID=0x00000013 Parent=0x00000000\n"
            + "Nonsense ID=0x00000014 Pos=1,1 Size=1,1\n"
    )
    settings :: g.dock_context.nodes_settings[..]
    testing.expect_eq(t, settings.count, 3, "three nodes: a zero parent and an unknown line rejected")
    if settings.count < 3 {
        return .Ok
    }
    testing.expect(
        t,
        settings[0].id == 0x10
            && settings[0].parent_window_id == 0x20
            && settings[0].pos.x == 8
            && settings[0].pos.y == 9,
        "the dockspace's ID, window and position"
    )
    testing.expect(t, settings[0].size.x == 300 && settings[0].size.y == 200, "its size")
    testing.expect(t, dock_axis_of_settings(settings[0].split_axis) == .Y, "its split")
    testing.expect_eq(t, settings[0].selected_tab_id, 0x33, "its selected tab")
    testing.expect(t, (settings[0].flags & ImGuiDockNodeFlags_DockSpace) != 0, "a dockspace")
    testing.expect(
        t,
        settings[1].parent_node_id == 0x10 && settings[1].size_ref.y == 80 && settings[1].depth == 1,
        "the first child's parent, size and depth"
    )
    testing.expect_eq(
        t,
        settings[1].flags,
        ImGuiDockNodeFlags_HiddenTabBar | ImGuiDockNodeFlags_NoCloseButton,
        "its flags"
    )
    testing.expect_eq(t, settings[2].flags, ImGuiDockNodeFlags_CentralNode, "the second child central")
    return .Ok
}
