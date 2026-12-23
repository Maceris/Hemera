/**
 * Gamepads: which are connected, and what's held and pushed on each, read as often as a program likes, once a frame
 * most often. A pad's buttons are named by where they are, so FaceDown is an Xbox pad's A, a PlayStation's cross and a
 * Nintendo's B. On Windows, macOS and Linux; on other systems there are never any.
 *
 *     pads :: gamepad.open()
 *     defer gamepad.close(pads)
 *     // Each frame:
 *     gamepad.update(pads)
 *     match gamepad.combined_state(pads) {
 *         case Some(state) => {
 *             if gamepad.is_held(state, .FaceDown) { jump() }
 *             walk(gamepad.past_dead_zone(state.left_x, gamepad.STICK_DEAD_ZONE))
 *         }
 *         case None => {}
 *     }
 *
 * What's read is how a pad is at the update: a button pressed and let go of between two is missed. Pads are read
 * whether or not the program's window has the keys, so a program that isn't to hear them then doesn't ask.
 *
 * - On Windows it's XInput, which has up to four pads: Xbox pads, and those that pass for one, as most others can. The
 *   PlayStation 4's and 5's pads (DualShock 4, DualSense and DualSense Edge) are read by themselves, by cable or
 *   Bluetooth. A Nintendo pad, or an older PlayStation's, is only there through a program that has it pass for an Xbox
 *   one, like Steam. If such a program doesn't hide a PlayStation pad that it has pass, that's two pads: combined_state
 *   takes them as one.
 * - On Linux it's the kernel's own event devices, /dev/input/event*, so a program needs no library. A desktop gives
 *   the user who's logged in its pads; without the right to read one, as over SSH, it's as if it weren't there. A
 *   joystick whose driver doesn't say it's a gamepad isn't one here: nothing says which of its buttons is which.
 * - On macOS it's the GameController framework, which is loaded by open. It tells of pads connecting and
 *   disconnecting through the first thread's run loop, which std/window's poll_events runs, or any AppKit program:
 *   without one there may be none. It doesn't tell a program what's pressed while another's in front.
 *
 * There's no rumble, motion sensing, touchpad or lights, and no button for the system's menu (Xbox, PS, Home), which
 * systems keep to themselves.
 */
package gamepad

import tiers from "std:tiers"

/** This package's tier: it makes the system's calls. */
PACKAGE_TIER :: tiers.Tier.Os
