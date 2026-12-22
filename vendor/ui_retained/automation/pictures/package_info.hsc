/**
 * Compares how a UI looks with a picture of how it should: a step for a test driven by vendor:ui_retained/automation.
 * It's drawn by the software renderer (vendor:imgui/backends/cpu), so it needs no window or graphics card, and looks
 * the same everywhere but for rounding.
 *
 *     SHOP :: Picture.{name = "shop", png = #file_data("references/shop.png")}
 *     pictures.expect(&steps, "shop", SHOP)?
 *
 * - The reference is in the test program, so a test runs from any folder. For a new one, start with an empty file: the
 *   test fails, and writes how it looks now.
 * - What differs is written where the test runs, or in the folder the environment's UI_PICTURES names: <name>.png as it
 *   looks now, and <name>.difference.png, white where it's as it should be and red where it isn't.
 * - Once it's looked at and right, it goes over the reference: by hand, or with UI_PICTURES_ACCEPT naming the
 *   references' folder, where a run writes each picture that differs and passes. The next build has them.
 * - Put the mouse somewhere it's always the same first: what's under it may be lit.
 */
package ui_retained_pictures

import tiers from "std:tiers"

/** The package's tier: Os, as it writes files. */
PACKAGE_TIER :: tiers.Tier.Os
