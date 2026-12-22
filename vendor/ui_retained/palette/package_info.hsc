/**
 * A command palette for a retained UI: a box to type an action's name in, over the program, that runs it.
 *
 *     palette :: ui_retained_palette.make(ui)
 *     // Each frame, after the program's own:
 *     ui_retained.frame(ui, g)
 *     ui_retained_palette.frame(palette, g)
 *
 * Ctrl+Shift+P opens it (Options.chord). It lists every action that's registered, with what it takes and what it's
 * about (ui_retained.describe), and the keys that run it (Ui.keys), those that can't run now dimmed.
 *
 * - Typing keeps those whose names have the letters in that order, the best first: "sg" is graph.save's. The up and
 *   down arrows choose one, and Enter runs it, or a click.
 * - One that takes parameters is put in the box to have them typed: "layer.show(name: 'Water')", as markup has them.
 *   Those left out are their defaults, as is the closing bracket.
 * - It closes once an action has run, and says why if one didn't. Escape, and a click outside it, close it too.
 * - It's a retained UI itself, with nodes, actions and a theme of its own, so the program's own markup, theme and
 *   selectors don't see it. Palette.ui.theme is its to change, before it's first opened.
 */
package ui_retained_palette

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is. */
PACKAGE_TIER :: tiers.Tier.Allocating
