package imgui

import intrinsics from "base:intrinsics"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section SCROLLING.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_SCROLLING_PORTED :: true

// [SECTION] SCROLLING

/*
 * Helper to snap on edges when aiming at an item very close to the edge,
 * So the difference between WindowPadding and ItemSpacing will be in the visible area after scrolling.
 * When we refactor the scrolling API this may be configurable with a flag?
 * Note that the effect for this won't be visible on X axis with default Style settings as WindowPadding.x ==
 * ItemSpacing.x by default.
 */
/**
 * CalcScrollEdgeSnap: a scroll target within snap_threshold of either end moved toward that end, by center_ratio.
 *
 * @param center_ratio 0 to 1: how far toward the end it moves, as the target is centred.
 */
calc_scroll_edge_snap :: fn(
    target : f32,
    snap_min : f32,
    snap_max : f32,
    snap_threshold : f32,
    center_ratio : f32
) -> f32 {
    if target <= snap_min + snap_threshold {
        return math.lerp(snap_min, target, center_ratio)
    }
    if target >= snap_max - snap_threshold {
        return math.lerp(target, snap_max, center_ratio)
    }
    return target
}

/**
 * CalcNextScrollFromScrollTargetAndClamp: the window's scroll after its scroll target (set by SetScroll* this or last
 * frame) is applied, in whole pixels, from 0 to its scroll max (unless it's collapsed or skipping items).
 */
calc_next_scroll_from_scroll_target_and_clamp :: fn(window : ptr[mut ImGuiWindow]) -> ImVec2 {
    scroll := window.scroll
    decoration_size :: f32.[
        window.deco_outer_size_x1 + window.deco_inner_size_x1 + window.deco_outer_size_x2,
        window.deco_outer_size_y1 + window.deco_inner_size_y1 + window.deco_outer_size_y2
    ]
    for axis in 0..<2 {
        if window.scroll_target[axis] < FLT_MAX {
            center_ratio :: window.scroll_target_center_ratio[axis]
            scroll_target := window.scroll_target[axis]
            if window.scroll_target_edge_snap_dist[axis] > 0 {
                snap_min :: cast[f32](0)
                snap_max :: window.scroll_max[axis] + window.size_full[axis] - decoration_size[axis]
                scroll_target = calc_scroll_edge_snap(
                    scroll_target,
                    snap_min,
                    snap_max,
                    window.scroll_target_edge_snap_dist[axis],
                    center_ratio
                )
            }
            scroll[axis] = scroll_target - center_ratio * (window.size_full[axis] - decoration_size[axis])
        }
        scroll[axis] = im_round_positive64(max(scroll[axis], cast[f32](0)))
        if !window.collapsed && !window.skip_items {
            scroll[axis] = min(scroll[axis], window.scroll_max[axis])
        }
    }
    return scroll
}

/** ScrollToItem: the current window scrolled to show the last item, by ScrollToRectEx's rules. */
scroll_to_item :: fn(g : ptr[mut ImGuiContext], flags : ImGuiScrollFlags = ImGuiScrollFlags_None) {
    window :: current_window_must(g)
    _ = scroll_to_rect_ex(g, window, g.last_item_data.nav_rect, flags)
}

/** ScrollToRect: a window scrolled to show a rectangle, by ScrollToRectEx's rules. */
scroll_to_rect :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    item_rect : ImRect,
    flags : ImGuiScrollFlags = ImGuiScrollFlags_None
) {
    _ = scroll_to_rect_ex(g, window, item_rect, flags)
}

// Scroll to keep newly navigated item fully into view
/**
 * ScrollToRectEx: a window's scroll target set to show a rectangle, and its parents' too unless the flags say not.
 *
 * @param item_rect The rectangle, in screen coordinates.
 * @param flags_in At most one of each axis's behaviours (ImGuiScrollFlags_MaskX_, _MaskY_); none for the defaults: keep
 *     the edge visible, or centre it vertically in a window appearing.
 * @return How far the scroll will move, in pixels, the parents' moves included.
 */
scroll_to_rect_ex :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    item_rect : ImRect,
    flags_in : ImGuiScrollFlags = ImGuiScrollFlags_None
) -> ImVec2 {
    flags := flags_in
    scroll_rect := ImRect.{window.inner_rect.min - f32.[1, 1], window.inner_rect.max + f32.[1, 1]}
    scroll_rect.min.x = min(scroll_rect.min.x + window.deco_inner_size_x1, scroll_rect.max.x)
    scroll_rect.min.y = min(scroll_rect.min.y + window.deco_inner_size_y1, scroll_rect.max.y)
    /*
     * GetForegroundDrawList(window)->AddRect(item_rect.Min, item_rect.Max, IM_COL32(255,0,0,255), 0.0f, 0, 5.0f); //
     * [DEBUG] GetForegroundDrawList(window)->AddRect(scroll_rect.Min, scroll_rect.Max, IM_COL32_WHITE); // [DEBUG]
     */

    // Check that only one behavior is selected per axis
    assert(im_is_power_of_two_or_zero(cast[i32](flags & ImGuiScrollFlags_MaskX_)), "one X scroll behavior at most")
    assert(im_is_power_of_two_or_zero(cast[i32](flags & ImGuiScrollFlags_MaskY_)), "one Y scroll behavior at most")

    // Defaults
    in_flags := flags
    if (flags & ImGuiScrollFlags_MaskX_) == 0 && window.scrollbar_x {
        flags |= ImGuiScrollFlags_KeepVisibleEdgeX
    }
    if (flags & ImGuiScrollFlags_MaskY_) == 0 {
        flags |= if window.appearing { ImGuiScrollFlags_AlwaysCenterY } else { ImGuiScrollFlags_KeepVisibleEdgeY }
    }

    fully_visible_x :: item_rect.min.x >= scroll_rect.min.x && item_rect.max.x <= scroll_rect.max.x
    fully_visible_y :: item_rect.min.y >= scroll_rect.min.y && item_rect.max.y <= scroll_rect.max.y
    can_be_fully_visible_x :: rect_get_width(&item_rect) + g.style.item_spacing.x * 2 <= rect_get_width(&scroll_rect)
        || window.auto_fit_frames_x > 0
        || (window.flags & ImGuiWindowFlags_AlwaysAutoResize) != 0
    can_be_fully_visible_y :: rect_get_height(&item_rect) + g.style.item_spacing.y * 2 <= rect_get_height(&scroll_rect)
        || window.auto_fit_frames_y > 0
        || (window.flags & ImGuiWindowFlags_AlwaysAutoResize) != 0

    if (flags & ImGuiScrollFlags_KeepVisibleEdgeX) != 0 && !fully_visible_x {
        if item_rect.min.x < scroll_rect.min.x || !can_be_fully_visible_x {
            set_scroll_from_pos_x_window(window, item_rect.min.x - g.style.item_spacing.x - window.pos.x, 0)
        }
        else if item_rect.max.x >= scroll_rect.max.x {
            set_scroll_from_pos_x_window(window, item_rect.max.x + g.style.item_spacing.x - window.pos.x, 1)
        }
    }
    else if ((flags & ImGuiScrollFlags_KeepVisibleCenterX) != 0 && !fully_visible_x)
        || (flags & ImGuiScrollFlags_AlwaysCenterX) != 0 {
        if can_be_fully_visible_x {
            set_scroll_from_pos_x_window(
                window,
                im_trunc((item_rect.min.x + item_rect.max.x) * 0.5) - window.pos.x,
                0.5
            )
        }
        else {
            set_scroll_from_pos_x_window(window, item_rect.min.x - window.pos.x, 0)
        }
    }

    if (flags & ImGuiScrollFlags_KeepVisibleEdgeY) != 0 && !fully_visible_y {
        if item_rect.min.y < scroll_rect.min.y || !can_be_fully_visible_y {
            set_scroll_from_pos_y_window(window, item_rect.min.y - g.style.item_spacing.y - window.pos.y, 0)
        }
        else if item_rect.max.y >= scroll_rect.max.y {
            set_scroll_from_pos_y_window(window, item_rect.max.y + g.style.item_spacing.y - window.pos.y, 1)
        }
    }
    else if ((flags & ImGuiScrollFlags_KeepVisibleCenterY) != 0 && !fully_visible_y)
        || (flags & ImGuiScrollFlags_AlwaysCenterY) != 0 {
        if can_be_fully_visible_y {
            set_scroll_from_pos_y_window(
                window,
                im_trunc((item_rect.min.y + item_rect.max.y) * 0.5) - window.pos.y,
                0.5
            )
        }
        else {
            set_scroll_from_pos_y_window(window, item_rect.min.y - window.pos.y, 0)
        }
    }

    next_scroll :: calc_next_scroll_from_scroll_target_and_clamp(window)
    delta_scroll := next_scroll - window.scroll

    // Also scroll parent window to keep us into view if necessary
    if (flags & ImGuiScrollFlags_NoScrollParent) == 0 && (window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
        // FIXME-SCROLL: May be an option?
        if (in_flags & (ImGuiScrollFlags_AlwaysCenterX | ImGuiScrollFlags_KeepVisibleCenterX)) != 0 {
            in_flags = (in_flags & ~ImGuiScrollFlags_MaskX_) | ImGuiScrollFlags_KeepVisibleEdgeX
        }
        if (in_flags & (ImGuiScrollFlags_AlwaysCenterY | ImGuiScrollFlags_KeepVisibleCenterY)) != 0 {
            in_flags = (in_flags & ~ImGuiScrollFlags_MaskY_) | ImGuiScrollFlags_KeepVisibleEdgeY
        }
        parent_window :: window.parent_window or_else compute[ptr[mut ImGuiWindow]] {
                assert(false, "a child window has a parent")
                intrinsics.trap()
            }
        delta_scroll += scroll_to_rect_ex(
            g,
            parent_window,
            ImRect.{item_rect.min - delta_scroll, item_rect.max - delta_scroll},
            in_flags
        )
    }

    return delta_scroll
}

/** GetScrollX: the current window's horizontal scroll, in pixels, 0 to get_scroll_max_x. */
get_scroll_x :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: current_window_must(g)
    return window.scroll.x
}

/** GetScrollY: the current window's vertical scroll, in pixels, 0 to get_scroll_max_y. */
get_scroll_y :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: current_window_must(g)
    return window.scroll.y
}

/** GetScrollMaxX: how far the current window can scroll horizontally, in pixels. */
get_scroll_max_x :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: current_window_must(g)
    return window.scroll_max.x
}

/** GetScrollMaxY: how far the current window can scroll vertically, in pixels. */
get_scroll_max_y :: fn(g : ptr[mut ImGuiContext]) -> f32 {
    window :: current_window_must(g)
    return window.scroll_max.y
}

/** SetScrollX(window, ...): a window's horizontal scroll target, in pixels, applied (and clamped) next frame. */
set_scroll_x_window :: fn(window : ptr[mut ImGuiWindow], scroll_x : f32) {
    window.scroll_target.x = scroll_x
    window.scroll_target_center_ratio.x = 0
    window.scroll_target_edge_snap_dist.x = 0
}

/** SetScrollY(window, ...): a window's vertical scroll target, in pixels, applied (and clamped) next frame. */
set_scroll_y_window :: fn(window : ptr[mut ImGuiWindow], scroll_y : f32) {
    window.scroll_target.y = scroll_y
    window.scroll_target_center_ratio.y = 0
    window.scroll_target_edge_snap_dist.y = 0
}

/** SetScrollX: the current window's horizontal scroll target, in pixels. */
set_scroll_x :: fn(g : ptr[mut ImGuiContext], scroll_x : f32) {
    set_scroll_x_window(current_window_must(g), scroll_x)
}

/** SetScrollY: the current window's vertical scroll target, in pixels. */
set_scroll_y :: fn(g : ptr[mut ImGuiContext], scroll_y : f32) {
    set_scroll_y_window(current_window_must(g), scroll_y)
}

/*
 * Note that a local position will vary depending on initial scroll value,
 * This is a little bit confusing so bear with us:
 * - local_pos = (absolution_pos - window->Pos)
 * - So local_x/local_y are 0.0f for a position at the upper-left corner of a window,
 * and generally local_x/local_y are >(padding+decoration) && <(size-padding-decoration) when in the visible area.
 * - They mostly exist because of legacy API.
 * Following the rules above, when trying to work with scrolling code, consider that:
 * - SetScrollFromPosY(0.0f) == SetScrollY(0.0f + scroll.y) == has no effect!
 * - SetScrollFromPosY(-scroll.y) == SetScrollY(-scroll.y + scroll.y) == SetScrollY(0.0f) == reset scroll. Of course
 *   writing SetScrollY(0.0f) directly then makes more sense
 * We store a target position so centering and clamping can occur on the next frame when we are guaranteed to have a
 * known window size
 */
/**
 * SetScrollFromPosX(window, ...): a window scrolled so a position, from its left, is at a point across its view.
 *
 * @param local_x The position, in pixels from the window's left edge as it's scrolled now.
 * @param center_x_ratio 0 to 1: where in the view it goes, 0 the left, 0.5 the middle.
 */
set_scroll_from_pos_x_window :: fn(window : ptr[mut ImGuiWindow], local_x : f32, center_x_ratio : f32) {
    assert(center_x_ratio >= 0 && center_x_ratio <= 1, "a ratio from 0 to 1")
    // Convert local position to scroll offset
    window.scroll_target.x = im_trunc(local_x - window.deco_outer_size_x1 - window.deco_inner_size_x1 + window.scroll.x)
    window.scroll_target_center_ratio.x = center_x_ratio
    window.scroll_target_edge_snap_dist.x = 0
}

/**
 * SetScrollFromPosY(window, ...): a window scrolled so a position, from its top, is at a point down its view.
 *
 * @param local_y The position, in pixels from the window's top edge as it's scrolled now.
 * @param center_y_ratio 0 to 1: where in the view it goes, 0 the top, 0.5 the middle.
 */
set_scroll_from_pos_y_window :: fn(window : ptr[mut ImGuiWindow], local_y : f32, center_y_ratio : f32) {
    assert(center_y_ratio >= 0 && center_y_ratio <= 1, "a ratio from 0 to 1")
    // Convert local position to scroll offset
    window.scroll_target.y = im_trunc(local_y - window.deco_outer_size_y1 - window.deco_inner_size_y1 + window.scroll.y)
    window.scroll_target_center_ratio.y = center_y_ratio
    window.scroll_target_edge_snap_dist.y = 0
}

/** SetScrollFromPosX: set_scroll_from_pos_x_window on the current window. */
set_scroll_from_pos_x :: fn(g : ptr[mut ImGuiContext], local_x : f32, center_x_ratio : f32 = 0.5) {
    set_scroll_from_pos_x_window(current_window_must(g), local_x, center_x_ratio)
}

/** SetScrollFromPosY: set_scroll_from_pos_y_window on the current window. */
set_scroll_from_pos_y :: fn(g : ptr[mut ImGuiContext], local_y : f32, center_y_ratio : f32 = 0.5) {
    set_scroll_from_pos_y_window(current_window_must(g), local_y, center_y_ratio)
}

// center_x_ratio: 0.0f left of last item, 0.5f horizontal center of last item, 1.0f right of last item.
/** SetScrollHereX: the current window scrolled to show the last item, snapping to the edge when it's near one. */
set_scroll_here_x :: fn(g : ptr[mut ImGuiContext], center_x_ratio : f32 = 0.5) {
    window :: current_window_must(g)
    spacing_x :: max(window.window_padding.x, g.style.item_spacing.x)
    target_pos_x :: math.lerp(
        g.last_item_data.rect.min.x - spacing_x,
        g.last_item_data.rect.max.x + spacing_x,
        center_x_ratio
    )
    set_scroll_from_pos_x_window(window, target_pos_x - window.pos.x, center_x_ratio) // Convert from absolute to local pos

    // Tweak: snap on edges when aiming at an item very close to the edge
    window.scroll_target_edge_snap_dist.x = max(cast[f32](0), window.window_padding.x - spacing_x)
}

// center_y_ratio: 0.0f top of last item, 0.5f vertical center of last item, 1.0f bottom of last item.
/** SetScrollHereY: the current window scrolled to show the last line, snapping to the edge when it's near one. */
set_scroll_here_y :: fn(g : ptr[mut ImGuiContext], center_y_ratio : f32 = 0.5) {
    window :: current_window_must(g)
    spacing_y :: max(window.window_padding.y, g.style.item_spacing.y)
    target_pos_y :: math.lerp(
        window.dc.cursor_pos_prev_line.y - spacing_y,
        window.dc.cursor_pos_prev_line.y + window.dc.prev_line_size.y + spacing_y,
        center_y_ratio
    )
    set_scroll_from_pos_y_window(window, target_pos_y - window.pos.y, center_y_ratio) // Convert from absolute to local pos

    // Tweak: snap on edges when aiming at an item very close to the edge
    window.scroll_target_edge_snap_dist.y = max(cast[f32](0), window.window_padding.y - spacing_y)
}
