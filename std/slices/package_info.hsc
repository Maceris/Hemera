/**
 * Working with views: sorting, stable or not, searching sorted ones, and the everyday reversing, filling, comparing and
 * summing every program otherwise writes for itself. Nothing here allocates.
 */
package slices

import tiers from "std:tiers"

/** This package's tier: it needs only base, and never allocates. */
PACKAGE_TIER :: tiers.Tier.Freestanding
