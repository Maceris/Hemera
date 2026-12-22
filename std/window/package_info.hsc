/**
 * A window on the desktop, as a program draws into one: opened, its events read once a frame (resizing, closing, keys,
 * the pointer, typed text), the pointer's shape and place set, and its native handle given to a graphics API to draw
 * with; and the desktop's clipboard. On Windows and macOS so far; other systems give Unsupported.
 *
 * On macOS windows are AppKit's, which works on the program's first thread alone: open, monitors, the pointer's place
 * and the clipboard say so on another, and a window is used only on that one. A program needs no app bundle. Its
 * desktop's pixels are its screens' own: each screen's top left is its place in macOS' points times the largest scale
 * of any, so screens of one scale meet, and those of different ones have gaps between them.
 */
package window

import tiers from "std:tiers"

/** This package's tier: it makes the system's windowing calls. */
PACKAGE_TIER :: tiers.Tier.Os
