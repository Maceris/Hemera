package imgui_demo

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsTooltips().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_TOOLTIPS_PORTED :: true

// [SECTION] DemoWindowWidgetsTooltips()

/** DemoWindowWidgetsTooltips's statics. */
DemoWindowWidgetsTooltipsState :: struct {
    arr : f32[7] = f32.[0.6, 0.1, 1.0, 0.5, 0.92, 0.1, 0.2],
    always_on : i32 = 0,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_tooltips_state :: fn(state : ptr[mut DemoWindowWidgetsTooltipsState]) {}

demo_window_widgets_tooltips :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowWidgetsTooltipsState]) {
    if imgui.tree_node(g, "Tooltips") {
        imgui_demo_marker(g, 4293, "Widgets/Tooltips")
        // Tooltips are windows following the mouse. They do not take focus away.
        imgui.separator_text(g, "General")

        /*
         * Typical use cases:
         * - Short-form (text only):      SetItemTooltip("Hello");
         * - Short-form (any contents):   if (BeginItemTooltip()) { Text("Hello"); EndTooltip(); }
         *
         * - Full-form (text only):       if (IsItemHovered(...)) { SetTooltip("Hello"); }
         * - Full-form (any contents):    if (IsItemHovered(...) && BeginTooltip()) { Text("Hello"); EndTooltip(); }
         */

        help_marker(
            g,
            "Tooltip are typically created by using a IsItemHovered() + SetTooltip() sequence.\n\n"
                + "We provide a helper SetItemTooltip() function to perform the two with standards flags."
        )

        sz :: f32.[-imgui.FLT_MIN, 0.0]

        _ = imgui.button(g, "Basic", sz)
        imgui.set_item_tooltip(g, "I am a tooltip")

        _ = imgui.button(g, "Fancy", sz)
        if imgui.begin_item_tooltip(g) {
            imgui.text(g, "I am a fancy tooltip")
            imgui.plot_lines(g, "Curve", &state.arr[0], cast[i32](state.arr.count))
            imgui.text(g, "Sin(time) = %{.6}", math.sin(cast[f32](imgui.get_time(g))))
            imgui.end_tooltip(g)
        }

        imgui.separator_text(g, "Always On")

        /*
         * Showcase NOT relying on a IsItemHovered() to emit a tooltip.
         * Here the tooltip is always emitted when 'always_on == true'.
         */
        _ = imgui.radio_button(g, "Off", &state.always_on, 0)
        imgui.same_line(g)
        _ = imgui.radio_button(g, "Always On (Simple)", &state.always_on, 1)
        imgui.same_line(g)
        _ = imgui.radio_button(g, "Always On (Advanced)", &state.always_on, 2)
        if state.always_on == 1 {
            imgui.set_tooltip(g, "I am following you around.")
        }
        else if state.always_on == 2 && imgui.begin_tooltip(g) {
            imgui.progress_bar(
                g,
                math.sin(cast[f32](imgui.get_time(g))) * 0.5 + 0.5,
                f32.[imgui.get_font_size(g) * 25, 0.0]
            )
            imgui.end_tooltip(g)
        }

        imgui.separator_text(g, "Custom")

        help_marker(
            g,
            "Passing ImGuiHoveredFlags_ForTooltip to IsItemHovered() is the preferred way to standardize "
                + "tooltip activation details across your application. You may however decide to use custom "
                + "flags for a specific tooltip instance."
        )

        /*
         * The following examples are passed for documentation purposes but may not be useful to most users.
         * Passing ImGuiHoveredFlags_ForTooltip to IsItemHovered() will pull ImGuiHoveredFlags flags values from
         * 'style.HoverFlagsForTooltipMouse' or 'style.HoverFlagsForTooltipNav' depending on whether mouse or
         * keyboard/gamepad is being used. With default settings, ImGuiHoveredFlags_ForTooltip is equivalent to
         * ImGuiHoveredFlags_DelayShort + ImGuiHoveredFlags_Stationary.
         */
        _ = imgui.button(g, "Manual", sz)
        if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_ForTooltip) {
            imgui.set_tooltip(g, "I am a manually emitted tooltip.")
        }

        _ = imgui.button(g, "DelayNone", sz)
        if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_DelayNone) {
            imgui.set_tooltip(g, "I am a tooltip with no delay.")
        }

        _ = imgui.button(g, "DelayShort", sz)
        if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_DelayShort | imgui.ImGuiHoveredFlags_NoSharedDelay) {
            imgui.set_tooltip(g, "I am a tooltip with a short delay (%{.2} sec).", imgui.get_style(g).hover_delay_short)
        }

        _ = imgui.button(g, "DelayLong", sz)
        if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_DelayNormal | imgui.ImGuiHoveredFlags_NoSharedDelay) {
            imgui.set_tooltip(g, "I am a tooltip with a long delay (%{.2} sec).", imgui.get_style(g).hover_delay_normal)
        }

        _ = imgui.button(g, "Stationary", sz)
        if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_Stationary) {
            imgui.set_tooltip(g, "I am a tooltip requiring mouse to be stationary before activating.")
        }

        /*
         * Using ImGuiHoveredFlags_ForTooltip will pull flags from 'style.HoverFlagsForTooltipMouse' or
         * 'style.HoverFlagsForTooltipNav', which default value include the ImGuiHoveredFlags_AllowWhenDisabled flag.
         */
        imgui.begin_disabled(g)
        _ = imgui.button(g, "Disabled item", sz)
        if imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_ForTooltip) {
            imgui.set_tooltip(g, "I am a tooltip for a disabled item.")
        }
        imgui.end_disabled(g)

        imgui.tree_pop(g)
    }
}
