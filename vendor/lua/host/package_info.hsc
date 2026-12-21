/**
 * The Hemera-native host layer over vendor:lua: what a Hemera program uses to run Lua without the C API's stack
 * juggling. A Vm owns a Lua state and everything the host keeps for it; Refs pin Lua values from Hemera and are
 * released when dropped; Values carry nil, booleans, numbers, copied strings and Refs across; scripts suspend in
 * memory for as long as they like, under an instruction budget, waiting on tokens and tags; a sandboxed _ENV grants
 * only what the host chooses; reflection converts Hemera values to Lua and back, and handles carry host objects.
 *
 * Built only on vendor:lua's public functions (lua_*, luaL_*, luaopen_*). Nothing here lets a Lua error escape as
 * anything but a value the caller sees: every step that can raise runs protected and comes back as a HostError.
 *
 * Allocating: the Vm's memory comes from the allocator it's opened with; nothing needs an operating system.
 */
package lua_host

import tiers from "std:tiers"

/** The package's tier, Allocating: it needs an allocator, and nothing from an operating system. */
PACKAGE_TIER :: tiers.Tier.Allocating
