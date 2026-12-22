/**
 * Recording what a user does to a retained UI as a Lua script: a test, of steps like test.click, or a macro, of the
 * actions that ran. Replaying one is running it as any script (vendor:ui_retained/scripts), so this needs no Lua.
 *
 *     recorder :: recording.start(ui, g, .Test)
 *     // .. the user works, a frame at a time
 *     recording.stop(recorder)
 *     save(recording.text(recorder)) // test.click("shop/buy") ..
 *
 * - A test names nodes by their paths of ids, so it holds through a change of language or looks; give what a user acts
 *   on ids of its own, not "button-3".
 * - A key bound with vendor:ui_retained/bindings is a step too, test.press("ctrl+s"), if the bindings were made before
 *   the recording was started. It's the key, not the input, so replay it with the same bindings.
 * - expect adds what a test's to wait for, a node's text as it is now.
 * - A macro doesn't have what an action got from its event, like the node surface.toggle opens a menu of: name what an
 *   action's about in its parameters.
 */
package ui_retained_recording

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is. */
PACKAGE_TIER :: tiers.Tier.Allocating
