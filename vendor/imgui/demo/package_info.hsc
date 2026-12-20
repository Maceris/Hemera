/**
 * Dear ImGui's demo window, imgui_demo.cpp, ported to Hemera over vendor:imgui: ShowDemoWindow and what it shows.
 *
 * Upstream's statics are the caller's: a DemoState holds each demo function's, so a program keeps one and passes it
 * each frame, `imgui_demo.show_demo_window(g, &state, &show)`, then frees it with free_demo_state.
 *
 * Ported: all of it, the helpers, ShowDemoWindow, its menu bar, the tree and image viewer helpers, every
 * DemoWindowWidgets* section and DemoWindowWidgets, DemoWindowLayout, DemoWindowPopups, DemoWindowTables,
 * DemoWindowColumns, DemoWindowInputs, the about window, the style selector and editor, the user guide and every
 * example app. Every section of vendor:imgui it calls is ported, so nothing in it is gated.
 */
package imgui_demo

import tiers from "std:tiers"

/** The package's tier, Allocating, as vendor:imgui's. */
PACKAGE_TIER :: tiers.Tier.Allocating
