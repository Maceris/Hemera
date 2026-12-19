package imgui

import intrinsics from "base:intrinsics"
import math from "std:math"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: SliderScalar, SliderFloat, SliderInt, etc.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_SLIDER_PORTED :: true

// [SECTION] Widgets: SliderScalar, SliderFloat, SliderInt, etc.

/**
 * Convert a value v in the output space of a slider into a parametric position on the slider itself (the logical
 * opposite of ScaleValueFromRatioT)
 *
 * @tparam TYPE The value's type: i32, u32, i64, u64, f32 or f64.
 * @tparam SIGNEDTYPE The signed type of TYPE's width, or TYPE for floats; derived from TYPE.
 * @tparam FLOATTYPE f32, or f64 for the 64-bit types; derived from TYPE.
 * @param v The value, clamped to the range first.
 * @param v_min_in The value at ratio 0; it may be above v_max, for a range that's backwards.
 * @param v_max_in The value at ratio 1.
 * @param logarithmic_zero_epsilon Above 0 for a logarithmic scale: how near 0 values are taken to be; 0 for linear.
 * @param zero_deadzone_halfsize Half of the ratio around 0 a logarithmic range across 0 snaps to 0 in.
 * @return The ratio, 0 to 1; 0 when v_min is v_max.
 */
scale_ratio_from_value_t :: fn[TYPE, SIGNEDTYPE = scalar_signed_type_of(TYPE), FLOATTYPE = scalar_float_type_of(TYPE)](
    data_type : ImGuiDataType,
    v : TYPE,
    v_min_in : TYPE,
    v_max_in : TYPE,
    logarithmic_zero_epsilon : f32,
    zero_deadzone_halfsize : f32
) -> f32 {
    v_min := v_min_in
    v_max := v_max_in
    if v_min == v_max {
        return 0.0
    }

    v_clamped :: if v_min < v_max { clamp(v, v_min, v_max) } else { clamp(v, v_max, v_min) }
    // == is_logarithmic from caller
    if logarithmic_zero_epsilon > 0.0 {
        flipped :: v_max < v_min

        // Handle the case where the range is backwards
        if flipped {
            swapped :: v_min
            v_min = v_max
            v_max = swapped
        }

        // Fudge min/max to avoid getting close to log(0)
        epsilon :: cast[FLOATTYPE](logarithmic_zero_epsilon)
        v_min_fudged := if abs(cast[FLOATTYPE](v_min)) < epsilon {
            if v_min < 0 {
                -epsilon
            }
            else {
                epsilon
            }
        }
        else {
            cast[FLOATTYPE](v_min)
        }
        v_max_fudged := if abs(cast[FLOATTYPE](v_max)) < epsilon {
            if v_max < 0 {
                -epsilon
            }
            else {
                epsilon
            }
        }
        else {
            cast[FLOATTYPE](v_max)
        }

        /*
         * Awkward special cases - we need ranges of the form (-100 .. 0) to convert to (-100 .. -epsilon), not (-100 ..
         * epsilon)
         */
        if (v_min == 0) && (v_max < 0) {
            v_min_fudged = -epsilon
        }
        else if (v_max == 0) && (v_min < 0) {
            v_max_fudged = -epsilon
        }

        result : f32 = 0
        if cast[FLOATTYPE](v_clamped) <= v_min_fudged {
            // Workaround for values that are in-range but below our fudge
            result = 0.0
        }
        else if cast[FLOATTYPE](v_clamped) >= v_max_fudged {
            // Workaround for values that are in-range but above our fudge
            result = 1.0
        }
        else if (cast[FLOATTYPE](v_min) * cast[FLOATTYPE](v_max)) < 0 {
            // Range crosses zero, so split into two portions
            /*
             * The zero point in parametric space.  There's an argument we should take the logarithmic nature into
             * account when calculating this, but for now this should do (and the most common case of a symmetrical
             * range works fine)
             */
            zero_point_center :: (-cast[f32](v_min)) / (cast[f32](v_max) - cast[f32](v_min))
            zero_point_snap_l :: zero_point_center - zero_deadzone_halfsize
            zero_point_snap_r :: zero_point_center + zero_deadzone_halfsize
            if v == 0 {
                // Special case for exactly zero
                result = zero_point_center
            }
            else if v < 0 {
                result = (1.0
                    - cast[f32](math.log(-cast[FLOATTYPE](v_clamped) / epsilon) / math.log(-v_min_fudged / epsilon)))
                    * zero_point_snap_l
            }
            else {
                result = zero_point_snap_r
                    + (cast[f32](math.log(cast[FLOATTYPE](v_clamped) / epsilon) / math.log(v_max_fudged / epsilon))
                        * (1.0 - zero_point_snap_r))
            }
        }
        else if (v_min < 0) || (v_max < 0) {
            // Entirely negative slider
            result = 1.0
                - cast[f32](math.log(-cast[FLOATTYPE](v_clamped) / -v_max_fudged)
                    / math.log(-v_min_fudged / -v_max_fudged))
        }
        else {
            result = cast[f32](math.log(cast[FLOATTYPE](v_clamped) / v_min_fudged)
                / math.log(v_max_fudged / v_min_fudged))
        }

        return if flipped { 1.0 - result } else { result }
    }
    else {
        // Linear slider
        return cast[f32](cast[FLOATTYPE](cast[SIGNEDTYPE](v_clamped - v_min))
            / cast[FLOATTYPE](cast[SIGNEDTYPE](v_max - v_min)))
    }
}

/**
 * Convert a parametric position on a slider into a value v in the output space (the logical opposite of
 * ScaleRatioFromValueT)
 *
 * @param data_type The data type TYPE is.
 * @param t The ratio: 0 or below is v_min, 1 or above v_max.
 * @param v_min The value at ratio 0; it may be above v_max.
 * @param v_max The value at ratio 1.
 * @param logarithmic_zero_epsilon Above 0 for a logarithmic scale; 0 for linear.
 * @param zero_deadzone_halfsize Half of the ratio around 0 a logarithmic range across 0 gives exactly 0 in.
 * @return The value; an integer is rounded to the nearest, so a click matches the grab drawn.
 */
scale_value_from_ratio_t :: fn[TYPE, SIGNEDTYPE = scalar_signed_type_of(TYPE), FLOATTYPE = scalar_float_type_of(TYPE)](
    data_type : ImGuiDataType,
    t : f32,
    v_min : TYPE,
    v_max : TYPE,
    logarithmic_zero_epsilon : f32,
    zero_deadzone_halfsize : f32
) -> TYPE {
    /*
     * We special-case the extents because otherwise our logarithmic fudging can lead to "mathematically correct"
     * but non-intuitive behaviors like a fully-left slider not actually reaching the minimum value. Also generally
     * simpler.
     */
    if t <= 0.0 || v_min == v_max {
        return v_min
    }
    if t >= 1.0 {
        return v_max
    }

    result : TYPE = 0
    // == is_logarithmic from caller
    if logarithmic_zero_epsilon > 0.0 {
        // Fudge min/max to avoid getting silly results close to zero
        epsilon :: cast[FLOATTYPE](logarithmic_zero_epsilon)
        v_min_fudged := if abs(cast[FLOATTYPE](v_min)) < epsilon {
            if v_min < 0 {
                -epsilon
            }
            else {
                epsilon
            }
        }
        else {
            cast[FLOATTYPE](v_min)
        }
        v_max_fudged := if abs(cast[FLOATTYPE](v_max)) < epsilon {
            if v_max < 0 {
                -epsilon
            }
            else {
                epsilon
            }
        }
        else {
            cast[FLOATTYPE](v_max)
        }

        // Check if range is "backwards"
        flipped :: v_max < v_min
        if flipped {
            swapped :: v_min_fudged
            v_min_fudged = v_max_fudged
            v_max_fudged = swapped
        }

        /*
         * Awkward special case - we need ranges of the form (-100 .. 0) to convert to (-100 .. -epsilon), not (-100 ..
         * epsilon)
         */
        if (v_max == 0) && (v_min < 0) {
            v_max_fudged = -epsilon
        }

        // t, but flipped if necessary to account for us flipping the range
        t_with_flip :: if flipped { 1.0 - t } else { t }

        if (cast[FLOATTYPE](v_min) * cast[FLOATTYPE](v_max)) < 0 {
            /*
             * Range crosses zero, so we have to do this in two parts
             * The zero point in parametric space
             */
            zero_point_center :: (-cast[f32](min(v_min, v_max))) / abs(cast[f32](v_max) - cast[f32](v_min))
            zero_point_snap_l :: zero_point_center - zero_deadzone_halfsize
            zero_point_snap_r :: zero_point_center + zero_deadzone_halfsize
            if t_with_flip >= zero_point_snap_l && t_with_flip <= zero_point_snap_r {
                // Special case to make getting exactly zero possible (the epsilon prevents it otherwise)
                result = 0
            }
            else if t_with_flip < zero_point_center {
                result = cast[TYPE](-(epsilon
                    * math.power(-v_min_fudged / epsilon, cast[FLOATTYPE](1.0 - (t_with_flip / zero_point_snap_l)))))
            }
            else {
                result = cast[TYPE](epsilon
                    * math.power(
                        v_max_fudged / epsilon,
                        cast[FLOATTYPE]((t_with_flip - zero_point_snap_r) / (1.0 - zero_point_snap_r))
                    ))
            }
        }
        else if (v_min < 0) || (v_max < 0) {
            // Entirely negative slider
            result = cast[TYPE](-(-v_max_fudged
                * math.power(-v_min_fudged / -v_max_fudged, cast[FLOATTYPE](1.0 - t_with_flip))))
        }
        else {
            result = cast[TYPE](v_min_fudged * math.power(v_max_fudged / v_min_fudged, cast[FLOATTYPE](t_with_flip)))
        }
    }
    else {
        // Linear slider
        is_floating_point :: (data_type == .Float) || (data_type == .Double)
        if is_floating_point {
            // ImLerp(v_min, v_max, t)
            result = cast[TYPE](cast[FLOATTYPE](v_min) + cast[FLOATTYPE](v_max - v_min) * cast[FLOATTYPE](t))
        }
        else {
            // t is already < 1.0 here
            /*
             * - For integer values we want the clicking position to match the grab box so we round above
             *   This code is carefully tuned to work with large values (e.g. high ranges of U64) while preserving this
             *   property..
             * - Not doing a *1.0 multiply at the end of a range as it tends to be lossy. While absolute aiming at a
             *   large s64/u64 range is going to be imprecise anyway, with this check we at least make the edge values
             *   match expected limits.
             */
            v_new_off_f :: cast[FLOATTYPE](cast[SIGNEDTYPE](v_max - v_min)) * cast[FLOATTYPE](t)
            half :: cast[FLOATTYPE](if v_min > v_max { -0.5 } else { 0.5 })
            result = cast[TYPE](cast[SIGNEDTYPE](v_min) + cast[SIGNEDTYPE](v_new_off_f + half))
        }
    }

    return result
}

/*
 * FIXME: Try to move more of the code into shared SliderBehavior()
 */
/**
 * SliderBehaviorT: the active slider's input applied to its value, and where its grab is.
 *
 * @param bb The slider's frame.
 * @param id The item.
 * @param data_type The data type TYPE is.
 * @param v The value, set from the mouse's position along the frame while the item is active.
 * @param v_min The value at the frame's start (bottom, for a vertical slider).
 * @param v_max The value at its end.
 * @param format The format it's shown with: a float is rounded to what it shows.
 * @param flags ImGuiSliderFlags.
 * @param out_grab_bb Set to the grab's rectangle; empty, at bb.min, for a frame under a pixel long.
 * @return Whether the value changed.
 */
slider_behavior_t :: fn[TYPE, SIGNEDTYPE = scalar_signed_type_of(TYPE), FLOATTYPE = scalar_float_type_of(TYPE)](
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    data_type : ImGuiDataType,
    v : ptr[mut TYPE],
    v_min : TYPE,
    v_max : TYPE,
    format : string,
    flags : ImGuiSliderFlags,
    out_grab_bb : ptr[mut ImRect]
) -> bool {
    style :: &g.style

    axis :: if (flags & ImGuiSliderFlags_Vertical) != 0 { ImGuiAxis.Y } else { ImGuiAxis.X }
    is_logarithmic :: (flags & ImGuiSliderFlags_Logarithmic) != 0
    is_floating_point :: (data_type == .Float) || (data_type == .Double)
    // We don't need high precision for what we do with it.
    v_range_f :: cast[f32](if v_min < v_max { v_max - v_min } else { v_min - v_max })

    /*
     * Calculate bounds
     * FIXME: Should be part of style.
     */
    grab_padding : f32 : 2.0
    bb_min_axis :: if axis == .Y { bb.min.y } else { bb.min.x }
    bb_max_axis :: if axis == .Y { bb.max.y } else { bb.max.x }
    slider_sz :: (bb_max_axis - bb_min_axis) - grab_padding * 2.0
    grab_sz := style.grab_min_size
    // v_range_f < 0 may happen on integer overflows
    if !is_floating_point && v_range_f >= 0.0 {
        // For integer sliders: if possible have the grab size represent 1 unit
        grab_sz = max(slider_sz / (v_range_f + 1), style.grab_min_size)
    }
    grab_sz = min(grab_sz, slider_sz)
    slider_usable_sz :: slider_sz - grab_sz
    slider_usable_pos_min :: bb_min_axis + grab_padding + grab_sz * 0.5
    slider_usable_pos_max :: bb_max_axis - grab_padding - grab_sz * 0.5

    // Only valid when is_logarithmic is true
    logarithmic_zero_epsilon : f32 = 0.0
    // Only valid when is_logarithmic is true
    zero_deadzone_halfsize : f32 = 0.0
    if is_logarithmic {
        /*
         * When using logarithmic sliders, we need to clamp to avoid hitting zero, but our choice of clamp value greatly
         * affects slider precision. We attempt to use the specified precision to estimate a good lower bound.
         */
        decimal_precision :: if is_floating_point { im_parse_format_precision(format, 3) } else { 1 }
        logarithmic_zero_epsilon = math.power(cast[f32](0.1), cast[f32](decimal_precision))
        zero_deadzone_halfsize = (style.log_slider_deadzone * 0.5) / max(slider_usable_sz, 1.0)
    }

    // Process interacting with the slider
    value_changed := false
    if g.active_id == id {
        set_new_value := false
        clicked_t : f32 = 0.0
        if g.active_id_source == .Mouse {
            mouse_pos :: if axis == .Y { g.io.mouse_pos.y } else { g.io.mouse_pos.x }
            if g.active_id_is_just_activated {
                grab_t := scale_ratio_from_value_t(
                    data_type,
                    v^,
                    v_min,
                    v_max,
                    logarithmic_zero_epsilon,
                    zero_deadzone_halfsize
                )
                if axis == .Y {
                    grab_t = 1.0 - grab_t
                }
                grab_pos :: slider_usable_pos_min + (slider_usable_pos_max - slider_usable_pos_min) * grab_t
                // No harm being extra generous here.
                clicked_around_grab :: (mouse_pos >= grab_pos - grab_sz * 0.5 - 1.0)
                    && (mouse_pos <= grab_pos + grab_sz * 0.5 + 1.0)
                g.slider_grab_click_offset = if clicked_around_grab && is_floating_point {
                    mouse_pos - grab_pos
                }
                else {
                    0.0
                }
            }
            if slider_usable_sz > 0.0 {
                clicked_t = im_saturate(
                    (mouse_pos - g.slider_grab_click_offset - slider_usable_pos_min) / slider_usable_sz
                )
            }
            if axis == .Y {
                clicked_t = 1.0 - clicked_t
            }
            set_new_value = true
        }
        else if g.active_id_source == .Keyboard || g.active_id_source == .Gamepad {
            input_delta := if axis == .X {
                get_nav_tweak_pressed_amount(g, axis)
            }
            else {
                -get_nav_tweak_pressed_amount(g, axis)
            }
            if input_delta != 0.0 {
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
                decimal_precision :: if is_floating_point { im_parse_format_precision(format, 3) } else { 0 }
                if decimal_precision > 0 {
                    // Keyboard/Gamepad tweak speeds in % of slider bounds
                    input_delta /= 100.0
                    if tweak_slow {
                        input_delta /= 10.0
                    }
                }
                else {
                    if (v_range_f >= -100.0 && v_range_f <= 100.0 && v_range_f != 0.0) || tweak_slow {
                        // Keyboard/Gamepad tweak speeds in integer steps
                        input_delta = (if input_delta < 0.0 { cast[f32](-1.0) } else { cast[f32](1.0) }) / v_range_f
                    }
                    else {
                        input_delta /= 100.0
                    }
                }
                if tweak_fast {
                    input_delta *= 10.0
                }

                g.slider_current_accum += input_delta
                g.slider_current_accum_dirty = true
            }

            delta :: g.slider_current_accum
            if g.slider_current_accum_dirty {
                clicked_t = scale_ratio_from_value_t(
                    data_type,
                    v^,
                    v_min,
                    v_max,
                    logarithmic_zero_epsilon,
                    zero_deadzone_halfsize
                )

                if (clicked_t >= 1.0 && delta > 0.0) || (clicked_t <= 0.0 && delta < 0.0) {
                    // This is to avoid applying the saturation when already past the limits
                    set_new_value = false
                    // If pushing up against the limits, don't continue to accumulate
                    g.slider_current_accum = 0.0
                }
                else {
                    set_new_value = true
                    old_clicked_t :: clicked_t
                    clicked_t = im_saturate(clicked_t + delta)

                    /*
                     * Calculate what our "new" clicked_t will be, and thus how far we actually moved the slider, and
                     * subtract this from the accumulator
                     */
                    v_new := scale_value_from_ratio_t(
                        data_type,
                        clicked_t,
                        v_min,
                        v_max,
                        logarithmic_zero_epsilon,
                        zero_deadzone_halfsize
                    )
                    if is_floating_point && (flags & ImGuiSliderFlags_NoRoundToFormat) == 0 {
                        v_new = round_scalar_with_format_t(format, data_type, v_new)
                    }
                    new_clicked_t :: scale_ratio_from_value_t(
                        data_type,
                        v_new,
                        v_min,
                        v_max,
                        logarithmic_zero_epsilon,
                        zero_deadzone_halfsize
                    )

                    if delta > 0 {
                        g.slider_current_accum -= min(new_clicked_t - old_clicked_t, delta)
                    }
                    else {
                        g.slider_current_accum -= max(new_clicked_t - old_clicked_t, delta)
                    }
                }
                g.slider_current_accum_dirty = false
            }
        }

        if set_new_value {
            if (g.last_item_data.item_flags & ImGuiItemFlags_ReadOnly) != 0
                || (flags & ImGuiSliderFlags_ReadOnly) != 0 {
                set_new_value = false
            }
        }

        if set_new_value {
            v_new := scale_value_from_ratio_t(
                data_type,
                clicked_t,
                v_min,
                v_max,
                logarithmic_zero_epsilon,
                zero_deadzone_halfsize
            )

            // Round to user desired precision based on format string
            if is_floating_point && (flags & ImGuiSliderFlags_NoRoundToFormat) == 0 {
                v_new = round_scalar_with_format_t(format, data_type, v_new)
            }

            // Apply result
            if v^ != v_new {
                v^ = v_new
                value_changed = true
            }
        }
    }

    if slider_sz < 1.0 {
        out_grab_bb^ = ImRect.{bb.min, bb.min}
    }
    else {
        // Output grab position so it can be displayed by the caller
        grab_t := scale_ratio_from_value_t(
            data_type,
            v^,
            v_min,
            v_max,
            logarithmic_zero_epsilon,
            zero_deadzone_halfsize
        )
        if axis == .Y {
            grab_t = 1.0 - grab_t
        }
        grab_pos :: slider_usable_pos_min + (slider_usable_pos_max - slider_usable_pos_min) * grab_t
        if axis == .X {
            out_grab_bb^ = ImRect.{
                f32.[grab_pos - grab_sz * 0.5, bb.min.y + grab_padding],
                f32.[grab_pos + grab_sz * 0.5, bb.max.y - grab_padding]
            }
        }
        else {
            out_grab_bb^ = ImRect.{
                f32.[bb.min.x + grab_padding, grab_pos - grab_sz * 0.5],
                f32.[bb.max.x - grab_padding, grab_pos + grab_sz * 0.5]
            }
        }
    }

    return value_changed
}

/*
 * For 32-bit and larger types, slider bounds are limited to half the natural type range.
 * So e.g. an integer Slider between INT_MAX-10 and INT_MAX will fail, but an integer Slider between INT_MAX/2-10 and
 * INT_MAX/2 will be ok. It would be possible to lift that limitation with some work but it doesn't seem to be worth it
 * for sliders.
 */
/**
 * SliderBehavior: the active slider's input applied to its value, for any data type, and where its grab is.
 *
 * @param bb The slider's frame.
 * @param id The item, which only changes its value while it's g.active_id.
 * @param data_type S8 to Double.
 * @param p_v The value, of data_type.
 * @param p_min The value at the frame's start, of data_type; required.
 * @param p_max The value at its end, of data_type; required.
 * @param format The format it's shown with.
 * @param flags ImGuiSliderFlags; not ImGuiSliderFlags_WrapAround, which only drags take.
 * @param out_grab_bb Set to the grab's rectangle.
 * @return Whether the value changed, by the mouse or keys or by cancelling back to the value it had when activated.
 */
slider_behavior :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    data_type : ImGuiDataType,
    p_v : mut rawptr,
    p_min : rawptr,
    p_max : rawptr,
    format : string,
    flags : ImGuiSliderFlags,
    out_grab_bb : ptr[mut ImRect]
) -> bool {
    // Read imgui.cpp "API BREAKING CHANGES" section for 1.78 if you hit this assert.
    assert(
        flags == 1 || (flags & ImGuiSliderFlags_InvalidMask_) == 0,
        "Invalid ImGuiSliderFlags flags! Has the legacy 'float power' argument been mistakenly cast to flags? Call function with ImGuiSliderFlags_Logarithmic flags instead."
    )
    // Not supported by SliderXXX(), only by DragXXX()
    assert((flags & ImGuiSliderFlags_WrapAround) == 0, "SliderBehavior: ImGuiSliderFlags_WrapAround is only for drags")

    // Things we can do easily outside the SliderBehaviorT<> template, saves code generation.
    if g.active_id == id {
        if g.active_id_source == .Mouse && !g.io.mouse_down[0] {
            clear_active_id(g)
        }
        if g.active_id_source == .Keyboard || g.active_id_source == .Gamepad {
            if g.active_id_is_just_activated {
                // Reset any stored nav delta upon activation
                g.slider_current_accum = 0.0
                g.slider_current_accum_dirty = false
            }
            if g.nav_activate_pressed_id == id && !g.active_id_is_just_activated {
                clear_active_id(g)
            }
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

    match data_type {
        case .S8 => {
            v32 := cast[i32](cast[ptr[i8]](p_v)^)
            r :: slider_behavior_t(
                g,
                bb,
                id,
                .S32,
                &v32,
                cast[i32](cast[ptr[i8]](p_min)^),
                cast[i32](cast[ptr[i8]](p_max)^),
                format,
                flags,
                out_grab_bb
            )
            if r {
                cast[ptr[mut i8]](p_v)^ = cast[i8](v32)
            }
            return r
        }
        case .U8 => {
            v32 := cast[u32](cast[ptr[u8]](p_v)^)
            r :: slider_behavior_t(
                g,
                bb,
                id,
                .U32,
                &v32,
                cast[u32](cast[ptr[u8]](p_min)^),
                cast[u32](cast[ptr[u8]](p_max)^),
                format,
                flags,
                out_grab_bb
            )
            if r {
                cast[ptr[mut u8]](p_v)^ = cast[u8](v32)
            }
            return r
        }
        case .S16 => {
            v32 := cast[i32](cast[ptr[i16]](p_v)^)
            r :: slider_behavior_t(
                g,
                bb,
                id,
                .S32,
                &v32,
                cast[i32](cast[ptr[i16]](p_min)^),
                cast[i32](cast[ptr[i16]](p_max)^),
                format,
                flags,
                out_grab_bb
            )
            if r {
                cast[ptr[mut i16]](p_v)^ = cast[i16](v32)
            }
            return r
        }
        case .U16 => {
            v32 := cast[u32](cast[ptr[u16]](p_v)^)
            r :: slider_behavior_t(
                g,
                bb,
                id,
                .U32,
                &v32,
                cast[u32](cast[ptr[u16]](p_min)^),
                cast[u32](cast[ptr[u16]](p_max)^),
                format,
                flags,
                out_grab_bb
            )
            if r {
                cast[ptr[mut u16]](p_v)^ = cast[u16](v32)
            }
            return r
        }
        case .S32 => {
            assert(
                cast[ptr[i32]](p_min)^ >= IM_S32_MIN / 2 && cast[ptr[i32]](p_max)^ <= IM_S32_MAX / 2,
                "SliderBehavior: an S32 slider's bounds are within half the type's range"
            )
            return slider_behavior_t(
                g,
                bb,
                id,
                data_type,
                cast[ptr[mut i32]](p_v),
                cast[ptr[i32]](p_min)^,
                cast[ptr[i32]](p_max)^,
                format,
                flags,
                out_grab_bb
            )
        }
        case .U32 => {
            assert(
                cast[ptr[u32]](p_max)^ <= IM_U32_MAX / 2,
                "SliderBehavior: a U32 slider's bounds are within half the type's range"
            )
            return slider_behavior_t(
                g,
                bb,
                id,
                data_type,
                cast[ptr[mut u32]](p_v),
                cast[ptr[u32]](p_min)^,
                cast[ptr[u32]](p_max)^,
                format,
                flags,
                out_grab_bb
            )
        }
        case .S64 => {
            assert(
                cast[ptr[i64]](p_min)^ >= IM_S64_MIN / 2 && cast[ptr[i64]](p_max)^ <= IM_S64_MAX / 2,
                "SliderBehavior: an S64 slider's bounds are within half the type's range"
            )
            return slider_behavior_t(
                g,
                bb,
                id,
                data_type,
                cast[ptr[mut i64]](p_v),
                cast[ptr[i64]](p_min)^,
                cast[ptr[i64]](p_max)^,
                format,
                flags,
                out_grab_bb
            )
        }
        case .U64 => {
            assert(
                cast[ptr[u64]](p_max)^ <= IM_U64_MAX / 2,
                "SliderBehavior: a U64 slider's bounds are within half the type's range"
            )
            return slider_behavior_t(
                g,
                bb,
                id,
                data_type,
                cast[ptr[mut u64]](p_v),
                cast[ptr[u64]](p_min)^,
                cast[ptr[u64]](p_max)^,
                format,
                flags,
                out_grab_bb
            )
        }
        case .Float => {
            assert(
                cast[ptr[f32]](p_min)^ >= -FLT_MAX / 2.0 && cast[ptr[f32]](p_max)^ <= FLT_MAX / 2.0,
                "SliderBehavior: a Float slider's bounds are within half the type's range"
            )
            return slider_behavior_t(
                g,
                bb,
                id,
                data_type,
                cast[ptr[mut f32]](p_v),
                cast[ptr[f32]](p_min)^,
                cast[ptr[f32]](p_max)^,
                format,
                flags,
                out_grab_bb
            )
        }
        case .Double => {
            assert(
                cast[ptr[f64]](p_min)^ >= -DBL_MAX / 2.0 && cast[ptr[f64]](p_max)^ <= DBL_MAX / 2.0,
                "SliderBehavior: a Double slider's bounds are within half the type's range"
            )
            return slider_behavior_t(
                g,
                bb,
                id,
                data_type,
                cast[ptr[mut f64]](p_v),
                cast[ptr[f64]](p_min)^,
                cast[ptr[f64]](p_max)^,
                format,
                flags,
                out_grab_bb
            )
        }
        case _ => {}
    }
    assert(false, "SliderBehavior: not a scalar data type")
    return false
}

/*
 * Note: p_data, p_min and p_max are _pointers_ to a memory address holding the data. For a slider, they are all
 * required. Read code of e.g. SliderFloat(), SliderInt() etc. or examples in 'Demo->Widgets->Data Types' to understand
 * how to use this function directly.
 */
/**
 * SliderScalar: a value of any data type, shown in a frame with a grab, set by where it's clicked or dragged to.
 *
 * @param label Shown after the frame, up to any "##", and its ID within the window.
 * @param data_type S8 to Double.
 * @param p_data The value, of data_type.
 * @param p_min The value at the frame's left, of data_type.
 * @param p_max The value at its right, of data_type.
 * @param format_in How it's shown, in Hemera's format syntax; null for the data type's default.
 * @param flags ImGuiSliderFlags.
 * @return Whether the value changed this frame.
 */
slider_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    p_data : mut rawptr,
    p_min : rawptr,
    p_max : rawptr,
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
        // Tabbing or Ctrl+Click on Slider turns it into an input box
        clicked :: hovered && is_mouse_clicked_input_flags(g, .Left, ImGuiInputFlags_None, id)
        make_active :: clicked || g.nav_activate_id == id
        if make_active && clicked {
            set_key_owner(g, ImGuiKey.MouseLeft, id)
        }
        if make_active && temp_input_allowed {
            if (clicked && g.io.key_ctrl)
                || (g.nav_activate_id == id && (g.nav_activate_flags & ImGuiActivateFlags_PreferInput) != 0) {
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
            g.active_id_using_nav_dir_mask |= (1 << cast[u32](ImGuiDir.Left)) | (1 << cast[u32](ImGuiDir.Right))
        }
    }

    // Until WIDGETS' InputText is ported
    if temp_input_is_active && WIDGETS_INPUT_TEXT_PORTED {
        /*
         * Only clamp Ctrl+Click input when ImGuiSliderFlags_ClampOnInput is set (generally via
         * ImGuiSliderFlags_AlwaysClamp) Don't use TempInputIsClampEnabled()
         */
        clamp_enabled :: (flags & ImGuiSliderFlags_ClampOnInput) != 0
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

    // Slider behavior
    grab_bb : ImRect
    value_changed :: slider_behavior(g, frame_bb, id, data_type, p_data, p_min, p_max, format, flags, &grab_bb)
    if value_changed {
        mark_item_edited(g, id)
    }

    // Render grab
    if grab_bb.max.x > grab_bb.min.x {
        draw_list_add_rect_filled(
            window.draw_list,
            grab_bb.min,
            grab_bb.max,
            get_color_u32(g, if g.active_id == id { ImGuiCol.SliderGrabActive } else { ImGuiCol.SliderGrab }),
            style.grab_rounding
        )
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
 * Add multiple sliders on 1 line for compact edition of multiple components
 *
 * @param v_in The first of components values of data_type, one after another.
 * @param components How many, at least 1 (4 at most with ImGuiSliderFlags_ColorMarkers).
 * @return Whether any changed this frame.
 */
slider_scalar_n :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    data_type : ImGuiDataType,
    v_in : mut rawptr,
    components : i32,
    v_min : rawptr,
    v_max : rawptr,
    format : string? = null,
    flags : ImGuiSliderFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    v := v_in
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
        value_changed |= slider_scalar(g, "", data_type, v, v_min, v_max, format, flags)
        pop_id(g)
        pop_item_width(g)
        v = v + type_size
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
 * SliderFloat: a float set by a slider from v_min to v_max. adjust format to decorate the value with a prefix or a
 * suffix for in-slider labels or unit display.
 *
 * @param format How it's shown, in Hemera's format syntax: "%{.3}" for three decimals.
 */
slider_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32],
    v_min : f32,
    v_max : f32,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar(g, label, .Float, v, &lowest, &highest, format, flags)
}

slider_float2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[2]],
    v_min : f32,
    v_max : f32,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar_n(g, label, .Float, v, 2, &lowest, &highest, format, flags)
}

slider_float3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[3]],
    v_min : f32,
    v_max : f32,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar_n(g, label, .Float, v, 3, &lowest, &highest, format, flags)
}

slider_float4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut f32[4]],
    v_min : f32,
    v_max : f32,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar_n(g, label, .Float, v, 4, &lowest, &highest, format, flags)
}

/**
 * SliderAngle: an angle in radians, shown and set in degrees.
 *
 * @param format How the degrees are shown; upstream's "%.0f deg", Hemera's "%{.0} deg".
 */
slider_angle :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v_rad : ptr[mut f32],
    v_degrees_min : f32 = -360.0,
    v_degrees_max : f32 = +360.0,
    format : string = "%{.0} deg",
    flags : ImGuiSliderFlags = 0
) -> bool {
    v_deg := (v_rad^) * 360.0 / (2 * IM_PI)
    value_changed :: slider_float(g, label, &v_deg, v_degrees_min, v_degrees_max, format, flags)
    if value_changed {
        v_rad^ = v_deg * (2 * IM_PI) / 360.0
    }
    return value_changed
}

slider_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32],
    v_min : i32,
    v_max : i32,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar(g, label, .S32, v, &lowest, &highest, format, flags)
}

slider_int2 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[2]],
    v_min : i32,
    v_max : i32,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar_n(g, label, .S32, v, 2, &lowest, &highest, format, flags)
}

slider_int3 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[3]],
    v_min : i32,
    v_max : i32,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar_n(g, label, .S32, v, 3, &lowest, &highest, format, flags)
}

slider_int4 :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    v : ptr[mut i32[4]],
    v_min : i32,
    v_max : i32,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return slider_scalar_n(g, label, .S32, v, 4, &lowest, &highest, format, flags)
}

/**
 * VSliderScalar: a vertical slider of any data type, its minimum at the bottom.
 *
 * @param size The frame's size.
 * @param format_in How the value is shown; null for the data type's default.
 * @return Whether the value changed this frame.
 */
v_slider_scalar :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size : ImVec2,
    data_type : ImGuiDataType,
    p_data : mut rawptr,
    p_min : rawptr,
    p_max : rawptr,
    format_in : string? = null,
    flags : ImGuiSliderFlags = 0
) -> bool {
    window :: get_current_window(g)
    if window.skip_items {
        return false
    }

    style :: &g.style
    id :: window_get_id(g, window, label)

    label_end :: find_rendered_text_end(string_bytes(label))
    label_shown :: label[0..<min(label_end, label.count)]
    label_size :: calc_text_size(g, label_shown, false)
    frame_bb :: ImRect.{window.dc.cursor_pos, window.dc.cursor_pos + size}
    bb :: ImRect.{
        frame_bb.min,
        frame_bb.max + f32.[if label_size.x > 0 { style.item_inner_spacing.x + label_size.x } else { 0 }, 0]
    }

    item_size_rect(g, bb, style.frame_padding.y)
    if !item_add(g, frame_bb, id) {
        return false
    }

    // Default format string when passing NULL
    format :: format_in or_else data_type_get_info(data_type).print_fmt

    hovered :: item_hoverable(g, frame_bb, id, g.last_item_data.item_flags)
    clicked :: hovered && is_mouse_clicked_input_flags(g, .Left, ImGuiInputFlags_None, id)
    if clicked || g.nav_activate_id == id {
        if clicked {
            set_key_owner(g, ImGuiKey.MouseLeft, id)
        }
        set_active_id(g, id, window)
        // Until KEYBOARD/GAMEPAD NAVIGATION is ported
        if IMGUI_NAVIGATION_PORTED {
            set_focus_id(g, id, window)
        }
        focus_window(g, window)
        g.active_id_using_nav_dir_mask |= (1 << cast[u32](ImGuiDir.Up)) | (1 << cast[u32](ImGuiDir.Down))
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
    render_frame(g, frame_bb.min, frame_bb.max, frame_col, true, g.style.frame_rounding)

    // Slider behavior
    grab_bb : ImRect
    value_changed :: slider_behavior(
        g,
        frame_bb,
        id,
        data_type,
        p_data,
        p_min,
        p_max,
        format,
        flags | ImGuiSliderFlags_Vertical,
        &grab_bb
    )
    if value_changed {
        mark_item_edited(g, id)
    }

    // Render grab
    if grab_bb.max.y > grab_bb.min.y {
        draw_list_add_rect_filled(
            window.draw_list,
            grab_bb.min,
            grab_bb.max,
            get_color_u32(g, if g.active_id == id { ImGuiCol.SliderGrabActive } else { ImGuiCol.SliderGrab }),
            style.grab_rounding
        )
    }

    /*
     * Display value using user-provided display format so user can add prefix/suffix/decorations to the value.
     * For the vertical slider we allow centered text to overlap the frame padding
     */
    is_mixed :: (g.last_item_data.item_flags & ImGuiItemFlags_MixedValue) != 0
    value_buf : u8[64]
    value_format :: if is_mixed && (g.mixed_value_label is_some) { g.mixed_value_label or_else format } else { format }
    value_buf_end :: data_type_format_string(value_buf, data_type, p_data, value_format)
    if is_mixed {
        push_style_color(g, .Text, g.style.colors[cast[usize](ImGuiCol_TextMixedValue)])
    }
    render_text_clipped(
        g,
        f32.[frame_bb.min.x, frame_bb.min.y + style.frame_padding.y],
        frame_bb.max,
        string_of_bytes(value_buf[0..<min(cast[usize](value_buf_end), value_buf.count)]),
        null,
        f32.[0.5, 0.0]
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

    imgui_test_engine_item_info(g, id, label, g.last_item_data.status_flags)
    return value_changed
}

v_slider_float :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size : ImVec2,
    v : ptr[mut f32],
    v_min : f32,
    v_max : f32,
    format : string = "%{.3}",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return v_slider_scalar(g, label, size, .Float, v, &lowest, &highest, format, flags)
}

v_slider_int :: fn(
    g : ptr[mut ImGuiContext],
    label : string,
    size : ImVec2,
    v : ptr[mut i32],
    v_min : i32,
    v_max : i32,
    format : string = "%",
    flags : ImGuiSliderFlags = 0
) -> bool {
    lowest := v_min
    highest := v_max
    return v_slider_scalar(g, label, size, .S32, v, &lowest, &highest, format, flags)
}
