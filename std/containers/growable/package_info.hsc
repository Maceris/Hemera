/**
 * Containers that grow as they're filled, from context.allocator: a priority queue (a binary heap), a double-ended
 * queue, and a set of bits. The ones of a fixed size, which need no allocator, are std/containers'.
 */
package growable

import tiers from "std:tiers"

/** This package's tier: it allocates, so it needs an Allocator in context, but makes no system calls. */
PACKAGE_TIER :: tiers.Tier.Allocating
