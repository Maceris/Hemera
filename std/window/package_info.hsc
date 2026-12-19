/**
 * A window on the desktop, as a program draws into one: opened, its events read once a frame (resizing, closing, keys,
 * the pointer, typed text), the pointer's shape and place set, and its native handle given to a graphics API to draw
 * with. Windows so far; other systems give Unsupported.
 */
package window

import tiers from "std:tiers"

/** This package's tier: it makes the system's windowing calls. */
PACKAGE_TIER :: tiers.Tier.Os
