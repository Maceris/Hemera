/**
 * A port of Dear ImGui (Omar Cornut and contributors, MIT, https://github.com/ocornut/imgui) to Hemera, in progress:
 * so far the spike, enough of it to measure what a full port costs. It has ImDrawList's tessellation (anti-aliased
 * polylines through a baked line texture, anti-aliased convex fills, rounded rectangles from the fast arc table), a
 * font atlas baked with std/fonts and std/canvas, the ID stack with upstream's CRC32c hashing, windows that can be
 * moved and collapsed, and Text and Button with upstream's ItemSize, ItemAdd, ItemHoverable and ButtonBehavior.
 * backends/cpu draws ImDrawData's triangles into BGRA pixels.
 *
 * It follows the docking branch at DEAR_IMGUI_COMMIT. README.md says how names are carried over, what stands in for
 * overloads, globals and printf, and how later upstream commits are brought over.
 *
 * Allocating: everything is in arrays from the context's allocator, which the context keeps.
 */
package imgui

import tiers from "std:tiers"

/** The package's tier, Allocating: it needs an allocator in the context, and std's canvas, fonts and math. */
PACKAGE_TIER :: tiers.Tier.Allocating

/** The upstream commit this port follows, on the docking branch of ocornut/imgui. */
DEAR_IMGUI_COMMIT :: "59cd7cafc206d694cc0564d440778af9940ab4be"

/** The upstream version at DEAR_IMGUI_COMMIT, as imgui.h's IMGUI_VERSION and IMGUI_VERSION_NUM say it. */
DEAR_IMGUI_VERSION :: "1.93.2 WIP"
DEAR_IMGUI_VERSION_NUM :: 19312
