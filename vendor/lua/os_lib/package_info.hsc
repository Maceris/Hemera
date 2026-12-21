/**
 * Lua 5.5's os and io libraries (loslib.c and liolib.c, whole), lauxlib's file loading and lbaselib's loadfile and
 * dofile, translated to Hemera over std's files, clocks and environment, apart from vendor:lua so that the VM itself
 * needs no operating system: cfile.hsc stands in for C's FILE, and system.hsc holds what std doesn't offer (seeking,
 * a CPU clock, the local time zone, the shell, errno). A host gives a state the process's own with lua_setprocesswrite,
 * lua_setprocessread and lua_setprocesspackage before opening the libraries, and io and os with
 * vendor:lua's luaL_setoslibs(L, luaopen_io, luaopen_os) before or luaL_openoslibs after. vendor:lua's README.md has
 * the port's rules.
 */
package lua_os

import tiers from "std:tiers"

/** The package's tier, Os: files, clocks and the environment come from the operating system. */
PACKAGE_TIER :: tiers.Tier.Os
