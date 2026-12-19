package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section User Guide / ShowUserGuide().
 */

/** Whether all of this section is ported. */
DEMO_USER_GUIDE_PORTED :: true

// [SECTION] User Guide / ShowUserGuide()

// We omit the ImGui:: prefix in this function, as we don't expect user to be copy and pasting this code.
show_user_guide :: fn(g : ptr[mut imgui.ImGuiContext]) {
    io :: imgui.get_io(g)
    imgui.bullet_text(g, "Double-click on title bar to collapse window.")
    imgui.bullet_text(
        g,
        "Click and drag on lower corner or border to resize window.\n"
            + "(double-click to auto fit window to its contents)"
    )
    imgui.bullet_text(g, "Ctrl+Click on a slider or drag box to input value as text.")
    imgui.bullet_text(g, "Tab/Shift+Tab to cycle through keyboard editable fields.")
    imgui.bullet_text(g, "Ctrl+Tab/Ctrl+Shift+Tab to focus windows.")
    if io.font_allow_user_scaling {
        imgui.bullet_text(g, "Ctrl+Mouse Wheel to zoom window contents.")
    }
    imgui.bullet_text(g, "While inputting text:\n")
    imgui.indent(g)
    imgui.bullet_text(g, "Ctrl+Left/Right to word jump.")
    imgui.bullet_text(g, "Ctrl+A or double-click to select all.")
    imgui.bullet_text(g, "Ctrl+X/C/V to use clipboard cut/copy/paste.")
    imgui.bullet_text(g, "Ctrl+Z to undo, Ctrl+Y/Ctrl+Shift+Z to redo.")
    imgui.bullet_text(g, "Escape to revert.")
    imgui.unindent(g)
    imgui.bullet_text(g, "With Keyboard controls enabled:")
    imgui.indent(g)
    imgui.bullet_text(g, "Arrow keys or Home/End/PageUp/PageDown to navigate.")
    imgui.bullet_text(g, "Space to activate a widget.")
    imgui.bullet_text(g, "Return to input text into a widget.")
    imgui.bullet_text(
        g,
        "Escape to deactivate a widget, close popup,\nexit a child window or the menu layer, clear focus."
    )
    imgui.bullet_text(g, "Alt to jump to the menu layer of a window.")
    imgui.bullet_text(g, "Menu or Shift+F10 to open a context menu.")
    imgui.unindent(g)
    imgui.bullet_text(g, "With Gamepad controls enabled:")
    imgui.indent(g)
    imgui.bullet_text(g, "D-Pad: Navigate / Tweak / Resize (in Windowing mode).")
    imgui.bullet_text(
        g,
        "% Face button: Activate / Open / Toggle. Hold: activate with text input.",
        if io.config_nav_swap_gamepad_buttons { "East" } else { "South" }
    )
    imgui.bullet_text(
        g,
        "% Face button: Cancel / Close / Exit.",
        if io.config_nav_swap_gamepad_buttons { "South" } else { "East" }
    )
    imgui.bullet_text(g, "West Face button: Toggle Menu. Hold for Windowing mode (Focus/Move/Resize windows).")
    imgui.bullet_text(g, "North Face button: Open Context Menu.")
    imgui.bullet_text(g, "L1/R1: Tweak Slower/Faster, Focus Previous/Next (in Windowing Mode).")
    imgui.unindent(g)
}
