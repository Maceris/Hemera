/**
 * Memory-mapped device registers: reads and writes of 8 to 64 bits at a block's base plus an offset, each one volatile
 * access, in the CPU's byte order or a set one; 64-bit registers as two 32-bit halves; setting and clearing bits; and
 * waiting, a bounded number of reads, for bits to settle.
 */
package mmio

import tiers from "std:tiers"

/** This package's tier: it needs nothing but base, so a kernel's or a firmware's code can use it. */
PACKAGE_TIER :: tiers.Tier.Freestanding
