package imgui

import testing from "std:testing"

/*
 * Tests of the METRICS/DEBUGGER WINDOW's DebugNode* functions (imgui_metrics_nodes.hsc): each draws a node of live
 * state, a window, a draw list, a font, a tab bar, a dock node and so on, in a window "Debug", open where the test
 * asks, and checks it was drawn and grew when opened. Frames run over test_fixtures.hsc's UiFixture, with docking
 * enabled and a mouse at NOWHERE, so no node is hovered.
 */

/** Which node metrics_nodes_frame draws in its "Debug" window. */
MetricsNodeKind :: enum {
    Nothing,
    Window,
    WindowDrawList,
    Font,
    FontGlyph,
    TabBar,
    DockNode,
    Storage,
    Viewport,
    PlatformMonitor,
    WindowSettings,
    WindowsList,
    WindowsByBeginStack,
    Columns,
}

/** What metrics_nodes_frame is asked to draw, and what it saw. */
MetricsNodesFrame :: struct {
    kind : MetricsNodeKind,
    /** Whether the node and the nodes the test opens inside it are open */
    open : bool,
    /** The tab bar "Tabs" in the window "Target" */
    tab_bar : ptr[mut ImGuiTabBar]?,
    /** The dockspace in the window "Host" */
    dockspace_id : ImGuiID,
    /** How far down the "Debug" window's cursor went drawing the node, in pixels */
    height : f32,
}

/** A tree node's ID inside the open tree node of parent_id, as tree_node_str gives it. */
metrics_nodes_child_id :: fn(g : ptr[mut ImGuiContext], parent_id : ImGuiID, label : string) -> ImGuiID {
    push_override_id(g, parent_id)
    id :: get_id(g, label)
    pop_id(g)
    return id
}

/** A tree node's ID inside the open tree node of parent_id, as tree_node_ptr gives it. */
metrics_nodes_child_id_ptr :: fn(g : ptr[mut ImGuiContext], parent_id : ImGuiID, ptr_id : rawptr) -> ImGuiID {
    push_override_id(g, parent_id)
    id :: get_id_ptr(g, ptr_id)
    pop_id(g)
    return id
}

/**
 * A frame: a window "Host" with a dockspace, "A" docked left of it and "B" right (built on the first frame, build);
 * a window "Target" with a tab bar "Tabs" of two tabs, a legacy columns set of two, and an entry in its storage; and a
 * window "Debug" drawing the node frame.kind asks for, opened as frame.open says.
 */
metrics_nodes_frame :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut MetricsNodesFrame], build : bool) {
    g.io.mouse_pos = NOWHERE
    new_frame(g)

    set_next_window_pos(g, f32.[10, 10], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200], ImGuiCond.FirstUseEver)
    _ = begin(g, "Host")
    frame.dockspace_id = get_id(g, "MyDockSpace")
    if build {
        _ = dock_builder_add_node(g, frame.dockspace_id, ImGuiDockNodeFlags_DockSpace)
        dock_builder_set_node_size(g, frame.dockspace_id, f32.[280, 160])
        right_id : ImGuiID = 0
        left_id :: dock_builder_split_node(g, frame.dockspace_id, .Left, 0.40, null, &right_id)
        dock_builder_dock_window(g, "A", left_id)
        dock_builder_dock_window(g, "B", right_id)
        dock_builder_finish(g, frame.dockspace_id)
    }
    _ = dock_space(g, frame.dockspace_id)
    end(g)
    _ = begin(g, "A")
    text_unformatted(g, "A's text")
    end(g)
    _ = begin(g, "B")
    text_unformatted(g, "B's text")
    end(g)

    set_next_window_pos(g, f32.[320, 10], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200], ImGuiCond.FirstUseEver)
    _ = begin(g, "Target")
    if begin_tab_bar(g, "Tabs") {
        frame.tab_bar = g.current_tab_bar
        if begin_tab_item(g, "First") {
            text_unformatted(g, "First's text")
            end_tab_item(g)
        }
        if begin_tab_item(g, "Second") {
            end_tab_item(g)
        }
        end_tab_bar(g)
    }
    columns(g, 2, "Cols")
    text_unformatted(g, "Left")
    next_column(g)
    text_unformatted(g, "Right")
    columns(g, 1)
    target :: get_current_window(g)
    storage_set_int(&target.state_storage, 0x1234, 7)
    end(g)

    set_next_window_pos(g, f32.[0, 220], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[640, 260], ImGuiCond.FirstUseEver)
    _ = begin(g, "Debug")
    start_y :: get_cursor_pos_y(g)
    metrics_nodes_draw(g, frame, target)
    frame.height = get_cursor_pos_y(g) - start_y
    end(g)
    render(g)
}

/** Draws the node frame.kind asks for in the current window, opening it and the nodes in it the test reaches. */
metrics_nodes_draw :: fn(g : ptr[mut ImGuiContext], frame : ptr[mut MetricsNodesFrame], target : ptr[mut ImGuiWindow]) {
    if frame.kind == .Nothing {
        return void
    }
    match frame.kind {
        case .Window => {
            // The window's node, its draw list's and the draw list's first command's
            window_node_id :: get_id(g, "Target")
            draw_list_node_id :: metrics_nodes_child_id_ptr(g, window_node_id, cast[rawptr](target.draw_list))
            tree_node_set_open(g, draw_list_node_id, frame.open)
            tree_node_set_open(
                g,
                metrics_nodes_child_id_ptr(g, draw_list_node_id, cast[rawptr](cast[usize](0))),
                frame.open
            )
            set_next_item_open(g, frame.open)
            debug_node_window(g, target, "Target")
        }
        case .WindowDrawList => {
            set_next_item_open(g, frame.open)
            debug_node_draw_list(g, target, target.viewport, target.draw_list, "DrawList")
        }
        case .Font => {
            font :: g.io.fonts or_return void
            first :: font_atlas_fonts_first(font)
            font_node_id :: get_id_ptr(g, cast[rawptr](first))
            tree_node_set_open(
                g,
                metrics_nodes_child_id(g, font_node_id, "Input Glyphs Overlap Detection Tool"),
                frame.open
            )
            builder :: font.builder or_return void
            for baked_n in 0..<builder.baked_pool.size {
                baked :: stable_vector_at(&builder.baked_pool, baked_n)
                if baked.owner_font != first {
                    continue
                }
                push_override_id(g, font_node_id)
                push_id_int(g, cast[i32](baked.baked_id))
                glyphs_id :: get_id(g, "Glyphs")
                pop_id(g)
                pop_id(g)
                tree_node_set_open(g, glyphs_id, frame.open)
                // The page of U+0000..U+00FF
                tree_node_set_open(
                    g,
                    metrics_nodes_child_id_ptr(g, glyphs_id, cast[rawptr](cast[usize](0))),
                    frame.open
                )
            }
            set_next_item_open(g, frame.open)
            debug_node_font(g, first)
        }
        case .FontGlyph => {
            font :: g.io.fonts or_return void
            first :: font_atlas_fonts_first(font)
            baked :: font_get_font_baked(first, 16) or_return void
            /*
             * The glyphs of the node's lines first: one loaded while it shows them would move the glyph shown, as
             * upstream's would (DebugNodeFontGlyph takes a pointer into the baked font's glyphs).
             */
            _ = calc_text_size(
                g,
                "Codepoint: U+0123456789ABCDEF Visible AdvanceX Pos (,.-)> UV PackId x rect at SourceIdx"
            )
            debug_node_font_glyph(g, first, font_baked_find_glyph(baked, 0x41))
        }
        case .TabBar => {
            tab_bar :: frame.tab_bar or_return void
            set_next_item_open(g, frame.open)
            debug_node_tab_bar(g, tab_bar, "TabBar")
        }
        case .DockNode => {
            node :: dock_builder_get_node(g, frame.dockspace_id) or_return void
            node_id :: get_id_ptr(g, cast[rawptr](cast[usize](node.id)))
            tree_node_set_open(g, metrics_nodes_child_id(g, node_id, "flags"), frame.open)
            set_next_item_open(g, frame.open)
            debug_node_dock_node(g, node, "Node")
        }
        case .Storage => {
            set_next_item_open(g, frame.open)
            debug_node_storage(g, &target.state_storage, "Storage")
        }
        case .Viewport => {
            debug_node_viewport(g, get_main_viewport_p(g))
        }
        case .PlatformMonitor => {
            monitor := ImGuiPlatformMonitor.{main_pos = f32.[0, 0], main_size = f32.[1920, 1080]}
            monitor.work_size = f32.[1920, 1040]
            debug_node_platform_monitor(g, &monitor, "Monitor", 0)
        }
        case .WindowSettings => {
            settings :: create_new_window_settings(g, "Settings")
            debug_node_window_settings(g, settings)
            settings.want_delete = true
            debug_node_window_settings(g, settings)
        }
        case .WindowsList => {
            set_next_item_open(g, frame.open)
            debug_node_windows_list(g, &g.windows, "Windows")
        }
        case .WindowsByBeginStack => {
            debug_node_windows_list_by_begin_stack_parent(g, g.windows[..], null)
        }
        case .Columns => {
            if target.columns_storage.count > 0 {
                set_next_item_open(g, frame.open)
                debug_node_columns(g, &target.columns_storage[0])
            }
        }
        case .Nothing => {}
    }
}

/** The atlas's first font, which the fixture added. */
font_atlas_fonts_first :: fn(atlas : ptr[mut ImFontAtlas]) -> ptr[mut ImFont] {
    assert(atlas.fonts.count > 0, "the fixture's atlas has its font")
    return atlas.fonts[0]
}

/** The main viewport, as the internal ImGuiViewportP. */
get_main_viewport_p :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiViewportP] {
    assert(g.viewports.count > 0, "a context has its main viewport")
    return g.viewports[0]
}

/**
 * Runs the fixture's frames with kind drawn closed, then open, and gives the heights the node took each way. A few
 * frames each, so the docked windows and the tab bar settle, and the nodes opened through their storage show.
 */
metrics_nodes_heights :: fn(g : ptr[mut ImGuiContext], kind : MetricsNodeKind) -> (closed : f32, opened : f32) {
    frame := MetricsNodesFrame.{kind = .Nothing}
    metrics_nodes_frame(g, &frame, true)
    for frame_n in 0..<2 {
        metrics_nodes_frame(g, &frame, false)
    }
    frame.kind = kind
    frame.open = false
    for frame_n in 0..<2 {
        metrics_nodes_frame(g, &frame, false)
    }
    closed :: frame.height
    frame.open = true
    for frame_n in 0..<3 {
        metrics_nodes_frame(g, &frame, false)
    }
    return closed, frame.height
}

new_metrics_nodes_ui :: fn() -> ptr[mut UiFixture] {
    ui :: new_ui()
    ui.g.io.config_flags |= ImGuiConfigFlags_DockingEnable
    return ui
}

draws_a_window_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    /*
     * Until Other Debug Tools (DebugLocateItemOnHover) and the metrics window (FormatTextureRefForDebugDisplay) are
     * ported
     */
    if !IMGUI_DEBUG_TOOLS_PORTED || !IMGUI_METRICS_WINDOW_PORTED {
        return testing.skip(t, "DebugLocateItemOnHover and FormatTextureRefForDebugDisplay aren't ported yet")
    }
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    closed, opened :: metrics_nodes_heights(ui.g, .Window)
    testing.expect(t, closed > 0, "the closed node is a line")
    testing.expect(t, opened > closed * 10, "open, with its draw list and a draw command open, it shows many lines")
    return .Ok
}

draws_a_draw_list_node_closed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    frame := MetricsNodesFrame.{kind = .Nothing}
    metrics_nodes_frame(ui.g, &frame, true)
    frame.kind = .WindowDrawList
    for frame_n in 0..<2 {
        metrics_nodes_frame(ui.g, &frame, false)
    }
    testing.expect(t, frame.height > 0, "the closed node is a line")
    return .Ok
}

draws_a_draw_list_node_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Until the metrics window (FormatTextureRefForDebugDisplay) is ported
    if !IMGUI_METRICS_WINDOW_PORTED {
        return testing.skip(t, "FormatTextureRefForDebugDisplay isn't ported yet")
    }
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    closed, opened :: metrics_nodes_heights(ui.g, .WindowDrawList)
    testing.expect(t, opened > closed, "open, it shows its draw commands")
    return .Ok
}

draws_a_font_node_with_its_glyphs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    g :: ui.g
    closed, opened :: metrics_nodes_heights(g, .Font)
    testing.expect(t, closed > 0, "closed, it shows its line and the preview")
    // A page of glyphs is a 16 by 16 grid of 16-pixel cells
    testing.expect(t, opened > closed + 16 * 16, "open, with a baked size and a page open, it shows the glyph grid")
    testing.expect(t, g.font_stack.count == 0, "the preview's PushFont is popped")
    return .Ok
}

draws_a_font_glyph #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    frame := MetricsNodesFrame.{kind = .FontGlyph}
    metrics_nodes_frame(ui.g, &frame, true)
    metrics_nodes_frame(ui.g, &frame, false)
    // Codepoint, separator, Visible, AdvanceX, Pos, UV, PackId, SourceIdx
    testing.expect(t, frame.height > 7 * 16, "a line for each of the glyph's details")
    return .Ok
}

finds_the_sources_that_overlap_on_a_codepoint #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    atlas, font_opt :: new_atlas()
    defer free_atlas(atlas)
    font :: font_opt or_else compute[ptr[mut ImFont]] {
            return testing.require(t, false, "the font is added")
        }
    testing.expect_eq(t, calc_font_glyph_src_overlap_mask(atlas, font, 0x41), 0, "one source never overlaps")

    // The same font again, merged into the first: every glyph is in both sources
    cfg := ImFontConfig.{}
    cfg.font_data_owned_by_atlas = false
    cfg.merge_mode = true
    _ = font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg)
    testing.expect_eq(t, font.sources.count, 2, "merged into the first font")
    testing.expect_eq(t, calc_font_glyph_src_overlap_mask(atlas, font, 0x41), 0b11, "'A' is in both sources")
    testing.expect_eq(t, calc_font_glyph_src_overlap_mask(atlas, font, 0xE000), 0, "a codepoint in neither isn't")
    return .Ok
}

draws_the_overlap_tool_of_a_merged_font #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    g :: ui.g
    atlas :: g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
            return testing.require(t, false, "the context has an atlas")
        }
    cfg := ImFontConfig.{}
    cfg.font_data_owned_by_atlas = false
    cfg.merge_mode = true
    _ = font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg)
    closed, opened :: metrics_nodes_heights(g, .Font)
    testing.expect(t, opened > closed + 16 * 16, "open, it shows the overlap table and the glyph grid")
    return .Ok
}

draws_a_tab_bar_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    closed, opened :: metrics_nodes_heights(ui.g, .TabBar)
    testing.expect(t, closed > 0, "the closed node is a line")
    testing.expect(t, opened > closed * 2, "open, it shows a line for each of its two tabs")
    return .Ok
}

draws_a_dock_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    closed, opened :: metrics_nodes_heights(ui.g, .DockNode)
    testing.expect(t, closed > 0, "the closed node is a line")
    // Pos, the host and visible windows, tab IDs, misc, the flags' table, two children, the windows
    testing.expect(t, opened > closed * 10, "open, with its flags open, it shows its details and the flags' checkboxes")
    return .Ok
}

draws_a_storage_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    g :: ui.g
    if !IMGUI_DEBUG_TOOLS_PORTED {
        // Until Other Debug Tools (DebugLocateItemOnHover) is ported, only closed
        frame := MetricsNodesFrame.{kind = .Storage}
        metrics_nodes_frame(g, &frame, true)
        metrics_nodes_frame(g, &frame, false)
        testing.expect(t, frame.height > 0, "the closed node is a line")
        return .Ok
    }
    closed, opened :: metrics_nodes_heights(g, .Storage)
    testing.expect(t, opened > closed, "open, it shows its entries")
    return .Ok
}

draws_a_viewport_node_open_at_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    frame := MetricsNodesFrame.{kind = .Viewport}
    metrics_nodes_frame(ui.g, &frame, true)
    metrics_nodes_frame(ui.g, &frame, false)
    // The node, 4 lines of positions, the flags, and a closed node for each draw list rendered
    testing.expect(t, frame.height > 6 * 16, "open the first time, it shows its details and draw lists")
    return .Ok
}

draws_a_platform_monitor #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    frame := MetricsNodesFrame.{kind = .PlatformMonitor}
    metrics_nodes_frame(ui.g, &frame, true)
    testing.expect(t, frame.height > 3 * 16, "three lines")
    return .Ok
}

draws_window_settings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := MetricsNodesFrame.{kind = .WindowSettings}
    metrics_nodes_frame(g, &frame, true)
    testing.expect(t, frame.height > 2 * 16, "a line each, the second disabled")
    testing.expect_eq(t, g.disabled_stack_size, 0, "the disabled block of settings to delete is ended")
    return .Ok
}

draws_the_windows_list #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    g :: ui.g
    closed, opened :: metrics_nodes_heights(g, .WindowsList)
    testing.expect(t, opened >= closed * cast[f32](g.windows.count), "open, a line for each window")
    return .Ok
}

draws_the_windows_by_begin_stack_parent #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    g :: ui.g
    frame := MetricsNodesFrame.{kind = .WindowsByBeginStack}
    metrics_nodes_frame(g, &frame, true)
    metrics_nodes_frame(g, &frame, false)
    // Host, A, B, Target, Debug and the fallback "Debug##Default" are begun outside any other
    testing.expect(t, frame.height > 5 * 16, "a line for each window at the top of the begin stack")
    return .Ok
}

draws_a_columns_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    closed, opened :: metrics_nodes_heights(ui.g, .Columns)
    testing.expect(t, closed > 0, "the closed node is a line")
    // Width, and a line for each of the 3 offsets of the 2 columns
    testing.expect(t, opened > closed * 3, "open, it shows its width and columns")
    return .Ok
}

shows_a_draw_commands_mesh_and_bounding_box #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_metrics_nodes_ui()
    defer free_ui(ui)
    source :: new_fixture(ImDrawFlags_AALines)
    defer free_fixture(source)
    out :: new_fixture(ImDrawFlags_AALines)
    defer free_fixture(out)
    draw_list_add_rect_filled(&source.dl, f32.[10, 10], f32.[50, 30], im_col32(255, 0, 0, 255))
    if source.dl.cmd_buffer.count == 0 {
        return testing.require(t, false, "the rectangle has a draw command")
    }
    cmd :: source.dl.cmd_buffer[0]
    testing.expect_eq(t, cmd.elem_count, 6, "two triangles")
    flags_before :: out.dl.flags
    debug_node_draw_cmd_show_mesh_and_bounding_box(ui.g, &out.dl, &source.dl, &cmd, true, false)
    mesh_only :: out.dl.idx_buffer.count
    testing.expect(t, mesh_only > 0, "the mesh's two triangles are outlined")
    testing.expect_eq(t, out.dl.flags, flags_before, "the AA flag pushed is popped")
    debug_node_draw_cmd_show_mesh_and_bounding_box(ui.g, &out.dl, &source.dl, &cmd, false, true)
    testing.expect(t, out.dl.idx_buffer.count > mesh_only, "the clip and vertex rectangles are outlined")
    testing.expect_eq(t, out.dl.flags, flags_before, "and the flag popped again")
    return .Ok
}
