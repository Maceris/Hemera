/**
 * PNG (the W3C's Portable Network Graphics): pictures as pixels of red, green, blue and alpha, a byte each, to a file's
 * bytes and back.
 *
 * It reads every colour type and depth, as those four bytes, interlaced or not, and writes them not. It keeps nothing
 * but the pixels: no gamma or colour profile, and of an animation, the first picture.
 */
package png

import tiers from "std:tiers"

/** This package's tier: it needs an allocator in context, for what it makes. */
PACKAGE_TIER :: tiers.Tier.Allocating
