/**
 * Stable sorts that take the scratch memory they merge through from context.allocator: std/slices' buffered merge
 * sort, O(n log n), with that memory given back before they return. std/slices' own stable sorts need no allocator.
 */
package allocating

import tiers from "std:tiers"

/** This package's tier: it allocates, so it needs an Allocator in context, but makes no system calls. */
PACKAGE_TIER :: tiers.Tier.Allocating
