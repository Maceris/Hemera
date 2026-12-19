package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import linear_algebra as linalg from "std:linear_algebra"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING: its internal types, ImGuiDockContext and its docking and undocking functions. The
 * section's other parts are in the imgui_docking_*.hsc files beside this one, a file to each of upstream's
 * sub-sections: imgui_docking_node.hsc (ImGuiDockNode), imgui_docking_node_tree.hsc (tree manipulation),
 * imgui_docking_public.hsc (SetWindowDock, DockSpace, DockSpaceOverViewport), imgui_docking_builder.hsc (the
 * DockBuilder functions), imgui_docking_begin_end.hsc (Begin/End support) and imgui_docking_settings.hsc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DOCKING_PORTED :: true

// [SECTION] DOCKING

/*
 * Docking: Internal Types
 * Docking: Forward Declarations
 * Docking: ImGuiDockContext
 * Docking: ImGuiDockContext Docking/Undocking functions
 * Docking: ImGuiDockNode
 * Docking: ImGuiDockNode Tree manipulation functions
 * Docking: Public Functions (SetWindowDock, DockSpace, DockSpaceOverViewport)
 * Docking: Builder Functions
 * Docking: Begin/End Support Functions (called from Begin/End)
 * Docking: Settings
 */

/*
 * Typical Docking call flow: (root level is generally public API):
 *
 * - NewFrame()                               new dear imgui frame
 *    | DockContextNewFrameUpdateUndocking()  - process queued undocking requests
 *    | - DockContextProcessUndockWindow()    - process one window undocking request
 *    | - DockContextProcessUndockNode()      - process one whole node undocking request
 *    | DockContextNewFrameUpdateUndocking()  - process queued docking requests, create floating dock nodes
 *    | - update g.HoveredDockNode            - [debug] update node hovered by mouse
 *    | - DockContextProcessDock()            - process one docking request
 *    | - DockNodeUpdate()
 *    |   - DockNodeUpdateForRootNode()
 *    |     - DockNodeUpdateFlagsAndCollapse()
 *    |     - DockNodeFindInfo()
 *    |   - destroy unused node or tab bar
 *    |   - create dock node host window
 *    |      - Begin() etc.
 *    |   - DockNodeStartMouseMovingWindow()
 *    |   - DockNodeTreeUpdatePosSize()
 *    |   - DockNodeTreeUpdateSplitter()
 *    |   - draw node background
 *    |   - DockNodeUpdateTabBar()            - create/update tab bar for a docking node
 *    |     - DockNodeAddTabBar()
 *    |     - DockNodeWindowMenuUpdate()
 *    |     - DockNodeCalcTabBarLayout()
 *    |     - BeginTabBarEx()
 *    |     - TabItemEx() calls
 *    |     - EndTabBar()
 *    |   - BeginDockableDragDropTarget()
 *    |      - DockNodeUpdate()               - recurse into child nodes...
 *
 * - DockSpace()                              user submits a dockspace into a window
 *    | Begin(Child)                          - create a child window
 *    | DockNodeUpdate()                      - call main dock node update function
 *    | End(Child)
 *    | ItemSize()
 *
 * - Begin()
 *    | BeginDocked()
 *    | BeginDockableDragDropSource()
 *    | BeginDockableDragDropTarget()
 *    | - DockNodePreviewDockRender()
 *
 * - EndFrame()
 *    | DockContextEndFrame()
 */

// Docking: Internal Types

/*
 * - ImGuiDockRequestType
 * - ImGuiDockRequest
 * - ImGuiDockPreviewData
 * - ImGuiDockNodeSettings
 * - ImGuiDockContext
 */

/** What a queued ImGuiDockRequest asks for. */
ImGuiDockRequestType :: enum #backed_by(u32) {
    None,
    Dock,
    Undock,
    /** Split is the same as Dock but without a DockPayload */
    Split,
}

/** A docking or undocking queued by dock_context_queue_*, done at the next NewFrame. */
ImGuiDockRequest :: struct {
    type_ : ImGuiDockRequestType = .None,
    /**
     * Destination/Target Window to dock into (may be a loose window or a DockNode, might be NULL in which case
     * DockTargetNode cannot be NULL)
     */
    dock_target_window : ptr[mut ImGuiWindow]?,
    /** Destination/Target Node to dock into */
    dock_target_node : ptr[mut ImGuiDockNode]?,
    /** Source/Payload window to dock (may be a loose window or a DockNode), [Optional] */
    dock_payload         : ptr[mut ImGuiWindow]?,
    dock_split_dir       : ImGuiDir = .None,
    dock_split_ratio     : f32      = 0.5,
    dock_split_outer     : bool,
    undock_target_window : ptr[mut ImGuiWindow]?,
    undock_target_node   : ptr[mut ImGuiDockNode]?,
}

/** What a drop of a window onto a dock target would do, as dock_node_preview_dock_setup works it out. */
ImGuiDockPreviewData :: struct {
    /** Upstream's constructor makes it ImGuiDockNode(0): the field defaults. */
    future_node : ImGuiDockNode,
    is_drop_allowed : bool,
    is_center_available : bool,
    /** Hold your breath, grammar freaks.. */
    is_sides_available : bool,
    /** Set when hovered the drop rect (vs. implicit SplitDir==None when hovered the window) */
    is_split_dir_explicit : bool,
    split_node            : ptr[mut ImGuiDockNode]?,
    split_dir             : ImGuiDir = .None,
    split_ratio           : f32,
    /**
     * May be slightly different from hit-testing drop rects used in DockNodeCalcDropRects(). Indexed by
     * dock_dir_index: 0 for ImGuiDir.None (upstream's -1 + 1), then Left, Right, Up, Down. make_dock_preview_data
     * inverts them all.
     */
    drop_rects_draw : ImRect[ImGuiDir_COUNT + 1],
}

/**
 * ImGuiDockPreviewData(): a preview with nothing allowed, its drop rectangles inverted (+FLT_MAX to -FLT_MAX).
 *
 * @return The preview; its future_node holds no memory until a setup moves into it, and free_dock_preview_data frees
 *     it after.
 */
make_dock_preview_data :: fn() -> ImGuiDockPreviewData {
    data := ImGuiDockPreviewData.{}
    for n in 0..<data.drop_rects_draw.count {
        data.drop_rects_draw[n] = ImRect.{f32.[FLT_MAX, FLT_MAX], f32.[-FLT_MAX, -FLT_MAX]}
    }
    return data
}

/**
 * ~ImGuiDockPreviewData: what the preview's future_node holds freed (upstream's destructor runs ~ImGuiDockNode on it).
 * The port's own.
 */
free_dock_preview_data :: fn(data : ptr[mut ImGuiDockPreviewData]) {
    runtime.array_free(&data.future_node.windows)
}

/**
 * The index of a direction in ImGuiDockPreviewData.drop_rects_draw, where upstream indexes with dir + 1: 0 for
 * ImGuiDir.None (upstream's -1), 1 to 4 for Left, Right, Up and Down. The port's own.
 */
dock_dir_index :: fn(dir : ImGuiDir) -> usize {
    return if dir == .None { 0 } else { min(cast[usize](dir) + 1, ImGuiDir_COUNT) }
}

// Persistent Settings data, stored contiguously in SettingsNodes (sizeof() ~32 bytes)
ImGuiDockNodeSettings :: struct {
    id               : ImGuiID,
    parent_node_id   : ImGuiID,
    parent_window_id : ImGuiID,
    selected_tab_id  : ImGuiID,
    /** An ImGuiAxis, -1 for ImGuiAxis.None as upstream's signed char; dock_axis_of_settings reads it. */
    split_axis : i8 = -1,
    depth : u8,
    /** NB: We save individual flags one by one in ascii format (ImGuiDockNodeFlags_SavedFlagsMask_) */
    flags    : ImGuiDockNodeFlags,
    pos      : ImVec2ih,
    size     : ImVec2ih,
    size_ref : ImVec2ih,
}

/** An ImGuiDockNodeSettings.split_axis as an ImGuiAxis: -1 (or any other value) is None. The port's own. */
dock_axis_of_settings :: fn(split_axis : i8) -> ImGuiAxis {
    return if split_axis == 0 { .X } else if split_axis == 1 { .Y } else { .None }
}

/** An ImGuiAxis as an ImGuiDockNodeSettings.split_axis: None is -1. The port's own. */
dock_settings_of_axis :: fn(axis : ImGuiAxis) -> i8 {
    return if axis == .X { 0 } else if axis == .Y { 1 } else { -1 }
}

// Docking: Forward Declarations

/*
 * Upstream declares its static functions here; the port needs no declarations. DockNodeGetHostWindowTitle, declared
 * and defined here upstream, is below.
 */

/**
 * DockNodeGetHostWindowTitle: the name of the window hosting a node, "##DockNode_%02X" of its ID.
 *
 * @param node The node, a root node.
 * @param buf Where the name is written, zero-terminated; upstream's callers give 20 bytes.
 * @return The name, in buf, cut to fit it.
 */
dock_node_get_host_window_title :: fn(node : ptr[ImGuiDockNode], buf : mut u8[]) -> string {
    tb := text_buffer.make(buf)
    text_buffer.append_format(&tb, "##DockNode_%{02X}", node.id)
    return string_of_bytes(buf[0..<min(tb.count, buf.count)])
}

/** A dock node an optional holds, where upstream's code trusts it's set: its being null is a fault in the caller. */
dock_node_must :: fn(node #escaping : ptr[mut ImGuiDockNode]?) -> ptr[mut ImGuiDockNode] {
    return node or_else compute[ptr[mut ImGuiDockNode]] {
            assert(false, "ImGui: a dock node that has to be set isn't")
            intrinsics.trap()
        }
}

/** A dock node's tab bar, which upstream's code trusts is set there: its being null is a fault in the caller. */
dock_node_must_tab_bar :: fn(node : ptr[ImGuiDockNode]) -> ptr[mut ImGuiTabBar] {
    return node.tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
            assert(false, "ImGui: a dock node without the tab bar it has to have")
            intrinsics.trap()
        }
}

/** The node in slot n of the dock context's node storage; null for a slot past the end, or a deleted node's. */
dock_context_node_at :: fn(g : ptr[mut ImGuiContext], n : usize) -> ptr[mut ImGuiDockNode]? {
    if n >= g.dock_context.nodes.data.count {
        return null
    }
    p :: g.dock_context.nodes.data[n].val_p
    if p == null {
        return null
    }
    return cast[ptr[mut ImGuiDockNode]](p)
}

// Docking: ImGuiDockContext

/*
 * The lifetime model is different from the one of regular windows: we always create a ImGuiDockNode for each
 * ImGuiDockNodeSettings, or we always hold the entire docking node tree. Nodes are frequently hidden, e.g. if the
 * window(s) or child nodes they host are not active. At boot time only, we run a simple GC to remove nodes that have no
 * references. Because dock node settings (which are small, contiguous structures) are always mirrored by their
 * corresponding dock nodes (more complete structures), we can also very easily recreate the nodes from scratch given
 * the settings data (this is what DockContextRebuild() does). This is convenient as docking reconfiguration can be
 * implemented by mostly poking at the simpler settings data.
 *
 * - DockContextInitialize()
 * - DockContextShutdown()
 * - DockContextClearNodes()
 * - DockContextRebuildNodes()
 * - DockContextNewFrameUpdateUndocking()
 * - DockContextNewFrameUpdateDocking()
 * - DockContextEndFrame()
 * - DockContextFindNodeByID()
 * - DockContextBindNodeToWindow()
 * - DockContextGenNodeID()
 * - DockContextAddNode()
 * - DockContextRemoveNode()
 * - ImGuiDockContextPruneNodeData
 * - DockContextPruneUnusedSettingsNodes()
 * - DockContextBuildNodesFromSettings()
 * - DockContextBuildAddWindowsToNodes()
 */

/** DockContextInitialize: the "Docking" .ini handler added, and the default window menu handler set. */
dock_context_initialize :: fn(g : ptr[mut ImGuiContext]) {
    // Add .ini handle for persistent docking data
    ini_handler := ImGuiSettingsHandler.{}
    ini_handler.type_name = "Docking"
    ini_handler.type_hash = im_hash_str("Docking", 0)
    ini_handler.clear_all_fn = dock_settings_handler_clear_all
    // Also clear on read
    ini_handler.read_init_fn = dock_settings_handler_clear_all
    ini_handler.read_open_fn = dock_settings_handler_read_open
    ini_handler.read_line_fn = dock_settings_handler_read_line
    ini_handler.apply_all_fn = dock_settings_handler_apply_all
    ini_handler.write_all_fn = dock_settings_handler_write_all
    array_add(&g.settings_handlers, ini_handler)

    g.dock_node_window_menu_handler = dock_node_window_menu_handler_default
}

/** DockContextShutdown: every dock node deleted; the requests and node settings freed too (upstream's destructor). */
dock_context_shutdown :: fn(g : ptr[mut ImGuiContext]) {
    dc :: &g.dock_context
    for n in 0..<dc.nodes.data.count {
        match dock_context_node_at(g, n) {
            case Some(node) => dock_context_delete_node(g, node)
            case None => {}
        }
    }
    // Upstream: ~ImGuiContext frees these with the context
    storage_clear(g, &dc.nodes)
    runtime.array_free(&dc.requests)
    runtime.array_free(&dc.nodes_settings)
}

/**
 * DockContextClearNodes: the windows of a node's tree undocked and its split undone.
 *
 * @param root_id The root node's ID; 0 for every node.
 * @param clear_settings_refs Whether the windows forget their dock ID too.
 */
dock_context_clear_nodes :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID, clear_settings_refs : bool) {
    dock_builder_remove_node_docked_windows(g, root_id, clear_settings_refs)
    dock_builder_remove_node_child_nodes(g, root_id)
}

/*
 * [DEBUG] This function also acts as a de facto test to make sure we can rebuild from scratch without a glitch
 * (Different from DockSettingsHandler_ClearAll() + DockSettingsHandler_ApplyAll() because this reuses current
 * settings!)
 */
dock_context_rebuild_nodes :: fn(g : ptr[mut ImGuiContext]) {
    dc :: &g.dock_context
    imgui_debug_log_docking(g, "[docking] DockContextRebuildNodes\n")
    _ = save_ini_settings_to_memory(g)
    // Rebuild all
    root_id : ImGuiID = 0
    dock_context_clear_nodes(g, root_id, false)
    dock_context_build_nodes_from_settings(g, dc.nodes_settings[..])
    dock_context_build_add_windows_to_nodes(g, root_id)
}

// Docking context update function, called by NewFrame()
dock_context_new_frame_update_undocking :: fn(g : ptr[mut ImGuiContext]) {
    dc :: &g.dock_context
    if (g.io.config_flags & ImGuiConfigFlags_DockingEnable) == 0 {
        if dc.nodes.data.count > 0 || dc.requests.count > 0 {
            dock_context_clear_nodes(g, 0, true)
        }
        return void
    }

    // Setting NoSplit at runtime merges all nodes
    if g.io.config_docking_no_split {
        n : usize = 0
        loop {
            node_opt :: dock_context_node_at(g, n)
            n += 1
            node :: node_opt or_continue
            if dock_node_is_root_node(node) && dock_node_is_split_node(node) {
                dock_builder_remove_node_child_nodes(g, node.id)
                // dc->WantFullRebuild = true;
            }
        }
        while n < dc.nodes.data.count
    }

    /*
     * Process full rebuild
     * #if 0
     * if (ImGui::IsKeyPressed(ImGui::GetKeyIndex(ImGuiKey_C)))
     *     dc->WantFullRebuild = true;
     * #endif
     */
    if dc.want_full_rebuild {
        dock_context_rebuild_nodes(g)
        dc.want_full_rebuild = false
    }

    /*
     * Process Undocking requests (we need to process them _before_ the UpdateMouseMovingWindowNewFrame call in
     * NewFrame)
     */
    for n in 0..<dc.requests.count {
        // Bounds: an undocking may queue requests, which the checks can't rule out
        if n >= dc.requests.count {
            break
        }
        req :: dc.requests[n]
        if req.type_ == .Undock && req.undock_target_window != null {
            dock_context_process_undock_window(g, req.undock_target_window or_else intrinsics.trap())
        }
        else if req.type_ == .Undock && req.undock_target_node != null {
            dock_context_process_undock_node(g, req.undock_target_node or_else intrinsics.trap())
        }
    }
}

// Docking context update function, called by NewFrame()
dock_context_new_frame_update_docking :: fn(g : ptr[mut ImGuiContext]) {
    dc :: &g.dock_context
    if (g.io.config_flags & ImGuiConfigFlags_DockingEnable) == 0 {
        return void
    }

    /*
     * [DEBUG] Store hovered dock node.
     * We could in theory use DockNodeTreeFindVisibleNodeByPos() on the root host dock node, but using ->DockNode is a
     * good shortcut. Note this is mostly a debug thing and isn't actually used for docking target, because docking
     * involves more detailed filtering.
     */
    g.debug_hovered_dock_node = null
    match g.hovered_window_under_moving_window {
        case Some(hovered_window) => {
            match hovered_window.dock_node_as_host {
                case Some(host) => {
                    g.debug_hovered_dock_node = dock_node_tree_find_visible_node_by_pos(host, g.io.mouse_pos)
                }
                case None => {
                    root_window :: window_must(hovered_window.root_window)
                    if root_window.dock_node != null {
                        g.debug_hovered_dock_node = root_window.dock_node
                    }
                }
            }
        }
        case None => {}
    }

    // Process Docking requests
    for n in 0..<dc.requests.count {
        // Bounds: a docking may queue requests, which the checks can't rule out
        if n >= dc.requests.count {
            break
        }
        if dc.requests[n].type_ == .Dock {
            // Upstream passes a pointer into the requests; a copy, as processing it may queue more
            req := dc.requests[n]
            dock_context_process_dock(g, &req)
        }
    }
    runtime.array_resize(&dc.requests, 0)

    /*
     * Create windows for each automatic docking node
     * We can have NULL pointers when we delete nodes, but because IDs are recycled this should amortize nicely (and
     * our node count will never be very high)
     */
    n : usize = 0
    loop {
        node_opt :: dock_context_node_at(g, n)
        n += 1
        node :: node_opt or_continue
        if dock_node_is_floating_node(node) {
            dock_node_update(g, node)
        }
    }
    while n < dc.nodes.data.count
}

/** DockContextEndFrame: the background of each visible leaf node drawn, where no window of it drew one this frame. */
dock_context_end_frame :: fn(g : ptr[mut ImGuiContext]) {
    // Draw backgrounds of nodes missing their window
    dc :: &g.dock_context
    for n in 0..<dc.nodes.data.count {
        node :: dock_context_node_at(g, n) or_continue
        host_window :: node.host_window or_continue
        if node.last_frame_active == g.frame_count
            && node.is_visible
            && dock_node_is_leaf_node(node)
            && !node.is_bg_drawn_this_frame {
            bg_rect :: ImRect.{node.pos + f32.[0.0, get_frame_height(g)], node.pos + node.size}
            bg_rounding_flags :: calc_rounding_flags_for_rect_in_rect(
                bg_rect,
                window_rect(host_window),
                g.style.docking_separator_size
            )
            draw_list_channels_set_current(host_window.draw_list, DOCKING_HOST_DRAW_CHANNEL_BG)
            draw_list_add_rect_filled(
                host_window.draw_list,
                bg_rect.min,
                bg_rect.max,
                node.last_bg_color,
                host_window.window_rounding,
                bg_rounding_flags
            )
        }
    }
}

/** DockContextFindNodeByID: the node of an ID; null when there's none. Good until the node is removed. */
dock_context_find_node_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiDockNode]? {
    p :: storage_get_void_ptr(&g.dock_context.nodes, id)
    if p == null {
        return null
    }
    return cast[ptr[mut ImGuiDockNode]](p)
}

/** DockContextGenNodeID: the lowest ID from 1 up that no node has. */
dock_context_gen_node_id :: fn(g : ptr[mut ImGuiContext]) -> ImGuiID {
    /*
     * Generate an ID for new node (the exact ID value doesn't matter as long as it is not already used)
     * FIXME-OPT FIXME-DOCK: This is suboptimal, even if the node count is small enough not to be a worry.
     * We should poke in ctx->Nodes to find a suitable ID faster. Even more so trivial that ctx->Nodes lookup is
     * already sorted.
     */
    id : ImGuiID = 0x0001
    loop {
        id += 1
    }
    while dock_context_find_node_by_id(g, id) != null
    return id
}

/**
 * DockContextAddNode: a new node, on the heap, in the dock context.
 *
 * @param id_arg Its ID, one no node has; 0 for dock_context_gen_node_id's.
 * @return The node, the dock context's, until dock_context_delete_node.
 */
dock_context_add_node :: fn(g : ptr[mut ImGuiContext], id_arg : ImGuiID) -> ptr[mut ImGuiDockNode] {
    /*
     * Generate an ID for the new node (the exact ID value doesn't matter as long as it is not already used) and add
     * the first window.
     */
    id := id_arg
    if id == 0 {
        id = dock_context_gen_node_id(g)
    }
    else {
        assert(dock_context_find_node_by_id(g, id) == null, "DockContextAddNode: a node of that ID already")
    }

    // We don't set node->LastFrameAlive on construction. Nodes are always created at all time to reflect .ini settings!
    imgui_debug_log_docking(g, "[docking] DockContextAddNode 0x%{08X}\n", id)
    node :: make_dock_node(id)
    storage_set_void_ptr(&g.dock_context.nodes, node.id, cast[rawptr](node))
    return node
}

/**
 * DockContextRemoveNode: a node without children or windows removed; merging its sibling into their parent, or
 * deleting it.
 */
dock_context_remove_node :: fn(
    g : ptr[mut ImGuiContext],
    node #escaping : ptr[mut ImGuiDockNode],
    merge_sibling_into_parent_node : bool
) {
    imgui_debug_log_docking(g, "[docking] DockContextRemoveNode 0x%{08X}\n", node.id)
    assert(dock_context_find_node_by_id(g, node.id) == node, "DockContextRemoveNode: a node not in the context")
    assert(node.child_nodes[0] == null && node.child_nodes[1] == null, "DockContextRemoveNode: a split node")
    assert(node.windows.count == 0, "DockContextRemoveNode: a node with windows")

    match node.host_window {
        case Some(host_window) => host_window.dock_node_as_host = null
        case None => {}
    }

    parent_node_opt :: node.parent_node
    merge :: merge_sibling_into_parent_node && parent_node_opt != null
    if merge {
        parent_node :: dock_node_must(parent_node_opt)
        assert(
            parent_node.child_nodes[0] == node || parent_node.child_nodes[1] == node,
            "DockContextRemoveNode: a node not among its parent's children"
        )
        sibling_node :: if parent_node.child_nodes[0] == node {
            parent_node.child_nodes[1]
        }
        else {
            parent_node.child_nodes[0]
        }
        dock_node_tree_merge(g, parent_node, sibling_node)
    }
    else {
        match parent_node_opt {
            case Some(parent_node) => {
                for n in 0..<parent_node.child_nodes.count {
                    if parent_node.child_nodes[n] == node {
                        parent_node.child_nodes[n] = null
                    }
                }
            }
            case None => {}
        }
        dock_context_delete_node(g, node)
    }
}

// Raw-ish delete
dock_context_delete_node :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    dc :: &g.dock_context
    match node.tab_bar {
        case Some(tab_bar) => {
            free_tab_bar(tab_bar)
            free(tab_bar)
        }
        case None => {}
    }
    node.tab_bar = null
    storage_set_void_ptr(&dc.nodes, node.id, null)
    free_dock_node(node)
}

/** For im_qsort: nodes deepest first. lhs and rhs point at a ptr[mut ImGuiDockNode]. */
dock_node_comparer_depth_most_first :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[ptr[mut ImGuiDockNode]]](lhs)^
    b :: cast[ptr[ptr[mut ImGuiDockNode]]](rhs)^
    return dock_node_get_depth(b) - dock_node_get_depth(a)
}

/*
 * Pre C++0x doesn't allow us to use a function-local type (without linkage) as template parameter, so we moved this
 * here.
 */
ImGuiDockContextPruneNodeData :: struct {
    count_windows       : i32,
    count_child_windows : i32,
    count_child_nodes   : i32,
    root_id             : ImGuiID,
}

// Garbage collect unused nodes (run once at init time)
dock_context_prune_unused_settings_nodes :: fn(g : ptr[mut ImGuiContext]) {
    dc :: &g.dock_context
    assert(g.windows.count == 0, "DockContextPruneUnusedSettingsNodes: called with windows")

    pool := ImPool[ImGuiDockContextPruneNodeData].{}
    defer pool_clear(g, &pool)
    pool_reserve(&pool, cast[i32](dc.nodes_settings.count))

    // Count child nodes and compute RootID
    for settings_n in 0..<dc.nodes_settings.count {
        // Bounds: the checks forget the settings' count across the pool's calls, which don't change it
        if settings_n >= dc.nodes_settings.count {
            break
        }
        settings :: &dc.nodes_settings[settings_n]
        if pool_get_by_key(&pool, settings.id) != null {
            // Duplicate
            settings.id = 0
            continue
        }
        parent_data :: if settings.parent_node_id != 0 { pool_get_by_key(&pool, settings.parent_node_id) } else { null }
        root_id :: match parent_data {
            case Some(it) => it.root_id
            case None => settings.id
        }
        pool_get_or_add_by_key(&pool, settings.id).root_id = root_id
        if settings.parent_node_id != 0 {
            pool_get_or_add_by_key(&pool, settings.parent_node_id).count_child_nodes += 1
        }
    }

    /*
     * Count references to dock ids from dockspaces
     * We track the 'auto-DockNode <- manual-Window <- manual-DockSpace' in order to avoid 'auto-DockNode' being
     * ditched by DockContextPruneUnusedSettingsNodes()
     */
    for settings_n in 0..<dc.nodes_settings.count {
        // Bounds: the checks forget the settings' count across the pool's calls, which don't change it
        if settings_n >= dc.nodes_settings.count {
            break
        }
        settings :: &dc.nodes_settings[settings_n]
        if settings.parent_window_id != 0 {
            window_settings :: find_window_settings_by_id(g, settings.parent_window_id) or_continue
            if window_settings.dock_id != 0 {
                data :: pool_get_by_key(&pool, window_settings.dock_id) or_continue
                data.count_child_nodes += 1
            }
        }
    }

    /*
     * Count references to dock ids from window settings
     * We guard against the possibility of an invalid .ini file (RootID may point to a missing node)
     */
    settings_it := chunk_stream_begin(&g.settings_windows)
    loop {
        settings :: settings_it or_break
        settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
        dock_id :: settings.dock_id
        if dock_id == 0 {
            continue
        }
        data :: pool_get_by_key(&pool, dock_id) or_continue
        data.count_windows += 1
        data_root_id :: data.root_id
        data_root : ptr[mut ImGuiDockContextPruneNodeData]? = if data_root_id == dock_id {
            data
        }
        else {
            pool_get_by_key(&pool, data_root_id)
        }
        match data_root {
            case Some(it) => it.count_child_windows += 1
            case None => {}
        }
    }

    // Prune
    for settings_n in 0..<dc.nodes_settings.count {
        // Bounds: the checks forget the settings' count across the pool's calls, which don't change it
        if settings_n >= dc.nodes_settings.count {
            break
        }
        settings :: &dc.nodes_settings[settings_n]
        data :: pool_get_by_key(&pool, settings.id) or_continue
        if data.count_windows > 1 {
            continue
        }
        data_root : ptr[mut ImGuiDockContextPruneNodeData]? = if settings.id == data.root_id {
            data
        }
        else {
            pool_get_by_key(&pool, data.root_id)
        }
        data_parent :: if settings.parent_node_id != 0 { pool_get_by_key(&pool, settings.parent_node_id) } else { null }

        remove := false
        // Floating root node with only 1 window
        remove |= data.count_windows == 1
            && settings.parent_node_id == 0
            && data.count_child_nodes == 0
            && (settings.flags & ImGuiDockNodeFlags_CentralNode) == 0
        // Leaf nodes with 0 window
        remove |= data.count_windows == 0 && settings.parent_node_id == 0 && data.count_child_nodes == 0
        match data_root {
            case Some(it) => remove |= it.count_child_windows == 0
            case None => remove = true
        }
        if remove {
            imgui_debug_log_docking(g, "[docking] DockContextPruneUnusedSettingsNodes: Prune 0x%{08X}\n", settings.id)
            removed_id := settings.id
            dock_settings_remove_node_references(g, view_of(&removed_id, 1))
            settings.id = 0
        }
        else if data_parent_has_one_child(data_parent) {
            imgui_debug_log_docking(
                g,
                "[docking] DockContextPruneUnusedSettingsNodes: Merge 0x%{08X}->0X%{08X}\n",
                settings.id,
                settings.parent_node_id
            )
            dock_settings_rename_node_references(g, settings.id, settings.parent_node_id)
            settings.id = 0
        }
    }
}

/** Whether a prune entry is there and counts one child node, for DockContextPruneUnusedSettingsNodes. */
data_parent_has_one_child :: fn(data_parent : ptr[mut ImGuiDockContextPruneNodeData]?) -> bool {
    it :: data_parent or_return false
    return it.count_child_nodes == 1
}

/**
 * DockContextBuildNodesFromSettings: a node made for each of the settings, linked to its parent and to its host
 * window when that exists.
 *
 * @param node_settings_array The settings; an ID of 0 is skipped, and so is an ID a node already has.
 */
dock_context_build_nodes_from_settings :: fn(g : ptr[mut ImGuiContext], node_settings_array : ImGuiDockNodeSettings[]) {
    // Build nodes
    for node_n in 0..<node_settings_array.count {
        settings :: node_settings_array[node_n]
        if settings.id == 0 {
            continue
        }
        if dock_context_find_node_by_id(g, settings.id) != null {
            imgui_debug_log_docking(
                g,
                "[docking] DockContextBuildNodesFromSettings: skip duplicate node 0x%{08X}\n",
                settings.id
            )
            continue
        }
        node :: dock_context_add_node(g, settings.id)
        node.parent_node = if settings.parent_node_id != 0 {
            dock_context_find_node_by_id(g, settings.parent_node_id)
        }
        else {
            null
        }
        node.pos = f32.[cast[f32](settings.pos.x), cast[f32](settings.pos.y)]
        node.size = f32.[cast[f32](settings.size.x), cast[f32](settings.size.y)]
        node.size_ref = f32.[cast[f32](settings.size_ref.x), cast[f32](settings.size_ref.y)]
        node.authority_for_pos = cast[u8](ImGuiDataAuthority.DockNode)
        node.authority_for_size = cast[u8](ImGuiDataAuthority.DockNode)
        node.authority_for_viewport = cast[u8](ImGuiDataAuthority.DockNode)
        match node.parent_node {
            case Some(parent_node) => {
                if parent_node.child_nodes[0] == null {
                    parent_node.child_nodes[0] = node
                }
                else if parent_node.child_nodes[1] == null {
                    parent_node.child_nodes[1] = node
                }
            }
            case None => {}
        }
        node.selected_tab_id = settings.selected_tab_id
        node.split_axis = dock_axis_of_settings(settings.split_axis)
        dock_node_set_local_flags(node, settings.flags & ImGuiDockNodeFlags_SavedFlagsMask_)

        /*
         * Bind host window immediately if it already exists (in case of a rebuild)
         * This is useful as the RootWindowForTitleBarHighlight links necessary to highlight the currently focused node
         * require node->HostWindow to be set.
         */
        host_window_title : u8[20]
        root_node :: dock_node_get_root_node(node)
        node.host_window = find_window_by_name(g, dock_node_get_host_window_title(root_node, host_window_title[..]))
    }
}

/**
 * DockContextBuildAddWindowsToNodes: each window active last frame added to the node of its dock ID, when it isn't
 * docked already.
 *
 * @param root_id Only windows of nodes in the tree of this root; 0 for all.
 */
dock_context_build_add_windows_to_nodes :: fn(g : ptr[mut ImGuiContext], root_id : ImGuiID) {
    // Rebind all windows to nodes (they can also lazily rebind but we'll have a visible glitch during the first frame)
    for window in g.windows {
        if window.dock_id == 0 || window.last_frame_active < g.frame_count - 1 {
            continue
        }
        if window.dock_node != null {
            continue
        }

        // This should have been called after DockContextBuildNodesFromSettings()
        node :: dock_node_must(dock_context_find_node_by_id(g, window.dock_id))
        if root_id == 0 || dock_node_get_root_node(node).id == root_id {
            dock_node_add_window(g, node, window, true)
        }
    }
}

// Docking: ImGuiDockContext Docking/Undocking functions

/*
 * - DockContextQueueDock()
 * - DockContextQueueUndockWindow()
 * - DockContextQueueUndockNode()
 * - DockContextQueueNotifyRemovedNode()
 * - DockContextProcessDock()
 * - DockContextProcessUndockWindow()
 * - DockContextProcessUndockNode()
 * - DockContextCalcDropPosForDocking()
 */

/**
 * DockContextQueueDock: a docking queued, done at the next NewFrame.
 *
 * @param target The window to dock into; null when target_node is given.
 * @param target_node The node to dock into; null to dock into the target window (and its node, if any).
 * @param payload The window docked, not target; null for a split without a payload.
 * @param split_dir The side of the target to split to; ImGuiDir.None to add a tab.
 * @param split_ratio The new node's share of the split, from 0 to 1.
 * @param split_outer Whether to split at the outer edge of the target's dockspace.
 */
dock_context_queue_dock :: fn(
    g : ptr[mut ImGuiContext],
    target #escaping : ptr[mut ImGuiWindow]?,
    target_node #escaping : ptr[mut ImGuiDockNode]?,
    payload #escaping : ptr[mut ImGuiWindow]?,
    split_dir : ImGuiDir,
    split_ratio : f32,
    split_outer : bool
) {
    assert(target != payload || target == null, "DockContextQueueDock: a window docked into itself")
    req := ImGuiDockRequest.{}
    req.type_ = .Dock
    req.dock_target_window = target
    req.dock_target_node = target_node
    req.dock_payload = payload
    req.dock_split_dir = split_dir
    req.dock_split_ratio = split_ratio
    req.dock_split_outer = split_outer
    array_add(&g.dock_context.requests, req)
}

/** DockContextQueueUndockWindow: an undocking of the window queued, done at the next NewFrame. */
dock_context_queue_undock_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    req := ImGuiDockRequest.{}
    req.type_ = .Undock
    req.undock_target_window = window
    array_add(&g.dock_context.requests, req)
}

/** DockContextQueueUndockNode: an undocking of the node queued, done at the next NewFrame. */
dock_context_queue_undock_node :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    req := ImGuiDockRequest.{}
    req.type_ = .Undock
    req.undock_target_node = node
    array_add(&g.dock_context.requests, req)
}

/** DockContextQueueNotifyRemovedNode: the queued requests docking into a node, about to go, cancelled. */
dock_context_queue_notify_removed_node :: fn(g : ptr[mut ImGuiContext], node #escaping : ptr[mut ImGuiDockNode]) {
    dc :: &g.dock_context
    for &req in dc.requests {
        if req.dock_target_node == node {
            req.type_ = .None
        }
    }
}

/** DockContextProcessDock: a docking or split request done. */
dock_context_process_dock :: fn(g : ptr[mut ImGuiContext], req : ptr[mut ImGuiDockRequest]) {
    assert(
        (req.type_ == .Dock && req.dock_payload != null) || (req.type_ == .Split && req.dock_payload == null),
        "DockContextProcessDock: a dock without a payload, or a split with one"
    )
    assert(
        req.dock_target_window != null || req.dock_target_node != null,
        "DockContextProcessDock: neither a target window nor a target node"
    )

    // Optional
    payload_window_opt :: req.dock_payload
    target_window_opt :: req.dock_target_window
    node_opt := req.dock_target_node
    match payload_window_opt {
        case Some(payload_window) => {
            imgui_debug_log_docking(
                g,
                "[docking] DockContextProcessDock node 0x%{08X} target '%' dock window '%', split_dir %\n",
                match node_opt {
                    case Some(it) => it.id
                    case None => 0
                },
                match target_window_opt {
                    case Some(it) => window_name(it)
                    case None => "NULL"
                },
                window_name(payload_window),
                dock_dir_debug_value(req.dock_split_dir)
            )
        }
        case None => {
            imgui_debug_log_docking(
                g,
                "[docking] DockContextProcessDock node 0x%{08X}, split_dir %\n",
                match node_opt {
                    case Some(it) => it.id
                    case None => 0
                },
                dock_dir_debug_value(req.dock_split_dir)
            )
        }
    }

    // Decide which Tab will be selected at the end of the operation
    next_selected_id : ImGuiID = 0
    payload_node : ptr[mut ImGuiDockNode]? = null
    match payload_window_opt {
        case Some(payload_window) => {
            payload_node = payload_window.dock_node_as_host
            /*
             * Important to clear this as the node will have its life as a child which might be merged/deleted
             * later.
             */
            payload_window.dock_node_as_host = null
            match payload_node {
                case Some(it) => {
                    if dock_node_is_leaf_node(it) {
                        tab_bar :: dock_node_must_tab_bar(it)
                        next_selected_id = if tab_bar.next_selected_tab_id != 0 {
                            tab_bar.next_selected_tab_id
                        }
                        else {
                            tab_bar.selected_tab_id
                        }
                    }
                }
                case None => next_selected_id = payload_window.tab_id
            }
        }
        case None => {}
    }

    /*
     * FIXME-DOCK: When we are trying to dock an existing single-window node into a loose window, transfer Node ID as
     * well When processing an interactive split, usually LastFrameAlive will be < g.FrameCount. But DockBuilder
     * operations can make it ==.
     */
    match node_opt {
        case Some(it) => {
            assert(it.last_frame_alive <= g.frame_count, "DockContextProcessDock: a node alive in a later frame")
            match target_window_opt {
                case Some(target_window) => {
                    if target_window.dock_node_as_host == it {
                        assert(
                            it.windows.count > 0 || dock_node_is_split_node(it) || dock_node_is_central_node(it),
                            "DockContextProcessDock: an empty host node"
                        )
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }

    // Create new node and add existing window to it
    if node_opt == null {
        target_window :: window_must(target_window_opt)
        created :: dock_context_add_node(g, 0)
        created.pos = target_window.pos
        created.size = target_window.size
        if target_window.dock_node_as_host == null {
            dock_node_add_window(g, created, target_window, true)
            tab_bar :: dock_node_must_tab_bar(created)
            // Bounds: dock_node_add_window added the window's tab, which the checks can't see
            if tab_bar.tabs.count == 0 {
                intrinsics.trap()
            }
            tab_bar.tabs[0].flags &= ~ImGuiTabItemFlags_Unsorted
            target_window.dock_is_active = true
        }
        node_opt = created
    }
    node := dock_node_must(node_opt)

    split_dir :: req.dock_split_dir
    if split_dir != .None {
        // Split into two, one side will be our payload node unless we are dropping a loose window
        split_axis :: if split_dir == .Left || split_dir == .Right { ImGuiAxis.X } else { ImGuiAxis.Y }
        // Current contents will be moved to the opposite side
        split_inheritor_child_idx : i32 = if split_dir == .Left || split_dir == .Up { 1 } else { 0 }
        split_ratio :: req.dock_split_ratio
        // payload_node may be NULL here!
        dock_node_tree_split(g, node, split_axis, split_inheritor_child_idx, split_ratio, payload_node)
        new_node :: dock_node_must(node.child_nodes[cast[usize](split_inheritor_child_idx ~ 1)])
        new_node.host_window = node.host_window
        node = new_node
    }
    dock_node_set_local_flags(node, node.local_flags & ~ImGuiDockNodeFlags_HiddenTabBar)

    if node != payload_node {
        /*
         * Create tab bar before we call DockNodeMoveWindows (which would attempt to move the old tab-bar, which would
         * lead us to payload tabs wrongly appearing before target tabs!)
         */
        if node.windows.count > 0 && node.tab_bar == null {
            dock_node_add_tab_bar(g, node)
            for window in node.windows {
                tab_bar_add_tab(g, dock_node_must_tab_bar(node), ImGuiTabItemFlags_None, window)
            }
        }

        match payload_node {
            case Some(payload) => {
                // Transfer full payload node (with 1+ child windows or child nodes)
                if dock_node_is_split_node(payload) {
                    if node.windows.count > 0 {
                        /*
                         * We can dock a split payload into a node that already has windows _only_ if our payload is a
                         * node tree with a single visible node. In this situation, we move the windows of the target
                         * node into the currently visible node of the payload. This allows us to preserve some of the
                         * underlying dock tree settings nicely.
                         * The docking should have been blocked by DockNodePreviewDockSetup() early on and never
                         * submitted.
                         */
                        visible_node :: dock_node_must(payload.only_node_with_windows)
                        match visible_node.tab_bar {
                            case Some(tab_bar) => {
                                assert(tab_bar.tabs.count > 0, "DockContextProcessDock: a visible node without tabs")
                            }
                            case None => {}
                        }
                        dock_node_move_windows(g, node, visible_node)
                        dock_node_move_windows(g, visible_node, node)
                        dock_settings_rename_node_references(g, node.id, visible_node.id)
                    }
                    if dock_node_is_central_node(node) {
                        /*
                         * Central node property needs to be moved to a leaf node, pick the last focused one.
                         * FIXME-DOCK: If we had to transfer other flags here, what would the policy be?
                         */
                        last_focused_node :: dock_node_must(
                            dock_context_find_node_by_id(g, payload.last_focused_node_id)
                        )
                        last_focused_root_node :: dock_node_get_root_node(last_focused_node)
                        assert(
                            last_focused_root_node == dock_node_get_root_node(payload),
                            "DockContextProcessDock: the payload's last focused node is in another tree"
                        )
                        dock_node_set_local_flags(
                            last_focused_node,
                            last_focused_node.local_flags | ImGuiDockNodeFlags_CentralNode
                        )
                        dock_node_set_local_flags(node, node.local_flags & ~ImGuiDockNodeFlags_CentralNode)
                        last_focused_root_node.central_node = last_focused_node
                    }

                    assert(node.windows.count == 0, "DockContextProcessDock: a split payload into a node with windows")
                    dock_node_move_child_nodes(node, payload)
                }
                else {
                    payload_dock_id :: payload.id
                    dock_node_move_windows(g, node, payload)
                    dock_settings_rename_node_references(g, payload_dock_id, node.id)
                }
                dock_context_remove_node(g, payload, true)
            }
            case None => {
                match payload_window_opt {
                    case Some(payload_window) => {
                        // Transfer single window
                        payload_dock_id :: payload_window.dock_id
                        node.visible_window = payload_window
                        dock_node_add_window(g, node, payload_window, true)
                        if payload_dock_id != 0 {
                            dock_settings_rename_node_references(g, payload_dock_id, node.id)
                        }
                    }
                    case None => {}
                }
            }
        }
    }
    else {
        // When docking a floating single window node we want to reevaluate auto-hiding of the tab bar
        node.want_hidden_tab_bar_update = true
    }

    // Update selection immediately
    match node.tab_bar {
        case Some(tab_bar) => tab_bar.next_selected_tab_id = next_selected_id
        case None => {}
    }
    mark_ini_settings_dirty_none(g)
}

/** A direction as upstream's "%d" logs it: -1 for ImGuiDir.None. The port's own. */
dock_dir_debug_value :: fn(dir : ImGuiDir) -> i32 {
    return if dir == .None { -1 } else { cast[i32](dir) }
}

/*
 * Problem:
 * Undocking a large (~full screen) window would leave it so large that the bottom right sizing corner would more
 * than likely be off the screen and the window would be hard to resize to fit on screen. This can be particularly
 * problematic with 'ConfigWindowsMoveFromTitleBarOnly=true' and/or with 'ConfigWindowsResizeFromEdges=false' as well
 * (the latter can be due to missing ImGuiBackendFlags_HasMouseCursors backend flag).
 * Solution:
 * When undocking a window we currently force its maximum size to 90% of the host viewport or monitor.
 * Reevaluate this when we implement preserving docked/undocked size ("docking_wip/undocked_size" branch).
 */
fix_large_windows_when_undocking :: fn(
    g : ptr[mut ImGuiContext],
    size : ImVec2,
    ref_viewport_opt : ptr[mut ImGuiViewportP]?
) -> ImVec2 {
    ref_viewport :: ref_viewport_opt or_return size

    max_size := im_trunc_vec2(ref_viewport.work_size * 0.90)
    if (g.config_flags_curr_frame & ImGuiConfigFlags_ViewportsEnable) != 0 {
        match get_viewport_platform_monitor(g, cast[ptr[mut ImGuiViewport]](ref_viewport)) {
            case Some(monitor) => max_size = im_trunc_vec2(monitor.work_size * 0.90)
            case None => {}
        }
    }
    return linalg.minimum(size, max_size)
}

/**
 * DockContextProcessUndockWindow: a window taken out of its dock node, made a loose window.
 *
 * @param clear_persistent_docking_ref Whether it forgets its dock ID too, so isn't docked back at the next run.
 */
dock_context_process_undock_window :: fn(
    g : ptr[mut ImGuiContext],
    window #escaping : ptr[mut ImGuiWindow],
    clear_persistent_docking_ref : bool = true
) {
    imgui_debug_log_docking(
        g,
        "[docking] DockContextProcessUndockWindow window '%', clear_persistent_docking_ref = %\n",
        window_name(window),
        if clear_persistent_docking_ref { 1 } else { 0 }
    )
    match window.dock_node {
        case Some(node) => {
            dock_node_remove_window(g, node, window, if clear_persistent_docking_ref { 0 } else { window.dock_id })
        }
        case None => window.dock_id = 0
    }
    window.collapsed = false
    window.dock_is_active = false
    window.dock_node_is_visible = false
    window.dock_tab_is_visible = false
    window.size_full = fix_large_windows_when_undocking(g, window.size_full, window.viewport)
    window.size = window.size_full

    mark_ini_settings_dirty_none(g)
}

/** DockContextProcessUndockNode: a leaf node with windows taken out of its tree, made a floating node to move. */
dock_context_process_undock_node :: fn(g : ptr[mut ImGuiContext], node_arg #escaping : ptr[mut ImGuiDockNode]) {
    node := node_arg
    imgui_debug_log_docking(g, "[docking] DockContextProcessUndockNode node %{08X}\n", node.id)
    assert(dock_node_is_leaf_node(node), "DockContextProcessUndockNode: a split node")
    assert(node.windows.count >= 1, "DockContextProcessUndockNode: a node without windows")

    if dock_node_is_root_node(node) || dock_node_is_central_node(node) {
        /*
         * In the case of a root node or central node, the node will have to stay in place. Create a new node to
         * receive the payload.
         */
        new_node :: dock_context_add_node(g, 0)
        new_node.pos = node.pos
        new_node.size = node.size
        new_node.size_ref = node.size_ref
        dock_node_move_windows(g, new_node, node)
        dock_settings_rename_node_references(g, node.id, new_node.id)
        node = new_node
    }
    else {
        // Otherwise extract our node and merge our sibling back into the parent node.
        parent_node :: dock_node_must(node.parent_node)
        assert(
            parent_node.child_nodes[0] == node || parent_node.child_nodes[1] == node,
            "DockContextProcessUndockNode: a node not among its parent's children"
        )
        index_in_parent : usize = if parent_node.child_nodes[0] == node { 0 } else { 1 }
        parent_node.child_nodes[index_in_parent] = null
        dock_node_tree_merge(g, parent_node, parent_node.child_nodes[index_in_parent ~ 1])
        /*
         * The node that stays in place keeps the viewport, so our newly dragged out node will create a new
         * viewport
         */
        parent_node.authority_for_viewport = cast[u8](ImGuiDataAuthority.Window)
        node.parent_node = null
    }
    for window in node.windows {
        window.flags &= ~ImGuiWindowFlags_ChildWindow
        match window.parent_window {
            case Some(parent_window) => window_child_windows_find_erase(parent_window, window)
            case None => {}
        }
        update_window_parent_and_root_links(window, window.flags, null)
    }
    node.authority_for_pos = cast[u8](ImGuiDataAuthority.DockNode)
    node.authority_for_size = cast[u8](ImGuiDataAuthority.DockNode)
    // Bounds: the node has a window (asserted above), which the checks forget across the calls since
    if node.windows.count == 0 {
        intrinsics.trap()
    }
    node.size = fix_large_windows_when_undocking(g, node.size, node.windows[0].viewport)
    node.want_mouse_move = true
    mark_ini_settings_dirty_none(g)
}

/** window->DC.ChildWindows.find_erase(child): the child taken out of a window's child windows, if it's there. */
window_child_windows_find_erase :: fn(window #escaping : ptr[mut ImGuiWindow], child #escaping : ptr[mut ImGuiWindow]) {
    for n in 0..<window.dc.child_windows.count {
        if window.dc.child_windows[n] == child {
            runtime.array_remove(&window.dc.child_windows, n)
            return void
        }
    }
}

/**
 * DockContextCalcDropPosForDocking: where to drop a payload on a target to dock it there. This is mostly used for
 * automation.
 *
 * @param target The window to dock into; null when target_node is given.
 * @param target_node_arg The node to dock into; null for the target's.
 * @param split_dir The side to drop on; ImGuiDir.None for the center.
 * @param out_pos Set to the drop position, in screen pixels, when there's one.
 * @return Whether there's a drop target for it.
 */
dock_context_calc_drop_pos_for_docking :: fn(
    g : ptr[mut ImGuiContext],
    target #escaping : ptr[mut ImGuiWindow]?,
    target_node_arg #escaping : ptr[mut ImGuiDockNode]?,
    payload_window #escaping : ptr[mut ImGuiWindow],
    payload_node #escaping : ptr[mut ImGuiDockNode]?,
    split_dir : ImGuiDir,
    split_outer_arg : bool,
    out_pos : ptr[mut ImVec2]
) -> bool {
    target_node := target_node_arg
    split_outer := split_outer_arg
    if target_node == null {
        match target {
            case Some(it) => target_node = it.dock_node
            case None => {}
        }
    }

    /*
     * In DockNodePreviewDockSetup() for a root central node instead of showing both "inner" and "outer" drop rects
     * (which would be functionally identical) we only show the outer one. Reflect this here.
     */
    match target_node {
        case Some(it) => {
            if it.parent_node == null && dock_node_is_central_node(it) && split_dir != .None {
                split_outer = true
            }
        }
        case None => {}
    }
    split_data := make_dock_preview_data()
    defer free_dock_preview_data(&split_data)
    dock_node_preview_dock_setup(
        g,
        window_must(target),
        target_node,
        payload_window,
        payload_node,
        &split_data,
        false,
        split_outer
    )
    if rect_is_inverted(&split_data.drop_rects_draw[dock_dir_index(split_dir)]) {
        return false
    }
    out_pos^ = rect_get_center(&split_data.drop_rects_draw[dock_dir_index(split_dir)])
    return true
}
