/**
 * Key bindings for a retained UI (vendor:ui_retained): which keys, mouse and pad buttons run which of its actions, from
 * a file of the program's, and changed by the player in one of theirs.
 *
 *     // keys.kdl
 *     group game "The Game" in=table {
 *         bind roll "Roll the dice" key=space pad=face-down do="dice.roll"
 *         bind peek "Look at the table" key=tab
 *     }
 *     bind undo "Undo" key=cmd-or-ctrl+z do="game.undo"
 *
 *     KEYS :: #file_data("keys.kdl")
 *     #run ui_retained_bindings.check(KEYS, "keys.kdl", set_up)
 *
 *     bindings :: ui_retained_bindings.make(ui)
 *     _ = ui_retained_bindings.load(bindings, string_of_bytes(KEYS))
 *     // Each frame:
 *     ui_retained.frame(ui, g)
 *     ui_retained_bindings.update(bindings, g)
 *     peeking = ui_retained_bindings.is_down(bindings, "game.peek")
 *
 * - An input (bindings.hsc) has an id, up to one chord of the keyboard and mouse and one button of a pad, and maybe a
 *   call: an action with its parameters, as markup writes them, which a press runs. Any can be asked is_down,
 *   was_pressed and was_released too. Two inputs with one call are two keys for it.
 * - Chords (chords.hsc) are text like "ctrl+shift+f3", "mouse-right", "wheel-up" and "shift". A letter's key is the one
 *   that types it on the user's own layout.
 * - An input with in= works only while that surface is shown, and not behind a modal; one without works everywhere,
 *   over modals too, so give what a dialog is to stop the surface it's behind.
 * - A key is one input's from when it goes down until it's let go of: of those it's for, the one with the most
 *   modifiers, then in the surface shown last, then the first in the file. One without modifiers works whatever
 *   modifiers are held, so a player can walk while they sprint.
 * - While a text field's typed in, it has the keys that type and edit: Ctrl+S is still an input's, S and Ctrl+Z aren't.
 *   While ImGui's keyboard cursor is shown, it has the arrows, Tab, Space and Enter. A key held through either isn't
 *   pressed until it's pressed again.
 * - The mouse's keys work over the UI's surfaces where nothing uses them, and over no window at all.
 * - What the player changes (set_chord, reset) is kept apart from the defaults, and append_changes writes only it.
 *   vendor:ui_retained/bindings/files keeps it in a file.
 * - The player changes one by pressing another: pick, for a screen over Bindings.view (changing.hsc), whose buttons run
 *   register_actions' actions. vendor:ui_retained/bindings/screen is one that's ready.
 * - The keys are shown where they matter: in tooltips, on a button with keys=#true and by key_of('undo') in markup
 *   (vendor:ui_retained/markup), and in the command palette. bindings_of finds a UI's bindings. A player who last
 *   pressed a pad's button is shown those.
 * - A pad is read by vendor:imgui/backends/window, or whatever else gives ImGui its gamepad keys. A stick's direction
 *   and a trigger are buttons like the rest, down once they're past their dead zone.
 *
 * The inspector's breakpoints on actions hold events and scripts, not what a key runs.
 */
package ui_retained_bindings

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is. */
PACKAGE_TIER :: tiers.Tier.Allocating
