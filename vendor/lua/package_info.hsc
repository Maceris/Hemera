/**
 * A port of Lua 5.5 (Lua.org, PUC-Rio, MIT, https://www.lua.org) to Hemera, in progress: the virtual machine, the
 * compiler from source to bytecode, the collector, the C API and the standard libraries, each translated from
 * upstream's C file of the same name, with no C anywhere. So far the skeleton: every upstream function, each a stub
 * until it's ported.
 *
 * README.md says how names and types are carried over, how errors and yields unwind without longjmp, and how later
 * releases are brought over.
 *
 * Allocating: everything is allocated through the allocator a state is made with; no system calls, threads or fibers.
 * The os and io libraries are in vendor:lua/os_lib.
 */
package lua

import tiers from "std:tiers"

/** The package's tier, Allocating: it needs an allocator, and nothing from an operating system. */
PACKAGE_TIER :: tiers.Tier.Allocating

/** The upstream release this port follows. */
LUA_RELEASE :: "5.5.1"
