/**
 * Drives a retained UI (vendor:ui_retained) as a user does, for tests: finds nodes by selector, moves the mouse to
 * them, clicks and types, through Dear ImGui's input, and waits for what should follow. It runs on the port's test
 * driver (vendor:imgui/test_driver), whose frames it steps through itself, headless.
 *
 * Every step waits for what it needs, for up to Steps.patience seconds of the UI's time, never a fixed number of
 * frames; one that runs out fails the test, saying what it was waiting for and how it was. Steps give an Outcome, so a
 * test reads as a list of them: click(&steps, "menu//play")?.
 */
package ui_retained_automation

import tiers from "std:tiers"

/** The package's tier: Allocating, as vendor:ui_retained is. */
PACKAGE_TIER :: tiers.Tier.Allocating
