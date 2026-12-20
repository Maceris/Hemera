/**
 * The driver of Lua 5.5.1's own test suite (testes/, upstream's files unchanged; patches/, the port's changes to
 * them): it builds vendor/lua/tools/lua and runs each suite file through it, as upstream's all.lua would, against a
 * list of the failures expected while the port is unfinished. vendor:lua's README.md has the port's rules.
 */
package lua_test_suite

import tiers from "std:tiers"

/** The package's tier, Os: it builds a program, runs it, and reads and writes files. */
PACKAGE_TIER :: tiers.Tier.Os
