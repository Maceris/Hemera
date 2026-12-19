package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section FORWARD DECLARATIONS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_FORWARD_DECLARATIONS_PORTED :: false

// [SECTION] FORWARD DECLARATIONS

/**
 * Using an arbitrary constant instead of e.g. ImHashStr("ViewportDefault", 0); so it's easier to spot in the debugger.
 * The exact value doesn't matter.
 */
IMGUI_VIEWPORT_DEFAULT_ID : ImGuiID : 0x11111111
