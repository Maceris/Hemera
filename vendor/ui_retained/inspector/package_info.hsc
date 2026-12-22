/**
 * An inspector for a retained UI, over the program it's of: its nodes with their looks, rectangles and what markup
 * binds them to; what happened and which actions ran; scripts, what they wait for and where they're stopped; and
 * recording.
 *
 *     inspector :: ui_retained_inspector.make(ui)
 *     ui_retained_inspector.add_markup(inspector, markup)
 *     ui_retained_scripts_inspecting.connect(inspector, scripts) // with scripts
 *     // Each frame, after the program's own:
 *     ui_retained.frame(ui, g)
 *     ui_retained_inspector.frame(inspector, g)
 *
 * F12 opens and closes it (Options.key).
 *
 * - It's a retained UI itself, in markup (inspector.kdl), with nodes, actions and a theme of its own, so it's never
 *   among what it shows, and works while the program has a modal dialog up.
 * - Breakpoints: an action that's checked is held when an event's about to run it, with the program going on otherwise,
 *   until it's let go or dropped. An action a script or another action calls isn't held. A script stops at a line
 *   that's clicked in its source.
 * - It sees what happens from when it's made, open or not. Once it's freed the program's UI is as if it never was.
 */
package ui_retained_inspector

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is. */
PACKAGE_TIER :: tiers.Tier.Allocating
