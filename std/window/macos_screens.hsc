package window

/*
 * The desktop's pixels on macOS, whose own coordinates are points, a screen's scale to a pixel. A screen's drawn at its
 * own scale, so the desktop has no pixels of its own when they differ: here each screen's top left is its place in
 * points times the largest scale of any, and what's on it goes from there at its own scale. So screens of one scale
 * meet as they do on the desktop, and those of different ones have gaps between them, but never overlap.
 */
#if OS == .Mac {
    import intrinsics from "base:intrinsics"

    /** A screen, in points from the primary one's top left, y down. */
    Screen :: struct {
        x      : f64,
        y      : f64,
        width  : f64,
        height : f64,
        /** Its pixels to a point: 1, or 2 on a Retina display. */
        scale : f64,
    }

    /** The largest scale of any screen; 1 for none. */
    largest_scale :: fn(screens : Screen[]) -> f64 {
        largest : f64 = 0
        for screen in screens {
            largest = max(largest, screen.scale)
        }
        return if largest > 0 { largest } else { 1 }
    }

    /** How far a place is outside a rectangle, squared: 0 inside it. */
    distance_outside :: fn(x : f64, y : f64, left : f64, top : f64, width : f64, height : f64) -> f64 {
        across :: max(max(left - x, x - (left + width)), 0)
        down :: max(max(top - y, y - (top + height)), 0)
        return across * across + down * down
    }

    /** The nearest whole number, halves up. */
    rounded :: fn(value : f64) -> i32 {
        return cast[i32](intrinsics.floor(value + 0.5))
    }

    /**
     * Convert a place in points to the desktop's pixels, by the screen it's on, or the nearest.
     *
     * @param screens The screens, the primary first; with none, a point's a pixel.
     * @param x Across from the primary's left.
     * @param y Down from its top.
     * @return The place, in pixels.
     */
    pixels_of :: fn(screens : Screen[], x : f64, y : f64) -> Point {
        largest :: largest_scale(screens)
        best := Screen.{scale = 1}
        nearest : f64 = -1
        for screen in screens {
            distance :: distance_outside(x, y, screen.x, screen.y, screen.width, screen.height)
            // A place on the edge of two is the second's: the first ends there
            on_end :: x == screen.x + screen.width || y == screen.y + screen.height
            if nearest < 0 || distance < nearest || (distance == nearest && !on_end) {
                nearest = distance
                best = screen
            }
        }
        return Point.{
            x = rounded(best.x * largest + (x - best.x) * best.scale),
            y = rounded(best.y * largest + (y - best.y) * best.scale),
        }
    }

    /**
     * Convert a place in the desktop's pixels to points, by the screen it's on, or the nearest: pixels_of's inverse for
     * a place on a screen.
     *
     * @param screens The screens, as pixels_of takes them.
     * @param point The place, in pixels.
     * @return The place in points, from the primary's top left, y down.
     */
    points_of :: fn(screens : Screen[], point : Point) -> Place {
        largest :: largest_scale(screens)
        x :: cast[f64](point.x)
        y :: cast[f64](point.y)
        best := Screen.{scale = 1}
        nearest : f64 = -1
        for screen in screens {
            left :: screen.x * largest
            top :: screen.y * largest
            width :: screen.width * screen.scale
            height :: screen.height * screen.scale
            distance :: distance_outside(x, y, left, top, width, height)
            on_end :: x == left + width || y == top + height
            if nearest < 0 || distance < nearest || (distance == nearest && !on_end) {
                nearest = distance
                best = screen
            }
        }
        return Place.{
            x = best.x + (x - best.x * largest) / best.scale,
            y = best.y + (y - best.y * largest) / best.scale,
        }
    }
}
