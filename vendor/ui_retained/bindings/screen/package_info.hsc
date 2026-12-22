/**
 * A screen for the player to change a program's key bindings (vendor:ui_retained/bindings), over the program.
 *
 *     screen :: ui_retained_bindings_screen.make(bindings)
 *     // Each frame, after the program's own:
 *     ui_retained.frame(ui, g)
 *     ui_retained_bindings.update(bindings, g)
 *     ui_retained_bindings_screen.frame(screen, g)
 *     // From the program's menu:
 *     ui_retained_bindings_screen.open(screen)
 *
 * It lists the inputs by group, with a button for each one's keys that picks others: Escape leaves them. One that's
 * been changed can be put back, and one with the keys of another in the same place says whose.
 *
 * It's a retained UI itself, so its look is Screen.ui.theme, the program's to change before it's opened. For a screen
 * that's part of a program's own markup, give its data a field that points to Bindings.view, register
 * ui_retained_bindings.register_actions, and take screen.kdl as a start.
 */
package ui_retained_bindings_screen

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is. */
PACKAGE_TIER :: tiers.Tier.Allocating
