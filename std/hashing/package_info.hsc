/**
 * Hashes for tables and checksums of identity, not for security: FNV-1a, small and stable, and wyhash, fast over
 * longer input, with hash_combine for hashing several values together, and the checksums CRC-32 and Adler-32, which file
 * formats ask for. None resists anyone choosing input to collide; std/crypto has BLAKE3 and SHA-2 for that.
 */
package hashing

import tiers from "std:tiers"

/** This package's tier: it needs only base, and never allocates. */
PACKAGE_TIER :: tiers.Tier.Freestanding
