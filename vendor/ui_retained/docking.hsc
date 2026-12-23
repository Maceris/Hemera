package ui_retained

import runtime from "base:runtime"
import text_buffer from "std:text_buffer"
import imgui from "vendor:imgui"

/*
 * Windows and dock spaces: surfaces that are ordinary ImGui windows, which the user moves, sizes and docks into the
 * rectangle of a DockSpace node, and into each other.
 *
 * ImGui says how large a window is, and so where what's in it goes: it's laid out in the size ImGui gives it, as it's
 * submitted, when that isn't the size it was laid out in.
 */

/** Which side of an area a dock area is split off. */
DockSide :: enum #backed_by(u8) {
    Left,
    Right,
    Up,
    Down,
}

/**
 * An area of a DockSpace as it starts out, split off a side of another, for windows to start in as tabs. Areas are
 * numbered from 1 in the order they're given; 0 is what's left of the dock space once they're all split off, which is
 * there even while it's empty.
 */
DockArea :: struct {
    /** The number of the area it's split off: 0, or an earlier one's. What's left of that is its area from then on. */
    of : u32,
    side : DockSide,
    /** How much of that it takes, over 0 and under 1. */
    share : f32,
}

/** The most areas a dock space may have. */
MAX_DOCK_AREAS :: 64

/** A DockSpace node's own; on the heap while it has areas or has been submitted. */
Dock :: struct {
    areas : DockArea[..],
    /**
     * ImGui's dock node for each area, 0 first; 0 for one that isn't known, or there are fewer: from ImGui's settings.
     */
    ids : imgui.ImGuiID[..],
    /** Whether it's been submitted, so ImGui has it. */
    made : bool,
    /** Whether the windows are to be put back where they start, however they are. */
    reset : bool,
    /** The ImGui frame it was last submitted in, or kept alive. */
    frame : i32 = -1,
}

/**
 * Say how a DockSpace starts out: its areas, which windows are put in by Placement.dock_area. Changing them once it's
 * been shown puts its windows back where they start; the same again does nothing. If ImGui's settings, loaded from its
 * ini file, already have the dock space, how it is there is used in place of these.
 *
 * @param ui The UI.
 * @param handle The DockSpace.
 * @param areas The areas, copied, at most MAX_DOCK_AREAS.
 * @return False, changing nothing, if the node's gone or isn't a DockSpace, or an area's share isn't over 0 and under
 *     1, or it's split off one that isn't before it.
 */
set_dock_areas :: fn(ui : ptr[mut Ui], handle : Handle, areas : DockArea[]) -> bool {
    index :: index_of(ui, handle)
    dock :: node_at(ui, index).dock or_return false
    if areas.count > MAX_DOCK_AREAS {
        return false
    }
    same := areas.count == dock.areas.count
    for area, i in areas {
        if !(area.share > 0 && area.share < 1) || cast[usize](area.of) > i {
            return false
        }
        if i < dock.areas.count {
            old :: dock.areas[i]
            same = same && old.of == area.of && old.side == area.side && old.share == area.share
        }
    }
    if same {
        return true
    }
    runtime.array_reset(&dock.areas)
    for area in areas {
        runtime.array_add(&dock.areas, area)
    }
    dock.reset = dock.made
    return true
}

/** Put a DockSpace's windows back where they start, those that float too. False if it's gone, or isn't one. */
reset_dock :: fn(ui : ptr[mut Ui], handle : Handle) -> bool {
    dock :: node_at(ui, index_of(ui, handle)).dock or_return false
    dock.reset = true
    return true
}

/** Show a window over the others, or as its dock's open tab, and give it the keyboard. False if it's no window. */
raise_window :: fn(ui : ptr[mut Ui], handle : Handle) -> bool {
    index :: index_of(ui, handle)
    if !node_at(ui, index).placement.window {
        return false
    }
    node_at(ui, index).raise = true
    return true
}

/** Free a DockSpace's own. */
free_dock :: fn(made : ptr[mut Node]) {
    dock :: made.dock or_return void
    runtime.array_free(&dock.areas)
    runtime.array_free(&dock.ids)
    free(dock)
    made.dock = null
}

// ---- Submission

/** A colour of a look, for ImGui's style. */
push_colour :: fn(g : ptr[mut imgui.ImGuiContext], which : imgui.ImGuiCol, colour : u32) {
    imgui.push_style_color(g, which, imgui.color_convert_u32_to_float4(colour))
}

/** How many colours push_window_colours pushes. */
WINDOW_COLOURS :: 16

/** Have ImGui draw windows and their tabs as the theme's Boxes of the classes "window", "title-bar" and "tab". */
push_window_colours :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], class : string) {
    window :: look_of(&ui.theme, .Box, class, States_None)
    bar :: look_of(&ui.theme, .Box, "title-bar", States_None)
    tab :: look_of(&ui.theme, .Box, "tab", States_None)
    hovered :: look_of(&ui.theme, .Box, "tab", States_Hovered)
    chosen :: look_of(&ui.theme, .Box, "tab", States_Checked)
    focused :: look_of(&ui.theme, .Box, "tab", States_Checked | States_Focused)
    push_colour(g, .WindowBg, window.background)
    push_colour(g, .Border, window.border)
    push_colour(g, .Text, tab.text)
    push_colour(g, .TitleBg, bar.background)
    push_colour(g, .TitleBgActive, bar.background)
    push_colour(g, .TitleBgCollapsed, bar.background)
    push_colour(g, .Tab, tab.background)
    push_colour(g, .TabHovered, hovered.background)
    push_colour(g, .TabSelected, focused.background)
    push_colour(g, .TabSelectedOverline, focused.border)
    push_colour(g, .TabDimmed, tab.background)
    push_colour(g, .TabDimmedSelected, chosen.background)
    push_colour(g, .TabDimmedSelectedOverline, chosen.border)
    push_colour(g, .Separator, window.border)
    push_colour(g, .ResizeGrip, bar.background)
    push_colour(g, .DockingEmptyBg, look_of(&ui.theme, .DockSpace, "", States_None).background)
}

/** Submit a DockSpace: ImGui's, in the node's rectangle. */
submit_dock_space :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, disabled : bool) {
    made :: node_at(ui, index)
    draw_box(ui, g, made, note_states(ui, g, index, made, if disabled { States_Disabled } else { States_None }))
    dock :: made.dock or_return void
    if (g.io.config_flags & imgui.ImGuiConfigFlags_DockingEnable) == 0 {
        if !ui.dock_warned {
            ui.dock_warned = true
            runtime.log_error("the dock space % does nothing: ImGui's io.config_flags hasn't DockingEnable", made.id)
        }
        return void
    }
    size :: f32.[max(made.w, 4), max(made.h, 4)]
    if dock.reset || (!dock.made && imgui.dock_builder_get_node(g, made.imgui_id) is_none) {
        build_areas(g, made.imgui_id, dock, size)
        if dock.reset {
            // Each goes back as it's next submitted: after this, as they're in shown_surfaces' order
            for surface in ui.surfaces {
                window :: node_at(ui, surface)
                if window.placement.window && index_of(ui, window.placement.dock) == index {
                    window.put_back = true
                }
            }
        }
        dock.reset = false
    }
    else {
        for surface in ui.shown_surfaces {
            window :: node_at(ui, surface)
            here :: window.placement.window && index_of(ui, window.placement.dock) == index
            if here && to_be_placed(g, window) {
                restore_area(ui, g, index, window.placement.dock_area)
            }
        }
    }
    dock.made = true
    dock.frame = g.frame_count
    push_window_colours(ui, g, "window")
    imgui.set_cursor_screen_pos(g, made.rect.min)
    _ = imgui.dock_space(g, made.imgui_id, size)
    imgui.pop_style_color(g, WINDOW_COLOURS)
}

/** Make a dock space's areas, in place of whatever it has. */
build_areas :: fn(g : ptr[mut imgui.ImGuiContext], id : imgui.ImGuiID, dock : ptr[mut Dock], size : imgui.ImVec2) {
    _ = imgui.dock_builder_add_node(g, id, imgui.ImGuiDockNodeFlags_DockSpace)
    imgui.dock_builder_set_node_size(g, id, size)
    runtime.array_reset(&dock.ids)
    runtime.array_add(&dock.ids, id)
    for area, i in dock.areas {
        of :: cast[usize](area.of)
        runtime.array_add(&dock.ids, 0)
        if of < dock.ids.count {
            split_area(g, dock, area, i + 1, dock.ids[of])
        }
    }
    imgui.dock_builder_finish(g, id)
}

/** Keep ImGui's dock space for a node that isn't submitted this frame, so windows in it stay docked. */
keep_dock :: fn(g : ptr[mut imgui.ImGuiContext], made : ptr[mut Node]) {
    dock :: made.dock or_return void
    if !dock.made || dock.frame == g.frame_count {
        return void
    }
    dock.frame = g.frame_count
    _ = imgui.dock_space(g, made.imgui_id, f32.[0, 0], imgui.ImGuiDockNodeFlags_KeepAliveOnly)
}

/** keep_dock for every DockSpace, after all's been submitted. */
keep_docks :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    for index in ui.dock_spaces {
        keep_dock(g, node_at(ui, index))
    }
}

/** Whether a window's to be put where it starts: as it's first submitted, or put back. */
to_be_placed :: fn(g : ptr[mut imgui.ImGuiContext], made : ptr[Node]) -> bool {
    return made.put_back || imgui.find_window_by_id(g, made.imgui_id) is_none
}

/** ImGui's dock node for an area of a dock space: its own, or that of a window that starts there; 0 for none. */
area_node :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], space : u32, area : u32) -> imgui.ImGuiID {
    dock :: node_at(ui, space).dock or_return 0
    id :: node_at(ui, space).imgui_id
    if area == 0 {
        central :: imgui.dock_builder_get_central_node(g, id) or_return 0
        return central.id
    }
    at :: cast[usize](area)
    if at < dock.ids.count && dock.ids[at] != 0 {
        match imgui.dock_builder_get_node(g, dock.ids[at]) {
            // A node dragged out as a whole is still the same one, floating or in another dock space
            case Some(node) => if imgui.dock_node_get_root_node(node).id == id {
                return node.id
            }
            case None => {}
        }
    }
    // The user's settings don't say which node was which area's
    for index in ui.surfaces {
        made :: node_at(ui, index)
        starts :: made.placement.window
            && made.placement.dock_area == area
            && index_of(ui, made.placement.dock) == space
        if !starts || to_be_placed(g, made) {
            continue
        }
        window :: imgui.find_window_by_id(g, made.imgui_id) or_continue
        node :: window.dock_node or_continue
        if imgui.dock_node_get_root_node(node).id == id {
            return node.id
        }
    }
    return 0
}

/**
 * Split an area off again if it's gone: ImGui removes one as the last window in it goes elsewhere. The dock space isn't
 * to have been submitted yet this frame.
 */
restore_area :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], space : u32, area : u32) {
    dock :: node_at(ui, space).dock or_return void
    at :: cast[usize](area)
    if at == 0 || at > dock.areas.count || area_node(ui, g, space, area) != 0 {
        return void
    }
    wanted :: dock.areas[at - 1]
    if wanted.of >= area {
        return void
    }
    restore_area(ui, g, space, wanted.of)
    of :: area_node(ui, g, space, wanted.of)
    if of == 0 || imgui.dock_builder_get_node(g, of) is_none {
        return void
    }
    loop {
        if dock.ids.count > dock.areas.count {
            break
        }
        runtime.array_add(&dock.ids, 0)
    }
    split_area(g, dock, wanted, at, whole_area(g, dock, wanted.of, at, of))
}

/**
 * The node with an area and all that was split off it after another: what that other's to be split off, to be as it
 * was.
 *
 * @param of The area.
 * @param at The other's number.
 * @param from The area's own node.
 */
whole_area :: fn(
    g : ptr[mut imgui.ImGuiContext],
    dock : ptr[Dock],
    of : u32,
    at : usize,
    from : imgui.ImGuiID
) -> imgui.ImGuiID {
    node := imgui.dock_builder_get_node(g, from) or_return from
    loop {
        above :: node.parent_node or_break
        for child in above.child_nodes {
            beside :: child or_return node.id
            if beside.id != node.id && !split_after(dock, beside, of, at) {
                return node.id
            }
        }
        node = above
    }
    return node.id
}

/** Whether all that's in a node was split off an area, or what's of it, after another area was. */
split_after :: fn(dock : ptr[Dock], node : ptr[imgui.ImGuiDockNode], of : u32, at : usize) -> bool {
    leaf := true
    for child in node.child_nodes {
        inner :: child or_continue
        leaf = false
        if !split_after(dock, inner, of, at) {
            return false
        }
    }
    if !leaf {
        return true
    }
    for id, i in dock.ids {
        if id != node.id {
            continue
        }
        number := i
        loop {
            if number <= at || number > dock.areas.count {
                break
            }
            number = cast[usize](dock.areas[number - 1].of)
        }
        return number == cast[usize](of)
    }
    return false
}

/** Split an area, the at'th, off a node of ImGui's, and note what each now is. */
split_area :: fn(
    g : ptr[mut imgui.ImGuiContext],
    dock : ptr[mut Dock],
    area : DockArea,
    at : usize,
    node : imgui.ImGuiID
) {
    side :: match area.side {
        case .Left => imgui.ImGuiDir.Left
        case .Right => imgui.ImGuiDir.Right
        case .Up => imgui.ImGuiDir.Up
        case .Down => imgui.ImGuiDir.Down
    }
    split : imgui.ImGuiID = 0
    rest : imgui.ImGuiID = 0
    _ = imgui.dock_builder_split_node(g, node, side, area.share, &split, &rest)
    of :: cast[usize](area.of)
    if of < dock.ids.count && (dock.ids[of] == node || dock.ids[of] == 0) {
        // Else what's split off isn't of its own node, which stays
        dock.ids[of] = rest
    }
    if at < dock.ids.count {
        dock.ids[at] = split
    }
}

/** Submit a surface that's a window. */
submit_window :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32) {
    made :: node_at(ui, index)
    space :: index_of(ui, made.placement.dock)
    if space != NO_NODE {
        // Its surface may be in a tab that isn't open
        keep_dock(g, node_at(ui, space))
    }
    storage : u8[512]
    name := text_buffer.make(storage[..])
    // Cut to leave room for the id, which is what ImGui knows it by
    title :: if made.text.count > 0 { made.text } else { made.id }
    room :: storage.count - min(made.id.count, 300) - 4
    for byte, i in string_bytes(title) {
        if i < room {
            text_buffer.append_byte(&name, byte)
        }
    }
    text_buffer.append(&name, "###")
    text_buffer.append(&name, made.id)
    // Where it starts, if ImGui doesn't know it yet
    bar :: imgui.get_frame_height(g)
    shift :: scaled_float(ui, made.placement.float)
    imgui.set_next_window_pos(g, f32.[made.x + shift.shift_x, made.y + shift.shift_y], .FirstUseEver)
    // A place would undock it
    g.next_window_data.pos_undock = false
    imgui.set_next_window_size(g, f32.[max(made.w, 1), max(made.h, 1) + bar], .FirstUseEver)
    if space != NO_NODE {
        start :: area_node(ui, g, space, made.placement.dock_area)
        if start != 0 {
            imgui.set_next_window_dock_id(g, start, if made.put_back { .Always } else { .FirstUseEver })
            made.put_back = false
        }
        // Else another's just left it, and it's split off again next frame
    }
    else {
        made.put_back = false
    }
    if made.raise {
        made.raise = false
        imgui.set_next_window_focus(g)
    }
    flags := imgui.ImGuiWindowFlags_NoCollapse
        | imgui.ImGuiWindowFlags_NoScrollbar
        | imgui.ImGuiWindowFlags_NoScrollWithMouse
    if !made.placement.focus {
        flags |= imgui.ImGuiWindowFlags_NoFocusOnAppearing
    }
    push_window_colours(ui, g, made.class)
    imgui.push_style_var(g, .WindowPadding, f32.[0, 0])
    stays := true
    open :: imgui.begin(g, text_buffer.as_string(&name), if made.placement.closes { &stays } else { null }, flags)
    imgui.pop_style_var(g)
    imgui.pop_style_color(g, WINDOW_COLOURS)
    if open {
        corner :: imgui.get_cursor_screen_pos(g)
        size :: imgui.get_content_region_avail(g)
        if size.x != made.window_size.x || size.y != made.window_size.y {
            made.window_size = size
            lay_out_surface(ui, g, index)
            // What's attached to it may be sized by it
            ui.dirty = true
        }
        now :: node_at(ui, index)
        now.x = corner.x
        now.y = corner.y
        submit_node(ui, g, index, f32.[0, 0], now.disabled)
    }
    else {
        clear_rects(ui, index)
    }
    imgui.end(g)
    if !stays {
        close(ui, index)
    }
}
