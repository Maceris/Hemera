/**
 * Dear ImGui's test suite (imgui_test_engine's imgui_test_suite, Omar Cornut, MIT, test_suite/LICENSE.txt), ported
 * test by test over the port's own driver, vendor:imgui/test_driver. The test engine the suite runs on upstream is
 * under a license that isn't MIT, so nothing of it is copied or translated.
 *
 * Each suite test is a #test, run with hemera --test: it registers its GUI function and test function with
 * run_test, which drives frames of a context of its own. A test whose sections of the port aren't ported yet skips
 * itself with needs(t, IMGUI_POPUPS_PORTED)?, so a run passes, its skipped count what's left.
 */
package imgui_test_suite

import tiers from "std:tiers"

/** The package's tier: Allocating, as the port is. */
PACKAGE_TIER :: tiers.Tier.Allocating

/** The imgui_test_engine commit the suite's tests are ported from, on its main branch. */
IMGUI_TEST_ENGINE_COMMIT :: "b17993d806e77670f9db1ea9229f5b6971ef0ed8"
