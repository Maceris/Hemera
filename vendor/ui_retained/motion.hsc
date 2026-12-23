package ui_retained

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Motion: a node's look changing over time as its states do, and nodes moved, turned, scaled and faded as they're
 * drawn.
 *
 * None of it lays anything out: what a node and what's in it drew is moved once they've drawn it, so it costs the
 * vertices it moves, and where a node is clicked, and what's attached to it, stay where it was laid out. That's also
 * why a button that grows or lifts under the mouse doesn't flicker at its edge.
 */

/** How a change goes from its start to its end. */
Ease :: enum #backed_by(u8) {
    /** Slowing down to its end, as most things a user does should. */
    Out,
    /** Even. */
    Linear,
    /** Speeding up from its start, for what leaves. */
    In,
    /** Speeding up, then slowing down. */
    InOut,
    /** A little past its end, and back. */
    Back,
    /** Bouncing at its end, as something dropped does. */
    Bounce,
}

/** Where and how a node's drawn, against how it was laid out: about its middle, what's in it along with it. */
Pose :: struct {
    /** Moved right, in pixels at a scale of 1. */
    move_x : f32,
    /** Moved down. */
    move_y : f32,
    /** Its size, times this. */
    zoom : f32 = 1,
    /** Turned clockwise, in degrees. */
    turn : f32,
    /** How much of it's seen: 1 for all, 0 for none. It's clicked all the same. */
    opacity : f32 = 1,
}

/** A node's motion: made as it first needs one. */
Motion :: struct {
    /** How it's drawn now. */
    shown : Look,
    /** What it's changing from. */
    from : Look,
    /** What it's changing to, or has. */
    to : Look,
    /** How long ago it began to, in seconds; at least time once it's done. */
    at : f32,
    /** What it's given: animate. */
    start : Pose,
    /** How long ago that was, in seconds. */
    start_at : f32,
    /** How long it lasts; 0 for none. */
    start_time : f32,
    start_ease : Ease,
    /** What the program holds it at: set_pose. */
    held : Pose,
}

/** How far a change is, from 0 to 1 and for some eases past it on the way, when a part of its time has gone by. */
eased :: fn(ease : Ease, part : f32) -> f32 {
    t :: max(0, min(part, 1))
    left :: 1 - t
    return match ease {
        case .Linear => t
        case .In => t * t * t
        case .Out => 1 - left * left * left
        case .InOut => if t < 0.5 {
            4 * t * t * t
        }
        else {
            1 - 4 * left * left * left
        }
        case .Back => 1 - left * left * (2.70158 * left - 1.70158)
        case .Bounce => bounced(t)
    }
}

/** Ease.Bounce: falling, then three lower bounces, each a parabola. */
bounced :: fn(t : f32) -> f32 {
    part :: t * 2.75
    if part < 1 {
        return part * part
    }
    if part < 2 {
        return (part - 1.5) * (part - 1.5) + 0.75
    }
    if part < 2.5 {
        return (part - 2.25) * (part - 2.25) + 0.9375
    }
    return (part - 2.625) * (part - 2.625) + 0.984375
}

/** A length between two. */
between :: fn(a : f32, b : f32, part : f32) -> f32 {
    return a + (b - a) * part
}

/** A colour between two; to or from one that's clear, it's the other's colour, fainter. */
colour_between :: fn(a : u32, b : u32, part : f32) -> u32 {
    from :: if a >> imgui.IM_COL32_A_SHIFT == 0 { b & ~imgui.IM_COL32_A_MASK } else { a }
    to :: if b >> imgui.IM_COL32_A_SHIFT == 0 { a & ~imgui.IM_COL32_A_MASK } else { b }
    made : u32 = 0
    for i in cast[u32](0)..<4 {
        x :: cast[f32]((from >> (i * 8)) & 255)
        y :: cast[f32]((to >> (i * 8)) & 255)
        made |= cast[u32](max(0, min(between(x, y, part) + 0.5, 255))) << (i * 8)
    }
    return made
}

/** A colour with a part of its alpha, from 0 to 1. */
faded :: fn(colour : u32, part : f32) -> u32 {
    alpha :: cast[f32](colour >> imgui.IM_COL32_A_SHIFT) * max(0, min(part, 1)) + 0.5
    return (colour & ~imgui.IM_COL32_A_MASK) | (cast[u32](alpha) << imgui.IM_COL32_A_SHIFT)
}

/** A look between two: what's drawn, that is; what places things, its font and its image are to's. */
look_between :: fn(from #escaping : Look, to #escaping : Look, part : f32) -> Look {
    look := to
    look.background = colour_between(from.background, to.background, part)
    look.border = colour_between(from.border, to.border, part)
    look.text = colour_between(from.text, to.text, part)
    look.tint = colour_between(from.tint, to.tint, part)
    look.corner = max(between(from.corner, to.corner, part), 0)
    look.border_width = max(between(from.border_width, to.border_width, part), 0)
    look.pose = pose_between(from.pose, to.pose, part)
    return look
}

/** A pose between two. */
pose_between :: fn(from : Pose, to : Pose, part : f32) -> Pose {
    return Pose.{
        move_x = between(from.move_x, to.move_x, part),
        move_y = between(from.move_y, to.move_y, part),
        zoom = max(between(from.zoom, to.zoom, part), 0),
        turn = between(from.turn, to.turn, part),
        opacity = max(0, min(between(from.opacity, to.opacity, part), 1)),
    }
}

/** Two poses at once. */
both_poses :: fn(a : Pose, b : Pose) -> Pose {
    return Pose.{
        move_x = a.move_x + b.move_x,
        move_y = a.move_y + b.move_y,
        zoom = a.zoom * b.zoom,
        turn = a.turn + b.turn,
        opacity = a.opacity * b.opacity,
    }
}

/** Whether two poses are the same. */
same_pose :: fn(a : Pose, b : Pose) -> bool {
    return a.move_x == b.move_x
        && a.move_y == b.move_y
        && a.zoom == b.zoom
        && a.turn == b.turn
        && a.opacity == b.opacity
}

/** Whether two looks are drawn the same, but for what doesn't change over time. */
same_paint :: fn(a : ptr[Look], b : ptr[Look]) -> bool {
    return a.background == b.background
        && a.border == b.border
        && a.text == b.text
        && a.tint == b.tint
        && a.corner == b.corner
        && a.border_width == b.border_width
        && same_pose(a.pose, b.pose)
}

/** A node's motion, made if it has none, at rest as it looks in the states it was in. */
motion_of :: fn(ui : ptr[mut Ui], made : ptr[mut Node]) -> ptr[mut Motion] {
    match made.motion {
        case Some(motion) => return motion
        case None => {}
    }
    motion :: new(Motion)
    look :: node_look(ui, made, made.states)
    motion.shown = look
    motion.from = look
    motion.to = look
    motion.at = look.time
    made.motion = motion
    return motion
}

/**
 * Begin a one-time motion: the node's drawn in a pose, and goes from there to how it'd be drawn anyway. A chip that
 * lands: from a move of -40 up and no opacity; a score that pops: from a zoom of 1.4; a card that's changed its place:
 * from where it was. It takes the place of one that's still going on.
 *
 * @param ui The UI.
 * @param handle The node; not a window, which ImGui draws.
 * @param from What it's drawn in at first, besides its look's.
 * @param time How long it takes, in seconds of ImGui's time; 0, or with Ui.still, for none.
 * @param ease How it goes.
 * @return False if the node's gone.
 */
animate :: fn(ui : ptr[mut Ui], handle : Handle, from : Pose, time : f32, ease : Ease = .Out) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    motion :: motion_of(ui, node_at(ui, index))
    motion.start = from
    motion.start_at = 0
    motion.start_time = if time > 0 && !ui.still { time } else { 0 }
    motion.start_ease = ease
    return true
}

/**
 * Hold a node in a pose, besides its look's, until it's given another: for motion a program works out itself, each
 * frame. Pose.{} is how it was laid out. False if the node's gone.
 */
set_pose :: fn(ui : ptr[mut Ui], handle : Handle, pose : Pose) -> bool {
    index :: index_of(ui, handle)
    if index == NO_NODE {
        return false
    }
    motion_of(ui, node_at(ui, index)).held = pose
    return true
}

/**
 * How a node's drawn this frame, in the states it's now in, and its pose put in made.pose: what it's changing from, on
 * its way to that look. It appears, changing from its look in States_Appearing, if it wasn't drawn last frame.
 */
moved_look :: fn(ui : ptr[mut Ui], made : ptr[mut Node], states : States) -> Look {
    appears :: made.drawn + 1 != ui.frames
    made.drawn = ui.frames
    to :: if states == States_None { made.look } else { node_look(ui, made, states) }
    if appears {
        start :: node_look(ui, made, states | States_Appearing)
        if made.motion is_some || !same_paint(&start, &to) {
            motion :: motion_of(ui, made)
            motion.shown = start
            motion.from = start
            motion.to = to
            motion.at = 0
        }
    }
    else if made.motion is_none && to.time > 0 {
        // Made at rest in the states it was in, so it changes from those
        _ = motion_of(ui, made)
    }
    motion :: made.motion or_else compute[ptr[mut Motion]] {
            made.pose = to.pose
            return to
        }
    if !same_paint(&motion.to, &to) {
        motion.from = motion.shown
        motion.at = 0
    }
    motion.to = to
    motion.at += ui.step
    if ui.still || motion.at >= to.time {
        motion.at = to.time
        motion.shown = to
    }
    else {
        motion.shown = look_between(motion.from, to, eased(to.ease, motion.at / to.time))
        ui.moving = true
    }
    made.pose = both_poses(motion.shown.pose, motion.held)
    if motion.start_time > 0 {
        motion.start_at += ui.step
        if ui.still || motion.start_at >= motion.start_time {
            motion.start_time = 0
        }
        else {
            part :: eased(motion.start_ease, motion.start_at / motion.start_time)
            made.pose = both_poses(made.pose, pose_between(motion.start, Pose.{}, part))
            ui.moving = true
        }
    }
    if made.leaving && motion.at >= to.time {
        // It's gone from the next layout
        made.leaving = false
        ui.dirty = true
    }
    if made.placement.window {
        made.pose = Pose.{}
    }
    return motion.shown
}

/** Hide a node: at once, or if the theme has it leave (States_Leaving) and it's shown, once it has. */
hide :: fn(ui : ptr[mut Ui], index : u32) {
    made :: node_at(ui, index)
    made.hidden = true
    made.opened = 0
    if made.shown && !ui.still && !made.placement.window && made.drawn == ui.frames {
        leaving :: node_look(ui, made, States_Leaving)
        plain :: node_look(ui, made, States_None)
        made.leaving = leaving.time > 0 && !same_paint(&leaving, &plain)
    }
    ui.dirty = true
}

// ---- What's drawn

/** What a node had drawn before it, for move_drawn. */
Drawn :: struct {
    /** The draw list. */
    list : ptr[mut imgui.ImDrawList],
    /** How many vertices it had. */
    vertices : usize,
    /** How many indexes. */
    indices : usize,
    /** How many commands. */
    commands : usize,
    /** What it was clipped to. */
    clip : imgui.ImVec4,
}

/** Where a window's draw list is now. */
drawn_so_far :: fn(g : ptr[mut imgui.ImGuiContext]) -> Drawn {
    list :: imgui.get_window_draw_list(g)
    return Drawn.{
        list = list,
        vertices = list.vtx_buffer.count,
        indices = list.idx_buffer.count,
        commands = list.cmd_buffer.count,
        clip = list.cmd_header.clip_rect,
    }
}

/** Degrees as radians. */
RADIANS : f32 : 0.017453292519943295

/** The sine and cosine of degrees; exactly 0 and 1 for none. */
turned :: fn(degrees : f32) -> (f32, f32) {
    if degrees == 0 {
        return 0, 1
    }
    sine, cosine :: math.sin_cos(degrees * RADIANS)
    return sine, cosine
}

/** A point turned, scaled and moved as a pose says about a node's middle. */
posed_point :: fn(ui : ptr[Ui], pose : Pose, middle : imgui.ImVec2, point : imgui.ImVec2) -> imgui.ImVec2 {
    from :: (point - middle) * pose.zoom
    sine, cosine :: turned(pose.turn)
    return f32.[
        middle.x + from.x * cosine - from.y * sine + pose.move_x * ui.scale,
        middle.y + from.x * sine + from.y * cosine + pose.move_y * ui.scale
    ]
}

/** Move and fade what's been drawn since before as a pose says about a rectangle's middle. */
move_drawn :: fn(ui : ptr[Ui], before : ptr[Drawn], rect : imgui.ImRect, pose : Pose) {
    list :: before.list
    middle :: (rect.min + rect.max) * 0.5
    sine, cosine :: turned(pose.turn)
    moved :: middle + f32.[pose.move_x, pose.move_y] * ui.scale
    fades :: pose.opacity < 1
    for i in before.vertices..<list.vtx_buffer.count {
        if i >= list.vtx_buffer.count {
            break
        }
        vertex :: &list.vtx_buffer[i]
        from :: (vertex.pos - middle) * pose.zoom
        vertex.pos = f32.[moved.x + from.x * cosine - from.y * sine, moved.y + from.x * sine + from.y * cosine]
        if fades {
            vertex.col = faded(vertex.col, pose.opacity)
        }
    }
    // What was clipped to less than all was clipped to something that's moved
    for i in before.commands..<list.cmd_buffer.count {
        if i >= list.cmd_buffer.count {
            break
        }
        clip :: list.cmd_buffer[i].clip_rect
        if clip.x == before.clip.x && clip.y == before.clip.y && clip.z == before.clip.z && clip.w == before.clip.w {
            continue
        }
        corners :: imgui.ImVec2.[
            posed_point(ui, pose, middle, f32.[clip.x, clip.y]),
            posed_point(ui, pose, middle, f32.[clip.z, clip.y]),
            posed_point(ui, pose, middle, f32.[clip.z, clip.w]),
            posed_point(ui, pose, middle, f32.[clip.x, clip.w])
        ]
        low := corners[0]
        high := corners[0]
        for corner in corners {
            low = f32.[min(low.x, corner.x), min(low.y, corner.y)]
            high = f32.[max(high.x, corner.x), max(high.y, corner.y)]
        }
        x :: max(low.x, before.clip.x)
        y :: max(low.y, before.clip.y)
        list.cmd_buffer[i].clip_rect = f32.[
            x,
            y,
            max(min(high.x, before.clip.z), x),
            max(min(high.y, before.clip.w), y)
        ]
    }
}

/** Put what a node and what's in it drew in the node's pose, and let what's next be clipped as it was. */
finish_pose :: fn(ui : ptr[Ui], made : ptr[mut Node], before : ptr[mut Drawn]) {
    if same_pose(made.pose, Pose.{}) {
        return void
    }
    if made.lifted {
        before.clip = before.list.cmd_header.clip_rect
    }
    move_drawn(ui, before, made.rect, made.pose)
    if made.lifted {
        made.lifted = false
        imgui.draw_list_pop_clip_rect(before.list)
    }
}

/** Take the keyboard from a window that's leaving, for the one under it, as ImGui does once it's gone. */
leave_focus :: fn(g : ptr[mut imgui.ImGuiContext], id : imgui.ImGuiID) {
    window :: g.nav_window or_return void
    root :: window.root_window or_else window
    if root.id == id {
        imgui.focus_top_most_window_under_one(g, root, null, null, imgui.ImGuiFocusRequestFlags_RestoreFocusedChild)
    }
}

/** Whether what a node draws stays inside something: a scroll area it's in, or a window with a title. */
is_kept_in :: fn(ui : ptr[mut Ui], made : ptr[Node]) -> bool {
    at := made.parent
    loop {
        if at == NO_NODE {
            return false
        }
        above :: node_at(ui, at)
        if above.spec.kind == .Scroll || above.placement.window {
            return true
        }
        at = above.parent
    }
}

/**
 * Move what a scroll area's own window has drawn as the area, and each node it's in, is: theirs is moved as each is
 * done with, but only in their own window. No deeper than MAX_DEPTH.
 */
move_scrolled :: fn(ui : ptr[mut Ui], g : ptr[mut imgui.ImGuiContext], index : u32) {
    list :: imgui.get_window_draw_list(g)
    at := index
    loop {
        if at == NO_NODE {
            break
        }
        made :: node_at(ui, at)
        if !same_pose(made.pose, Pose.{}) {
            // Its commands' clips are moved from what the display would have them be
            before :: Drawn.{list = list, clip = f32.[-1e9, -1e9, 1e9, 1e9]}
            move_drawn(ui, &before, made.rect, made.pose)
        }
        at = made.parent
    }
}
