package imgui

import intrinsics from "base:intrinsics"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section METRICS/DEBUGGER WINDOW, from DebugNodeColumns to its end (the DebugNode* functions).
 * imgui_metrics.hsc has the rest of the section. The port has no IMGUI_DISABLE_DEBUG_TOOLS: these are always here, as
 * upstream's are by default.
 */

/** Whether this file's part of the section is ported, the DebugNode* functions. */
IMGUI_METRICS_NODES_PORTED :: true

// [DEBUG] Display contents of Columns
/**
 * DebugNodeColumns: a tree node of a legacy columns set, its width and each column's offset, in the current window.
 *
 * @param columns The set, only read (the tree node's ID is its ID).
 */
debug_node_columns :: fn(g : ptr[mut ImGuiContext], columns : ptr[mut ImGuiOldColumns]) {
    if !tree_node_ptr(
        g,
        cast[rawptr](cast[usize](columns.id)),
        "Columns Id: 0x%{08X}, Count: %, Flags: 0x%{04X}",
        columns.id,
        columns.count,
        columns.flags
    ) {
        return void
    }
    bullet_text(
        g,
        "Width: %{.1} (MinX: %{.1}, MaxX: %{.1})",
        columns.off_max_x - columns.off_min_x,
        columns.off_min_x,
        columns.off_max_x
    )
    for column, column_n in columns.columns {
        bullet_text(
            g,
            "Column %{02}: OffsetNorm %{.3} (= %{.1} px)",
            column_n,
            column.offset_norm,
            get_column_offset_from_norm(columns, column.offset_norm)
        )
    }
    tree_pop(g)
}

/**
 * DebugNodeDockNodeFlags, upstream's static: "label:" and a checkbox for each dock node flag, the ID stack pushed by
 * label.
 *
 * @param p_flags The flags the checkboxes show, and change when enabled.
 * @param label Shown first, and the ID pushed around the checkboxes.
 * @param enabled false shows the checkboxes disabled, so the flags are only read.
 */
debug_node_dock_node_flags :: fn(
    g : ptr[mut ImGuiContext],
    p_flags : ptr[mut ImGuiDockNodeFlags],
    label : string,
    enabled : bool
) {
    push_id(g, label)
    push_style_var(g, ImGuiStyleVar.FramePadding, f32.[0.0, 0.0])
    text(g, "%:", label)
    if !enabled {
        begin_disabled(g)
    }
    _ = checkbox_flags(g, "NoResize", p_flags, ImGuiDockNodeFlags_NoResize)
    _ = checkbox_flags(g, "NoResizeX", p_flags, ImGuiDockNodeFlags_NoResizeX)
    _ = checkbox_flags(g, "NoResizeY", p_flags, ImGuiDockNodeFlags_NoResizeY)
    _ = checkbox_flags(g, "NoTabBar", p_flags, ImGuiDockNodeFlags_NoTabBar)
    _ = checkbox_flags(g, "HiddenTabBar", p_flags, ImGuiDockNodeFlags_HiddenTabBar)
    _ = checkbox_flags(g, "NoWindowMenuButton", p_flags, ImGuiDockNodeFlags_NoWindowMenuButton)
    _ = checkbox_flags(g, "NoCloseButton", p_flags, ImGuiDockNodeFlags_NoCloseButton)
    _ = checkbox_flags(g, "DockedWindowsInFocusRoute", p_flags, ImGuiDockNodeFlags_DockedWindowsInFocusRoute)
    // Multiple flags
    _ = checkbox_flags(g, "NoDocking", p_flags, ImGuiDockNodeFlags_NoDocking)
    _ = checkbox_flags(g, "NoDockingSplit", p_flags, ImGuiDockNodeFlags_NoDockingSplit)
    _ = checkbox_flags(g, "NoDockingSplitOther", p_flags, ImGuiDockNodeFlags_NoDockingSplitOther)
    _ = checkbox_flags(g, "NoDockingOver", p_flags, ImGuiDockNodeFlags_NoDockingOverMe)
    _ = checkbox_flags(g, "NoDockingOverOther", p_flags, ImGuiDockNodeFlags_NoDockingOverOther)
    _ = checkbox_flags(g, "NoDockingOverEmpty", p_flags, ImGuiDockNodeFlags_NoDockingOverEmpty)
    _ = checkbox_flags(g, "NoUndocking", p_flags, ImGuiDockNodeFlags_NoUndocking)
    if !enabled {
        end_disabled(g)
    }
    pop_style_var(g)
    pop_id(g)
}

// [DEBUG] Display contents of ImDockNode
/**
 * DebugNodeDockNode: a tree node of a dock node, greyed when it wasn't submitted last frame, its rectangle outlined in
 * the foreground while hovered; open, its state, flags (LocalFlags and SharedFlags editable), parent, children, tab bar
 * and windows, each a node of its own.
 *
 * @param node The node; its flags may be changed through the checkboxes.
 * @param label Shown before the node's ID.
 */
debug_node_dock_node :: fn(g : ptr[mut ImGuiContext], node : ptr[mut ImGuiDockNode], label : string) {
    // Submitted with ImGuiDockNodeFlags_KeepAliveOnly
    is_alive :: g.frame_count - node.last_frame_alive < 2
    // Submitted
    is_active :: g.frame_count - node.last_frame_active < 2
    if !is_alive {
        push_style_color(g, ImGuiCol.Text, get_style_color_vec4(g, ImGuiCol.TextDisabled))
    }
    open : bool
    tree_node_flags :: if node.is_focused { ImGuiTreeNodeFlags_Selected } else { ImGuiTreeNodeFlags_None }
    visible_window_name :: match node.visible_window {
        case Some(it) => window_name(it)
        case None => "NULL"
    }
    if node.windows.count > 0 {
        open = tree_node_ex_ptr(
            g,
            cast[rawptr](cast[usize](node.id)),
            tree_node_flags,
            "% 0x%{04X}%{<}: % windows (vis: '%')",
            label,
            node.id,
            if node.is_visible { "" } else { " (hidden)" },
            node.windows.count,
            visible_window_name
        )
    }
    else {
        open = tree_node_ex_ptr(
            g,
            cast[rawptr](cast[usize](node.id)),
            tree_node_flags,
            "% 0x%{04X}%{<}: % (vis: '%')",
            label,
            node.id,
            if node.is_visible { "" } else { " (hidden)" },
            if node.split_axis == ImGuiAxis.X {
                "horizontal split"
            }
            else if node.split_axis == ImGuiAxis.Y {
                "vertical split"
            }
            else {
                "empty"
            },
            visible_window_name
        )
    }
    if !is_alive {
        pop_style_color(g)
    }
    if is_active && is_item_hovered(g) {
        hovered_window :: if node.host_window != null { node.host_window } else { node.visible_window }
        match hovered_window {
            case Some(
                window
            ) => draw_list_add_rect(
                get_foreground_draw_list_window(g, window),
                node.pos,
                node.pos + node.size,
                im_col32(255, 255, 0, 255)
            )
            case None => {}
        }
    }
    if open {
        for child_n in 0..<2 {
            match node.child_nodes[child_n] {
                case Some(
                    child
                ) => assert(child.parent_node == node, "DebugNodeDockNode: a child node of another parent")
                case None => {}
            }
        }
        bullet_text(
            g,
            "Pos (%{.0},%{.0}), Size (%{.0}, %{.0}) Ref (%{.0}, %{.0})",
            node.pos.x,
            node.pos.y,
            node.size.x,
            node.size.y,
            node.size_ref.x,
            node.size_ref.y
        )
        debug_node_window(g, node.host_window, "HostWindow")
        debug_node_window(g, node.visible_window, "VisibleWindow")
        bullet_text(
            g,
            "SelectedTabID: 0x%{08X}, LastFocusedNodeID: 0x%{08X}",
            node.selected_tab_id,
            node.last_focused_node_id
        )
        bullet_text(
            g,
            "Misc:%{<}%{<}%{<}%{<}%{<}%{<}%",
            if dock_node_is_dock_space(node) { " IsDockSpace" } else { "" },
            if dock_node_is_central_node(node) { " IsCentralNode" } else { "" },
            if is_alive { " IsAlive" } else { "" },
            if is_active { " IsActive" } else { "" },
            if node.is_focused { " IsFocused" } else { "" },
            if node.want_lock_size_once { " WantLockSizeOnce" } else { "" },
            if node.has_central_node_child { " HasCentralNodeChild" } else { "" }
        )
        if tree_node_str(
            g,
            "flags",
            "Flags Merged: 0x%{04X}, Local: 0x%{04X}, InWindows: 0x%{04X}, Shared: 0x%{04X}",
            node.merged_flags,
            node.local_flags,
            node.local_flags_in_windows,
            node.shared_flags
        ) {
            if begin_table(g, "flags", 4) {
                _ = table_next_column(g)
                debug_node_dock_node_flags(g, &node.merged_flags, "MergedFlags", false)
                _ = table_next_column(g)
                debug_node_dock_node_flags(g, &node.local_flags, "LocalFlags", true)
                _ = table_next_column(g)
                debug_node_dock_node_flags(g, &node.local_flags_in_windows, "LocalFlagsInWindows", false)
                _ = table_next_column(g)
                debug_node_dock_node_flags(g, &node.shared_flags, "SharedFlags", true)
                end_table(g)
            }
            tree_pop(g)
        }
        match node.parent_node {
            case Some(parent) => debug_node_dock_node(g, parent, "ParentNode")
            case None => {}
        }
        match node.child_nodes[0] {
            case Some(child) => debug_node_dock_node(g, child, "Child[0]")
            case None => {}
        }
        match node.child_nodes[1] {
            case Some(child) => debug_node_dock_node(g, child, "Child[1]")
            case None => {}
        }
        match node.tab_bar {
            case Some(tab_bar) => debug_node_tab_bar(g, tab_bar, "TabBar")
            case None => {}
        }
        debug_node_windows_list(g, &node.windows, "Windows")

        tree_pop(g)
    }
}

/*
 * [DEBUG] Display contents of ImDrawList
 * Note that both 'window' and 'viewport' may be NULL here. Viewport is generally null for destroyed popups which
 * previously owned a viewport.
 */
/**
 * DebugNodeDrawList: a tree node of a draw list, its counts (a last empty command not counted); open, a node for each
 * command, its triangles' area and each triangle's vertices, hovering one outlining it in the viewport's foreground.
 * The current window's draw list, still being written, shows "CURRENTLY APPENDING" and nothing more.
 *
 * @param window The window owning the draw list, outlined while hovered and warned of when inactive; null for none.
 * @param viewport The viewport whose foreground draw list the outlines go to; null draws none.
 * @param draw_list The draw list, only read.
 * @param label Shown before its owner's name.
 */
debug_node_draw_list :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow]?,
    viewport : ptr[mut ImGuiViewportP]?,
    draw_list : ptr[ImDrawList],
    label : string
) {
    cfg :: &g.debug_metrics_config
    cmd_count := draw_list.cmd_buffer.count
    if cmd_count > 0 {
        last_cmd :: &draw_list.cmd_buffer[cmd_count - 1]
        if last_cmd.elem_count == 0 && last_cmd.user_callback == null {
            cmd_count -= 1
        }
    }
    node_open :: tree_node_ptr(
        g,
        cast[rawptr](draw_list),
        "%: '%' % vtx, % indices, % cmds",
        label,
        draw_list.owner_name,
        draw_list.vtx_buffer.count,
        draw_list.idx_buffer.count,
        cmd_count
    )
    if draw_list == get_window_draw_list(g) {
        same_line(g)
        // Can't display stats for active draw list! (we don't have the data double-buffered)
        text_colored(g, f32.[1.0, 0.4, 0.4, 1.0], "CURRENTLY APPENDING")
        if node_open {
            tree_pop(g)
        }
        return void
    }

    // Render additional visuals into the top-most draw list
    fg_draw_list : ptr[mut ImDrawList]? = match viewport {
        case Some(it) => get_foreground_draw_list(g, cast[ptr[mut ImGuiViewport]](it))
        case None => null
    }
    match window {
        case Some(it) => {
            if is_item_hovered(g) {
                match fg_draw_list {
                    case Some(fg) => draw_list_add_rect(fg, it.pos, it.pos + it.size, im_col32(255, 255, 0, 255))
                    case None => {}
                }
            }
        }
        case None => {}
    }
    if !node_open {
        return void
    }

    match window {
        case Some(it) => {
            if !it.was_active {
                text_disabled(g, "Warning: owning Window is inactive. This DrawList is not being rendered!")
            }
        }
        case None => {}
    }

    for cmd_n in 0..<cmd_count {
        // Bounds: cmd_count is at most the count, which the calls below don't change but may, as the checks see it
        if cmd_n >= draw_list.cmd_buffer.count {
            break
        }
        pcmd :: &draw_list.cmd_buffer[cmd_n]
        match pcmd.user_callback {
            case Some(callback) => {
                bullet_text(g, "Callback %, user_data %", callback, pcmd.user_callback_data)
                continue
            }
            case None => {}
        }

        texid_desc_bytes : u8[30]
        texid_desc :: format_texture_ref_for_debug_display(texid_desc_bytes[..], pcmd.tex_ref)
        buf_bytes : u8[300]
        buf := text_buffer.make(buf_bytes[..])
        text_buffer.append_format(
            &buf,
            "DrawCmd:%{5} tris, Tex %, ClipRect (%{4.0},%{4.0})-(%{4.0},%{4.0})",
            pcmd.elem_count / 3,
            texid_desc,
            pcmd.clip_rect.x,
            pcmd.clip_rect.y,
            pcmd.clip_rect.z,
            pcmd.clip_rect.w
        )
        pcmd_node_open :: tree_node_ptr(g, cast[rawptr](cmd_n), "%", text_buffer.as_string(&buf))
        if is_item_hovered(g) && (cfg.show_draw_cmd_mesh || cfg.show_draw_cmd_bounding_boxes) {
            match fg_draw_list {
                case Some(
                    fg
                ) => debug_node_draw_cmd_show_mesh_and_bounding_box(
                    fg,
                    draw_list,
                    pcmd,
                    cfg.show_draw_cmd_mesh,
                    cfg.show_draw_cmd_bounding_boxes
                )
                case None => {}
            }
        }
        if !pcmd_node_open {
            continue
        }

        /*
         * Calculate approximate coverage area (touched pixel count)
         * This will be in pixels squared as long there's no post-scaling happening to the renderer output.
         */
        total_area : f32 = 0.0
        idx_n := pcmd.idx_offset
        loop {
            triangle : ImVec2[3]
            for n in 0..<3 {
                triangle[n] = debug_draw_cmd_vertex(draw_list, pcmd, idx_n).pos
                idx_n += 1
            }
            total_area += im_triangle_area(triangle[0], triangle[1], triangle[2])
        }
        while idx_n < pcmd.idx_offset + pcmd.elem_count

        // Display vertex information summary. Hover to get all triangles drawn in wire-frame
        text_buffer.clear(&buf)
        text_buffer.append_format(
            &buf,
            "Mesh: ElemCount: %, VtxOffset: +%, IdxOffset: +%, Area: ~%{.0} px",
            pcmd.elem_count,
            pcmd.vtx_offset,
            pcmd.idx_offset,
            total_area
        )
        _ = selectable(g, text_buffer.as_string(&buf))
        if is_item_hovered(g) {
            match fg_draw_list {
                case Some(fg) => debug_node_draw_cmd_show_mesh_and_bounding_box(fg, draw_list, pcmd, true, false)
                case None => {}
            }
        }

        // Display individual triangles/vertices. Hover on to get the corresponding triangle highlighted.
        clipper := ImGuiListClipper.{}
        // Manually coarse clip our print out of individual vertices to save CPU, only items that may be visible.
        list_clipper_begin(g, &clipper, cast[i32](pcmd.elem_count / 3))
        loop {
            idx_i := pcmd.idx_offset + cast[u32](clipper.display_start) * 3
            for prim in clipper.display_start..<clipper.display_end {
                text_buffer.clear(&buf)
                triangle : ImVec2[3]
                for n in 0..<3 {
                    v :: debug_draw_cmd_vertex(draw_list, pcmd, idx_i)
                    triangle[n] = v.pos
                    text_buffer.append_format(
                        &buf,
                        "% %{04}: pos (%{8.2},%{8.2}), uv (%{.6},%{.6}), col %{08X}\n",
                        if n == 0 { "Vert:" } else { "     " },
                        idx_i,
                        v.pos.x,
                        v.pos.y,
                        v.uv.x,
                        v.uv.y,
                        v.col
                    )
                    idx_i += 1
                }

                _ = selectable(g, text_buffer.as_string(&buf), false)
                match fg_draw_list {
                    case Some(fg) => {
                        if is_item_hovered(g) {
                            // Disable AA on triangle outlines is more readable for very large and thin triangles.
                            draw_list_push_draw_flag(fg, ImDrawFlags_AALines, false)
                            draw_list_add_polyline(
                                fg,
                                triangle[..],
                                im_col32(255, 255, 0, 255),
                                1.0,
                                ImDrawFlags_Closed
                            )
                            draw_list_pop_draw_flag(fg)
                        }
                    }
                    case None => {}
                }
            }
        }
        while list_clipper_step(g, &clipper)
        free_list_clipper(g, &clipper)
        tree_pop(g)
    }
    tree_pop(g)
}

/**
 * The vertex a draw command's idx_n-th index points at, through the draw list's index buffer, or the idx_n-th vertex
 * from the command's VtxOffset when the buffer is empty. The port's own, for upstream's
 * `vtx_buffer[idx_buffer ? idx_buffer[idx_n] : idx_n]`.
 *
 * @param idx_n An index into the index buffer (from the command's IdxOffset up to IdxOffset + ElemCount).
 * @return The vertex; a zeroed one, after an assert, for an index past the buffers.
 */
debug_draw_cmd_vertex :: fn(draw_list : ptr[ImDrawList], draw_cmd : ptr[ImDrawCmd], idx_n : u32) -> ImDrawVert {
    vtx_n := cast[usize](idx_n)
    if draw_list.idx_buffer.count > 0 {
        // Bounds: a command's indices are within the index buffer, which the checks can't know
        if vtx_n >= draw_list.idx_buffer.count {
            assert(false, "DebugNodeDrawList: a draw command past the index buffer")
            return ImDrawVert.{}
        }
        vtx_n = cast[usize](draw_list.idx_buffer[vtx_n])
    }
    vtx_n += cast[usize](draw_cmd.vtx_offset)
    // Bounds: an index points at a vertex of the buffer, which the checks can't know
    if vtx_n >= draw_list.vtx_buffer.count {
        assert(false, "DebugNodeDrawList: an index past the vertex buffer")
        return ImDrawVert.{}
    }
    return draw_list.vtx_buffer[vtx_n]
}

// [DEBUG] Display mesh/aabb of a ImDrawCmd
/**
 * DebugNodeDrawCmdShowMeshAndBoundingBox: outline a draw command's triangles, and its clip rectangle and its vertices'
 * bounds, into a draw list, without anti-aliasing.
 *
 * @param out_draw_list Where the outlines go; it may be draw_list itself.
 * @param draw_list The draw list the command is from, read for its indices and vertices.
 * @param draw_cmd The command, one of draw_list's.
 * @param show_mesh Whether to outline each triangle, in yellow.
 * @param show_aabb Whether to outline the clip rectangle, in pink, and the vertices' bounds, in cyan. One of the two
 *     must be true.
 */
debug_node_draw_cmd_show_mesh_and_bounding_box :: fn(
    out_draw_list : ptr[mut ImDrawList],
    draw_list : ptr[ImDrawList],
    draw_cmd : ptr[ImDrawCmd],
    show_mesh : bool,
    show_aabb : bool
) {
    assert(show_mesh || show_aabb, "DebugNodeDrawCmdShowMeshAndBoundingBox: nothing to show")

    // Draw wire-frame version of all triangles
    clip_rect :: ImRect.{
        min = f32.[draw_cmd.clip_rect.x, draw_cmd.clip_rect.y],
        max = f32.[draw_cmd.clip_rect.z, draw_cmd.clip_rect.w],
    }
    vtxs_rect := ImRect.{min = f32.[FLT_MAX, FLT_MAX], max = f32.[-FLT_MAX, -FLT_MAX]}
    // Disable AA on triangle outlines is more readable for very large and thin triangles.
    draw_list_push_draw_flag(out_draw_list, ImDrawFlags_AALines, false)
    idx_n := draw_cmd.idx_offset
    idx_end :: draw_cmd.idx_offset + draw_cmd.elem_count
    loop {
        /*
         * We don't hold on those pointers past iterations as ->AddPolyline() may invalidate them if
         * out_draw_list==draw_list
         */
        triangle : ImVec2[3]
        for n in 0..<3 {
            triangle[n] = debug_draw_cmd_vertex(draw_list, draw_cmd, idx_n).pos
            rect_add(&vtxs_rect, triangle[n])
            idx_n += 1
        }
        if show_mesh {
            // In yellow: mesh triangles
            draw_list_add_polyline(out_draw_list, triangle[..], im_col32(255, 255, 0, 255), 1.0, ImDrawFlags_Closed)
        }
    }
    while idx_n < idx_end
    // Draw bounding boxes
    if show_aabb {
        // In pink: clipping rectangle submitted to GPU
        draw_list_add_rect(
            out_draw_list,
            im_trunc_vec2(clip_rect.min),
            im_trunc_vec2(clip_rect.max),
            im_col32(255, 0, 255, 255)
        )
        // In cyan: bounding box of triangles
        draw_list_add_rect(
            out_draw_list,
            im_trunc_vec2(vtxs_rect.min),
            im_trunc_vec2(vtxs_rect.max),
            im_col32(0, 255, 255, 255)
        )
    }
    draw_list_pop_draw_flag(out_draw_list)
}

// [DEBUG] Compute mask of inputs with the same codepoint.
/**
 * CalcFontGlyphSrcOverlapMask, upstream's static.
 *
 * @param codepoint The codepoint to look for in each of font's sources.
 * @return A bit for each source (bit n for font.sources[n]) that has a glyph for codepoint, when two or more do; 0
 *     otherwise.
 */
calc_font_glyph_src_overlap_mask :: fn(atlas : ptr[mut ImFontAtlas], font : ptr[mut ImFont], codepoint : u32) -> i32 {
    mask : i32 = 0
    count : i32 = 0
    for src, src_n in font.sources {
        loader :: im_font_atlas_get_source_loader(atlas, src)
        get_index :: loader.font_src_get_glyph_index_from_codepoint or_continue
        if get_index(atlas, src, codepoint) == 0 {
            continue
        }
        mask |= 1 << cast[u32](src_n)
        count += 1
    }
    return if count > 1 { mask } else { 0 }
}

/** A font's atlas, which upstream's debug nodes take as set (a font is always made by an atlas). The port's own. */
debug_node_font_owner_atlas :: fn(font : ptr[ImFont]) -> ptr[mut ImFontAtlas] {
    return font.owner_atlas or_else compute[ptr[mut ImFontAtlas]] {
            assert(false, "DebugNodeFont: a font without an atlas")
            intrinsics.trap()
        }
}

// [DEBUG] Display details for a single font, called by ShowStyleEditor().
/**
 * DebugNodeFont: a tree node of a font, with its preview line when g.debug_metrics_config.show_font_preview; open,
 * buttons to make it the default, remove it and discard its bakes, its sources, an overlap tool and its baked sizes'
 * glyphs.
 *
 * @param font The font, made by an atlas; "Set as default" keeps it as io.font_default, and "Remove" frees it.
 */
debug_node_font :: fn(g : ptr[mut ImGuiContext], font #escaping : ptr[mut ImFont]) {
    cfg :: &g.debug_metrics_config
    atlas :: debug_node_font_owner_atlas(font)
    opened :: tree_node_ptr(
        g,
        cast[rawptr](font),
        "Font: \"%\": % sources(s)",
        font_get_debug_name(font),
        font.sources.count
    )

    // Display preview text
    if !opened {
        indent(g)
    }
    indent(g)
    if cfg.show_font_preview {
        push_font(g, font, 0.0)
        text(g, "The quick brown fox jumps over the lazy dog")
        pop_font(g)
    }
    if !opened {
        unindent(g)
        unindent(g)
        return void
    }
    if small_button(g, "Set as default") {
        get_io(g).font_default = font
    }
    same_line(g)
    begin_disabled(g, atlas.fonts.count <= 1 || atlas.locked)
    if small_button(g, "Remove") {
        font_atlas_remove_font(atlas, font)
    }
    end_disabled(g)
    same_line(g)
    if small_button(g, "Clear bakes") {
        im_font_atlas_font_discard_bakes(atlas, font, 0)
    }
    same_line(g)
    if small_button(g, "Clear unused") {
        im_font_atlas_font_discard_bakes(atlas, font, 2)
    }

    /*
     * Display details
     * Upstream shows a "Font scale" DragFloat of ImFont::Scale here unless IMGUI_DISABLE_OBSOLETE_FUNCTIONS: the
     * field is obsolete, and not ported.
     */

    c_str : u8[5]
    _ = im_text_char_to_utf8(&c_str, font.fallback_char)
    text(g, "Fallback character: '%' (U+%{04X})", text_before_zero(c_str[..]), font.fallback_char)
    _ = im_text_char_to_utf8(&c_str, font.ellipsis_char)
    text(g, "Ellipsis character: '%' (U+%{04X})", text_before_zero(c_str[..]), font.ellipsis_char)

    for src, src_n in font.sources {
        if tree_node_ptr(
            g,
            cast[rawptr](src),
            "Input %: '%' [%], Oversample: %,%, PixelSnapH: %{d}, Offset: (%{.1},%{.1})",
            src_n,
            text_before_zero(src.name[..]),
            src.font_no,
            src.oversample_h,
            src.oversample_v,
            src.pixel_snap_h,
            src.glyph_offset.x,
            src.glyph_offset.y
        ) {
            loader :: im_font_atlas_get_source_loader(atlas, src)
            text(g, "Loader: '%'", if loader.name != "" { loader.name } else { "N/A" })

            /*
             * if (DragFloat("ExtraSizeScale", &src->ExtraSizeScale, 0.01f, 0.10f, 2.0f))
             *    ImFontAtlasFontRebuildOutput(atlas, font);
             * Upstream's IMGUI_ENABLE_FREETYPE block, under an imconfig.h option, is left out (README, What Isn't
             * Ported): the port has no FreeType loader.
             */
            tree_pop(g)
        }
    }
    if font.sources.count > 1 && tree_node(g, "Input Glyphs Overlap Detection Tool") {
        text_wrapped(
            g,
            "- First Input that contains the glyph is used.\n"
                + "- Use ImFontConfig::GlyphExcludeRanges[] to specify ranges to ignore glyph in given Input.\n"
                + "- Prefer using a small number of ranges as the list is scanned every time a new glyph is loaded,\n"
                + "  - e.g. GlyphExcludeRanges[] = { ICON_MIN_FA, ICON_MAX_FA, 0 };\n"
                + "- This tool doesn't cache results and is slow, don't keep it open!"
        )
        if begin_table(g, "table", 2) {
            c : u32 = 0
            loop {
                overlap_mask :: calc_font_glyph_src_overlap_mask(atlas, font, c)
                if overlap_mask != 0 {
                    c_end := c + 1
                    loop {
                        c_end += 1
                    }
                    while c_end < 0x10000 && calc_font_glyph_src_overlap_mask(atlas, font, c_end) == overlap_mask
                    if table_next_column(g)
                        && tree_node_ptr(
                            g,
                            cast[rawptr](cast[usize](c)),
                            "U+%{04X}-U+%{04X}: % codepoints in % inputs",
                            c,
                            c_end - 1,
                            c_end - c,
                            im_count_set_bits(cast[u32](overlap_mask))
                        ) {
                        utf8_buf : u8[5]
                        for n in c..<c_end {
                            _ = im_text_char_to_utf8(&utf8_buf, n)
                            bullet_text(g, "Codepoint U+%{04X} (%)", n, text_before_zero(utf8_buf[..]))
                        }
                        tree_pop(g)
                    }
                    _ = table_next_column(g)
                    for src_n in 0..<font.sources.count {
                        if (overlap_mask & (1 << cast[u32](src_n))) != 0 {
                            text(g, "% ", src_n)
                            same_line(g)
                        }
                    }
                    c = c_end - 1
                }
                c += 1
            }
            while c < 0x10000
            end_table(g)
        }
        tree_pop(g)
    }

    // Display all glyphs of the fonts in separate pages of 256 characters
    builder :: atlas.builder or_else compute[ptr[mut ImFontAtlasBuilder]] {
            assert(false, "DebugNodeFont: an atlas that isn't built")
            intrinsics.trap()
        }
    for baked_n in 0..<builder.baked_pool.size {
        baked :: stable_vector_at(&builder.baked_pool, baked_n)
        if baked.owner_font != font {
            continue
        }
        push_id_int(g, cast[i32](baked.baked_id))
        if tree_node_str(
            g,
            "Glyphs",
            "Baked at { %{.2}px, d.%{.2} }: % glyphs%{<}",
            baked.size,
            baked.rasterizer_density,
            baked.glyphs.count,
            if baked.last_used_frame < builder.frame_count - 1 { " *Unused*" } else { "" }
        ) {
            if small_button(g, "Load all") {
                for base in 0..=IM_UNICODE_CODEPOINT_MAX {
                    _ = font_baked_find_glyph(baked, cast[u32](base))
                }
            }

            surface_sqrt :: cast[i32](intrinsics.square_root(cast[f32](baked.metrics_total_surface)))
            text(
                g,
                "Ascent: %{.6}, Descent: %{.6}, Ascent-Descent: %{.6}",
                baked.ascent,
                baked.descent,
                baked.ascent - baked.descent
            )
            text(g, "Texture Area: about % px ~%x% px", baked.metrics_total_surface, surface_sqrt, surface_sqrt)
            for src, src_n in font.sources {
                oversample_h : i32 = 0
                oversample_v : i32 = 0
                im_font_atlas_build_get_oversample_factors(src, baked, &oversample_h, &oversample_v)
                bullet_text(
                    g,
                    "Input %: '%', Oversample: (%=>%,%=>%), PixelSnapH: %{d}, Offset: (%{.1},%{.1})",
                    src_n,
                    text_before_zero(src.name[..]),
                    src.oversample_h,
                    oversample_h,
                    src.oversample_v,
                    oversample_v,
                    src.pixel_snap_h,
                    src.glyph_offset.x,
                    src.glyph_offset.y
                )
            }

            debug_node_font_glyphs_for_src_mask(g, font, baked, ~0)
            tree_pop(g)
        }
        pop_id(g)
    }
    tree_pop(g)
    unindent(g)
}

/**
 * DebugNodeFontGlyphsForSrcMask: a tree node for each page of 256 codepoints with glyphs loaded, a 16x16 grid of them;
 * hovering a glyph shows its details in a tooltip.
 *
 * @param font The font baked is of, which draws the glyphs.
 * @param baked The baked size whose loaded glyphs are shown; none are loaded by this.
 * @param src_mask A bit for each source (bit n for font.sources[n]) whose glyphs are shown; ~0 for all.
 */
debug_node_font_glyphs_for_src_mask :: fn(
    g : ptr[mut ImGuiContext],
    font : ptr[mut ImFont],
    baked : ptr[mut ImFontBaked],
    src_mask : i32
) {
    draw_list :: get_window_draw_list(g)
    glyph_col :: get_color_u32(g, ImGuiCol.Text)
    cell_size :: baked.size * 1
    cell_spacing :: get_style(g).item_spacing.y
    base : u32 = 0
    loop {
        page :: base
        base += 256
        /*
         * Skip ahead if a large bunch of glyphs are not present in the font (test in chunks of 4k)
         * This is only a small optimization to reduce the number of iterations when IM_UNICODE_MAX_CODEPOINT
         * is large // (if ImWchar==ImWchar32 we will do at least about 272 queries here)
         */
        if (page & 8191) == 0 && font_is_glyph_range_unused(font, page, page + 8191) {
            base = page + 8192
            continue
        }

        count : i32 = 0
        for n in 0..<256 {
            match debug_node_font_find_loaded_glyph(baked, page + cast[u32](n)) {
                case Some(glyph) => {
                    if (src_mask & (1 << cast[u32](glyph.source_idx))) != 0 {
                        count += 1
                    }
                }
                case None => {}
            }
        }
        if count <= 0 {
            continue
        }
        if !tree_node_ptr(
            g,
            cast[rawptr](cast[usize](page)),
            "U+%{04X}..U+%{04X} (% %)",
            page,
            page + 255,
            count,
            if count > 1 { "glyphs" } else { "glyph" }
        ) {
            continue
        }

        // Draw a 16x16 grid of glyphs
        base_pos :: get_cursor_screen_pos(g)
        for n in 0..<256 {
            /*
             * We use ImFont::RenderChar as a shortcut because we don't have UTF-8 conversion functions
             * available here and thus cannot easily generate a zero-terminated UTF-8 encoded string.
             */
            cell_p1 :: f32.[
                base_pos.x + cast[f32](n % 16) * (cell_size + cell_spacing),
                base_pos.y + cast[f32](n / 16) * (cell_size + cell_spacing)
            ]
            cell_p2 :: f32.[cell_p1.x + cell_size, cell_p1.y + cell_size]
            glyph_opt :: debug_node_font_find_loaded_glyph(baked, page + cast[u32](n))
            draw_list_add_rect(
                draw_list,
                cell_p1,
                cell_p2,
                if glyph_opt is_some { im_col32(255, 255, 255, 100) } else { im_col32(255, 255, 255, 50) }
            )
            glyph :: glyph_opt or_continue
            if (src_mask & (1 << cast[u32](glyph.source_idx))) == 0 {
                continue
            }
            font_render_char(font, draw_list, cell_size, cell_p1, glyph_col, page + cast[u32](n))
            if is_mouse_hovering_rect(g, cell_p1, cell_p2) && begin_tooltip(g) {
                debug_node_font_glyph(g, font, glyph)
                end_tooltip(g)
            }
        }
        dummy(g, f32.[(cell_size + cell_spacing) * 16, (cell_size + cell_spacing) * 16])
        tree_pop(g)
    }
    while base <= IM_UNICODE_CODEPOINT_MAX
}

/**
 * Upstream's `baked->IsGlyphLoaded(c) ? baked->FindGlyph(c) : NULL`. The port's own.
 *
 * @return The glyph of c, if baked has loaded it; null otherwise (nothing is loaded).
 */
debug_node_font_find_loaded_glyph :: fn(baked : ptr[mut ImFontBaked], c : u32) -> ptr[mut ImFontGlyph]? {
    if !font_baked_is_glyph_loaded(baked, c) {
        return null
    }
    return font_baked_find_glyph(baked, c)
}

/**
 * DebugNodeFontGlyph: a glyph's codepoint, metrics, UVs, rectangle in the atlas and source, as text lines.
 *
 * @param font The font the glyph is of, made by an atlas.
 * @param glyph The glyph, only read.
 */
debug_node_font_glyph :: fn(g : ptr[mut ImGuiContext], font : ptr[mut ImFont], glyph : ptr[ImFontGlyph]) {
    text(g, "Codepoint: U+%{04X}", glyph.codepoint)
    separator(g)
    text(g, "Visible: %", glyph.visible)
    text(g, "AdvanceX: %{.1}", glyph.advance_x)
    text(g, "Pos: (%{.2},%{.2})->(%{.2},%{.2})", glyph.x0, glyph.y0, glyph.x1, glyph.y1)
    text(g, "UV: (%{.3},%{.3})->(%{.3},%{.3})", glyph.u0, glyph.v0, glyph.u1, glyph.v1)
    if glyph.pack_id >= 0 {
        r :: im_font_atlas_pack_get_rect(debug_node_font_owner_atlas(font), glyph.pack_id)
        text(g, "PackId: 0x%{X} (%x% rect at %,%)", glyph.pack_id, r.w, r.h, r.x, r.y)
    }
    text(g, "SourceIdx: %", glyph.source_idx)
}

// [DEBUG] Display contents of ImGuiStorage
/**
 * DebugNodeStorage: a tree node of a storage, each pair's key and value as an integer; hovering one locates the item of
 * that ID.
 *
 * @param storage The storage, only read.
 * @param label Shown first, and the tree node's ID.
 */
debug_node_storage :: fn(g : ptr[mut ImGuiContext], storage : ptr[mut ImGuiStorage], label : string) {
    if !tree_node_str(
        g,
        label,
        "%: % entries, % bytes",
        label,
        storage.data.count,
        storage.data.count * size_of(ImGuiStoragePair)
    ) {
        return void
    }
    for p in storage.data {
        // Important: we currently don't store a type, real value may not be integer.
        bullet_text(g, "Key 0x%{08X} Value { i: % }", p.key, p.val_i)
        debug_locate_item_on_hover(g, p.key)
    }
    tree_pop(g)
}

// [DEBUG] Display contents of ImGuiTabBar
/**
 * DebugNodeTabBar: a tree node of a tab bar with its first three tabs' names, greyed when it wasn't visible lately, its
 * rectangles outlined while hovered; open, a line for each tab with buttons queueing it to move left or right.
 *
 * @param tab_bar The tab bar; a reorder is queued on it by the buttons.
 * @param label Shown first, and the tree node's ID.
 */
debug_node_tab_bar :: fn(g : ptr[mut ImGuiContext], tab_bar : ptr[mut ImGuiTabBar], label : string) {
    // Standalone tab bars (not associated to docking/windows functionality) currently hold no discernible strings.
    buf_bytes : u8[256]
    buf := text_buffer.make(buf_bytes[..])
    is_active :: tab_bar.prev_frame_visible >= get_frame_count(g) - 2
    text_buffer.append_format(
        &buf,
        "% 0x%{08X} (% tabs)%{<}  {",
        label,
        tab_bar.id,
        tab_bar.tabs.count,
        if is_active { "" } else { " *Inactive*" }
    )
    for tab_n in 0..<min(tab_bar.tabs.count, 3) {
        // Bounds: the loop's calls don't change the count, but may, as the checks see it
        if tab_n >= tab_bar.tabs.count {
            break
        }
        tab :: &tab_bar.tabs[tab_n]
        text_buffer.append_format(
            &buf,
            "%{<}'%'",
            if tab_n > 0 { ", " } else { "" },
            tab_bar_get_tab_name(tab_bar, tab)
        )
    }
    text_buffer.append(&buf, if tab_bar.tabs.count > 3 { " ... }" } else { " } " })
    if !is_active {
        push_style_color(g, ImGuiCol.Text, get_style_color_vec4(g, ImGuiCol.TextDisabled))
    }
    open :: tree_node_str(g, label, "%", text_buffer.as_string(&buf))
    if !is_active {
        pop_style_color(g)
    }
    if is_active && is_item_hovered(g) {
        match tab_bar.window {
            case Some(window) => {
                draw_list :: get_foreground_draw_list_window(g, window)
                draw_list_add_rect(draw_list, tab_bar.bar_rect.min, tab_bar.bar_rect.max, im_col32(255, 255, 0, 255))
                draw_list_add_line_v(
                    draw_list,
                    tab_bar.scrolling_rect_min_x,
                    tab_bar.bar_rect.min.y,
                    tab_bar.bar_rect.max.y,
                    im_col32(0, 255, 0, 255)
                )
                draw_list_add_line_v(
                    draw_list,
                    tab_bar.scrolling_rect_max_x,
                    tab_bar.bar_rect.min.y,
                    tab_bar.bar_rect.max.y,
                    im_col32(0, 255, 0, 255)
                )
            }
            case None => {}
        }
    }
    if open {
        for tab_n in 0..<tab_bar.tabs.count {
            // Bounds: a reorder is only queued, so the count doesn't change, but may, as the checks see it
            if tab_n >= tab_bar.tabs.count {
                break
            }
            tab :: &tab_bar.tabs[tab_n]
            push_id_ptr(g, cast[rawptr](tab))
            if small_button(g, "<") {
                tab_bar_queue_reorder(tab_bar, tab, -1)
            }
            same_line(g, 0, 2)
            if small_button(g, ">") {
                tab_bar_queue_reorder(tab_bar, tab, +1)
            }
            same_line(g)
            text(
                g,
                "%{02}% Tab 0x%{08X} '%' Offset: %{.2}, Width: %{.2}/%{.2}",
                tab_n,
                if tab.id == tab_bar.selected_tab_id { "*" } else { " " },
                tab.id,
                tab_bar_get_tab_name(tab_bar, tab),
                tab.offset,
                tab.width,
                tab.content_width
            )
            pop_id(g)
        }
        tree_pop(g)
    }
}

/**
 * DebugNodeViewport: a tree node of a viewport, open the first time; hovering it highlights the viewport (through
 * g.debug_metrics_config). Open, its geometry, flags and draw lists, and for a viewport other than the main one a
 * "Reset Pos" button moving it (and its window) to (200, 200).
 *
 * @param viewport The viewport.
 */
debug_node_viewport :: fn(g : ptr[mut ImGuiContext], viewport : ptr[mut ImGuiViewportP]) {
    set_next_item_open(g, true, ImGuiCond.Once)
    open :: tree_node_ptr(
        g,
        cast[rawptr](cast[usize](viewport.id)),
        "Viewport #%, ID: 0x%{08X}, Parent: 0x%{08X}, Window: \"%\"",
        viewport.idx,
        viewport.id,
        viewport.parent_viewport_id,
        match viewport.window {
            case Some(it) => window_name(it)
            case None => "N/A"
        }
    )
    if is_item_hovered(g) {
        g.debug_metrics_config.highlight_viewport_id = viewport.id
    }
    if open {
        flags :: viewport.flags
        bullet_text(
            g,
            "Main Pos: (%{.0},%{.0}), Size: (%{.0},%{.0})\nFrameBufferScale: (%{.2},%{.2})\n"
                + "WorkArea Inset Left: %{.0} Top: %{.0}, Right: %{.0}, Bottom: %{.0}\n"
                + "Monitor: %, DpiScale: %{.0}%%",
            viewport.pos.x,
            viewport.pos.y,
            viewport.size.x,
            viewport.size.y,
            viewport.framebuffer_scale.x,
            viewport.framebuffer_scale.y,
            viewport.work_inset_min.x,
            viewport.work_inset_min.y,
            viewport.work_inset_max.x,
            viewport.work_inset_max.y,
            viewport.platform_monitor,
            viewport.dpi_scale * 100.0
        )
        if viewport.idx > 0 {
            same_line(g)
            if small_button(g, "Reset Pos") {
                viewport.pos = f32.[200, 200]
                viewport_p_update_work_rect(viewport)
                match viewport.window {
                    case Some(window) => window.pos = viewport.pos
                    case None => {}
                }
            }
        }
        bullet_text(
            g,
            "Flags: 0x%{04X} =%{<}%{<}%{<}%{<}%{<}%{<}%{<}%{<}%{<}%{<}%{<}%{<}%",
            viewport.flags,
            /*
             * (flags & ImGuiViewportFlags_IsPlatformWindow) ? " IsPlatformWindow" : "", // Omitting because it is the
             * standard
             */
            if (flags & ImGuiViewportFlags_IsPlatformMonitor) != 0 { " IsPlatformMonitor" } else { "" },
            if (flags & ImGuiViewportFlags_IsMinimized) != 0 { " IsMinimized" } else { "" },
            if (flags & ImGuiViewportFlags_IsFocused) != 0 { " IsFocused" } else { "" },
            if (flags & ImGuiViewportFlags_OwnedByApp) != 0 { " OwnedByApp" } else { "" },
            if (flags & ImGuiViewportFlags_NoDecoration) != 0 { " NoDecoration" } else { "" },
            if (flags & ImGuiViewportFlags_NoTaskBarIcon) != 0 { " NoTaskBarIcon" } else { "" },
            if (flags & ImGuiViewportFlags_NoFocusOnAppearing) != 0 { " NoFocusOnAppearing" } else { "" },
            if (flags & ImGuiViewportFlags_NoFocusOnClick) != 0 { " NoFocusOnClick" } else { "" },
            if (flags & ImGuiViewportFlags_NoInputs) != 0 { " NoInputs" } else { "" },
            if (flags & ImGuiViewportFlags_NoRendererClear) != 0 { " NoRendererClear" } else { "" },
            if (flags & ImGuiViewportFlags_NoAutoMerge) != 0 { " NoAutoMerge" } else { "" },
            if (flags & ImGuiViewportFlags_TopMost) != 0 { " TopMost" } else { "" },
            if (flags & ImGuiViewportFlags_CanHostOtherWindows) != 0 { " CanHostOtherWindows" } else { "" }
        )
        for draw_list in viewport.draw_data_p.cmd_lists {
            debug_node_draw_list(g, null, viewport, draw_list, "DrawList")
        }
        tree_pop(g)
    }
}

/**
 * DebugNodePlatformMonitor: a bullet of a monitor's DPI and its main and work rectangles.
 *
 * @param monitor The monitor, only read.
 * @param label Shown first.
 * @param idx Shown after label, the monitor's index.
 */
debug_node_platform_monitor :: fn(
    g : ptr[mut ImGuiContext],
    monitor : ptr[mut ImGuiPlatformMonitor],
    label : string,
    idx : i32
) {
    bullet_text(
        g,
        "% %: DPI %{.0}%%\n MainMin (%{.0},%{.0}), MainMax (%{.0},%{.0}), MainSize (%{.0},%{.0})\n"
            + " WorkMin (%{.0},%{.0}), WorkMax (%{.0},%{.0}), WorkSize (%{.0},%{.0})",
        label,
        idx,
        monitor.dpi_scale * 100.0,
        monitor.main_pos.x,
        monitor.main_pos.y,
        monitor.main_pos.x + monitor.main_size.x,
        monitor.main_pos.y + monitor.main_size.y,
        monitor.main_size.x,
        monitor.main_size.y,
        monitor.work_pos.x,
        monitor.work_pos.y,
        monitor.work_pos.x + monitor.work_size.x,
        monitor.work_pos.y + monitor.work_size.y,
        monitor.work_size.x,
        monitor.work_size.y
    )
}

/**
 * DebugNodeWindow: a tree node of a window, greyed when inactive, outlined while hovered; open, its draw list, state,
 * dock node, related windows, columns and storage, each a node of its own.
 *
 * @param window_arg The window to show; null shows "label: NULL".
 * @param label Shown before the window's name, and the tree node's ID.
 */
debug_node_window :: fn(g : ptr[mut ImGuiContext], window_arg : ptr[mut ImGuiWindow]?, label : string) {
    window :: window_arg or_else compute[ptr[mut ImGuiWindow]] {
            bullet_text(g, "%: NULL", label)
            return void
        }

    is_active :: window.was_active
    tree_node_flags :: if window == g.nav_window { ImGuiTreeNodeFlags_Selected } else { ImGuiTreeNodeFlags_None }
    if !is_active {
        push_style_color(g, ImGuiCol.Text, get_style_color_vec4(g, ImGuiCol.TextDisabled))
    }
    open :: tree_node_ex_str(
        g,
        label,
        tree_node_flags,
        "% '%'%",
        label,
        window_name(window),
        if is_active { "" } else { " *Inactive*" }
    )
    if !is_active {
        pop_style_color(g)
    }
    if is_item_hovered(g) && is_active {
        draw_list_add_rect(
            get_foreground_draw_list_window(g, window),
            window.pos,
            window.pos + window.size,
            im_col32(255, 255, 0, 255)
        )
    }
    if !open {
        return void
    }

    if window.memory_compacted {
        text_disabled(g, "Note: some memory buffers have been compacted/freed.")
    }

    if g.io.config_debug_is_debugger_present && debug_break_button(g, "**DebugBreak**", "in Begin()") {
        g.debug_break_in_window = window.id
    }

    flags :: window.flags
    debug_node_draw_list(g, window, window.viewport, window.draw_list, "DrawList")
    bullet_text(
        g,
        "Pos: (%{.1},%{.1}), Size: (%{.1},%{.1}), ContentSize (%{.1},%{.1}) Ideal (%{.1},%{.1})",
        window.pos.x,
        window.pos.y,
        window.size.x,
        window.size.y,
        window.content_size.x,
        window.content_size.y,
        window.content_size_ideal.x,
        window.content_size_ideal.y
    )
    bullet_text(
        g,
        "Flags: 0x%{08X} (%{<}%{<}%{<}%{<}%{<}%{<}%{<}%{<}%..)",
        flags,
        if (flags & ImGuiWindowFlags_ChildWindow) != 0 { "Child " } else { "" },
        if (flags & ImGuiWindowFlags_Tooltip) != 0 { "Tooltip " } else { "" },
        if (flags & ImGuiWindowFlags_Popup) != 0 { "Popup " } else { "" },
        if (flags & ImGuiWindowFlags_Modal) != 0 { "Modal " } else { "" },
        if (flags & ImGuiWindowFlags_ChildMenu) != 0 { "ChildMenu " } else { "" },
        if (flags & ImGuiWindowFlags_NoSavedSettings) != 0 { "NoSavedSettings " } else { "" },
        if (flags & ImGuiWindowFlags_NoMouseInputs) != 0 { "NoMouseInputs" } else { "" },
        if (flags & ImGuiWindowFlags_NoNavInputs) != 0 { "NoNavInputs" } else { "" },
        if (flags & ImGuiWindowFlags_AlwaysAutoResize) != 0 { "AlwaysAutoResize" } else { "" }
    )
    if (flags & ImGuiWindowFlags_ChildWindow) != 0 {
        bullet_text(
            g,
            "ChildFlags: 0x%{08X} (%{<}%{<}%{<}%..)",
            window.child_flags,
            if (window.child_flags & ImGuiChildFlags_Borders) != 0 { "Borders " } else { "" },
            if (window.child_flags & ImGuiChildFlags_ResizeX) != 0 { "ResizeX " } else { "" },
            if (window.child_flags & ImGuiChildFlags_ResizeY) != 0 { "ResizeY " } else { "" },
            if (window.child_flags & ImGuiChildFlags_NavFlattened) != 0 { "NavFlattened " } else { "" }
        )
    }
    bullet_text(g, "WindowClassId: 0x%{08X}", window.window_class.class_id)
    bullet_text(
        g,
        "Scroll: (%{.2}/%{.2},%{.2}/%{.2}) Scrollbar:%{<}%",
        window.scroll.x,
        window.scroll_max.x,
        window.scroll.y,
        window.scroll_max.y,
        if window.scrollbar_x { "X" } else { "" },
        if window.scrollbar_y { "Y" } else { "" }
    )
    bullet_text(
        g,
        "Active: %{d}/%{d}, WriteAccessed: %{d}, BeginOrderWithinContext: %",
        window.active,
        window.was_active,
        window.write_accessed,
        if window.active || window.was_active { cast[i32](window.begin_order_within_context) } else { -1 }
    )
    bullet_text(
        g,
        "Appearing: %{d}, Hidden: %{d} (CanSkip % Cannot %), SkipItems: %{d}",
        window.appearing,
        window.hidden,
        window.hidden_frames_can_skip_items,
        window.hidden_frames_cannot_skip_items,
        window.skip_items
    )
    for layer in 0..<ImGuiNavLayer_COUNT {
        r :: window.nav_rect_rel[layer]
        if r.min.x >= r.max.x && r.min.y >= r.max.y {
            bullet_text(g, "NavLastIds[%]: 0x%{08X}", layer, window.nav_last_ids[layer])
        }
        else {
            bullet_text(
                g,
                "NavLastIds[%]: 0x%{08X} at +(%{.1},%{.1})(%{.1},%{.1})",
                layer,
                window.nav_last_ids[layer],
                r.min.x,
                r.min.y,
                r.max.x,
                r.max.y
            )
        }
        debug_locate_item_on_hover(g, window.nav_last_ids[layer])
    }
    for layer in 0..<ImGuiNavLayer_COUNT {
        pr :: window.nav_preferred_scoring_pos_rel[layer]
        // Display as 99999.0f so it looks neater.
        bullet_text(
            g,
            "NavPreferredScoringPosRel[%] = (%{.1},%{.1})",
            layer,
            if pr.x == FLT_MAX { -99999.0 } else { pr.x },
            if pr.y == FLT_MAX { -99999.0 } else { pr.y }
        )
    }
    bullet_text(
        g,
        "NavLayersActiveMask: %{X}, NavLastChildNavWindow: %",
        window.dc.nav_layers_active_mask,
        match window.nav_last_child_nav_window {
            case Some(it) => window_name(it)
            case None => "NULL"
        }
    )

    bullet_text(
        g,
        "Viewport: %{d}%, ViewportId: 0x%{08X}, ViewportPos: (%{.1},%{.1})",
        match window.viewport {
            case Some(it) => it.idx
            case None => -1
        },
        if window.viewport_owned { " (Owned)" } else { "" },
        window.viewport_id,
        window.viewport_pos.x,
        window.viewport_pos.y
    )
    bullet_text(g, "ViewportMonitor: %", match window.viewport {
        case Some(it) => cast[i32](it.platform_monitor)
        case None => -1
    })
    bullet_text(
        g,
        "DockId: 0x%{04X}, DockOrder: %, Act: %{d}, Vis: %{d}",
        window.dock_id,
        window.dock_order,
        window.dock_is_active,
        window.dock_tab_is_visible
    )
    match window.dock_node_as_host {
        case Some(node) => debug_node_dock_node(g, node, "DockNodeAsHost")
        case None => {
            match window.dock_node {
                case Some(node) => debug_node_dock_node(g, node, "DockNode")
                case None => {}
            }
        }
    }

    if window.root_window != window {
        debug_node_window(g, window.root_window, "RootWindow")
    }
    if window.root_window_dock_tree != window.root_window {
        debug_node_window(g, window.root_window_dock_tree, "RootWindowDockTree")
    }
    if window.parent_window != null {
        debug_node_window(g, window.parent_window, "ParentWindow")
    }
    if window.parent_window_for_focus_route != null {
        debug_node_window(g, window.parent_window_for_focus_route, "ParentWindowForFocusRoute")
    }
    if window.dc.child_windows.count > 0 {
        debug_node_windows_list(g, &window.dc.child_windows, "ChildWindows")
    }
    if window.columns_storage.count > 0
        && tree_node_str(g, "Columns", "Columns sets (%)", window.columns_storage.count) {
        for columns_n in 0..<window.columns_storage.count {
            // Bounds: showing columns doesn't change the window's, but may, as the checks see it
            if columns_n >= window.columns_storage.count {
                break
            }
            debug_node_columns(g, &window.columns_storage[columns_n])
        }
        tree_pop(g)
    }
    debug_node_storage(g, &window.state_storage, "Storage")
    tree_pop(g)
}

/**
 * DebugNodeWindowSettings: a bullet of a window's saved settings, disabled when they're to be deleted.
 *
 * @param settings The settings, only read.
 */
debug_node_window_settings :: fn(g : ptr[mut ImGuiContext], settings : ptr[mut ImGuiWindowSettings]) {
    if settings.want_delete {
        begin_disabled(g)
    }
    bullet_text(
        g,
        "0x%{08X} \"%\" Pos (%,%) Size (%,%) Collapsed=%{d}",
        settings.id,
        window_settings_get_name(settings),
        settings.pos[0],
        settings.pos[1],
        settings.size[0],
        settings.size[1],
        settings.collapsed
    )
    if settings.want_delete {
        end_disabled(g)
    }
}

/**
 * DebugNodeWindowsList: a tree node of a list of windows, each a node of its own, front (the list's end) to back.
 *
 * @param windows The list, only read.
 * @param label Shown with the count, and the tree node's ID.
 */
debug_node_windows_list :: fn(g : ptr[mut ImGuiContext], windows : ptr[mut ptr[mut ImGuiWindow][..]], label : string) {
    if !tree_node_str(g, label, "% (%)", label, windows.count) {
        return void
    }
    // Iterate front to back
    for i in 0..<windows.count #reverse {
        // Bounds: showing a window doesn't change the list, but may, as the checks see it
        if i >= windows.count {
            continue
        }
        window :: windows[i]
        push_id_ptr(g, cast[rawptr](window))
        debug_node_window(g, window, "Window")
        pop_id(g)
    }
    tree_pop(g)
}

// FIXME-OPT: This is technically suboptimal, but it is simpler this way.
/**
 * DebugNodeWindowsListByBeginStackParent: a node for each window whose parent in the begin stack is the one given, in
 * begin order, each followed by its own children's, indented.
 *
 * @param windows Upstream's `windows` and `windows_size`, as one view.
 * @param parent_in_begin_stack The parent whose children to list; null lists the windows begun at the top level.
 */
debug_node_windows_list_by_begin_stack_parent :: fn(
    g : ptr[mut ImGuiContext],
    windows : ptr[mut ImGuiWindow][],
    parent_in_begin_stack : ptr[mut ImGuiWindow]?
) {
    for i in 0..<windows.count {
        window :: windows[i]
        if window.parent_window_in_begin_stack != parent_in_begin_stack {
            continue
        }
        buf_bytes : u8[20]
        buf := text_buffer.make(buf_bytes[..])
        text_buffer.append_format(&buf, "[%{04}] Window", window.begin_order_within_context)
        // BulletText("[%04d] Window '%s'", window->BeginOrderWithinContext, window->Name);
        debug_node_window(g, window, text_buffer.as_string(&buf))
        tree_push(g, text_buffer.as_string(&buf))
        debug_node_windows_list_by_begin_stack_parent(g, windows[i + 1..<windows.count], window)
        tree_pop(g)
    }
}
