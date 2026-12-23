package ui_retained

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"

/*
 * A frame: the tree laid out if anything changed, then each surface submitted as an ImGui window and its nodes as items
 * at the places the layout gave them, then the events dispatched. Sizes are found before anything's submitted, so
 * nothing's a frame late.
 *
 * Every item's ImGui ID is its node's path of ids, given with push_override_id and an empty label, so it doesn't change
 * with a node's text, or with the scroll area it's in.
 */

/** What measuring a tree's text needs. */
Measuring :: struct #scoped {
    g : ptr[mut imgui.ImGuiContext],
    ui : ptr[mut Ui],
}

/**
 * Do a frame of a UI: lay it out if it changed, submit it, and run the actions of what the user did.
 *
 * Call it once a frame, between imgui.new_frame and imgui.render, outside any window. Actions run in it, after every
 * node's been submitted; what they change shows next frame.
 *
 * @param ui The UI.
 * @param g The ImGui context.
 */
frame :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    runtime.array_remove_range(&ui.events, 0, min(ui.dispatched, ui.events.count))
    ui.dispatched = 0
    ui.frames += 1
    ui.step = g.io.delta_time
    ui.moving = false
    continue_drag(ui, g)
    close_surfaces(ui, g)
    if ui.dirty
        || ui.display.x != g.io.display_size.x
        || ui.display.y != g.io.display_size.y
        || ui.font_size != g.font_size
        || ui.font != g.font {
        lay_out(ui, g)
    }
    ui.submitting = true
    for i in cast[usize](0)..<ui.shown_surfaces.count {
        submit_surface(ui, g, if i < ui.shown_surfaces.count { ui.shown_surfaces[i] } else { NO_NODE })
    }
    keep_docks(ui, g)
    submit_backdrop(ui, g)
    order_windows(ui, g)
    hold_focus(ui, g)
    finish_drag(ui, g)
    ui.popup_open = g.open_popup_stack.count > 0
    ui.submitting = false
    close_clicked(ui)
    dispatch(ui)
}

// ---- Layout

/** Lay out every surface. */
lay_out :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext]) {
    ui.dirty = false
    ui.layouts += 1
    ui.display = g.io.display_size
    ui.font_size = g.font_size
    ui.font = g.font
    ui.bar = g.style.scrollbar_size * ui.scale
    drop_tooltips(ui)
    for index in cast[u32](0)..<cast[u32](ui.nodes.count) {
        made :: node_at(ui, index)
        made.shown = false
        made.bar = 0
        if made.alive {
            made.look = node_look(ui, made, States_None)
        }
    }
    runtime.array_reset(&ui.shown_surfaces)
    /*
     * An attached surface goes after the one it's attached to, whose sizes it needs: in rounds, each placing those
     * whose target's placed, until none is. Those left are attached to what isn't shown, or to each other
     */
    for round in cast[usize](0)..<ui.surfaces.count {
        placed :: ui.shown_surfaces.count
        for i in cast[usize](0)..<ui.surfaces.count {
            index :: surface_at(ui, i)
            surface :: node_at(ui, index)
            if surface.shown || (surface.hidden && !surface.leaving) {
                continue
            }
            placed_by :: if surface.placement.window { surface.placement.dock } else { surface.placement.attached }
            if placed_by.generation != 0 {
                target :: get(ui, placed_by) or_continue
                if !target.shown {
                    continue
                }
            }
            lay_out_surface(ui, g, index)
            runtime.array_add(&ui.shown_surfaces, index)
        }
        if ui.shown_surfaces.count == placed {
            break
        }
    }
    for &made in ui.nodes {
        // One in what's hidden too has nobody to see it leave
        made.leaving = made.leaving && made.shown
    }
    note_shown(ui)
}

/** The place of a surface by its order; NO_NODE past the last. */
surface_at :: fn(ui : ptr[Ui], i : usize) -> u32 {
    return if i < ui.surfaces.count { ui.surfaces[i] } else { NO_NODE }
}

/** Lay out one surface: again, with room for scroll bars, for as long as another scroll area needs one. */
lay_out_surface :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], surface : u32) {
    measuring := Measuring.{g = g, ui = ui}
    // A window's is ImGui's to say, once it has
    given :: node_at(ui, surface).window_size
    room :: if given.x > 0 { given } else { ui.display }
    for pass in 0..=MAX_DEPTH {
        layout.clear(&ui.tree)
        runtime.array_reset(&ui.order)
        // The display, which the surface sits in
        placement :: node_at(ui, surface).placement
        _ = layout.add(
            &ui.tree,
            layout.NO_NODE,
            layout.Node.{
                width = layout.fixed(room.x),
                height = layout.fixed(room.y),
                align_x = placement.x,
                align_y = placement.y,
            }
        )
        runtime.array_add(&ui.order, NO_NODE)
        float : layout.Float? = null
        match get(ui, placement.attached) {
            case Some(target) => {
                // Stands in for the node, for sizes; where it is is known when the surface is submitted
                stand_in :: layout.add(
                    &ui.tree,
                    0,
                    layout.Node.{
                        width = layout.fixed(target.w),
                        height = layout.fixed(target.h),
                        float = layout.Float.{},
                    }
                )
                runtime.array_add(&ui.order, NO_NODE)
                by := scaled_float(ui, placement.float)
                by.to = stand_in
                float = by
            }
            case None => {}
        }
        add_to_layout(ui, surface, 0, float, false)
        layout.lay_out(&ui.tree, layout.Measurer.{data = &measuring, width = content_width, height = content_height})
        again := false
        for index, i in ui.order {
            placed :: layout.node(&ui.tree, cast[u32](i))
            made :: node_at(ui, index)
            if made.spec.kind == .Scroll && made.bar == 0 && placed.content_h > placed.h + 0.5 {
                made.bar = ui.bar
                again = true
            }
        }
        if !again {
            break
        }
    }
    // The surface is after the display, and what stands in for the node it's attached to
    first := cast[u32](0)
    for index, i in ui.order {
        if index == surface {
            first = cast[u32](i)
            break
        }
    }
    origin :: layout.node(&ui.tree, first)^
    for index, i in ui.order {
        if index == NO_NODE {
            continue
        }
        placed :: layout.node(&ui.tree, cast[u32](i))
        made :: node_at(ui, index)
        made.shown = true
        // A surface's own place is the display's; what's in it is from its corner
        made.x = if index == surface { placed.x } else { placed.x - origin.x }
        made.y = if index == surface { placed.y } else { placed.y - origin.y }
        made.w = placed.w
        made.h = placed.h
        made.content_h = placed.content_h
    }
}

/**
 * Add a node and what's in it to the layout, but what's hidden. No deeper than MAX_DEPTH.
 *
 * @param float How it floats, for an attached surface.
 * @param overlaid Whether it's in an Overlay.
 */
add_to_layout :: fn(ui : ptr[mut Ui], index : u32, parent : u32, float : layout.Float?, overlaid : bool) {
    made :: node_at(ui, index)
    if made.hidden && !made.leaving {
        return void
    }
    box :: holds_children(made.spec.kind)
    // A window fills the size it's given
    given :: made.parent == NO_NODE && made.window_size.x > 0
    made.overlaid = overlaid
    // Scrolling is down a column
    direction :: if made.spec.kind == .Scroll { layout.Direction.Column } else { made.spec.direction }
    at :: layout.add(
        &ui.tree,
        parent,
        layout.Node.{
            width = if given { layout.fixed(made.window_size.x) } else { scaled_axis(ui, made.spec.width) },
            height = if given { layout.fixed(max(made.window_size.y, 0)) } else { scaled_axis(ui, made.spec.height) },
            direction = direction,
            padding_x = made.look.padding_x,
            padding_y = made.look.padding_y,
            gap = made.look.gap,
            align_x = made.spec.align_x,
            align_y = made.spec.align_y,
            anchor_x = made.spec.anchor_x,
            anchor_y = made.spec.anchor_y,
            shift_x = scaled(ui, made.spec.shift_x),
            shift_y = scaled(ui, made.spec.shift_y),
            float = float,
            bar = made.bar,
            measured = !box,
            scrolls = made.spec.kind == .Scroll,
        }
    )
    runtime.array_add(&ui.order, index)
    child := made.first
    loop {
        if child == NO_NODE {
            break
        }
        next :: node_at(ui, child).next
        add_to_layout(ui, child, at, null, overlaid || direction == .Overlay)
        child = next
    }
}

/** The pool's node for a layout's. */
measured_node :: fn(measuring : ptr[mut Measuring], at : u32) -> ptr[mut Node] {
    ui :: measuring.ui
    i :: cast[usize](at)
    return node_at(ui, if i < ui.order.count { ui.order[i] } else { NO_NODE })
}

/** A look's font and size, ImGui's current ones where it has none; None only if there's no font at all. */
font_of :: fn(g : ptr[mut imgui.ImGuiContext], look : Look) -> (font : ptr[mut imgui.ImFont]?, size : f32) {
    font :: if look.font is_some { look.font } else { g.font }
    return font, if look.text_size > 0 { look.text_size } else { g.font_size }
}

/** What imgui.push_font is given for text to be a size: ImGui scales it by the style's and window's own scales. */
size_to_push :: fn(g : ptr[mut imgui.ImGuiContext], size : f32) -> f32 {
    // Not get_current_window, which would have ImGui show its fallback window, current outside all others
    window :: imgui.current_window_must(g).font_window_scale
    scale :: g.style.font_scale_main * g.style.font_scale_dpi * window
    return if scale > 0 { size / scale } else { size }
}

/** Text's size in a look, wrapped to a width; 0 for not wrapped. */
measure_text :: fn(g : ptr[mut imgui.ImGuiContext], look : Look, text : string, wrap : f32) -> imgui.ImVec2 {
    font, size :: font_of(g, look)
    if text.count == 0 {
        return f32.[0, size]
    }
    match font {
        case Some(face) => return imgui.font_calc_text_size_a(face, size, imgui.FLT_MAX, wrap, text)
        case None => return f32.[0, size]
    }
}

/** What a node that isn't a box wants across: its text and what's around it. */
content_width :: fn(data : rawptr, at : u32) -> layout.Width {
    measuring :: cast[ptr[mut Measuring]](data)
    made :: measured_node(measuring, at)
    padding :: 2 * made.look.padding_x
    text :: measure_text(measuring.g, made.look, made.text, 0)
    match made.spec.kind {
        case .Label => {
            least := cast[f32](0)
            start := cast[usize](0)
            bytes :: string_bytes(made.text)
            for i in cast[usize](0)..=bytes.count {
                if i < bytes.count && bytes[i] != ' ' && bytes[i] != '\n' {
                    continue
                }
                if start < i && i <= bytes.count {
                    word :: measure_text(measuring.g, made.look, string_of_bytes(bytes[start..<i]), 0)
                    least = max(least, word.x)
                }
                start = i + 1
            }
            return layout.Width.{want = text.x + padding, least = least + padding}
        }
        case .Button => {
            hint :: if made.hint.count > 0 {
                measure_text(measuring.g, made.look, made.hint, 0).x + hint_gap(text)
            }
            else {
                cast[f32](0)
            }
            icon :: image_size(measuring.ui, made.icon).x + icon_gap(made)
            whole :: icon + text.x + hint + padding
            return layout.Width.{want = whole, least = whole}
        }
        case .Checkbox => {
            size :: text.y + made.look.gap + text.x + padding
            return layout.Width.{want = size, least = size}
        }
        case .Image => {
            size :: image_size(measuring.ui, made.text)
            tall :: scaled_axis(measuring.ui, made.spec.height)
            across :: if tall.kind == .Fixed && size.y > 0 {
                max(tall.value - 2 * made.look.padding_y, 0) * size.x / size.y
            }
            else {
                size.x
            }
            return layout.Width.{want = across + padding, least = across + padding}
        }
        // Room for some twenty characters, and no less than a few
        case .TextInput => return layout.Width.{want = text.y * 10 + padding, least = text.y * 2 + padding}
        case _ => return layout.Width.{}
    }
}

/** The room between a Button's icon and its text; none if it hasn't both. */
icon_gap :: fn(made : ptr[Node]) -> f32 {
    return if made.icon.count > 0 && made.text.count > 0 { made.look.gap } else { 0 }
}

/** The least room between a Button's text and its hint, by the text's size: two lines' height. */
hint_gap :: fn(text : imgui.ImVec2) -> f32 {
    return text.y * 2
}

/** How tall a node that isn't a box is, at a width. */
content_height :: fn(data : rawptr, at : u32, width : f32) -> f32 {
    measuring :: cast[ptr[mut Measuring]](data)
    made :: measured_node(measuring, at)
    if made.spec.kind == .Immediate || made.spec.kind == .DockSpace {
        return 0
    }
    padding :: 2 * made.look.padding_y
    if made.spec.kind == .Image {
        size :: image_size(measuring.ui, made.text)
        across :: max(width - 2 * made.look.padding_x, 0)
        // As its width has it, larger than it is only if that's fixed
        by :: if size.x > 0 && (made.spec.width.kind != .Fit || across < size.x) { across / size.x } else { 1 }
        fixed :: made.spec.height.kind == .Fixed
        return (if fixed { size.y } else { size.y * by }) + padding
    }
    // Half a pixel over, so rounding never wraps a line that fits exactly
    wrap :: if made.spec.kind == .Label { max(wrap_width(made, width), 1) } else { cast[f32](0) }
    text :: measure_text(measuring.g, made.look, made.text, wrap).y
    if made.spec.kind == .Button && made.icon.count > 0 {
        icon :: image_size(measuring.ui, made.icon).y
        return (if made.text.count > 0 { max(text, icon) } else { icon }) + padding
    }
    return text + padding
}

/** The width a Label's text wraps to, measured and drawn alike. */
wrap_width :: fn(made : ptr[Node], width : f32) -> f32 {
    return width - 2 * made.look.padding_x + 0.5
}

// ---- Submission

/** Submit a surface: its window and everything in it. */
submit_surface :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32) {
    made :: node_at(ui, index)
    if !made.shown {
        return void
    }
    if made.placement.window {
        push_scale(ui, g)
        submit_window(ui, g, index)
        pop_scale(ui, g)
        return void
    }
    follow :: made.placement.attached.generation != 0
    if (is_tooltip(made) && !tooltip_due(ui, g, made)) || (follow && !follow_node(ui, made)) {
        clear_rects(ui, index)
        return void
    }
    flags := imgui.ImGuiWindowFlags_NoDecoration
        | imgui.ImGuiWindowFlags_NoMove
        | imgui.ImGuiWindowFlags_NoSavedSettings
        | imgui.ImGuiWindowFlags_NoDocking
        | imgui.ImGuiWindowFlags_NoBackground
        | imgui.ImGuiWindowFlags_NoScrollWithMouse
    if follow && !made.placement.focus {
        flags |= imgui.ImGuiWindowFlags_NoFocusOnAppearing
    }
    if is_tooltip(made) {
        flags |= imgui.ImGuiWindowFlags_NoInputs
    }
    if made.leaving {
        flags |= imgui.ImGuiWindowFlags_NoInputs | imgui.ImGuiWindowFlags_NoFocusOnAppearing
        leave_focus(g, made.imgui_id)
    }
    if made.placement.layer == .Background {
        flags |= imgui.ImGuiWindowFlags_NoBringToFrontOnFocus
    }
    push_scale(ui, g)
    imgui.set_next_window_pos(g, f32.[made.x, made.y])
    /*
     * At least a pixel: a size of 0 would fit the window to its content. And up to a whole one, as ImGui drops what's
     * over, which would cut off the surface's last row or column
     */
    imgui.set_next_window_size(g, f32.[max(intrinsics.ceil(made.w), 1), max(intrinsics.ceil(made.h), 1)])
    imgui.push_style_var(g, .WindowPadding, f32.[0, 0])
    imgui.push_style_var(g, .WindowMinSize, f32.[1, 1])
    imgui.push_style_var_float(g, .WindowBorderSize, 0)
    open :: imgui.begin(g, made.id, null, flags)
    imgui.pop_style_var(g, 3)
    if open {
        // Its own place is the display's; its children's are from its corner
        submit_node(ui, g, index, f32.[0, 0], made.disabled)
    }
    imgui.end(g)
    pop_scale(ui, g)
}

/** Place an attached surface by its node, as submitted; false if that isn't on show. */
follow_node :: fn(ui : ptr[mut Ui], made : ptr[mut Node]) -> bool {
    target :: get(ui, made.placement.attached) or_return false
    rect :: target.rect
    if !target.shown || rect.max.x <= rect.min.x {
        return false
    }
    above := target.parent
    loop {
        if above == NO_NODE {
            break
        }
        area :: node_at(ui, above)
        if area.spec.kind == .Scroll && (rect.max.y <= area.rect.min.y || rect.min.y >= area.rect.max.y) {
            return false
        }
        above = area.parent
    }
    made.x, made.y = layout.place_float(
        scaled_float(ui, made.placement.float),
        layout.Place.{x = rect.min.x, y = rect.min.y, w = rect.max.x - rect.min.x, h = rect.max.y - rect.min.y},
        made.w,
        made.h,
        layout.Place.{w = ui.display.x, h = ui.display.y}
    )
    return true
}

/** Forget where a node and what's in it were, as they aren't on the display this frame. No deeper than MAX_DEPTH. */
clear_rects :: fn(ui : ptr[mut Ui], index : u32) {
    made :: node_at(ui, index)
    made.rect = imgui.ImRect.{}
    made.states = States_None
    child := made.first
    loop {
        if child == NO_NODE {
            break
        }
        next :: node_at(ui, child).next
        clear_rects(ui, child)
        child = next
    }
}

/**
 * Submit a node and what's in it, in the current window.
 *
 * @param origin What to add to its place for its place on the display.
 * @param disabled Whether it's in a disabled node.
 */
submit_node :: fn(
    ui : ptr[mut Ui],
    g : ptr[mut imgui.ImGuiContext],
    index : u32,
    origin : imgui.ImVec2,
    disabled : bool
) {
    made :: node_at(ui, index)
    if !made.shown {
        return void
    }
    low :: f32.[origin.x + made.x, origin.y + made.y]
    made.rect = imgui.ImRect.{low, f32.[low.x + made.w, low.y + made.h]}
    off :: disabled || made.disabled || action_disabled(ui, made)
    before := drawn_so_far(g)
    // It may be done with leaving once it's drawn
    leaves :: cast[u32](if made.leaving { 1 } else { 0 })
    ui.inert += leaves
    defer {
        ui.inert -= leaves
        if (made.states & States_Dragged) != 0 {
            draw_dragged(ui, g, made, &before)
        }
        finish_pose(ui, made, &before)
    }
    // Children of a surface are placed from its corner, others from the same corner as their parent
    inside :: if made.parent == NO_NODE { low } else { origin }
    match made.spec.kind {
        case .Box => {
            states :: if off { States_Disabled } else { submit_handle(ui, g, index, off) }
            look :: note_states(ui, g, index, made, states)
            if !made.placement.window {
                // ImGui draws a window's, under its frame
                draw_box(ui, g, made, look)
            }
            submit_children(ui, g, made.first, inside, off)
        }
        case .Scroll => submit_scroll(ui, g, index, inside, off)
        case .Label => {
            look :: note_states(
                ui,
                g,
                index,
                made,
                if off { States_Disabled } else { submit_handle(ui, g, index, off) }
            )
            draw_box(ui, g, made, look)
            draw_text(g, made, look, content_corner(made, look), wrap_width(made, made.w))
        }
        case .Image => {
            look :: note_states(
                ui,
                g,
                index,
                made,
                if off { States_Disabled } else { submit_handle(ui, g, index, off) }
            )
            draw_box(ui, g, made, look)
            inset :: f32.[look.padding_x, look.padding_y]
            draw_image(
                ui,
                g,
                made.text,
                made.rect.min + inset,
                made.rect.max - inset,
                made.spec.fit,
                look.tint,
                look.corner
            )
        }
        case .Button, .Checkbox => submit_control(ui, g, index, off)
        case .TextInput => submit_input(ui, g, index, off)
        case .Immediate => submit_immediate(ui, g, index, off)
        case .DockSpace => submit_dock_space(ui, g, index, off)
    }
}

/** Submit siblings, from the first. */
submit_children :: fn(
    ui : ptr[mut Ui],
    g : ptr[mut imgui.ImGuiContext],
    first : u32,
    origin : imgui.ImVec2,
    disabled : bool
) {
    child := first
    loop {
        if child == NO_NODE {
            break
        }
        submit_node(ui, g, child, origin, disabled)
        child = node_at(ui, child).next
    }
}

/** Whether an event of a node's is bound to an action that can't run now. */
action_disabled :: fn(ui : ptr[mut Ui], made : ptr[Node]) -> bool {
    actions :: ui.actions or_return false
    for binding, kind in made.bindings {
        /*
         * Nothing the user does to it: a menu's usable though what it does on closing isn't, or on a drop, which it
         * then doesn't take
         */
        if kind == kind_index(.Closed) || kind == kind_index(.Dropped) {
            continue
        }
        if binding.action != NO_ACTION && !is_enabled(actions, binding.action) {
            return true
        }
    }
    return false
}

/**
 * Record a node's states, giving how it looks in them now: what's to be asked before it draws anything. One that's
 * drawn elsewhere than it was laid out isn't clipped to its surface, unless it's in what scrolls or in a window.
 */
note_states :: fn(
    ui : ptr[mut Ui],
    g : ptr[mut imgui.ImGuiContext],
    index : u32,
    made : ptr[mut Node],
    states : States
) -> Look {
    dragging :: drag_states(ui, g, index, (states & States_Disabled) != 0)
    now :: states | dragging
    look :: moved_look(ui, made, if made.leaving { now | States_Leaving } else { now })
    made.states = if ui.inert > 0 { now | States_Leaving } else { now }
    made.lifted = !same_pose(made.pose, Pose.{}) && !is_kept_in(ui, made)
    if made.lifted {
        imgui.draw_list_push_clip_rect_full_screen(imgui.get_window_draw_list(g))
    }
    return look
}

/** The top left of a node's content, inside its padding. */
content_corner :: fn(made : ptr[Node], look : Look) -> imgui.ImVec2 {
    return f32.[made.rect.min.x + look.padding_x, made.rect.min.y + look.padding_y]
}

/** Draw a node's background and border. */
draw_box :: fn(ui : ptr[Ui], g : ptr[mut imgui.ImGuiContext], made : ptr[Node], look : Look) {
    draw_rect(ui, g, made.rect.min, made.rect.max, look)
}

/** Draw a rectangle filled and bordered as a look says, its image between. */
draw_rect :: fn(ui : ptr[Ui], g : ptr[mut imgui.ImGuiContext], low : imgui.ImVec2, high : imgui.ImVec2, look : Look) {
    list :: imgui.get_window_draw_list(g)
    imgui.draw_list_add_rect_filled(list, low, high, look.background, look.corner)
    draw_image(ui, g, look.image, low, high, .Stretch, look.tint, look.corner)
    if look.border_width > 0 && (look.border & imgui.IM_COL32_A_MASK) != 0 {
        imgui.draw_list_add_rect(list, low, high, look.border, look.corner, look.border_width)
    }
}

/** Draw a node's text, wrapped to a width; 0 for not. */
draw_text :: fn(g : ptr[mut imgui.ImGuiContext], made : ptr[Node], look : Look, at : imgui.ImVec2, wrap : f32) {
    if made.text.count == 0 {
        return void
    }
    font, size :: font_of(g, look)
    imgui.draw_list_add_text_font(imgui.get_window_draw_list(g), font, size, at, look.text, made.text, wrap)
}

/** Submit a scroll area: a child window, its content placed as it's scrolled. */
submit_scroll :: fn(
    ui : ptr[mut Ui],
    g : ptr[mut imgui.ImGuiContext],
    index : u32,
    origin : imgui.ImVec2,
    disabled : bool
) {
    made :: node_at(ui, index)
    states :: if disabled { States_Disabled } else { submit_handle(ui, g, index, disabled) }
    draw_box(ui, g, made, note_states(ui, g, index, made, states))
    imgui.set_cursor_screen_pos(g, made.rect.min)
    imgui.push_style_var(g, .WindowPadding, f32.[0, 0])
    // A surface's own ID is its window's, which nothing in it may have. No node's id has a space, so this is no node's
    id :: if made.parent == NO_NODE { imgui.im_hash_str("scroll area", made.imgui_id) } else { made.imgui_id }
    open :: imgui.begin_child_id(
        g,
        id,
        f32.[max(made.w, 1), max(made.h, 1)],
        0,
        imgui.ImGuiWindowFlags_NoBackground | imgui.ImGuiWindowFlags_NoSavedSettings
    )
    imgui.pop_style_var(g)
    if open {
        corner :: imgui.get_cursor_screen_pos(g)
        // Where its content's corner is now, against where it'd be unscrolled
        moved :: f32.[origin.x, origin.y + corner.y - made.rect.min.y]
        submit_children(ui, g, made.first, moved, disabled)
        // How tall the content is, for the window to scroll by
        imgui.set_cursor_screen_pos(g, corner)
        imgui.dummy(g, f32.[1, max(made.content_h, 1)])
        move_scrolled(ui, g, index)
    }
    imgui.end_child(g)
}

/** Submit a Button or a Checkbox. */
submit_control :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, disabled : bool) {
    made :: node_at(ui, index)
    imgui.begin_disabled(g, disabled || ui.inert > 0)
    if made.overlaid {
        imgui.set_next_item_allow_overlap(g)
    }
    visible :: imgui.item_add(g, made.rect, made.imgui_id, null, item_flags(ui, index, disabled))
    hovered := false
    held := false
    pressed := false
    if visible {
        pressed = imgui.button_behavior(g, made.rect, made.imgui_id, &hovered, &held)
        take_focus(ui, g, index, made.imgui_id)
        if made.drag.count > 0 && !disabled {
            drag_item(ui, g, index)
        }
    }
    imgui.end_disabled(g)
    checkable :: made.spec.kind == .Checkbox
    focused :: g.nav_id == made.imgui_id && g.nav_cursor_visible
    carried :: carry_over(ui, index, disabled, pressed, focused || hovered)
    if pressed && ui.drag.dropped {
        // What was carried's been dropped on it, which is all the press was for
    }
    else if pressed && !checkable && picks_up(g, made) {
        activate_draggable(ui, g, index, made.imgui_id)
    }
    else if pressed {
        if checkable {
            made.checked = !made.checked
        }
        emit(ui, handle_of(ui, index), if checkable { EventKind.Changed } else { EventKind.Clicked })
    }
    states := carried
    if checkable && made.checked {
        states |= States_Checked
    }
    if disabled {
        states |= States_Disabled
    }
    else {
        if focused {
            states |= States_Focused
        }
        if hovered {
            states |= States_Hovered
        }
        if held {
            states |= States_Held
        }
    }
    look :: note_states(ui, g, index, made, states)
    status := g.last_item_data.status_flags
    if checkable {
        status |= imgui.ImGuiItemStatusFlags_Checkable
        if made.checked {
            status |= imgui.ImGuiItemStatusFlags_Checked
        }
    }
    imgui.imgui_test_engine_item_info(g, made.imgui_id, made.id, status)
    if !visible {
        return void
    }
    text :: measure_text(g, look, made.text, 0)
    if !checkable {
        draw_box(ui, g, made, look)
        room :: made.rect.max - made.rect.min - f32.[2 * look.padding_x, 2 * look.padding_y]
        icon :: fit_within(image_size(ui, made.icon), room)
        gap :: icon_gap(made)
        // Together in the middle, or with a hint, at its near end
        start :: if made.hint.count > 0 { look.padding_x } else { max((made.w - icon.x - gap - text.x) / 2, 0) }
        if made.icon.count > 0 {
            low :: f32.[made.rect.min.x + start, made.rect.min.y + (made.h - icon.y) / 2]
            draw_image(ui, g, made.icon, low, low + icon, .Contain, look.tint, 0)
        }
        y :: made.rect.min.y + max((made.h - text.y) / 2, 0)
        draw_text(g, made, look, f32.[made.rect.min.x + start + icon.x + gap, y], 0)
        if made.hint.count > 0 {
            draw_hint(g, made, look, y)
        }
        return void
    }
    corner :: content_corner(made, look)
    draw_rect(ui, g, corner, f32.[corner.x + text.y, corner.y + text.y], look)
    if made.checked {
        inset :: text.y / 5
        list :: imgui.get_window_draw_list(g)
        imgui.render_check_mark(list, f32.[corner.x + inset, corner.y + inset], look.text, text.y - 2 * inset)
    }
    draw_text(g, made, look, f32.[corner.x + text.y + look.gap, corner.y], 0)
}

/** Draw a Button's hint at its far end, half as strong as its text, its top at y. */
draw_hint :: fn(g : ptr[mut imgui.ImGuiContext], made : ptr[Node], look : Look, y : f32) {
    font, size :: font_of(g, look)
    wide :: measure_text(g, look, made.hint, 0).x
    strength :: (look.text >> imgui.IM_COL32_A_SHIFT) / 2
    faint :: (look.text & ~imgui.IM_COL32_A_MASK) | (strength << imgui.IM_COL32_A_SHIFT)
    at :: f32.[made.rect.max.x - look.padding_x - wide, y]
    imgui.draw_list_add_text_font(imgui.get_window_draw_list(g), font, size, at, faint, made.hint, 0)
}

/** Submit a TextInput: ImGui's, in the node's look. */
submit_input :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, disabled : bool) {
    made :: node_at(ui, index)
    states := States_None
    if disabled {
        states |= States_Disabled
    }
    else if g.active_id == made.imgui_id || (g.nav_id == made.imgui_id && g.nav_cursor_visible) {
        states |= States_Focused
    }
    look :: note_states(ui, g, index, made, states)
    draw_box(ui, g, made, look)
    font, size :: font_of(g, look)
    imgui.push_font(g, font, size_to_push(g, size))
    imgui.push_style_var(g, .FramePadding, f32.[look.padding_x, look.padding_y])
    imgui.push_style_var_float(g, .FrameBorderSize, 0)
    // The box is drawn already, as the look has it, and how it shows it's focused
    for colour in imgui.ImGuiCol.[.FrameBg, .FrameBgHovered, .FrameBgActive, .NavCursor] {
        imgui.push_style_color(g, colour, f32.[0, 0, 0, 0])
    }
    imgui.push_style_color(g, .Text, imgui.color_convert_u32_to_float4(look.text))
    imgui.begin_disabled(g, disabled || ui.inert > 0)
    imgui.set_cursor_screen_pos(g, made.rect.min)
    imgui.set_next_item_width(g, max(made.w, 1))
    if made.overlaid {
        imgui.set_next_item_allow_overlap(g)
    }
    imgui.push_override_id(g, made.imgui_id)
    if made.reload {
        made.reload = false
        match imgui.get_input_text_state(g, made.imgui_id) {
            case Some(state) => imgui.input_text_state_reload_user_buf_and_move_to_end(state)
            case None => {}
        }
    }
    changed :: imgui.input_text(g, "", made.edit)
    imgui.pop_id(g)
    entered :: imgui.is_item_deactivated(g)
        && (imgui.is_key_pressed(g, .Enter, false) || imgui.is_key_pressed(g, .KeypadEnter, false))
    imgui.end_disabled(g)
    imgui.pop_style_color(g, 5)
    imgui.pop_style_var(g, 2)
    imgui.pop_font(g)
    handle :: handle_of(ui, index)
    if changed {
        emit(ui, handle, .Changed)
    }
    if entered {
        emit(ui, handle, .Submitted)
    }
}

/** Submit an Immediate node: its function's items. */
submit_immediate :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32, disabled : bool) {
    made :: node_at(ui, index)
    draw_box(ui, g, made, note_states(ui, g, index, made, if disabled { States_Disabled } else { States_None }))
    submit :: made.spec.immediate or_return void
    imgui.begin_disabled(g, disabled || ui.inert > 0)
    imgui.set_cursor_screen_pos(g, made.rect.min)
    imgui.push_override_id(g, made.imgui_id)
    imgui.push_clip_rect(g, made.rect.min, made.rect.max, true)
    submit(g, ui, handle_of(ui, index), made.spec.user)
    imgui.pop_clip_rect(g)
    imgui.pop_id(g)
    // An item for the cursor to have moved for, which ImGui asks for, if the function made none
    imgui.set_cursor_screen_pos(g, made.rect.min)
    imgui.dummy(g, made.rect.max - made.rect.min)
    imgui.end_disabled(g)
}
