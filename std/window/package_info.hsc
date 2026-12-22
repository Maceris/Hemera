/**
 * A window on the desktop, as a program draws into one: opened, its events read once a frame (resizing, closing, keys,
 * the pointer, typed text), the pointer's shape and place set, and its native handle given to a graphics API to draw
 * with; and the desktop's clipboard. On Windows, macOS and Linux; other systems give Unsupported.
 *
 * On macOS windows are AppKit's, which works on the program's first thread alone: open, monitors, the pointer's place
 * and the clipboard say so on another, and a window is used only on that one. A program needs no app bundle. Its
 * desktop's pixels are its screens' own: each screen's top left is its place in macOS' points times the largest scale
 * of any, so screens of one scale meet, and those of different ones have gaps between them.
 *
 * On Linux windows are X11's, by its protocol straight over the server's socket, so a program needs no library; on a
 * Wayland desktop that's its XWayland. The display is DISPLAY's, and its cookie from XAUTHORITY or ~/.Xauthority. Each
 * thread with a window open has a connection of its own, and every display has the one scale, the desktop's Xft.dpi.
 * What a window manager decides, like whether a window's given the keys, stays above others or is minimized, it can
 * refuse, and with none, as on a bare server, there are no title bars and nothing's minimized. Dead keys make accented
 * letters, but there are no input methods, as Chinese and Japanese need, and no Compose key.
 */
package window

import tiers from "std:tiers"

/** This package's tier: it makes the system's windowing calls. */
PACKAGE_TIER :: tiers.Tier.Os
