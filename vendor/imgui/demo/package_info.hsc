/**
 * Dear ImGui's demo window, imgui_demo.cpp, ported to Hemera over vendor:imgui: ShowDemoWindow and what it shows.
 *
 * Upstream's statics are the caller's: a DemoState holds each demo function's, so a program keeps one and passes it
 * each frame, `imgui_demo.show_demo_window(g, &state, &show)`, then frees it with free_demo_state.
 *
 * In progress. Ported: the helpers, ShowDemoWindow, its menu bar, the tree and image viewer helpers, every
 * DemoWindowWidgets* section and DemoWindowWidgets, DemoWindowLayout, DemoWindowPopups, DemoWindowTables,
 * DemoWindowColumns, DemoWindowInputs, the user guide and every example app. Each file says what in it is still
 * waiting on the library: a call into a section of vendor:imgui that isn't ported yet (Logging, Metrics, Debug Log,
 * the debug tools) is gated on that section's *_PORTED constant, showing a line saying so, until it lands. Not ported
 * yet, and gated where ShowDemoWindow calls them, each on its file's *_PORTED constant: the about window and the style
 * editor.
 */
package imgui_demo

import tiers from "std:tiers"

/** The package's tier, Allocating, as vendor:imgui's. */
PACKAGE_TIER :: tiers.Tier.Allocating
