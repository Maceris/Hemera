/**
 * Tests of a UI written in Lua: scripts (vendor:ui_retained/scripts) with a global test, that acts as a user does,
 * through Dear ImGui's input, by vendor:ui_retained/automation's steps.
 *
 *     -- shop_test.lua
 *     function buys_a_saw()
 *         test.click("shop//buy.saw")
 *         test.wait_text("shop/gold", "7.25 gold")
 *         test.expect_eq(#data.tools, 2, "it's sold")
 *     end
 *
 *     // In a test's function, whose GUI function updates the scripts after ui_retained.frame
 *     lua_tests :: ui_retained_scripts_automation.make(made)
 *     ui_retained_scripts_automation.run(&steps, lua_tests, "shop_test.lua#buys_a_saw")?
 *
 * test's functions each return once what they do is done, and need no await. A step that can't be done ends the script,
 * and fails the test with the script's line:
 *
 * - click(selector), hover(selector), type_into(selector, text), press(chord), like "enter", "ctrl+shift+s" or
 *   "mouse-right" (vendor:ui_retained/bindings), or a key as Dear ImGui names it;
 * - drag(selector, onto), by the mouse, dropping the node on another, which must take it;
 * - wait(selector, state), as ui.is's states; wait_text(selector, text); wait_count(selector, count).
 *
 * expect(condition, message) and expect_eq(value, expected, message) record a failure and go on, as std:testing's do;
 * note(text) adds to what's said of the test. The rest is what any script has: ui, data, the program's actions, await.
 */
package ui_retained_scripts_automation

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained/automation is. */
PACKAGE_TIER :: tiers.Tier.Allocating
