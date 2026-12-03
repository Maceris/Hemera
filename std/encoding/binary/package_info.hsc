/**
 * Numbers in byte buffers, in an order something else decides: read_at and write_at at an offset, and Reader and Writer
 * to go through a buffer in order, as a file format or a network message lays it out. The byte order is the type's:
 * read_at[u32be] reads big-endian, read_at[u32le] little-endian and read_at[u32] the target's own. Nothing reads or
 * writes past a buffer's end: a read that doesn't fit gives null, and a write that doesn't fit writes nothing.
 */
package binary

import tiers from "std:tiers"

/** This package's tier: it needs only base, and never allocates. */
PACKAGE_TIER :: tiers.Tier.Freestanding
