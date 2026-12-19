package imgui

import intrinsics from "base:intrinsics"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: DragScalar, DragFloat, DragInt, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_DRAG_PORTED :: true

// [SECTION] Widgets: DragScalar, DragFloat, DragInt, etc.

/*
 * This is called by DragBehavior() when the widget is active (held by mouse or being manipulated with Nav controls)
 */
/**
 * DragBehaviorT: the active drag's input applied to its value.
 *
 * @tparam TYPE The value's type: i32, u32, i64, u64, f32 or f64.
 * @tparam SIGNEDTYPE The signed type of TYPE's width, or TYPE for floats: what a step is added in.
 * @tparam FLOATTYPE f32, or f64 for the 64-bit types: what the logarithmic scale is worked in.
 * @param data_type The data type TYPE is.
 * @param v The value, changed by the drag.
 * @param v_speed_in How much the value moves for a pixel of mouse movement; 0 for (v_max - v_min) *
 *     g.drag_speed_default_ratio when bounded.
 * @param v_min The lowest it goes, when below v_max (or equal to it and not 0, or ImGuiSliderFlags_ClampZeroRange).
 * @param v_max The highest it goes.
 * @param format The format it's shown with: a float is rounded to what it shows.
 * @param flags ImGuiSliderFlags.
 * @return Whether the value changed.
 */
drag_behavior_t :: fn[TYPE, SIGNEDTYPE = scalar_signed_type_of(TYPE), FLOATTYPE = scalar_float_type_of(TYPE)](
    g : ptr[mut ImGuiContext],
    data_type : ImGuiDataType,
    v : ptr[mut TYPE],
    v_speed_in : f32,
    v_min : TYPE,
    v_max : TYPE,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    v_speed := v_speed_in
    axis :: if (flags & ImGuiSliderFlags_Vertical) != 0 { ImGuiAxis.Y } else { ImGuiAxis.X }
    is_bounded :: (v_min < v_max)
        || ((v_min == v_max) && (v_min != 0 || (flags & ImGuiSliderFlags_ClampZeroRange) != 0))
    is_wrapped :: is_bounded && (flags & ImGuiSliderFlags_WrapAround) != 0
    is_logarithmic :: (flags & ImGuiSliderFlags_Logarithmic) != 0
    is_floating_point :: (data_type == .Float) || (data_type == .Double)

    // Default tweak speed
    if v_speed == 0 && is_bounded && (cast[FLOATTYPE](v_max - v_min) < cast[FLOATTYPE](FLT_MAX)) {
        v_speed = cast[f32](cast[FLOATTYPE](v_max - v_min) * cast[FLOATTYPE](g.drag_speed_default_ratio))
    }

    /*
     * Inputs accumulates into g.drag_current_accum, which is flushed into the current value as soon as it makes a
     * difference with our precision settings
     */
    adjust_delta : f32 = 0
    if g.active_id_source == .Mouse
        && is_mouse_pos_valid(g)
        && is_mouse_drag_past_threshold(g, .Left, g.io.mouse_drag_threshold * DRAG_MOUSE_THRESHOLD_FACTOR) {
        adjust_delta = if axis == .Y { g.io.mouse_delta.y } else { g.io.mouse_delta.x }
        if g.io.key_alt && (flags & ImGuiSliderFlags_NoSpeedTweaks) == 0 {
            adjust_delta *= 1.0 / 100.0
        }
        if g.io.key_shift && (flags & ImGuiSliderFlags_NoSpeedTweaks) == 0 {
            adjust_delta *= 10.0
        }
    }
    else if g.active_id_source == .Keyboard || g.active_id_source == .Gamepad {
        decimal_precision :: if is_floating_point { im_parse_format_precision(format, 3) } else { 0 }
        tweak_slow :: is_key_down(
            g,
            if g.nav_input_source == .Gamepad {
                ImGuiKey_NavGamepadTweakSlow
            }
            else {
                cast[ImGuiKey](ImGuiKey_NavKeyboardTweakSlow)
            }
        )
        tweak_fast :: is_key_down(
            g,
            if g.nav_input_source == .Gamepad {
                ImGuiKey_NavGamepadTweakFast
            }
            else {
                cast[ImGuiKey](ImGuiKey_NavKeyboardTweakFast)
            }
        )
        tweak_factor : f32 = if (flags & ImGuiSliderFlags_NoSpeedTweaks) != 0 {
            1.0
        }
        else if tweak_slow {
            1.0 / 10.0
        }
        else if tweak_fast {
            10.0
        }
        else {
            1.0
        }
        adjust_delta = get_nav_tweak_pressed_amount(g, axis) * tweak_factor
        v_speed = max(v_speed, get_minimum_step_at_decimal_precision(decimal_precision))
    }
    adjust_delta *= v_speed

    /*
     * For vertical drag we currently assume that Up=higher value (like we do with vertical sliders). This may become
     * a parameter.
     */
    if axis == .Y {
        adjust_delta = -adjust_delta
    }

    // For logarithmic use our range is effectively 0..1 so scale the delta into that range
    if is_logarithmic
        && (cast[FLOATTYPE](v_max - v_min) < cast[FLOATTYPE](FLT_MAX))
        && (cast[f32](v_max - v_min) > 0.000001) {
        // Epsilon to avoid /0
        adjust_delta /= cast[f32](v_max - v_min)
    }

    /*
     * Clear current value on activation
     * Avoid altering values and clamping when we are _already_ past the limits and heading in the same direction, so
     * e.g. if range is 0..255, current value is 300 and we are pushing to the right side, keep the 300.
     */
    is_just_activated :: g.active_id_is_just_activated
    is_already_past_limits_and_pushing_outward :: is_bounded
        && !is_wrapped
        && ((v^ >= v_max && adjust_delta > 0) || (v^ <= v_min && adjust_delta < 0))
    if is_just_activated || is_already_past_limits_and_pushing_outward {
        g.drag_current_accum = 0
        g.drag_current_accum_dirty = false
    }
    else if adjust_delta != 0 {
        g.drag_current_accum += adjust_delta
        g.drag_current_accum_dirty = true
    }

    if !g.drag_current_accum_dirty {
        return false
    }

    v_cur := v^
    v_old_ref_for_accum_remainder : FLOATTYPE = 0

    // Only valid when is_logarithmic is true
    logarithmic_zero_epsilon : f32 = 0
    // Drag widgets have no deadzone (as it doesn't make sense)
    zero_deadzone_halfsize : f32 : 0
    if is_logarithmic {
        /*
         * When using logarithmic sliders, we need to clamp to avoid hitting zero, but our choice of clamp value greatly
         * affects slider precision. We attempt to use the specified precision to estimate a good lower bound.
         */
        decimal_precision :: if is_floating_point { im_parse_format_precision(format, 3) } else { 1 }
        logarithmic_zero_epsilon = math.power(cast[f32](0.1), cast[f32](decimal_precision))

        // Convert to parametric space, apply delta, convert back
        v_old_parametric :: scale_ratio_from_value_t(
            data_type,
            v_cur,
            v_min,
            v_max,
            logarithmic_zero_epsilon,
            zero_deadzone_halfsize
        )
        v_new_parametric :: v_old_parametric + g.drag_current_accum
        v_cur = scale_value_from_ratio_t(
            data_type,
            v_new_parametric,
            v_min,
            v_max,
            logarithmic_zero_epsilon,
            zero_deadzone_halfsize
        )
        v_old_ref_for_accum_remainder = cast[FLOATTYPE](v_old_parametric)
    }
    else {
        v_cur += cast[TYPE](cast[SIGNEDTYPE](g.drag_current_accum))
    }

    // Round to user desired precision based on format string
    if is_floating_point && (flags & ImGuiSliderFlags_NoRoundToFormat) == 0 {
        v_cur = round_scalar_with_format_t(format, data_type, v_cur)
    }

    // Preserve remainder after rounding has been applied. This also allow slow tweaking of values.
    g.drag_current_accum_dirty = false
    if is_logarithmic {
        // Convert to parametric space, apply delta, convert back
        v_new_parametric :: scale_ratio_from_value_t(
            data_type,
            v_cur,
            v_min,
            v_max,
            logarithmic_zero_epsilon,
            zero_deadzone_halfsize
        )
        g.drag_current_accum -= cast[f32](cast[FLOATTYPE](v_new_parametric) - v_old_ref_for_accum_remainder)
    }
    else {
        g.drag_current_accum -= cast[f32](cast[SIGNEDTYPE](v_cur) - cast[SIGNEDTYPE](v^))
    }

    // Lose zero sign for float/double
    if v_cur == 0 {
        v_cur = 0
    }

    if v^ != v_cur && is_bounded {
        if is_wrapped {
            // Wrap values
            range :: v_max - v_min + (if is_floating_point { cast[TYPE](0) } else { cast[TYPE](1) })
            offset := im_mod(cast[TYPE](v_cur - v_min), range)
            if offset < 0 {
                offset += range
            }
            v_cur = cast[TYPE](v_min + offset)
            // IM_ASSERT_PARANOID(v_cur >= v_min && v_cur <= v_max);
        }
        else {
            // Clamp values + handle overflow/wrap-around for integer types.
            if v_cur < v_min || (v_cur > v^ && adjust_delta < 0 && !is_floating_point) {
                v_cur = v_min
            }
            if v_cur > v_max || (v_cur < v^ && adjust_delta > 0 && !is_floating_point) {
                v_cur = v_max
            }
        }
    }

    // Apply result
    if v^ == v_cur {
        return false
    }
    v^ = v_cur
    return true
}

/**
 * ShortcutsForCancel: whether the active item is cancelled this frame, by Escape, the gamepad's cancel button, or a
 * right click let go.
 */
shortcuts_for_cancel :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> bool {
    is_cancel_with_keyboard :: shortcut_id(g, cast[ImGuiKeyChord](ImGuiKey.Escape), ImGuiInputFlags_None, id)
    is_cancel_with_gamepad :: (g.io.config_flags & ImGuiConfigFlags_NavEnableGamepad) != 0
        && (g.io.backend_flags & ImGuiBackendFlags_HasGamepad) != 0
        && shortcut_id(g, cast[ImGuiKeyChord](imgui_key_nav_gamepad_cancel(g)), ImGuiInputFlags_None, id)
    is_cancel_with_mouse :: is_mouse_released_id(g, .Right, id)
    if is_cancel_with_mouse {
        set_key_owner(g, ImGuiKey.MouseRight, id)
    }
    return is_cancel_with_keyboard || is_cancel_with_gamepad || is_cancel_with_mouse
}

/**
 * DragBehavior: the drag of the active item applied to its value, for any data type.
 *
 * @param id The item, which does nothing unless it's g.active_id.
 * @param data_type S8 to Double.
 * @param p_v The value, of data_type.
 * @param v_speed How much the value moves for a pixel of mouse movement.
 * @param p_min The lowest it goes, of data_type; null for the type's least.
 * @param p_max The highest it goes, of data_type; null for the type's most.
 * @param format The format it's shown with.
 * @param flags ImGuiSliderFlags.
 * @return Whether the value changed, by the drag or by cancelling back to the value it had when activated.
 */
drag_behavior :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    data_type : ImGuiDataType,
    p_v : mut rawptr,
    v_speed : f32,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags
) -> bool {
    // Read imgui.cpp "API BREAKING CHANGES" section for 1.78 if you hit this assert.
    assert(
        flags == 1 || (flags & ImGuiSliderFlags_InvalidMask_) == 0,
        "Invalid ImGuiSliderFlags flags! Has the legacy 'float power' argument been mistakenly cast to flags? Call function with ImGuiSliderFlags_Logarithmic flags instead."
    )

    // Things we can do easily outside the DragBehaviorT<> template, saves code generation.
    if g.active_id == id {
        if g.active_id_source == .Mouse && !g.io.mouse_down[0] {
            clear_active_id(g)
        }
        else if (g.active_id_source == .Keyboard || g.active_id_source == .Gamepad)
            && g.nav_activate_pressed_id == id
            && !g.active_id_is_just_activated {
            clear_active_id(g)
        }
        if shortcuts_for_cancel(g, id) && g.active_id == id {
            // Canceling action reverts to initial value
            data_size :: data_type_get_info(data_type).size
            value_changed :: !data_type_storage_equals(&g.active_id_value_on_activation, p_v, data_size)
            intrinsics.mem_copy(p_v, cast[rawptr](&g.active_id_value_on_activation), data_size)
            clear_active_id(g)
            return value_changed
        }
    }
    if g.active_id != id {
        return false
    }
    if (g.last_item_data.item_flags & ImGuiItemFlags_ReadOnly) != 0 || (flags & ImGuiSliderFlags_ReadOnly) != 0 {
        return false
    }

    match data_type {
        case .S8 => {
            v32 := cast[i32](cast[ptr[i8]](p_v)^)
            r :: drag_behavior_t(
                g,
                .S32,
                &v32,
                v_speed,
                if p_min != null { cast[i32](cast[ptr[i8]](p_min)^) } else { cast[i32](IM_S8_MIN) },
                if p_max != null { cast[i32](cast[ptr[i8]](p_max)^) } else { cast[i32](IM_S8_MAX) },
                format,
                flags
            )
            if r {
                cast[ptr[mut i8]](p_v)^ = cast[i8](v32)
            }
            return r
        }
        case .U8 => {
            v32 := cast[u32](cast[ptr[u8]](p_v)^)
            r :: drag_behavior_t(
                g,
                .U32,
                &v32,
                v_speed,
                if p_min != null { cast[u32](cast[ptr[u8]](p_min)^) } else { cast[u32](IM_U8_MIN) },
                if p_max != null { cast[u32](cast[ptr[u8]](p_max)^) } else { cast[u32](IM_U8_MAX) },
                format,
                flags
            )
            if r {
                cast[ptr[mut u8]](p_v)^ = cast[u8](v32)
            }
            return r
        }
        case .S16 => {
            v32 := cast[i32](cast[ptr[i16]](p_v)^)
            r :: drag_behavior_t(
                g,
                .S32,
                &v32,
                v_speed,
                if p_min != null { cast[i32](cast[ptr[i16]](p_min)^) } else { cast[i32](IM_S16_MIN) },
                if p_max != null { cast[i32](cast[ptr[i16]](p_max)^) } else { cast[i32](IM_S16_MAX) },
                format,
                flags
            )
            if r {
                cast[ptr[mut i16]](p_v)^ = cast[i16](v32)
            }
            return r
        }
        case .U16 => {
            v32 := cast[u32](cast[ptr[u16]](p_v)^)
            r :: drag_behavior_t(
                g,
                .U32,
                &v32,
                v_speed,
                if p_min != null { cast[u32](cast[ptr[u16]](p_min)^) } else { cast[u32](IM_U16_MIN) },
                if p_max != null { cast[u32](cast[ptr[u16]](p_max)^) } else { cast[u32](IM_U16_MAX) },
                format,
                flags
            )
            if r {
                cast[ptr[mut u16]](p_v)^ = cast[u16](v32)
            }
            return r
        }
        case .S32 => return drag_behavior_t(
            g,
            data_type,
            cast[ptr[mut i32]](p_v),
            v_speed,
            if p_min != null { cast[ptr[i32]](p_min)^ } else { IM_S32_MIN },
            if p_max != null { cast[ptr[i32]](p_max)^ } else { IM_S32_MAX },
            format,
            flags
        )
        case .U32 => return drag_behavior_t(
            g,
            data_type,
            cast[ptr[mut u32]](p_v),
            v_speed,
            if p_min != null { cast[ptr[u32]](p_min)^ } else { IM_U32_MIN },
            if p_max != null { cast[ptr[u32]](p_max)^ } else { IM_U32_MAX },
            format,
            flags
        )
        case .S64 => return drag_behavior_t(
            g,
            data_type,
            cast[ptr[mut i64]](p_v),
            v_speed,
            if p_min != null { cast[ptr[i64]](p_min)^ } else { IM_S64_MIN },
            if p_max != null { cast[ptr[i64]](p_max)^ } else { IM_S64_MAX },
            format,
            flags
        )
        case .U64 => return drag_behavior_t(
            g,
            data_type,
            cast[ptr[mut u64]](p_v),
            v_speed,
            if p_min != null { cast[ptr[u64]](p_min)^ } else { IM_U64_MIN },
            if p_max != null { cast[ptr[u64]](p_max)^ } else { IM_U64_MAX },
            format,
            flags
        )
        case .Float => return drag_behavior_t(
            g,
            data_type,
            cast[ptr[mut f32]](p_v),
            v_speed,
            if p_min != null { cast[ptr[f32]](p_min)^ } else { -FLT_MAX },
            if p_max != null { cast[ptr[f32]](p_max)^ } else { FLT_MAX },
            format,
            flags
        )
        case .Double => return drag_behavior_t(
            g,
            data_type,
            cast[ptr[mut f64]](p_v),
            v_speed,
            if p_min != null { cast[ptr[f64]](p_min)^ } else { -DBL_MAX },
            if p_max != null { cast[ptr[f64]](p_max)^ } else { DBL_MAX },
            format,
            flags
        )
        case _ => {}
    }
    assert(false, "DragBehavior: not a scalar data type")
    return false
}

// Only clamp Ctrl+Click input when ImGuiSliderFlags_ClampOnInput is set (generally via ImGuiSliderFlags_AlwaysClamp)
temp_input_is_clamp_enabled :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiSliderFlags,
    data_type : ImGuiDataType,
    p_min : rawptr,
    p_max : rawptr
) -> bool {
    if (flags & ImGuiSliderFlags_ClampOnInput) != 0 && (p_min != null || p_max != null) {
        // -1 when *p_min < *p_max, == 0 when *p_min == *p_max
        clamp_range_dir :: if p_min != null && p_max != null { data_type_compare(data_type, p_min, p_max) } else { 0 }
        if p_min == null || p_max == null || clamp_range_dir < 0 {
            return true
        }
        if clamp_range_dir == 0 {
            return if data_type_is_zero(g, data_type, p_min) {
                (flags & ImGuiSliderFlags_ClampZeroRange) != 0
            }
            else {
                true
            }
        }
    }
    return false
}

/*
 * Note: p_data, p_min and p_max are _pointers_ to a memory address holding the data. For a Drag widget, p_min and p_max
 * are optional. Read code of e.g. DragFloat(), DragInt() etc. or examples in 'Demo->Widgets->Data Types' to understand
 * how to use this function directly.
 */
/**
 * DragScalar: a value of any data type, shown in a frame and changed by dragging the mouse across it.
 *
 * @param label Shown after the frame, up to any "##", and its ID within the window.
 * @param data_type S8 to Double.
 * @param p_data The value, of data_type.
 * @param v_speed How much the value moves for a pixel of mouse movement.
 * @param p_min The lowest it's dragged to, of data_type; null for the type's least.
 * @param p_max The highest it's dragged to, of data_type; null for the type's most.
 * @param format_in How it's shown, in Hemera's format syntax; null for the data type's default.
 * @param flags ImGuiSliderFlags.
 * @return Whether the value changed this frame.
 */
drag_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : mut rawptr,
    v_speed : f32 = 1.0,
    p_min : rawptr = null,
    p_max : rawptr = null,
    format_in : string? = null,
    flags : ImGuiSliderFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)
    w :: calc_item_width(g)
    color_marker :: if (g.next_item_data.has_flags & ImGuiNextItemDataFlags_HasColorMarker) != 0 {
        g.next_item_data.color_marker
    }
    else {
        0
    }

    label_end :: find_rendered_text_end(string_bytes(label))
    label_shown :: label[0..<min(label_end, label.count)]
    label_size :: calc_text_size(g, label_shown, false)
    frame_bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + f32.[w, label_size.y + style.frame_padding.y * 2]}
    total_bb :: ImRect.{
        frame_bb.min,
        frame_bb.max + f32.[if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0 }, 0]
    }

    temp_input_allowed :: (flags & ImGuiSliderFlags_NoInput) == 0
    item_size_rect(g, total_bb, style.frame_padding.y)
    if !item_add(g, total_bb, id, &frame_bb, if temp_input_allowed { ImGuiItemFlags_Inputable } else { 0 }) {
        return false
    }

    // Default format string when passing NULL
    format :: format_in or_else data_type_get_info(data_type).print_fmt

    hovered :: item_hoverable(g, frame_bb, id, g.last_item_data.item_flags)
    temp_input_is_active := temp_input_allowed && temp_input_is_active(g, id)
    if !temp_input_is_active {
        // Tabbing or Ctrl+Click on Drag turns it into an InputText
        clicked :: hovered && is_mouse_clicked_input_flags(g, .Left, ImGuiInputFlags_None, id)
        double_clicked :: hovered && g.io.mouse_clicked_count[0] == 2 && test_key_owner(g, ImGuiKey.MouseLeft, id)
        make_active :: clicked || double_clicked || g.nav_activate_id == id
        if make_active && (clicked || double_clicked) {
            set_key_owner(g, ImGuiKey.MouseLeft, id)
        }
        if make_active && temp_input_allowed {
            if (clicked && g.io.key_ctrl)
                || double_clicked
                || (g.nav_activate_id == id && (g.nav_activate_flags & ImGuiActivateFlags_PreferInput) != 0) {
                temp_input_is_active = true
            }
        }

        // (Optional) simple click (without moving) turns Drag into an InputText
        if g.io.config_drag_click_to_input_text && temp_input_allowed && !temp_input_is_active {
            if g.active_id == id
                && hovered
                && g.io.mouse_released[0]
                && !is_mouse_drag_past_threshold(g, .Left, g.io.mouse_drag_threshold * DRAG_MOUSE_THRESHOLD_FACTOR) {
                g.nav_activate_id = id
                g.nav_activate_flags = ImGuiActivateFlags_PreferInput
                temp_input_is_active = true
            }
        }

        // Store initial value (not used by main lib but available as a convenience but some mods e.g. to revert)
        if make_active {
            intrinsics.mem_copy(
                cast[mut rawptr](&g.active_id_value_on_activation),
                p_data,
                data_type_get_info(data_type).size
            )
        }

        if make_active && !temp_input_is_active {
            set_active_id(g, id, window)
            // Until KEYBOARD/GAMEPAD NAVIGATION is ported
            if IMGUI_NAVIGATION_PORTED {
                set_focus_id(g, id, window)
            }
            focus_window(g, window)
            g.active_id_using_nav_dir_mask = (1 << cast[u32](ImGuiDir.Left)) | (1 << cast[u32](ImGuiDir.Right))
        }
    }

    // Until WIDGETS' InputText is ported
    if temp_input_is_active && WIDGETS_INPUT_TEXT_PORTED {
        clamp_enabled :: temp_input_is_clamp_enabled(g, flags, data_type, p_min, p_max)
        return temp_input_scalar(
            g,
            frame_bb,
            id,
            label,
            data_type,
            p_data,
            format,
            if clamp_enabled { p_min } else { null },
            if clamp_enabled { p_max } else { null }
        )
    }

    // Draw frame
    frame_col :: get_color_u32(
        g,
        if g.active_id == id {
            ImGuiCol.FrameBgActive
        }
        else if hovered {
            ImGuiCol.FrameBgHovered
        }
        else {
            ImGuiCol.FrameBg
        }
    )
    render_nav_cursor(g, frame_bb, id)
    render_frame(g, frame_bb.min, frame_bb.max, frame_col, false, style.frame_rounding)
    if color_marker != 0 && style.color_marker_size > 0 {
        render_color_component_marker(g, frame_bb, get_color_u32_u32(g, color_marker), style.frame_rounding)
    }
    render_frame_border(g, frame_bb.min, frame_bb.max, g.style.frame_rounding)

    // Drag behavior
    value_changed :: drag_behavior(g, id, data_type, p_data, v_speed, p_min, p_max, format, flags)
    if value_changed {
        mark_item_edited(g, id)
    }

    // Display value using user-provided display format so user can add prefix/suffix/decorations to the value.
    is_mixed :: (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0
    value_buf : u8[64]
    value_format :: if is_mixed && (g.mixed_value_label is_some) { g.mixed_value_label or_else format } else { format }
    value_buf_end :: data_type_format_string(value_buf, data_type, p_data, value_format)
    if g.log_enabled {
        log_set_next_text_decoration(g, "{", "}")
    }
    if is_mixed {
        push_style_color(g, .Text, g.style.colors[cast[usize](ImGuiCol_TextMixedValue)])
    }
    render_text_clipped(
        g,
        frame_bb.min,
        frame_bb.max,
        string_of_bytes(value_buf[0..<min(cast[usize](value_buf_end), value_buf.count)]),
        null,
        f32.[0.5, 0.5]
    )
    if is_mixed {
        pop_style_color(g)
    }

    if label_size.x > 0 {
        render_text(
            g,
            f32.[frame_bb.max.x + style.item_inner_spacing.x, frame_bb.min.y + style.frame_padding.y],
            label_shown,
            false
        )
    }

    imgui_test_engine_item_info(
        g,
        id,
        label,
        g.last_item_data.status_flags | (if temp_input_allowed { ImGuiItemStatusFlags_Inputable } else { 0 })
    )
    return value_changed
}

/**
 * DragScalarN: components values of a data type side by side, each a drag_scalar, the label after them.
 *
 * @param p_data_in The first of components values of data_type, one after another.
 * @param components How many, at least 1 (4 at most with ImGuiSliderFlags_ColorMarkers).
 * @return Whether any changed this frame.
 */
drag_scalar_n :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data_in : mut rawptr,
    components : i32,
    v_speed : f32 = 1.0,
    p_min : rawptr = null,
    p_max : rawptr = null,
    format : string? = null,
    flags : ImGuiSliderFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    p_data := p_data_in
    value_changed := false
    begin_group(g)
    push_id(g, label)
    push_multi_items_widths(g, components, calc_item_width(g))
    type_size :: data_type_get_info(data_type).size
    for i in 0..<components {
        push_id_int(g, i)
        if i > 0 {
            same_line(g, 0, g.style.item_inner_spacing.x)
        }
        if (flags & ImGuiSliderFlags_ColorMarkers) != 0 {
            // Upstream indexes with i, out of bounds past 4 components; wrapped here
            set_next_item_color_marker(g, GDefaultRgbaColorMarkers[cast[usize](i) & 3])
        }
        value_changed |= drag_scalar(g, "", data_type, p_data, v_speed, p_min, p_max, format, flags)
        pop_id(g)
        pop_item_width(g)
        p_data = p_data + type_size
    }
    pop_id(g)

    label_end :: find_rendered_text_end(string_bytes(label))
    if label_end != 0 {
        same_line(g, 0, g.style.item_inner_spacing.x)
        text_ex(g, label[0..<min(label_end, label.count)], 0)
    }

    end_group(g)
    return value_changed
}

/**
 * DragFloat: a float changed by dragging. If v_min >= v_max we have no bound
 *
 * @param format How it's shown, in Hemera's format syntax: "%{.3}" for three decimals.
 */
drag_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32],
    v_speed : f32 = 1.0,
    v_min : f32 = 0.0,
    v_max : f32 = 0.0,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar(g, label, .Float, v, v_speed, &lowest, &highest, format, flags)
}

drag_float2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[2]],
    v_speed : f32 = 1.0,
    v_min : f32 = 0.0,
    v_max : f32 = 0.0,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar_n(g, label, .Float, v, 2, v_speed, &lowest, &highest, format, flags)
}

drag_float3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[3]],
    v_speed : f32 = 1.0,
    v_min : f32 = 0.0,
    v_max : f32 = 0.0,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar_n(g, label, .Float, v, 3, v_speed, &lowest, &highest, format, flags)
}

drag_float4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[4]],
    v_speed : f32 = 1.0,
    v_min : f32 = 0.0,
    v_max : f32 = 0.0,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar_n(g, label, .Float, v, 4, v_speed, &lowest, &highest, format, flags)
}

/**
 * DragFloatRange2: two floats, a range's least and most, each dragged no further than the other.
 * NB: You likely want to specify the ImGuiSliderFlags_AlwaysClamp when using this.
 *
 * @param format_max How the most is shown; null for format.
 */
drag_float_range2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v_current_min : ptr[mut f32],
    v_current_max : ptr[mut f32],
    v_speed : f32 = 1.0,
    v_min : f32 = 0.0,
    v_max : f32 = 0.0,
    format : string = "%{.3}",
    format_max : string? = null,
    flags : ImGuiSliderFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    push_id(g, label)
    begin_group(g)
    push_multi_items_widths(g, 2, calc_item_width(g))

    min_min := if v_min >= v_max { -FLT_MAX } else { v_min }
    min_max := if v_min >= v_max { v_current_max^ } else { min(v_max, v_current_max^) }
    min_flags :: flags | (if min_min == min_max { ImGuiSliderFlags_ReadOnly } else { 0 })
    value_changed := drag_scalar(g, "##min", .Float, v_current_min, v_speed, &min_min, &min_max, format, min_flags)
    pop_item_width(g)
    same_line(g, 0, g.style.item_inner_spacing.x)

    max_min := if v_min >= v_max { v_current_min^ } else { max(v_min, v_current_min^) }
    max_max := if v_min >= v_max { FLT_MAX } else { v_max }
    max_flags :: flags | (if max_min == max_max { ImGuiSliderFlags_ReadOnly } else { 0 })
    value_changed |= drag_scalar(
        g,
        "##max",
        .Float,
        v_current_max,
        v_speed,
        &max_min,
        &max_max,
        format_max or_else format,
        max_flags
    )
    pop_item_width(g)
    same_line(g, 0, g.style.item_inner_spacing.x)

    text_ex(g, label[0..<min(find_rendered_text_end(string_bytes(label)), label.count)], 0)
    end_group(g)
    pop_id(g)

    return value_changed
}

/**
 * DragInt: an int changed by dragging. If v_min >= v_max we have no bound
 * NB: v_speed is float to allow adjusting the drag speed with more precision
 */
drag_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32],
    v_speed : f32 = 1.0,
    v_min : i32 = 0,
    v_max : i32 = 0,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar(g, label, .S32, v, v_speed, &lowest, &highest, format, flags)
}

drag_int2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[2]],
    v_speed : f32 = 1.0,
    v_min : i32 = 0,
    v_max : i32 = 0,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar_n(g, label, .S32, v, 2, v_speed, &lowest, &highest, format, flags)
}

drag_int3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[3]],
    v_speed : f32 = 1.0,
    v_min : i32 = 0,
    v_max : i32 = 0,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar_n(g, label, .S32, v, 3, v_speed, &lowest, &highest, format, flags)
}

drag_int4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[4]],
    v_speed : f32 = 1.0,
    v_min : i32 = 0,
    v_max : i32 = 0,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return drag_scalar_n(g, label, .S32, v, 4, v_speed, &lowest, &highest, format, flags)
}

/**
 * DragIntRange2: two ints, a range's least and most, each dragged no further than the other.
 * NB: You likely want to specify the ImGuiSliderFlags_AlwaysClamp when using this.
 *
 * @param format_max How the most is shown; null for format.
 */
drag_int_range2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v_current_min : ptr[mut i32],
    v_current_max : ptr[mut i32],
    v_speed : f32 = 1.0,
    v_min : i32 = 0,
    v_max : i32 = 0,
    format : string = "%",
    format_max : string? = null,
    flags : ImGuiSliderFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    push_id(g, label)
    begin_group(g)
    push_multi_items_widths(g, 2, calc_item_width(g))

    min_min :: if v_min >= v_max { INT_MIN } else { v_min }
    min_max :: if v_min >= v_max { v_current_max^ } else { min(v_max, v_current_max^) }
    min_flags :: flags | (if min_min == min_max { ImGuiSliderFlags_ReadOnly } else { 0 })
    value_changed := drag_int(g, "##min", v_current_min, v_speed, min_min, min_max, format, min_flags)
    pop_item_width(g)
    same_line(g, 0, g.style.item_inner_spacing.x)

    max_min :: if v_min >= v_max { v_current_min^ } else { max(v_min, v_current_min^) }
    max_max :: if v_min >= v_max { INT_MAX } else { v_max }
    max_flags :: flags | (if max_min == max_max { ImGuiSliderFlags_ReadOnly } else { 0 })
    value_changed |= drag_int(
        g,
        "##max",
        v_current_max,
        v_speed,
        max_min,
        max_max,
        format_max or_else format,
        max_flags
    )
    pop_item_width(g)
    same_line(g, 0, g.style.item_inner_spacing.x)

    text_ex(g, label[0..<min(find_rendered_text_end(string_bytes(label)), label.count)], 0)
    end_group(g)
    pop_id(g)

    return value_changed
}
