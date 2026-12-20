/**
 * Lua 5.5's os and io libraries (loslib.c, and the part of liolib.c the port keeps), translated to Hemera over std's
 * files, clocks and environment, apart from vendor:lua so that the VM itself needs no operating system. In progress:
 * so far the skeleton, every upstream function a stub until it's ported. vendor:lua's README.md has the port's rules.
 */
package lua_os

import tiers from "std:tiers"

/** The package's tier, Os: files, clocks and the environment come from the operating system. */
PACKAGE_TIER :: tiers.Tier.Os
