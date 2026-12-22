package window

/*
 * The displays, as the RandR extension gives them, and where they are on the desktop: its places are from the primary
 * display's top left, and X11's from the root window's, which other displays can be left of or above it in.
 */
#if OS == .Linux {
    import runtime from "base:runtime"

    /** A rectangle on the root window, in pixels. */
    Area :: struct {
        x      : i32,
        y      : i32,
        width  : i32,
        height : i32,
    }

    /** A display. */
    X11Screen :: struct {
        area : Area,
        primary : bool,
        /** The first of the outputs it's on, or 0. */
        output : u32,
    }

    /**
     * Read RRGetMonitors' reply.
     *
     * @param reply All of it.
     * @param into Where the displays go, after what's there: the primary first, or the first there is when none is.
     */
    parse_screens :: fn(reply : u8[], into : ptr[mut X11Screen[..]]) {
        at : usize = 32
        for step in 0..<cast[int](min(u32_at(reply, 12), 64)) {
            if at + 24 > reply.count {
                break
            }
            outputs :: cast[usize](u16_at(reply, at + 6))
            screen :: X11Screen.{
                area = Area.{
                    x = i16_at(reply, at + 8),
                    y = i16_at(reply, at + 10),
                    width = cast[i32](u16_at(reply, at + 12)),
                    height = cast[i32](u16_at(reply, at + 14)),
                },
                primary = byte_at(reply, at + 4) != 0,
                output = if outputs > 0 { u32_at(reply, at + 24) } else { 0 },
            }
            runtime.array_insert(into, if screen.primary { 0 } else { into.count }, screen)
            at += 24 + outputs * 4
        }
    }

    /** What two areas share; none of it when they're apart. */
    shared_area :: fn(a : Area, b : Area) -> Area {
        left :: max(a.x, b.x)
        top :: max(a.y, b.y)
        return Area.{
            x = left,
            y = top,
            width = max(min(a.x + a.width, b.x + b.width) - left, 0),
            height = max(min(a.y + a.height, b.y + b.height) - top, 0),
        }
    }

    /**
     * Give a display's work area.
     *
     * @param screen The display's area.
     * @param areas What the window manager says is left by docked bars, as 4 u32s each: one for every display, or one
     *     across them all; empty when it says nothing.
     * @return What the display shares with the one it shares the most with; all of it when it shares none.
     */
    work_area_of :: fn(screen : Area, areas : u8[]) -> Area {
        best := screen
        most : i64 = 0
        for i in cast[usize](0)..<areas.count / 16 {
            shared :: shared_area(
                screen,
                Area.{
                    x = i32_at(areas, i * 16),
                    y = i32_at(areas, i * 16 + 4),
                    width = i32_at(areas, i * 16 + 8),
                    height = i32_at(areas, i * 16 + 12),
                }
            )
            size :: cast[i64](shared.width) * cast[i64](shared.height)
            if size > most {
                most = size
                best = shared
            }
        }
        return best
    }

    /** RandR's requests. */
    RANDR_QUERY_VERSION : u8 : 0
    RANDR_SELECT_INPUT : u8 : 4
    RANDR_GET_MONITORS : u8 : 42

    /** Ask to be told when the displays change, and find where they are and their scale. */
    start_displays :: fn(desktop : ptr[mut Desktop]) {
        if desktop.displays != 0 {
            version :: wait_reply(desktop, request_of(desktop, desktop.displays, RANDR_QUERY_VERSION, u32.[1, 5]))
            // Monitors came with 1.5
            if u32_at(version, 8) == 1 && u32_at(version, 12) < 5 {
                desktop.displays = 0
            }
        }
        if desktop.displays != 0 {
            // The screen's size, and each display's place and output changing
            _ = request_of(desktop, desktop.displays, RANDR_SELECT_INPUT, u32.[desktop.setup.root, 7])
        }
        read_displays(desktop)
    }

    /** Find where the primary display is, and the desktop's scale. */
    read_displays :: fn(desktop : ptr[mut Desktop]) {
        screens := list_x_screens(desktop, desktop_allocator())
        if screens.count > 0 {
            desktop.origin = Point.{x = screens[0].area.x, y = screens[0].area.y}
        }
        runtime.array_free(&screens)
        resources : u8[..]
        runtime.resizable(&resources).allocator = desktop_allocator()
        _ = read_property(desktop, desktop.setup.root, RESOURCE_MANAGER, &resources)
        desktop.scale = scale_of_resources(string_of_bytes(resources))
        runtime.array_free(&resources)
    }

    /** The displays, the primary first; the whole root window when the server doesn't say. */
    list_x_screens :: fn(desktop : ptr[mut Desktop], allocator : runtime.Allocator) -> X11Screen[..] {
        screens : X11Screen[..]
        runtime.resizable(&screens).allocator = allocator
        if desktop.displays != 0 {
            request :: request_of(desktop, desktop.displays, RANDR_GET_MONITORS, u32.[desktop.setup.root, 1])
            parse_screens(wait_reply(desktop, request), &screens)
        }
        if screens.count == 0 && !desktop.lost {
            whole :: wait_reply(desktop, request_about(desktop, REQUEST_GET_GEOMETRY, desktop.setup.root))
            area :: Area.{width = cast[i32](u16_at(whole, 16)), height = cast[i32](u16_at(whole, 18))}
            runtime.array_add(&screens, X11Screen.{area = area, primary = true})
        }
        return screens
    }

    /**
     * List the displays, the primary first.
     *
     * @param allocator Where the list comes from.
     * @return The displays, native their RandR output's number; empty when there's no display to connect to.
     */
    system_monitors :: fn(allocator : runtime.Allocator) -> Monitor[..] {
        found : Monitor[..]
        runtime.resizable(&found).allocator = allocator
        desktop := use_desktop() or_return found
        defer let_go(desktop)
        screens := list_x_screens(desktop, desktop_allocator())
        defer runtime.array_free(&screens)
        areas : u8[..]
        runtime.resizable(&areas).allocator = desktop_allocator()
        defer runtime.array_free(&areas)
        // One for each display where the window manager says; and otherwise the first workspace's, across them all
        if read_property(desktop, desktop.setup.root, atom_of(desktop, .GtkWorkareas), &areas) == 0 {
            _ = read_property(desktop, desktop.setup.root, atom_of(desktop, .NetWorkarea), &areas)
            if areas.count > 16 {
                runtime.array_resize(&areas, 16)
            }
        }
        origin :: if screens.count > 0 { screens[0].area } else { Area.{} }
        for screen, i in screens {
            work :: work_area_of(screen.area, areas)
            made :: Monitor.{
                position = Point.{x = screen.area.x - origin.x, y = screen.area.y - origin.y},
                size = Size.{width = cast[u32](screen.area.width), height = cast[u32](screen.area.height)},
                work_position = Point.{x = work.x - origin.x, y = work.y - origin.y},
                work_size = Size.{width = cast[u32](work.width), height = cast[u32](work.height)},
                scale = desktop.scale,
                primary = i == 0,
                native = cast[rawptr](cast[usize](screen.output)),
            }
            if runtime.array_try_add(&found, made) != null {
                runtime.array_free(&found)
                none : Monitor[..]
                return none
            }
        }
        return found
    }
}
