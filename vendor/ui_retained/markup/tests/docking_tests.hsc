package ui_retained_markup_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

// ---- Docking

DOCKS ::
    \\template tool name title {
    \\    window $name title=$title { children }
    \\}
    \\surface main width="100%" height="100%" layer=background padding=0 {
    \\    button View id=view on-click="surface.open(surface: 'log')"
    \\    button Reset id=reset on-click="dock.reset"
    \\    button Saw id=saw on-click="surface.open(surface: 'tool.saw')"
    \\    button Hammer id=hammer on-click="surface.open(surface: 'tool.hammer')"
    \\    dock-space id=docks {
    \\        dock left size="25%" {
    \\            tool tools Tools { label "{gold} gold" id=gold }
    \\            dock down size="50%" {
    \\                window list { label all id=text }
    \\            }
    \\        }
    \\        dock down size="20%" { window log title="Log of {title}" closes=#true on-close="shop.open" }
    \\        for tool in=tools key="tool.id" {
    \\            window tool title="{tool.name}" { label "{tool.price}" id=price }
    \\        }
    \\    }
    \\}
    \\window notes title=Notes width=200 height=100 { button Go id=go }

/** A dock space is split as its docks say, and windows are made for it. */
docks_are_read #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = ui.register_surface_actions(&app.actions)
    u :: &app.ui
    if !load(t, app, DOCKS) {
        return .Error(.Failed)
    }
    docks :: ui.find(u, "main/docks").node
    dock :: ui.node_at(u, docks.index).dock or_return .Error(.Failed)
    testing.expect_eq(t, dock.areas.count, 3, "three docks")
    wanted :: ui.DockArea.[
        ui.DockArea.{of = 0, side = .Left, share = 0.25},
        ui.DockArea.{of = 1, side = .Down, share = 0.5},
        ui.DockArea.{of = 0, side = .Down, share = 0.2}
    ]
    for want, i in wanted {
        if i < dock.areas.count {
            area :: dock.areas[i]
            same :: area.of == want.of && area.side == want.side && area.share == want.share
            testing.expect(t, same, "each split off what it's in")
        }
    }
    for id in string.["tools", "list", "log", "tool.saw", "tool.hammer", "notes"] {
        window :: node_of(app, id)
        testing.expect(t, window.placement.window, "windows are windows")
        testing.expect_eq(t, window.class, "window", "and look like one")
        area : u32 = match id {
            case "tools" => 1
            case "list" => 2
            case "log" => 3
            case _ => 0
        }
        testing.expect_eq(t, window.placement.dock_area, area, "each in the dock it's written in")
        testing.expect_eq(
            t,
            window.placement.dock.index == docks.index,
            !strings.equal(id, "notes"),
            "docked if it's in a dock space"
        )
    }
    testing.expect_eq(t, text_at(app, "tools"), "Tools", "a title")
    testing.expect_eq(t, text_at(app, "log"), "Log of Shop", "with a value in it")
    testing.expect_eq(t, text_at(app, "tool.saw"), "Saw", "from a list")
    app.shop.title = "Bazaar"
    app.shop.gold = 7
    markup.refresh(its(app))
    testing.expect_eq(t, text_at(app, "log"), "Log of Bazaar", "titles are refreshed")
    testing.expect_eq(t, text_at(app, "tools/gold"), "7 gold", "and what's in windows")

    // Every "for" it's in tells one apart, through the nodes between
    if load(
        t,
        app,
        "surface s { for a in=tools key=\"a.id\" { dock-space { for b in=tools key=\"b.id\" { window w } } } }"
    ) {
        testing.expect_eq(t, ui.find(u, "w.saw.hammer").count, 1, "outer first")
    }
    testing.expect(
        t,
        load(t, app, "window w; for tool in=tools key=\"tool.id\" { window w }"),
        "a list's have ids of their own"
    )
    // What was a surface is made again as a window
    if load(t, app, "surface s") {
        was :: ui.find(u, "s").node
        if load(t, app, "window s") {
            now :: ui.find(u, "s").node
            testing.expect(t, was.generation != now.generation || was.index != now.index, "not the same node")
            testing.expect(t, node_of(app, "s").placement.window, "but a window")
        }
    }
    return .Ok
}

dock_mistakes_are_reported #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    expect_wrong(t, app, "surface s { dock left size=\"25%\" }", "", 1, "right in a dock-space")
    expect_wrong(t, app, "dock left size=\"25%\"", "", 1, "right in a dock-space")
    expect_wrong(
        t,
        app,
        "surface s { dock-space { for tool in=tools { dock left size=\"25%\" } } }",
        "",
        1,
        "right in a dock-space"
    )
    for text in string.[
        "surface s { dock-space { dock size=\"25%\" } }",
        "surface s { dock-space { dock left } }",
        "surface s { dock-space { dock middle size=\"25%\" } }",
        "surface s { dock-space { dock left up size=\"25%\" } }",
        "surface s { dock-space { dock left size=25 } }",
        "surface s { dock-space { dock left size=\"0%\" } }",
        "surface s { dock-space { dock left size=\"100%\" } }",
        "surface s { dock-space { dock left size=\"25%-3\" } }"
    ] {
        expect_wrong(t, app, text, "", 1, "dock left size=\"25%\"")
    }
    expect_wrong(t, app, "surface s { dock-space { dock left size=\"25%\" id=x } }", "", 1, "dock has no attribute id")
    expect_wrong(t, app, "surface s { dock-space { label x } }", "", 1, "docks and windows in it, not a label")
    expect_wrong(
        t,
        app,
        "surface s { dock-space { dock left size=\"9%\" { row } } }",
        "",
        1,
        "windows in it, not a row"
    )
    expect_wrong(t, app, "surface s { row { window w } }", "", 1, "not in a row")
    expect_wrong(t, app, "window a { window b }", "", 1, "not in a window")
    expect_wrong(t, app, "window", "", 1, "a window needs an id, like: window \"menu\"")
    expect_wrong(t, app, "window w modal=#true", "", 1, "window has no attribute modal")
    expect_wrong(t, app, "surface s title=x", "", 1, "surface has no attribute title")
    expect_wrong(t, app, "window w\nsurface s { dock-space { window w } }", "", 2, "the id w is already that of line 1")
    expect_wrong(t, app, "window w; window w", "", 1, "the id w is already that of line 1")
    many : u8[..]
    defer runtime.array_free(&many)
    for byte in string_bytes("surface s { dock-space { ") {
        runtime.array_add(&many, byte)
    }
    for i in 0..=ui.MAX_DOCK_AREAS {
        for byte in string_bytes("dock left size=\"5%\";") {
            runtime.array_add(&many, byte)
        }
    }
    for byte in string_bytes(" } }") {
        runtime.array_add(&many, byte)
    }
    expect_wrong(t, app, string_of_bytes(many), "", 1, "more than 64 docks")
    return .Ok
}

/** The dock node a surface's window is in; 0 for none, or if it isn't its open tab. */
docked_in :: fn(app : ptr[mut App], g : ptr[mut imgui.ImGuiContext], id : string) -> imgui.ImGuiID {
    window :: imgui.find_window_by_id(g, node_of(app, id).imgui_id) or_return 0
    return if window.dock_is_active { window.dock_id } else { 0 }
}

wide :: fn(rect : imgui.ImRect) -> f32 {
    return rect.max.x - rect.min.x
}

docking_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx, "")
    t :: &ctx.t
    g :: ctx.ui_context
    _ = ui.register_surface_actions(&app.actions)
    if !load(t, app, DOCKS) {
        return .Error(.Failed)
    }
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.wait(&steps, "tools/gold", .Shown)?
    driver.yield(ctx, 4)
    tools :: docked_in(app, g, "tools")
    log :: docked_in(app, g, "log")
    testing.expect(t, tools != 0 && log != 0 && tools != log, "windows start docked")
    testing.expect_eq(t, docked_in(app, g, "tool.saw"), docked_in(app, g, "tool.hammer"), "a list's share a place")
    testing.expect_eq(t, docked_in(app, g, "notes"), 0, "one outside floats")
    testing.expect(t, node_of(app, "list").rect.min.y > node_of(app, "tools").rect.max.y, "a dock in a dock's below")
    testing.expect(t, node_of(app, "tools").rect.max.x <= node_of(app, "log").rect.min.x, "beside the rest")
    auto.click(&steps, "notes/go")?
    for id in string.["saw", "hammer", "saw"] {
        saw :: strings.equal(id, "saw")
        auto.click(&steps, if saw { "main/saw" } else { "main/hammer" })?
        driver.yield(ctx, 3)
        shown :: node_of(app, if saw { "tool.saw" } else { "tool.hammer" })
        testing.expect(t, wide(shown.rect) > 0, "opening a window that's behind opens its tab")
    }

    // One that's added is with the others of its place, and one that's gone leaves the rest
    add_tool(app, "axe", "Axe", 4)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "tool.axe"), docked_in(app, g, "tool.saw"), "a new one joins them")
    runtime.array_remove(&app.shop.tools, 0)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "log"), log, "nothing else moves")

    // Closed by its button, opened by an action
    window :: imgui.find_window_by_id(g, node_of(app, "log").imgui_id) or_return .Error(.Failed)
    was_open :: app.shop.open
    driver.mouse_move_id(ctx, window.tab_id)
    driver.item_click_id(ctx, imgui.im_hash_str("#CLOSE", window.id))
    auto.wait(&steps, "log", .Hidden)?
    testing.expect(t, app.shop.open != was_open, "closing is an event")
    auto.click(&steps, "main/view")?
    auto.wait(&steps, "log", .Shown)?
    driver.yield(ctx, 3)
    testing.expect_eq(t, docked_in(app, g, "log"), log, "it's back where it was")

    // Dragged off, it stays off as the markup's loaded again, until it's reset
    driver.undock_window(ctx, imgui.window_name(window))
    driver.yield(ctx, 2)
    testing.expect_eq(t, docked_in(app, g, "log"), 0, "it floats")
    if !load(t, app, DOCKS) {
        return .Error(.Failed)
    }
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "log"), 0, "loading again leaves the user's layout")
    auto.click(&steps, "main/reset")?
    driver.yield(ctx, 4)
    testing.expect(t, docked_in(app, g, "log") != 0, "resetting doesn't")
    testing.expect(
        t,
        node_of(app, "log").rect.min.y > node_of(app, "tool.saw").rect.min.y
            && node_of(app, "log").rect.min.x >= node_of(app, "tools").rect.max.x,
        "and it's at the bottom again"
    )

    // Moved in the markup, it moves
    moved ::
        \\surface main width="100%" height="100%" layer=background {
        \\    button View id=view on-click="surface.open(surface: 'log')"
        \\    dock-space id=docks {
        \\        dock left size="25%" {
        \\            dock down size="50%" { window log }
        \\        }
        \\        dock down size="20%" { window tools }
        \\    }
        \\}
    if load(t, app, moved) {
        driver.yield(ctx, 4)
        testing.expect(
            t,
            node_of(app, "tools").rect.min.x >= node_of(app, "log").rect.max.x,
            "windows written in another dock go there"
        )
        testing.expect(t, wide(node_of(app, "log").rect) < 330, "which is as wide as it says")
    }

    // A dock that's empty until there's something for it
    listed ::
        \\surface main width="100%" height="100%" layer=background {
        \\    dock-space id=docks {
        \\        dock right size="25%" {
        \\            for tool in=tools key="tool.id" { window side title="{tool.name}" }
        \\        }
        \\        window middle
        \\    }
        \\}
    runtime.array_reset(&app.shop.tools)
    if load(t, app, listed) {
        driver.yield(ctx, 4)
        all :: wide(node_of(app, "middle").rect)
        testing.expect(t, all > 1000, "an empty dock takes no room")
        for round in 0..<2 {
            add_tool(app, "adze", "Adze", 4)
            driver.yield(ctx, 4)
            testing.expect(
                t,
                node_of(app, "side.adze").rect.min.x >= node_of(app, "middle").rect.max.x,
                "a window for it splits it off"
            )
            testing.expect(t, wide(node_of(app, "side.adze").rect) < all * 0.3, "as wide as it says")
            runtime.array_reset(&app.shop.tools)
            driver.yield(ctx, 4)
            testing.expect(t, wide(node_of(app, "middle").rect) > all - 2, "and it's gone with its last")
        }
    }
    return .Ok
}

docking_is_used #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, docking_test)
}
