/**
 * zlib's format (RFC 1950) around DEFLATE (RFC 1951): compress and decompress, all at once. What PNG holds its pixels
 * in.
 */
package zlib

import tiers from "std:tiers"

/** This package's tier: it needs an allocator in context, for what it makes. */
PACKAGE_TIER :: tiers.Tier.Allocating
