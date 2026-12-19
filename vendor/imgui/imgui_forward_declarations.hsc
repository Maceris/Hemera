package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section FORWARD DECLARATIONS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_FORWARD_DECLARATIONS_PORTED :: false

/*
 * imgui.cpp's static constants, from the end of its section INCLUDES, which has no file of its own.
 */

// Default font size if unspecified in both style.font_size_base and AddFontXXX() calls.
FONT_DEFAULT_SIZE_BASE : f32 : 20.0

/*
 * When using Ctrl+Tab (or Gamepad Square+L/R) we delay the visual a little in order to reduce visual noise doing a fast
 * switch.
 */
/** Time before the highlight and screen dimming starts fading in */
NAV_WINDOWING_HIGHLIGHT_DELAY : f32 : 0.20
/** Time before the window list starts to appear */
NAV_WINDOWING_LIST_APPEAR_DELAY : f32 : 0.15
/** Time to highlight an item activated by a shortcut. */
NAV_ACTIVATE_HIGHLIGHT_TIMER : f32 : 0.10
/** Time to hold activation button (e.g. FaceDown) to turn the activation into a text input. */
NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY : f32 : 0.60
/** Reduce visual noise by only highlighting the border after a certain time. */
WINDOWS_RESIZE_FROM_EDGES_FEEDBACK_TIMER : f32 : 0.04
/**
 * Lock scrolled window (so it doesn't pick child windows that are scrolling through) for a certain time, unless mouse
 * moved.
 */
WINDOWS_MOUSE_WHEEL_SCROLL_LOCK_TIMER : f32 : 0.70

// Tooltip offset
/** Multiplied by g.style.mouse_cursor_scale */
TOOLTIP_DEFAULT_OFFSET_MOUSE : ImVec2 : f32.[16, 10]
/** Multiplied by g.style.mouse_cursor_scale */
TOOLTIP_DEFAULT_OFFSET_TOUCH : ImVec2 : f32.[0, -20]
/** Multiplied by g.style.mouse_cursor_scale */
TOOLTIP_DEFAULT_PIVOT_TOUCH : ImVec2 : f32.[0.5, 1.0]

// Docking
/** For use with io.config_docking_transparent_payload. Apply to Viewport _or_ WindowBg in host viewport. */
DOCKING_TRANSPARENT_PAYLOAD_ALPHA : f32 : 0.50

// [SECTION] FORWARD DECLARATIONS

/**
 * Using an arbitrary constant instead of e.g. ImHashStr("ViewportDefault", 0); so it's easier to spot in the debugger.
 * The exact value doesn't matter.
 */
IMGUI_VIEWPORT_DEFAULT_ID : ImGuiID : 0x11111111
