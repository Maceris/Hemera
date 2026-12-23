package ui_retained

import math from "std:math"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"

/*
 * One factor for all of a UI's lengths and text, Ui.scale: themes and Specs are written for a scale of 1, and what's
 * worked out from them, looks and layouts, is in the display's pixels.
 */

/** The least and the most set_scale takes. */
MIN_SCALE : f32 : 0.1
MAX_SCALE : f32 : 10

/**
 * Draw a UI larger or smaller: every length its theme, its Specs and its Placements give, and all its text, that of
 * ImGui's current size too, is times this from the next frame on. So is what Immediate nodes submit, as ImGui's font
 * and the main sizes of its style are scaled while a surface is submitted; a function's own lengths are to be times
 * Ui.scale. Text is drawn at its real size, so it's as sharp at any.
 *
 * It's besides ImGui's own scales (style.font_scale_main and font_scale_dpi), which only text of ImGui's current size
 * has: leave those at 1 for a UI scaled by this.
 *
 * @param ui The UI.
 * @param scale The factor: 1 for sizes as they're written. Taken to MIN_SCALE or MAX_SCALE if it's past them, and to 1
 *     if it isn't a number.
 */
set_scale :: fn(ui : ptr[mut Ui], scale : f32) {
    given :: if math.is_nan(scale) { 1 } else { max(MIN_SCALE, min(scale, MAX_SCALE)) }
    if ui.scale != given {
        ui.scale = given
        ui.dirty = true
    }
}

/**
 * The scale at which something designed for one size fits another, as large as it can be: for a game's UI that's to
 * fill any display, set_scale(ui, scale_to_fit(io.display_size, f32.[1280, 720])) each frame.
 *
 * @param size The size there is, in pixels.
 * @param design The size it's designed for, each more than 0.
 * @return The factor; 1 for a design that has no size.
 */
scale_to_fit :: fn(size : imgui.ImVec2, design : imgui.ImVec2) -> f32 {
    return if design.x > 0 && design.y > 0 { min(size.x / design.x, size.y / design.y) } else { 1 }
}

/**
 * A length times a UI's scale, to whole pixels, so edges stay sharp; one of a pixel or more stays at least that. At a
 * scale of 1, as it is.
 */
scaled :: fn(ui : ptr[Ui], length : f32) -> f32 {
    if ui.scale == 1 {
        return length
    }
    whole :: math.round(length * ui.scale)
    return if length >= 1 { max(whole, 1) } else { whole }
}

/** A size times a UI's scale; a percent and a weight are as they are. */
scaled_axis :: fn(ui : ptr[Ui], axis : layout.Axis) -> layout.Axis {
    return layout.Axis.{
        kind = axis.kind,
        value = if axis.kind == .Fixed { scaled(ui, axis.value) } else { axis.value },
        offset = scaled(ui, axis.offset),
        min = scaled(ui, axis.min),
        max = scaled(ui, axis.max),
    }
}

/** A Placement's float, its shifts times a UI's scale. */
scaled_float :: fn(ui : ptr[Ui], float : layout.Float) -> layout.Float {
    result := float
    result.shift_x = scaled(ui, float.shift_x)
    result.shift_y = scaled(ui, float.shift_y)
    return result
}

/**
 * How a node looks in some states, in the display's pixels: its theme's look, its Spec's padding and gap over that,
 * and all of it scaled. Its text_size is never 0 once the UI's been laid out.
 */
node_look :: fn(ui : ptr[mut Ui], made : ptr[Node], states : States) -> Look {
    look := look_of(&ui.theme, made.spec.kind, made.class, states)
    look.padding_x = scaled(ui, made.spec.padding_x or_else look.padding_x)
    look.padding_y = scaled(ui, made.spec.padding_y or_else look.padding_y)
    look.gap = scaled(ui, made.spec.gap or_else look.gap)
    look.corner = scaled(ui, look.corner)
    look.border_width = scaled(ui, look.border_width)
    look.text_size = (if look.text_size > 0 { look.text_size } else { ui.font_size }) * ui.scale
    return look
}

/** How many of ImGui's style variables push_scale pushes. */
SCALED_VARS :: 7

/** Scale ImGui's font and the main sizes of its style, for what it draws itself, until pop_scale. */
push_scale :: fn(ui : ptr[Ui], g : ptr[mut imgui.ImGuiContext]) {
    if ui.scale == 1 {
        return void
    }
    imgui.push_font(g, null, size_to_push(g, g.font_size * ui.scale))
    style :: &g.style
    imgui.push_style_var(g, .FramePadding, style.frame_padding * ui.scale)
    imgui.push_style_var(g, .ItemSpacing, style.item_spacing * ui.scale)
    imgui.push_style_var(g, .ItemInnerSpacing, style.item_inner_spacing * ui.scale)
    imgui.push_style_var_float(g, .IndentSpacing, style.indent_spacing * ui.scale)
    imgui.push_style_var_float(g, .ScrollbarSize, style.scrollbar_size * ui.scale)
    imgui.push_style_var_float(g, .GrabMinSize, style.grab_min_size * ui.scale)
    imgui.push_style_var_float(g, .FrameRounding, style.frame_rounding * ui.scale)
}

/** Undo push_scale, at the same scale. */
pop_scale :: fn(ui : ptr[Ui], g : ptr[mut imgui.ImGuiContext]) {
    if ui.scale != 1 {
        imgui.pop_style_var(g, SCALED_VARS)
        imgui.pop_font(g)
    }
}
