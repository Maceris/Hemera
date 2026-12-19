package imgui

import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING, its part Docking: Public Functions (SetWindowDock, DockSpace, DockSpaceOverViewport).
 * The section's constant, IMGUI_DOCKING_PORTED, is in imgui_docking.hsc.
 */

// Docking: Public Functions (SetWindowDock, DockSpace, DockSpaceOverViewport)

/*
 * - SetWindowDock() [Internal]
 * - DockSpace()
 * - DockSpaceOverViewport()
 */

/**
 * SetWindowDock: the node a window is to dock into, from its next Begin. [Internal] Called via SetNextWindowDockID()
 *
 * @param dock_id_arg The node's ID; a split node's stands for its tree's central node, or its last focused one. 0 to
 *     undock it.
 * @param cond When to: ImGuiCond.None for always.
 */
set_window_dock :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow],
    dock_id_arg : ImGuiID,
    cond : ImGuiCond
) {
    // Test condition (NB: bit 0 is always true) and clear flags for next time
    if cond != .None && (window.set_window_dock_allow_flags & cond) == .None {
        return void
    }
    window.set_window_dock_allow_flags = cond_without(
        window.set_window_dock_allow_flags,
        ImGuiCond.Once | .FirstUseEver | .Appearing
    )

    dock_id := dock_id_arg
    if window.dock_id == dock_id {
        return void
    }

    // If the user attempts to set a dock id that is a split node, we'll dig within to find a suitable docking spot
    match dock_context_find_node_by_id(g, dock_id) {
        case Some(found) => {
            if dock_node_is_split_node(found) {
                // Policy: Find central node or latest focused node. We first move back to our root node.
                new_node :: dock_node_get_root_node(found)
                match new_node.central_node {
                    case Some(central_node) => {
                        assert(
                            dock_node_is_central_node(central_node),
                            "SetWindowDock: a central node without its flag"
                        )
                        dock_id = central_node.id
                    }
                    case None => dock_id = new_node.last_focused_node_id
                }
            }
        }
        case None => {}
    }

    if window.dock_id == dock_id {
        return void
    }

    match window.dock_node {
        case Some(node) => dock_node_remove_window(g, node, window, 0)
        case None => {}
    }
    window.dock_id = dock_id
}

/*
 * Create an explicit dockspace node within an existing window. Also expose dock node flags and create a CentralNode by
 * default. The Central Node is always displayed even when empty and shrinks/extends according to the requested size of
 * its neighbors. DockSpace() needs to be submitted _before_ any window it can host. If you use a dockspace, submit it
 * early in your app. When ImGuiDockNodeFlags_KeepAliveOnly is set, nothing is submitted in the current window (function
 * may be called from any location).
 */
/**
 * DockSpace: a dockspace, a node windows can dock into, in the current window.
 *
 * @param dockspace_id Its ID, not 0, as get_id makes one.
 * @param size_arg Its size, in pixels; 0 or less on an axis for the space left there, less that much (at least 4).
 * @param flags_arg ImGuiDockNodeFlags_, without DockSpace and CentralNode, which it sets itself.
 * @param window_class The class of the windows it takes; null for the default class.
 * @return dockspace_id; 0 when docking isn't enabled (io.config_flags' ImGuiConfigFlags_DockingEnable).
 */
dock_space :: fn(
    g : ptr[mut ImGuiContext],
    dockspace_id : ImGuiID,
    size_arg : ImVec2 = f32.[0, 0],
    flags_arg : ImGuiDockNodeFlags = 0,
    window_class : ptr[ImGuiWindowClass]? = null
) -> ImGuiID {
    window := current_window_must(g)
    if (g.io.config_flags & ImGuiConfigFlags_DockingEnable) == 0 {
        return 0
    }

    /*
     * Early out if parent window is hidden/collapsed
     * This is faster but also DockNodeUpdateTabBar() relies on TabBarLayout() running (which won't if SkipItems=true)
     * to set NextSelectedTabId = 0). See #2960. If for whichever reason this is causing problems we would need to
     * ensure that DockNodeUpdateTabBar() ends up clearing NextSelectedTabId even if SkipItems=true.
     */
    flags := flags_arg
    if window.skip_items {
        flags |= ImGuiDockNodeFlags_KeepAliveOnly
    }
    if (flags & ImGuiDockNodeFlags_KeepAliveOnly) == 0 {
        // call to set window->WriteAccessed = true;
        window = get_current_window(g)
    }

    // Flag is automatically set by DockSpace() as LocalFlags, not SharedFlags!
    assert((flags & ImGuiDockNodeFlags_DockSpace) == 0, "DockSpace: ImGuiDockNodeFlags_DockSpace given")
    // Flag is automatically set by DockSpace() as LocalFlags, not SharedFlags! (#8145)
    assert((flags & ImGuiDockNodeFlags_CentralNode) == 0, "DockSpace: ImGuiDockNodeFlags_CentralNode given")

    assert(dockspace_id != 0, "DockSpace: ID 0")
    node :: dock_context_find_node_by_id(g, dockspace_id) or_else compute[ptr[mut ImGuiDockNode]] {
            imgui_debug_log_docking(g, "[docking] DockSpace: dockspace node 0x%{08X} created\n", dockspace_id)
            created :: dock_context_add_node(g, dockspace_id)
            dock_node_set_local_flags(created, ImGuiDockNodeFlags_CentralNode)
            give created
        }
    match window_class {
        case Some(it) => {
            if it.class_id != node.window_class.class_id {
                imgui_debug_log_docking(
                    g,
                    "[docking] DockSpace: dockspace node 0x%{08X}: setup WindowClass 0x%{08X} -> 0x%{08X}\n",
                    dockspace_id,
                    node.window_class.class_id,
                    it.class_id
                )
            }
            node.window_class = it^
        }
        case None => node.window_class = ImGuiWindowClass.{}
    }
    node.shared_flags = flags

    /*
     * When a DockSpace transitioned from implicit to explicit this may be called a second time
     * It is possible that the node has already been claimed by a docked window which appeared before the DockSpace()
     * node, so we overwrite IsDockSpace again.
     */
    if node.last_frame_active == g.frame_count && (flags & ImGuiDockNodeFlags_KeepAliveOnly) == 0 {
        assert(dock_node_is_dock_space(node) == false, "Cannot call DockSpace() twice a frame with the same ID")
        dock_node_set_local_flags(node, node.local_flags | ImGuiDockNodeFlags_DockSpace)
        return dockspace_id
    }
    dock_node_set_local_flags(node, node.local_flags | ImGuiDockNodeFlags_DockSpace)

    // Keep alive mode, this allows windows docked into this node to stay docked even if they are not visible
    if (flags & ImGuiDockNodeFlags_KeepAliveOnly) != 0 {
        node.last_frame_alive = g.frame_count
        return dockspace_id
    }

    content_avail :: get_content_region_avail(g)
    size := im_trunc_vec2(size_arg)
    if size.x <= 0.0 {
        // Arbitrary minimum child size (0.0f causing too many issues)
        size.x = max(content_avail.x + size.x, 4.0)
    }
    if size.y <= 0.0 {
        size.y = max(content_avail.y + size.y, 4.0)
    }
    assert(size.x > 0.0 && size.y > 0.0, "DockSpace: no room")

    node.pos = window.dc.cursor_pos
    node.size = size
    node.size_ref = size
    set_next_window_pos(g, node.pos)
    set_next_window_size(g, node.size)
    g.next_window_data.pos_undock = false

    /*
     * FIXME-DOCK: Why do we need a child window to host a dockspace, could we host it in the existing window?
     * FIXME-DOCK: What is the reason for not simply calling BeginChild()? (OK to have a reason but should be commented)
     */
    window_flags := ImGuiWindowFlags_ChildWindow | ImGuiWindowFlags_DockNodeHost
    window_flags |= ImGuiWindowFlags_NoSavedSettings
        | ImGuiWindowFlags_NoResize
        | ImGuiWindowFlags_NoCollapse
        | ImGuiWindowFlags_NoTitleBar
    window_flags |= ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse
    window_flags |= ImGuiWindowFlags_NoBackground

    title_buf : u8[256]
    title_tb := text_buffer.make(title_buf[..])
    text_buffer.append_format(&title_tb, "%/DockSpace_%{08X}", window_name(window), dockspace_id)
    title :: string_of_bytes(title_buf[0..<min(title_tb.count, title_buf.count)])

    push_style_var_float(g, .ChildBorderSize, 0.0)
    _ = begin(g, title, null, window_flags)
    pop_style_var(g)

    host_window :: current_window_must(g)
    dock_node_setup_host_window(node, host_window)
    host_window.child_id = window_get_id(g, window, title)
    node.only_node_with_windows = null

    assert(dock_node_is_root_node(node), "DockSpace: a dockspace node with a parent")

    /*
     * We need to handle the rare case where a central node is missing.
     * This can happen if the node was first created manually with DockBuilderAddNode() but _without_ the
     * ImGuiDockNodeFlags_Dockspace. Doing it correctly would set the _CentralNode flags, which would then propagate
     * according to subsequent split. It would also be ambiguous to attempt to assign a central node while there are
     * split nodes, so we wait until there's a single node remaining. The specific sub-property of _CentralNode we are
     * interested in recovering here is the "Don't delete when empty" property, as it doesn't make sense for an empty
     * dockspace to not have this property.
     */
    if dock_node_is_leaf_node(node) && !dock_node_is_central_node(node) {
        dock_node_set_local_flags(node, node.local_flags | ImGuiDockNodeFlags_CentralNode)
    }

    // Update the node
    dock_node_update(g, node)

    end(g)

    bb :: ImRect.{node.pos, node.pos + size}
    item_size(g, size)
    /*
     * Not a nav point (could be, would need to draw the nav rect and replicate/refactor activation from BeginChild(),
     * but seems like CTRL+Tab works better here?)
     */
    _ = item_add(g, bb, dockspace_id, null, ImGuiItemFlags_NoNav)
    // To fulfill IsItemHovered(), similar to EndChild()
    if (g.last_item_data.status_flags & ImGuiItemStatusFlags_HoveredRect) != 0 {
        match g.hovered_window {
            case Some(hovered_window) => {
                if is_window_child_of(hovered_window, host_window, false, true) {
                    g.last_item_data.status_flags |= ImGuiItemStatusFlags_HoveredWindow
                }
            }
            case None => {}
        }
    }

    return dockspace_id
}

/*
 * Tips: Use with ImGuiDockNodeFlags_PassthruCentralNode!
 * The limitation with this call is that your window won't have a local menu bar, but you can also use
 * BeginMainMenuBar(). Even though we could pass window flags, it would also require the user to be able to call
 * BeginMenuBar() somehow meaning we can't Begin/End in a single function. If you really want a menu bar inside the same
 * window as the one hosting the dockspace, you will need to copy this code somewhere and tweak it.
 */
/**
 * DockSpaceOverViewport: a dockspace in a window covering a viewport's work area.
 *
 * @param dockspace_id_arg Its ID; 0 for get_id("DockSpace") in that window.
 * @param viewport_arg The viewport; null for the main one.
 * @param dockspace_flags ImGuiDockNodeFlags_, as dock_space takes them.
 * @param window_class The class of the windows it takes; null for the default class.
 * @return The dockspace's ID.
 */
dock_space_over_viewport :: fn(
    g : ptr[mut ImGuiContext],
    dockspace_id_arg : ImGuiID = 0,
    viewport_arg : ptr[ImGuiViewport]? = null,
    dockspace_flags : ImGuiDockNodeFlags = 0,
    window_class : ptr[ImGuiWindowClass]? = null
) -> ImGuiID {
    viewport : ptr[ImGuiViewport] = match viewport_arg {
        case Some(it) => it
        case None => cast[ptr[ImGuiViewport]](main_viewport_p(g))
    }

    // Submit a window filling the entire viewport
    set_next_window_pos(g, viewport.work_pos)
    set_next_window_size(g, viewport.work_size)
    set_next_window_viewport(g, viewport.id)

    host_window_flags : ImGuiWindowFlags = 0
    host_window_flags |= ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoCollapse
        | ImGuiWindowFlags_NoResize
        | ImGuiWindowFlags_NoMove
        | ImGuiWindowFlags_NoDocking
    host_window_flags |= ImGuiWindowFlags_NoBringToFrontOnFocus | ImGuiWindowFlags_NoNavFocus
    if (dockspace_flags & ImGuiDockNodeFlags_PassthruCentralNode) != 0 {
        host_window_flags |= ImGuiWindowFlags_NoBackground
    }

    /*
     * FIXME-OPT: When using ImGuiDockNodeFlags_KeepAliveOnly with DockSpaceOverViewport() we might be able to spare
     * submitting the window, since DockSpace() with that flag doesn't need a window. We'd only need to compute the
     * default ID accordingly.
     */
    if (dockspace_flags & ImGuiDockNodeFlags_KeepAliveOnly) != 0 {
        host_window_flags |= ImGuiWindowFlags_NoMouseInputs
    }

    label_buf : u8[32]
    label_tb := text_buffer.make(label_buf[..])
    text_buffer.append_format(&label_tb, "WindowOverViewport_%{08X}", viewport.id)
    label :: string_of_bytes(label_buf[0..<min(label_tb.count, label_buf.count)])

    push_style_var_float(g, .WindowRounding, 0.0)
    push_style_var_float(g, .WindowBorderSize, 0.0)
    push_style_var(g, .WindowPadding, f32.[0.0, 0.0])
    _ = begin(g, label, null, host_window_flags)
    pop_style_var(g, 3)

    // Submit the dockspace
    dockspace_id := dockspace_id_arg
    if dockspace_id == 0 {
        dockspace_id = get_id(g, "DockSpace")
    }
    _ = dock_space(g, dockspace_id, f32.[0.0, 0.0], dockspace_flags, window_class)

    end(g)

    return dockspace_id
}
