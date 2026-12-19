package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DOCKING, its part Docking: Settings. The section's constant, IMGUI_DOCKING_PORTED, is in
 * imgui_docking.hsc.
 */

// Docking: Settings

/*
 * - DockSettingsRenameNodeReferences()
 * - DockSettingsRemoveNodeReferences()
 * - DockSettingsFindNodeSettings()
 * - DockSettingsHandler_ApplyAll()
 * - DockSettingsHandler_ReadOpen()
 * - DockSettingsHandler_ReadLine()
 * - DockSettingsHandler_DockNodeToSettings()
 * - DockSettingsHandler_WriteAll()
 */

/**
 * DockSettingsRenameNodeReferences: a node's ID replaced by another in the dock IDs of windows not in a node yet, and
 * of window settings.
 */
dock_settings_rename_node_references :: fn(g : ptr[mut ImGuiContext], old_node_id : ImGuiID, new_node_id : ImGuiID) {
    imgui_debug_log_docking(
        g,
        "[docking] DockSettingsRenameNodeReferences: from 0x%{08X} -> to 0x%{08X}\n",
        old_node_id,
        new_node_id
    )
    for window in g.windows {
        if window.dock_id == old_node_id && window.dock_node == null {
            window.dock_id = new_node_id
        }
    }
    // FIXME-OPT: We could remove this loop by storing the index in the map
    settings_it := chunk_stream_begin(&g.settings_windows)
    loop {
        settings :: settings_it or_break
        settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
        if settings.dock_id == old_node_id {
            settings.dock_id = new_node_id
        }
    }
}

/**
 * DockSettingsRemoveNodeReferences: Remove references stored in ImGuiWindowSettings to the given ImGuiDockNodeSettings
 * (their dock IDs cleared and dock orders reset to -1).
 */
dock_settings_remove_node_references :: fn(g : ptr[mut ImGuiContext], node_ids : ImGuiID[]) {
    found : usize = 0
    // FIXME-OPT: We could remove this loop by storing the index in the map
    settings_it := chunk_stream_begin(&g.settings_windows)
    loop {
        settings :: settings_it or_break
        settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
        for node_id in node_ids {
            if settings.dock_id == node_id {
                settings.dock_id = 0
                settings.dock_order = -1
                found += 1
                if found < node_ids.count {
                    break
                }
                return void
            }
        }
    }
}

/** DockSettingsFindNodeSettings: the node settings with an ID; null when there are none. */
dock_settings_find_node_settings :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiDockNodeSettings]? {
    // FIXME-OPT
    dc :: &g.dock_context
    for &settings in dc.nodes_settings {
        if settings.id == id {
            return settings
        }
    }
    return null
}

/** DockSettingsHandler_ClearAll: Clear settings data, and every node (their windows undocked). */
dock_settings_handler_clear_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    dc :: &g.dock_context
    runtime.array_resize(&dc.nodes_settings, 0)
    dock_context_clear_nodes(g, 0, true)
}

/**
 * DockSettingsHandler_ApplyAll: Recreate nodes based on settings data, the unused settings pruned first at boot (with
 * no windows yet).
 */
dock_settings_handler_apply_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    // Prune settings at boot time only
    dc :: &g.dock_context
    if g.windows.count == 0 {
        dock_context_prune_unused_settings_nodes(g)
    }
    dock_context_build_nodes_from_settings(g, dc.nodes_settings[..])
    dock_context_build_add_windows_to_nodes(g, 0)
}

/** DockSettingsHandler_ReadOpen: an entry for "[Docking][Data]"; null (skipped) for any other name. */
dock_settings_handler_read_open :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    name : string
) -> rawptr {
    if name != "Data" {
        return null
    }
    return cast[rawptr](cast[usize](1))
}

/**
 * What upstream's sscanf does for a field of a dock node's line: blanks (when the field starts with a space, as the
 * format's does), the field's text, then an integer as settings_scan_integer reads it. The port's own.
 *
 * @param line The rest of the line.
 * @param field The field's text, as " Parent=0x"; a leading space stands for any blanks, none included.
 * @param base The integer's base: 10, 16, or 0 for scanf's "%i".
 * @param out Set to the integer when it's read.
 * @return How many bytes of line the field took; 0 when it wasn't read.
 */
dock_settings_scan_field :: fn(line : string, field : string, base : u64, out : ptr[mut i64]) -> usize {
    text := line
    literal := field
    if literal.count > 0 && literal[0] == ' ' {
        text = im_str_skip_blank(text)
        literal = literal[1..]
    }
    if text.count < literal.count || text[0..<literal.count] != literal {
        return 0
    }
    read :: settings_scan_integer(text[literal.count..], base, out)
    if read == 0 {
        return 0
    }
    return min(line.count - text.count + literal.count + read, line.count)
}

/**
 * What upstream's sscanf does for a field of two integers, as " Pos=%i,%i". The port's own.
 *
 * @return How many bytes of line the field took; 0 when it wasn't read whole.
 */
dock_settings_scan_pair :: fn(line : string, field : string, out_x : ptr[mut i64], out_y : ptr[mut i64]) -> usize {
    read_x :: dock_settings_scan_field(line, field, 0, out_x)
    if read_x == 0 {
        return 0
    }
    read_y :: dock_settings_scan_field(line[read_x..], ",", 0, out_y)
    if read_y == 0 {
        return 0
    }
    return min(read_x + read_y, line.count)
}

/**
 * A boolean field of a dock node's line, as " NoResize=%d": its flag added when it's read and isn't 0. The port's own.
 *
 * @return How many bytes of line the field took; 0 when it wasn't read.
 */
dock_settings_scan_flag :: fn(
    line : string,
    field : string,
    flag : ImGuiDockNodeFlags,
    flags : ptr[mut ImGuiDockNodeFlags]
) -> usize {
    x : i64 = 0
    read :: dock_settings_scan_field(line, field, 10, &x)
    if read != 0 && x != 0 {
        flags^ |= flag
    }
    return read
}

/**
 * DockSettingsHandler_ReadLine: a "DockNode" or "DockSpace" line read into a node's settings, added to
 * g.dock_context.nodes_settings; nothing for other lines, or ones missing a field a node needs.
 */
dock_settings_handler_read_line :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    a2 : rawptr,
    line_arg : string
) {
    x : i64 = 0
    y : i64 = 0

    /*
     * Parsing, e.g.
     * " DockNode   ID=0x00000001 Pos=383,193 Size=201,322 Split=Y,0.506 "
     * "   DockNode ID=0x00000002 Parent=0x00000001 "
     * Important: this code currently expects fields in a fixed order.
     */
    node := ImGuiDockNodeSettings.{}
    line := im_str_skip_blank(line_arg)
    if line.count >= 8 && line[0..<8] == "DockNode" {
        line = im_str_skip_blank(line[8..])
    }
    else if line.count >= 9 && line[0..<9] == "DockSpace" {
        line = im_str_skip_blank(line[9..])
        node.flags |= ImGuiDockNodeFlags_DockSpace
    }
    else {
        return void
    }
    /*
     * Hemera: upstream reads the IDs with "%08X", at most 8 digits; these read every digit and keep the low 32 bits,
     * the same for any .ini written here
     */
    read_1 :: dock_settings_scan_field(line, "ID=0x", 16, &x)
    if read_1 != 0 {
        line = line[read_1..]
        node.id = cast[u32](x)
    }
    else {
        return void
    }
    read_2 :: dock_settings_scan_field(line, " Parent=0x", 16, &x)
    if read_2 != 0 {
        line = line[read_2..]
        node.parent_node_id = cast[u32](x)
        if node.parent_node_id == 0 {
            return void
        }
    }
    read_3 :: dock_settings_scan_field(line, " Window=0x", 16, &x)
    if read_3 != 0 {
        line = line[read_3..]
        node.parent_window_id = cast[u32](x)
        if node.parent_window_id == 0 {
            return void
        }
    }
    if node.parent_node_id == 0 {
        read_4 :: dock_settings_scan_pair(line, " Pos=", &x, &y)
        if read_4 != 0 {
            line = line[read_4..]
            node.pos = i16.[cast[i16](x), cast[i16](y)]
        }
        else {
            return void
        }
        read_5 :: dock_settings_scan_pair(line, " Size=", &x, &y)
        if read_5 != 0 {
            line = line[read_5..]
            node.size = i16.[cast[i16](x), cast[i16](y)]
        }
        else {
            return void
        }
    }
    else {
        read_6 :: dock_settings_scan_pair(line, " SizeRef=", &x, &y)
        if read_6 != 0 {
            line = line[read_6..]
            node.size_ref = i16.[cast[i16](x), cast[i16](y)]
        }
    }
    // " Split=%c": one character, whatever it is
    split_rest :: im_str_skip_blank(line)
    if split_rest.count > 6 && split_rest[0..<6] == "Split=" {
        c :: split_rest[6]
        line = split_rest[7..]
        if c == 'X' {
            node.split_axis = dock_settings_of_axis(.X)
        }
        else if c == 'Y' {
            node.split_axis = dock_settings_of_axis(.Y)
        }
    }
    line = line[dock_settings_scan_flag(line, " NoResize=", ImGuiDockNodeFlags_NoResize, &node.flags)..]
    line = line[dock_settings_scan_flag(line, " CentralNode=", ImGuiDockNodeFlags_CentralNode, &node.flags)..]
    line = line[dock_settings_scan_flag(line, " NoTabBar=", ImGuiDockNodeFlags_NoTabBar, &node.flags)..]
    line = line[dock_settings_scan_flag(line, " HiddenTabBar=", ImGuiDockNodeFlags_HiddenTabBar, &node.flags)..]
    line = line[dock_settings_scan_flag(
        line,
        " NoWindowMenuButton=",
        ImGuiDockNodeFlags_NoWindowMenuButton,
        &node.flags
    )..]
    line = line[dock_settings_scan_flag(line, " NoCloseButton=", ImGuiDockNodeFlags_NoCloseButton, &node.flags)..]
    read_7 :: dock_settings_scan_field(line, " Selected=0x", 16, &x)
    if read_7 != 0 {
        line = line[read_7..]
        node.selected_tab_id = cast[u32](x)
    }
    if node.parent_node_id != 0 {
        match dock_settings_find_node_settings(g, node.parent_node_id) {
            case Some(parent_settings) => node.depth = parent_settings.depth + 1
            case None => {}
        }
    }
    array_add(&g.dock_context.nodes_settings, node)
}

/** DockSettingsHandler_DockNodeToSettings: a node's settings, then its children's, added to dc.nodes_settings. */
dock_settings_handler_dock_node_to_settings :: fn(
    dc : ptr[mut ImGuiDockContext],
    node : ptr[mut ImGuiDockNode],
    depth : i32
) {
    node_settings := ImGuiDockNodeSettings.{}
    assert(depth < 256, "DockSettingsHandler_DockNodeToSettings: a tree deeper than its settings keep")
    node_settings.id = node.id
    match node.parent_node {
        case Some(it) => node_settings.parent_node_id = it.id
        case None => {}
    }
    match node.host_window {
        case Some(host_window) => {
            match host_window.parent_window {
                case Some(parent_window) => {
                    if dock_node_is_dock_space(node) {
                        node_settings.parent_window_id = parent_window.id
                    }
                }
                case None => {}
            }
        }
        case None => {}
    }
    node_settings.selected_tab_id = node.selected_tab_id
    node_settings.split_axis = dock_settings_of_axis(
        if dock_node_is_split_node(node) { node.split_axis } else { .None }
    )
    node_settings.depth = cast[u8](depth)
    node_settings.flags = node.local_flags & ImGuiDockNodeFlags_SavedFlagsMask_
    node_settings.pos = vec2ih_of(node.pos)
    node_settings.size = vec2ih_of(node.size)
    node_settings.size_ref = vec2ih_of(node.size_ref)
    array_add(&dc.nodes_settings, node_settings)
    match node.child_nodes[0] {
        case Some(it) => dock_settings_handler_dock_node_to_settings(dc, it, depth + 1)
        case None => {}
    }
    match node.child_nodes[1] {
        case Some(it) => dock_settings_handler_dock_node_to_settings(dc, it, depth + 1)
        case None => {}
    }
}

/** Spaces appended to a text buffer, for upstream's "%*s" with "". The port's own. */
dock_settings_append_spaces :: fn(buf : ptr[mut ImGuiTextBuffer], count : i32) {
    for space_n in 0..<max(count, 0) {
        text_buffer_append(buf, " ")
    }
}

/**
 * DockSettingsHandler_WriteAll: the "[Docking][Data]" section written, a line per node, gathered from the nodes into
 * g.dock_context.nodes_settings first; nothing when docking isn't enabled.
 */
dock_settings_handler_write_all :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    dc :: &g.dock_context
    if (g.io.config_flags & ImGuiConfigFlags_DockingEnable) == 0 {
        return void
    }

    /*
     * Gather settings data
     * (unlike our windows settings, because nodes are always built we can do a full rewrite of the SettingsNode
     * buffer)
     */
    runtime.array_resize(&dc.nodes_settings, 0)
    for n in 0..<dc.nodes.data.count {
        node :: dock_context_node_at(g, n) or_continue
        if dock_node_is_root_node(node) {
            dock_settings_handler_dock_node_to_settings(dc, node, 0)
        }
    }

    max_depth : i32 = 0
    for node_settings in dc.nodes_settings {
        max_depth = max(cast[i32](node_settings.depth), max_depth)
    }

    // Write to text buffer
    text_buffer_appendf(buf, "[%][Data]\n", handler.type_name)
    for node_n in 0..<dc.nodes_settings.count {
        // Bounds: writing to the text buffer doesn't change the settings, but the checks forget their count across it
        if node_n >= dc.nodes_settings.count {
            break
        }
        line_start_pos :: text_buffer_size(buf)
        node_settings :: &dc.nodes_settings[node_n]
        depth :: cast[i32](node_settings.depth)
        // Text align nodes to facilitate looking at .ini file
        dock_settings_append_spaces(buf, depth * 2)
        text_buffer_append(
            buf,
            if (node_settings.flags & ImGuiDockNodeFlags_DockSpace) != 0 { "DockSpace" } else { "DockNode " }
        )
        dock_settings_append_spaces(buf, (max_depth - depth) * 2)
        text_buffer_appendf(buf, " ID=0x%{08X}", node_settings.id)
        if node_settings.parent_node_id != 0 {
            text_buffer_appendf(
                buf,
                " Parent=0x%{08X} SizeRef=%,%",
                node_settings.parent_node_id,
                node_settings.size_ref.x,
                node_settings.size_ref.y
            )
        }
        else {
            if node_settings.parent_window_id != 0 {
                text_buffer_appendf(buf, " Window=0x%{08X}", node_settings.parent_window_id)
            }
            text_buffer_appendf(
                buf,
                " Pos=%,% Size=%,%",
                node_settings.pos.x,
                node_settings.pos.y,
                node_settings.size.x,
                node_settings.size.y
            )
        }
        split_axis :: dock_axis_of_settings(node_settings.split_axis)
        if split_axis != .None {
            text_buffer_append(buf, if split_axis == .X { " Split=X" } else { " Split=Y" })
        }
        if (node_settings.flags & ImGuiDockNodeFlags_NoResize) != 0 {
            text_buffer_append(buf, " NoResize=1")
        }
        if (node_settings.flags & ImGuiDockNodeFlags_CentralNode) != 0 {
            text_buffer_append(buf, " CentralNode=1")
        }
        if (node_settings.flags & ImGuiDockNodeFlags_NoTabBar) != 0 {
            text_buffer_append(buf, " NoTabBar=1")
        }
        if (node_settings.flags & ImGuiDockNodeFlags_HiddenTabBar) != 0 {
            text_buffer_append(buf, " HiddenTabBar=1")
        }
        if (node_settings.flags & ImGuiDockNodeFlags_NoWindowMenuButton) != 0 {
            text_buffer_append(buf, " NoWindowMenuButton=1")
        }
        if (node_settings.flags & ImGuiDockNodeFlags_NoCloseButton) != 0 {
            text_buffer_append(buf, " NoCloseButton=1")
        }
        if node_settings.selected_tab_id != 0 {
            text_buffer_appendf(buf, " Selected=0x%{08X}", node_settings.selected_tab_id)
        }

        // [DEBUG] Include comments in the .ini file to ease debugging (this makes saving slower!)
        if g.io.config_debug_ini_settings {
            match dock_context_find_node_by_id(g, node_settings.id) {
                case Some(node) => {
                    // Align everything
                    dock_settings_append_spaces(buf, max(2, (line_start_pos + 92) - text_buffer_size(buf)))
                    match node.host_window {
                        case Some(host_window) => {
                            match host_window.parent_window {
                                case Some(parent_window) => {
                                    if dock_node_is_dock_space(node) {
                                        text_buffer_appendf(buf, " ; in '%'", window_name(parent_window))
                                    }
                                }
                                case None => {}
                            }
                        }
                        case None => {}
                    }
                    // Iterate settings so we can give info about windows that didn't exist during the session.
                    contains_window := 0
                    settings_it := chunk_stream_begin(&g.settings_windows)
                    loop {
                        settings :: settings_it or_break
                        settings_it = chunk_stream_next_chunk(&g.settings_windows, settings)
                        if settings.dock_id == node_settings.id {
                            if contains_window == 0 {
                                text_buffer_append(buf, " ; contains ")
                            }
                            contains_window += 1
                            text_buffer_appendf(buf, "'%' ", window_settings_get_name(settings))
                        }
                    }
                }
                case None => {}
            }
        }

        text_buffer_append(buf, "\n")
    }
    text_buffer_append(buf, "\n")
}
