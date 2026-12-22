/**
 * Clay-style layout of a tree of boxes, on its own: sizes and padding in, places and sizes out, with no text, no
 * drawing and no input. std/ui lays out its frames with it, and so can any other tree of boxes.
 *
 * It goes one axis at a time, widths first: each box's content width found bottom-up (what it wants, and the least it
 * can take); widths given top-down, growing boxes sharing what's left by weight and boxes that don't fit shrinking
 * towards their least; content that wraps, measured at its width; then heights the same way, bottom-up and top-down;
 * then positions, top-down, with alignment, gaps, padding and scrolling. What isn't a box of children, like text, is
 * measured by functions of the caller's (Measurer).
 *
 * A box's children go down, across, or on top of each other, each by its own anchors (Direction.Overlay). A node can
 * also float (Float): out of its parent's children, put on a point of any node before it, and kept inside the root.
 *
 * Nodes are added before their children, so going through them backwards is bottom-up, and forwards top-down.
 */
package layout

import tiers from "std:tiers"

/** The package's tier, Freestanding: it needs only base, and an allocator for its nodes. */
PACKAGE_TIER :: tiers.Tier.Freestanding
