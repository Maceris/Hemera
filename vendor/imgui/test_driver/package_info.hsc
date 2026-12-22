/**
 * A driver for tests of Dear ImGui programs: it runs a test's GUI function frame by frame, finds the items it submits
 * by paths of their IDs, and acts on them as a user does, moving the mouse, clicking, typing and navigating. It's what
 * the port's test suite runs on, and a program's own tests can. It stands in for imgui_test_engine, whose license isn't
 * MIT: nothing of that is copied or translated. It's written from what the suite's tests ask of it and from Dear
 * ImGui's own test engine hooks (g.test_engine_hooks); its mock viewports alone are ported, from the engine's
 * shared/imgui_app.cpp (Omar Cornut, MIT, LICENSE.txt).
 *
 * run_test runs a test in a context of its own, with no renderer: a test drives its own frames, so there are no
 * coroutines and no waiting on a real display. context.hsc says how.
 */
package imgui_test_driver

import tiers from "std:tiers"

/** The package's tier: Allocating, as the port is. */
PACKAGE_TIER :: tiers.Tier.Allocating
