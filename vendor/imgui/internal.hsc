package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui_internal.h, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui_internal.h: the internal API's types, macros and inline functions, those the port has so far. Upstream
 * reaches the context through the global GImGui; Hemera has no mutable globals, so every function takes it as g.
 */

/**
 * The body of a function not ported yet: it ends the program, through the context's assertion handler, saying which.
 * The port's own; README.md, Writing the Code.
 *
 * @param upstream What isn't ported, as upstream names it and why it stops, like "ImGui::BeginPopup isn't ported".
 * @param location Where it was called from, the stub; the caller's location by default.
 */
not_ported :: fn(upstream : string, location := #caller_location) #never_returns {
    runtime.assert(false, upstream, location)
    intrinsics.trap()
}

// [SECTION] Macros

IM_PI : f32 : 3.14159265358979323846

/** FLT_MAX. */
FLT_MAX : f32 : 3.402823466e + 38

/** IM_F32_TO_INT8_SAT. */
im_f32_to_int8_sat :: fn(value : f32) -> u32 {
    saturated :: if value < 0 { 0.0 } else if value > 1 { 1.0 } else { value }
    return cast[u32](saturated * 255.0 + 0.5)
}

/** IM_TRUNC: toward zero, as C's (float)(int)x; upstream uses it to keep positions on whole pixels. */
im_trunc :: fn(x : f32) -> f32 {
    return intrinsics.trunc(x)
}

/** IM_ROUND: to the nearest whole number, halves up, as (float)(int)(x + 0.5f) for positive x. */
im_round :: fn(x : f32) -> f32 {
    return intrinsics.trunc(x + 0.5)
}

// [SECTION] Generic helpers

/** ImRsqrt: one over the square root; upstream's precise form, as Hemera's square root is correctly rounded. */
im_rsqrt :: fn(x : f32) -> f32 {
    return 1.0 / intrinsics.square_root(x)
}

/** ImIsTruncated: whether a value is already a whole number. */
im_is_truncated :: fn(x : f32) -> bool {
    return intrinsics.trunc(x) == x
}

/** ImRect: from min, its top left, to max, its bottom right; empty when max is not past min. */
ImRect :: struct {
    min : ImVec2,
    max : ImVec2,
}

/** Whether a point is inside a rectangle: min included, max not. */
rect_contains :: fn(r : ImRect, p : ImVec2) -> bool {
    return p.x >= r.min.x && p.y >= r.min.y && p.x < r.max.x && p.y < r.max.y
}

/** Whether two rectangles share any area. */
rect_overlaps :: fn(a : ImRect, b : ImRect) -> bool {
    return b.min.y < a.max.y && b.max.y > a.min.y && b.min.x < a.max.x && b.max.x > a.min.x
}

/** ImRect::ClipWith: a rectangle cut to what's inside another. */
rect_clip_with :: fn(r : ImRect, clip : ImRect) -> ImRect {
    return ImRect.{
        min = f32.[max(r.min.x, clip.min.x), max(r.min.y, clip.min.y)],
        max = f32.[min(r.max.x, clip.max.x), min(r.max.y, clip.max.y)],
    }
}

// [SECTION] ImDrawList support

IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MIN :: 4
IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX :: 512

/** IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_CALC: how many segments keep a circle within max_error of round. */
im_drawlist_circle_auto_segment_calc :: fn(radius : f32, max_error : f32) -> i32 {
    segments :: cast[i32](intrinsics.ceil(IM_PI / math.acos(1 - min(max_error, radius) / radius)))
    even :: ((segments + 1) / 2) * 2
    return clamp(even, IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MIN, IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_MAX)
}

/** IM_DRAWLIST_CIRCLE_AUTO_SEGMENT_CALC_R: the radius at which n segments are max_error from round. */
im_drawlist_circle_auto_segment_calc_r :: fn(n : f32, max_error : f32) -> f32 {
    return max_error / (1 - math.cos(IM_PI / max(n, IM_PI)))
}

IM_DRAWLIST_ARCFAST_TABLE_SIZE             :: 48
IM_DRAWLIST_ARCFAST_SAMPLE_MAX             :: IM_DRAWLIST_ARCFAST_TABLE_SIZE
IM_DRAWLIST_TEX_LINES_WIDTH_MAX            :: 32
IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH       :: 4
IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT         :: 4
IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT :: (IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH - 1)
    * IM_DRAWLIST_TEX_LINES_SAMPLE_COUNT
    + 1

/** How many baked line widths there are: every whole width to WIDTH_MAX, then the detailed ones. */
DRAWLIST_TEX_LINES_COUNT :: IM_DRAWLIST_TEX_LINES_WIDTH_MAX + 1 + IM_DRAWLIST_TEX_LINES_DETAILED_WIDTH_COUNT

/** ImDrawListSharedData: what every draw list of a context reads, set up from the font atlas and the style. */
ImDrawListSharedData :: struct {
    /** UV of a white pixel in the atlas, for solid shapes. */
    tex_uv_white_pixel : ImVec2,
    /** Per baked line width: u0, u1, v, and one over the width. */
    tex_uv_lines : ImVec4[DRAWLIST_TEX_LINES_COUNT],
    /** The texture shapes are drawn with: the atlas. */
    texture : ImTextureID,
    /** Sample points of a unit circle, for PathArcToFast. */
    arc_fast_vtx : ImVec2[IM_DRAWLIST_ARCFAST_TABLE_SIZE],
    /** Below this radius, arcs come from arc_fast_vtx. */
    arc_fast_radius_cutoff : f32,
    /** Segments for a circle of each whole radius below 64. */
    circle_segment_counts : u8[64],
    circle_tessellation_max_error : f32,
    /** The whole display, the clip rectangle when none is pushed. */
    clip_rect_fullscreen : ImVec4,
    /** Flags every draw list starts its frame with (anti-aliasing, from the style). */
    initial_flags : ImDrawFlags,
    /** Scratch for normals and squared segment lengths. */
    temp_normals : ImVec2[..],
    temp_lengths : f32[..],
}

// [SECTION] Widgets support: flags, enums, data structures

/** What SetNextWindowPos and SetNextWindowSize asked for. */
ImGuiNextWindowData :: struct {
    has_pos   : bool,
    pos       : ImVec2,
    pos_cond  : ImGuiCond,
    has_size  : bool,
    size      : ImVec2,
    size_cond : ImGuiCond,
}

/** ImGuiLastItemData: what the last item added was. */
ImGuiLastItemData :: struct {
    id : ImGuiID,
    rect : ImRect,
}

// [SECTION] ImGuiContext (main Dear ImGui context)

/** ImGuiContext: everything; upstream's GImGui, passed as g. */
ImGuiContext :: struct {
    io : ImGuiIO,
    style : ImGuiStyle,
    /** The atlas text is drawn from, the caller's, kept for as long as the context is used. */
    atlas : ptr[ImFontAtlas],
    font_size : f32,
    /** On the heap, as each window's draw list points at it. */
    draw_list_shared_data : ptr[mut ImDrawListSharedData],
    time                  : f64,
    frame_count           : i32,
    within_frame_scope    : bool,
    /** Every window, back to front. */
    windows                   : ptr[mut ImGuiWindow][..],
    window_stack              : ptr[mut ImGuiWindow][..],
    current_window            : ptr[mut ImGuiWindow]?,
    hovered_window            : ptr[mut ImGuiWindow]?,
    nav_window                : ptr[mut ImGuiWindow]?,
    moving_window             : ptr[mut ImGuiWindow]?,
    hovered_id                : ImGuiID,
    hovered_id_previous_frame : ImGuiID,
    active_id                 : ImGuiID,
    active_id_is_alive        : ImGuiID,
    active_id_previous_frame  : ImGuiID,
    active_id_window          : ptr[mut ImGuiWindow]?,
    active_id_click_offset    : ImVec2,
    last_item_data            : ImGuiLastItemData,
    next_window_data          : ImGuiNextWindowData,
    draw_data                 : ImDrawData,
}

// [SECTION] ImGuiWindowTempData, ImGuiWindow

/** ImGuiWindowTempData: a window's layout cursor, worked out again each frame. */
ImGuiWindowTempData :: struct {
    cursor_pos                 : ImVec2,
    cursor_pos_prev_line       : ImVec2,
    cursor_start_pos           : ImVec2,
    cursor_max_pos             : ImVec2,
    curr_line_size             : ImVec2,
    prev_line_size             : ImVec2,
    curr_line_text_base_offset : f32,
    prev_line_text_base_offset : f32,
    is_same_line               : bool,
    indent_x                   : f32,
}

/** ImGuiWindow: a window's place, its state between frames, its layout and its draw list. */
ImGuiWindow :: struct {
    id : ImGuiID,
    flags : ImGuiWindowFlags,
    pos : ImVec2,
    /** Its size, and its size when not collapsed. */
    size : ImVec2,
    size_full : ImVec2,
    /** What its items took up last frame, from the cursor's start: what auto-fitting fits to. */
    content_size     : ImVec2,
    move_id          : ImGuiID,
    title_bar_height : f32,
    active           : bool,
    was_active       : bool,
    collapsed        : bool,
    skip_items       : bool,
    /** Frames it isn't drawn for: a new window's first, while it measures what it holds. */
    hidden_frames : i32,
    /** Frames left to fit its size to what it holds. */
    auto_fit_frames : i32,
    last_frame_active : i32,
    /** Where its items are clipped to, x1, y1, x2, y2. */
    clip_rect : ImRect,
    dc        : ImGuiWindowTempData,
    id_stack  : ImGuiID[..],
    draw_list : ImDrawList,
}

/** ImGuiWindow::Rect: a window's outer rectangle: its title bar alone when collapsed. */
window_rect :: fn(window : ptr[ImGuiWindow]) -> ImRect {
    return ImRect.{window.pos, window.pos + window.size}
}

// [SECTION] ImGui internal API

/**
 * GetCurrentWindow. Upstream reads g.CurrentWindow and trusts it's set, as it is between Begin and End; an optional
 * says so here, and outside them is a fault in the caller.
 */
get_current_window :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow] {
    return g.current_window or_else compute[ptr[mut ImGuiWindow]] {
            assert(false, "ImGui: an item outside Begin and End")
            intrinsics.trap()
        }
}

/** Whether an optional window is a window. */
is_window :: fn(maybe : ptr[mut ImGuiWindow]?, window : ptr[mut ImGuiWindow]) -> bool {
    match maybe {
        case Some(it) => {
            return it == window
        }
        case None => {
            return false
        }
    }
}
