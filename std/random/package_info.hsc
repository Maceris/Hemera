/**
 * Random numbers from context.random: bytes, integers, and integers in a range without bias; and Generators,
 * seeded and repeatable, for what has to give the same numbers every run.
 */
package random

import tiers from "std:tiers"

/** This package's tier: it needs only base, drawing from whatever generator context.random has. */
PACKAGE_TIER :: tiers.Tier.Freestanding
