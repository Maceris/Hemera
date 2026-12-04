/**
 * Hexadecimal (RFC 4648, section 8): bytes as text of two digits each, 0 to 9 and a to f, or A to F. Encoding and
 * decoding write into a buffer the caller gives.
 */
package hex

import tiers from "std:tiers"

/** This package's tier: it needs only base, and never allocates. */
PACKAGE_TIER :: tiers.Tier.Freestanding
