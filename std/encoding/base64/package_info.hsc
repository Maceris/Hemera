/**
 * Base64 (RFC 4648): bytes as text of 64 characters, in the standard alphabet (section 4) or the URL and file name safe
 * one (section 5), padded with = to groups of four or not. Encoding and decoding write into a buffer the caller gives,
 * and decoding is strict, so a value has one encoding.
 */
package base64

import tiers from "std:tiers"

/** This package's tier: it needs only base, and never allocates. */
PACKAGE_TIER :: tiers.Tier.Freestanding
