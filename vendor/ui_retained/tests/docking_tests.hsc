package ui_retained_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"

// ---- Docking

/** Add a window that starts in an area of a dock space, with a label "text" that fills it. */
add_window :: fn(
    ctx : ptr[mut driver.ImGuiTestContext],
    u : ptr[mut ui.Ui],
    id : string,
    title #escaping : string,
    dock : ui.Handle,
    area : u32
) -> ui.Handle {
    made :: must(
        ctx,
        ui.add_surface(
            u,
            id,
            ui.Placement.{window = true, dock = dock, dock_area = area, closes = true},
            ui.Spec.{text = title, width = layout.fixed(200), height = layout.fixed(100)}
        )
    )
    _ = must(ctx, ui.add(u, made, "text", ui.Spec.{kind = .Box, width = layout.grow(), height = layout.grow()}))
    return made
}

/**
 * A surface "main" filling 800 by 500 with a dock space "docks": 25% on the left, area 1, and 20% of the rest at the
 * bottom, area 2. "tools" and "layers" start on the left, "log" at the bottom, "view" in the middle.
 */
make_docks :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(
        ctx,
        ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{width = layout.fixed(800), height = layout.fixed(500)})
    )
    docks :: must(
        ctx,
        ui.add(u, main, "docks", ui.Spec.{kind = .DockSpace, width = layout.grow(), height = layout.grow()})
    )
    areas :: ui.DockArea.[
        ui.DockArea.{of = 0, side = .Left, share = 0.25},
        ui.DockArea.{of = 0, side = .Down, share = 0.2}
    ]
    testing.expect(t, ui.set_dock_areas(u, docks, areas[..]), "areas are set")
    _ = add_window(ctx, u, "tools", "Tools", docks, 1)
    _ = add_window(ctx, u, "layers", "Layers", docks, 1)
    _ = add_window(ctx, u, "log", "Log", docks, 2)
    _ = add_window(ctx, u, "view", "View", docks, 0)
    for id in string.["tools", "layers", "log", "view"] {
        testing.expect_ok(t, ui.bind(u, ui.find(u, id).node, .Closed, "count.add", Add.{}), "bound")
    }
    driver.yield(ctx, 4)
    return app
}

/** ImGui's window for a surface; null if it hasn't one. */
window_of :: fn(app : ptr[mut App], g : ptr[mut imgui.ImGuiContext], id : string) -> ptr[mut imgui.ImGuiWindow]? {
    made :: ui.get(&app.ui, ui.find(&app.ui, id).node) or_return null
    return imgui.find_window_by_id(g, made.imgui_id)
}

/** The dock node a surface's window is in; 0 for none. */
docked_in :: fn(app : ptr[mut App], g : ptr[mut imgui.ImGuiContext], id : string) -> imgui.ImGuiID {
    window :: window_of(app, g, id) or_return 0
    return if window.dock_is_active { window.dock_id } else { 0 }
}

/** Where a node is, all zeros if it's gone. */
rect_of :: fn(app : ptr[mut App], selector : string) -> imgui.ImRect {
    made :: ui.get(&app.ui, ui.find(&app.ui, selector).node) or_return imgui.ImRect.{}
    return made.rect
}

wide :: fn(rect : imgui.ImRect) -> f32 {
    return rect.max.x - rect.min.x
}

near :: fn(a : f32, b : f32, by : f32) -> bool {
    return a - b < by && b - a < by
}

docks_windows_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: make_docks(ctx)
    t :: &ctx.t
    g :: ctx.ui_context
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    tools :: docked_in(app, g, "tools")
    log :: docked_in(app, g, "log")
    view :: docked_in(app, g, "view")
    testing.expect(t, tools != 0 && log != 0 && view != 0, "all are docked")
    testing.expect(t, tools != log && log != view && tools != view, "each area's its own")
    testing.expect_eq(t, docked_in(app, g, "layers"), tools, "windows of one area share it")
    testing.expect(
        t,
        near(wide(rect_of(app, "log/text")), wide(rect_of(app, "log")) - 16, 1),
        "what's in a window fills it"
    )
    testing.expect(t, rect_of(app, "view/text").min.x > 200, "the middle's beside the left")
    testing.expect(t, rect_of(app, "log/text").min.y > rect_of(app, "view/text").max.y, "and over the bottom")

    // One tab of two is open
    open :: if auto.holds(&steps, "tools/text", .Shown) && wide(rect_of(app, "tools/text")) > 0 {
        "tools"
    }
    else {
        "layers"
    }
    other :: if strings.equal(open, "tools") { "layers" } else { "tools" }
    testing.expect(t, wide(rect_of(app, open)) > 0, "a tab's open")
    testing.expect_eq(t, wide(rect_of(app, other)), 0, "and the other isn't")
    shut :: window_of(app, g, other) or_return .Error(.Failed)
    driver.item_click_id(ctx, shut.tab_id)
    driver.yield(ctx, 2)
    testing.expect(t, wide(rect_of(app, other)) > 0, "clicking a tab opens it")
    testing.expect_eq(t, wide(rect_of(app, open)), 0, "and shuts the open one")
    testing.expect(t, ui.raise_window(&app.ui, ui.find(&app.ui, open).node), "a window's raised")
    driver.yield(ctx, 3)
    testing.expect(t, wide(rect_of(app, open)) > 0, "which opens its tab")
    testing.expect(t, !ui.raise_window(&app.ui, ui.find(&app.ui, "main").node), "but not what's no window")
    testing.expect(t, !ui.raise_window(&app.ui, ui.Handle.{}), "nor nothing")

    // Its close button hides it, and it comes back where it was
    closing :: window_of(app, g, open) or_return .Error(.Failed)
    driver.mouse_move_id(ctx, closing.tab_id)
    driver.item_click_id(ctx, imgui.im_hash_str("#CLOSE", closing.id))
    auto.wait(&steps, open, .Hidden)?
    testing.expect_eq(t, app.count, 1, "closing says so, once")
    auto.press(&steps, .Escape)
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.count, 1, "Escape closes no window")
    _ = ui.set_hidden(&app.ui, ui.find(&app.ui, open).node, false)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, open), docked_in(app, g, other), "a window comes back to its area")

    // A title is what a window's called, not what it is
    before :: window_of(app, g, "view") or_return .Error(.Failed)
    _ = ui.set_text(&app.ui, ui.find(&app.ui, "view").node, "Another")
    driver.yield(ctx, 2)
    after :: window_of(app, g, "view") or_return .Error(.Failed)
    testing.expect(t, before == after && docked_in(app, g, "view") == view, "a new title's the same window")
    testing.expect(t, strings.starts_with(imgui.window_name(after), "Another###"), "with the title")
    return .Ok
}

docks_windows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, docks_windows_test)
}

undocks_and_resets_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: make_docks(ctx)
    t :: &ctx.t
    g :: ctx.ui_context
    u :: &app.ui
    log :: window_of(app, g, "log") or_return .Error(.Failed)
    driver.undock_window(ctx, imgui.window_name(log))
    driver.yield(ctx, 3)
    testing.expect_eq(t, docked_in(app, g, "log"), 0, "a tab dragged away floats")
    testing.expect(t, wide(rect_of(app, "log/text")) > 0, "and shows what's in it")

    // It's kept over the dock space it came from, however that's clicked
    view :: rect_of(app, "view/text")
    click_at(ctx, view.max.x - 10, view.min.y + 10)
    behind :: window_of(app, g, "main") or_return .Error(.Failed)
    testing.expect(
        t,
        imgui.find_window_display_index(g, log) > imgui.find_window_display_index(g, behind),
        "a window's over the dock space it left"
    )
    testing.expect(t, near(wide(rect_of(app, "view")), 590, 10), "which has its area's share")

    // Sized by its corner, what's in it is laid out again
    imgui.set_window_size_window(g, log, f32.[333, 222])
    driver.yield(ctx)
    testing.expect(t, near(wide(rect_of(app, "log/text")), 333 - 16, 8), "it's laid out in the size it has")

    // Into another's area
    to :: window_of(app, g, "view") or_return .Error(.Failed)
    driver.dock_into_id(ctx, log.id, to.dock_id)
    driver.yield(ctx, 3)
    testing.expect_eq(t, docked_in(app, g, "log"), docked_in(app, g, "view"), "dropped on another, it's docked there")

    // Hidden with what it's docked in, and still there after
    main :: ui.find(u, "main").node
    _ = ui.set_hidden(u, main, true)
    driver.yield(ctx, 4)
    testing.expect(t, !log.active, "windows are hidden with their dock space")
    _ = ui.set_hidden(u, main, false)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "log"), docked_in(app, g, "view"), "and stay docked")

    docks :: ui.find(u, "main/docks").node
    testing.expect(t, ui.reset_dock(u, docks), "it's put back")
    driver.yield(ctx, 4)
    testing.expect(t, docked_in(app, g, "log") != docked_in(app, g, "view"), "where it started")
    testing.expect(t, rect_of(app, "log/text").min.y > rect_of(app, "view").max.y - 1, "at the bottom")
    driver.undock_window(ctx, imgui.window_name(log))
    driver.yield(ctx, 3)
    testing.expect_eq(t, docked_in(app, g, "log"), 0, "and can be taken out again")

    // Other areas: they're all put in those
    one :: ui.DockArea.[ui.DockArea.{of = 0, side = .Right, share = 0.5}]
    testing.expect(t, ui.set_dock_areas(u, docks, one[..]), "areas can be changed")
    driver.yield(ctx, 4)
    testing.expect(
        t,
        near(rect_of(app, "main").max.x - rect_of(app, "layers").min.x, 400, 30)
            || near(rect_of(app, "main").max.x - rect_of(app, "tools").min.x, 400, 30),
        "to the right half"
    )
    return .Ok
}

undocks_and_resets #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, undocks_and_resets_test)
}

windows_float_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    g :: ctx.ui_context
    u :: &app.ui
    window :: must(
        ctx,
        ui.add_surface(
            u,
            "notes",
            ui.Placement.{window = true, float = layout.Float.{shift_x = 40, shift_y = 30}},
            ui.Spec.{width = layout.fixed(300), height = layout.fixed(200)}
        )
    )
    _ = must(ctx, ui.add(u, window, "go", ui.Spec.{kind = .Button, text = "Go", width = layout.grow()}))
    testing.expect_ok(t, ui.bind(u, ui.find(u, "notes/go").node, .Clicked, "count.add", Add.{}), "bound")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "notes/go")?
    testing.expect_eq(t, app.count, 1, "what's in a window is used")
    made :: window_of(app, g, "notes") or_return .Error(.Failed)
    testing.expect(t, made.pos.x == 40 && made.pos.y == 30, "it starts where it's placed")
    testing.expect(t, near(wide(rect_of(app, "notes")), 300, 1), "as large as its spec says")
    testing.expect(t, strings.starts_with(imgui.window_name(made), "notes###"), "called by its id with no title")
    imgui.set_window_pos_window(g, made, f32.[100, 120])
    driver.yield(ctx, 2)
    testing.expect_eq(t, rect_of(app, "notes").min.x, 100, "it stays where it's moved to")
    auto.click(&steps, "notes/go")?
    testing.expect_eq(t, app.count, 2, "and is used there")

    placed := (ui.get(u, window) or_return .Error(.Failed)).placement
    placed.window = false
    testing.expect(t, ui.set_placement(u, window, placed), "a window's placement can be set")
    testing.expect(t, (ui.get(u, window) or_return .Error(.Failed)).placement.window, "but it stays a window")

    // What's wrong is refused, and changes nothing
    docks :: must(ctx, ui.add(u, window, "docks", ui.Spec.{kind = .DockSpace, width = layout.grow()}))
    good :: ui.DockArea.[ui.DockArea.{side = .Left, share = 0.5}]
    late :: ui.DockArea.[ui.DockArea.{of = 1, side = .Left, share = 0.5}]
    none :: ui.DockArea.[ui.DockArea.{side = .Left, share = 0}]
    whole :: ui.DockArea.[ui.DockArea.{side = .Left, share = 1}]
    many : ui.DockArea[..]
    defer runtime.array_free(&many)
    for i in 0..=ui.MAX_DOCK_AREAS {
        runtime.array_add(&many, ui.DockArea.{side = .Left, share = 0.5})
    }
    testing.expect(t, ui.set_dock_areas(u, docks, good[..]), "good areas are taken")
    testing.expect(t, !ui.set_dock_areas(u, docks, late[..]), "not ones split off a later one")
    testing.expect(t, !ui.set_dock_areas(u, docks, none[..]), "nor with no share")
    testing.expect(t, !ui.set_dock_areas(u, docks, whole[..]), "nor with all of it")
    testing.expect(t, !ui.set_dock_areas(u, docks, many[..]), "nor too many")
    testing.expect(t, !ui.set_dock_areas(u, window, good[..]), "nor for what's no dock space")
    testing.expect(t, !ui.reset_dock(u, window), "which isn't reset either")
    kept :: (ui.get(u, docks) or_return .Error(.Failed)).dock or_return .Error(.Failed)
    testing.expect_eq(t, kept.areas.count, 1, "the good ones stay")
    testing.expect_ok(t, ui.remove(u, docks), "a dock space can be removed")
    testing.expect_eq(t, u.dock_spaces.count, 0, "and is forgotten")
    driver.yield(ctx, 2)
    return .Ok
}

windows_float #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, windows_float_test)
}

/** The areas and windows of make_docks again, in a new UI over the same ImGui context. */
start_again :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: driver.get_vars[App](ctx)
    free_app(app)
    app^ = App.{}
    return make_docks(ctx)
}

keeps_layouts_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app := make_docks(ctx)
    t :: &ctx.t
    g :: ctx.ui_context
    log :: window_of(app, g, "log") or_return .Error(.Failed)
    driver.undock_window(ctx, imgui.window_name(log))
    driver.yield(ctx, 3)
    saved :: ui.copy_text(imgui.save_ini_settings_to_memory(g))
    defer ui.free_text(saved)
    imgui.load_ini_settings_from_memory(g, saved)
    app = start_again(ctx)
    testing.expect_eq(t, docked_in(app, g, "log"), 0, "what the settings say wins over the areas")
    testing.expect(t, docked_in(app, g, "tools") != 0, "for those docked too")
    testing.expect_eq(t, docked_in(app, g, "tools"), docked_in(app, g, "layers"), "together, as they were")
    docks :: ui.find(&app.ui, "main/docks").node
    _ = add_window(ctx, &app.ui, "extra", "Extra", docks, 1)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "extra"), docked_in(app, g, "tools"), "a new one joins its area's")
    _ = add_window(ctx, &app.ui, "more", "More", docks, 2)
    driver.yield(ctx, 4)
    more :: rect_of(app, "more")
    testing.expect(t, more.min.y > rect_of(app, "view").max.y, "or has the area split off again")
    testing.expect(t, more.min.x > 100 && wide(more) > 500, "off what it was first split off")

    // The left was split off first, so it's beside the bottom too
    into :: window_of(app, g, "view") or_return .Error(.Failed)
    for id in string.["tools", "layers", "extra"] {
        window :: window_of(app, g, id) or_return .Error(.Failed)
        driver.dock_into_id(ctx, window.id, into.dock_id)
        driver.yield(ctx, 2)
    }
    testing.expect_eq(t, docked_in(app, g, "extra"), docked_in(app, g, "view"), "the left's emptied")
    _ = add_window(ctx, &app.ui, "along", "Along", docks, 1)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "along"), docked_in(app, g, "view"), "a new one goes where the rest went")
    for id in string.["tools", "layers", "extra", "along"] {
        testing.expect_ok(t, ui.remove(&app.ui, ui.find(&app.ui, id).node), "removed")
    }
    _ = add_window(ctx, &app.ui, "last", "Last", docks, 1)
    driver.yield(ctx, 4)
    last :: rect_of(app, "last")
    testing.expect(t, last.max.x < rect_of(app, "more").min.x, "on the left of all")
    testing.expect(t, near(last.max.y, rect_of(app, "more").max.y, 2), "as tall as all")
    testing.expect(t, near(wide(last), 196, 8), "and a quarter as wide")
    return .Ok
}

keeps_layouts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, keeps_layouts_test)
}

keeps_others_docked_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: make_docks(ctx)
    t :: &ctx.t
    g :: ctx.ui_context
    app.own_window = true
    driver.yield(ctx, 2)
    own :: imgui.find_window_by_name(g, "Own") or_return .Error(.Failed)
    view :: docked_in(app, g, "view")
    driver.dock_into_id(ctx, own.id, view)
    driver.yield(ctx, 2)
    testing.expect_eq(t, own.dock_id, view, "a window of the program's own is docked")
    main :: ui.find(&app.ui, "main").node
    _ = ui.set_hidden(&app.ui, main, true)
    driver.yield(ctx, 4)
    _ = ui.set_hidden(&app.ui, main, false)
    driver.yield(ctx, 4)
    testing.expect_eq(t, own.dock_id, view, "and stays so while the dock space is hidden")

    // Windows that float together aren't where a new one goes
    tools :: window_of(app, g, "tools") or_return .Error(.Failed)
    layers :: window_of(app, g, "layers") or_return .Error(.Failed)
    driver.undock_window(ctx, imgui.window_name(tools))
    // Out from where the other's going
    imgui.set_window_pos_window(g, tools, f32.[400, 250])
    driver.yield(ctx, 2)
    driver.undock_window(ctx, imgui.window_name(layers))
    imgui.set_window_pos_window(g, layers, f32.[300, 60])
    driver.yield(ctx, 2)
    driver.dock_into_id(ctx, layers.id, tools.id)
    driver.yield(ctx, 3)
    testing.expect(t, tools.dock_id != 0 && tools.dock_id == layers.dock_id, "two float together")
    host :: tools.root_window_dock_tree or_return .Error(.Failed)
    behind :: window_of(app, g, "main") or_return .Error(.Failed)
    below :: rect_of(app, "log")
    testing.expect(t, wide(below) > 0, "there's somewhere to click")
    click_at(ctx, below.max.x - 5, below.max.y - 5)
    testing.expect(
        t,
        imgui.find_window_display_index(g, host) > imgui.find_window_display_index(g, behind),
        "over the dock space, however that's clicked"
    )
    docks :: ui.find(&app.ui, "main/docks").node
    _ = add_window(ctx, &app.ui, "extra", "Extra", docks, 1)
    driver.yield(ctx, 4)
    testing.expect(t, docked_in(app, g, "extra") != 0, "a new one's docked")
    testing.expect(t, docked_in(app, g, "extra") != tools.dock_id, "not with them")
    testing.expect(t, rect_of(app, "extra").max.x < rect_of(app, "log").min.x, "but on the left")
    return .Ok
}

keeps_others_docked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, keeps_others_docked_test)
}

docks_in_a_modal_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    g :: ctx.ui_context
    u :: &app.ui
    asks :: must(
        ctx,
        ui.add_surface(
            u,
            "asks",
            ui.Placement.{layer = .Front, modal = true},
            ui.Spec.{width = layout.fixed(500), height = layout.fixed(400)}
        )
    )
    docks :: must(
        ctx,
        ui.add(u, asks, "docks", ui.Spec.{kind = .DockSpace, width = layout.grow(), height = layout.grow()})
    )
    areas :: ui.DockArea.[
        ui.DockArea.{of = 0, side = .Left, share = 0.5},
        ui.DockArea.{of = 1, side = .Down, share = 0.5},
        ui.DockArea.{of = 1, side = .Down, share = 0.5}
    ]
    testing.expect(t, ui.set_dock_areas(u, docks, areas[..]), "areas are set")
    window :: add_window(ctx, u, "one", "One", docks, 1)
    go :: must(ctx, ui.add(u, window, "go", ui.Spec.{kind = .Button, text = "Go"}))
    testing.expect_ok(t, ui.bind(u, go, .Clicked, "count.add", Add.{}), "bound")
    three :: add_window(ctx, u, "three", "Three", docks, 3)
    driver.yield(ctx, 4)
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "one/go")?
    testing.expect_eq(t, app.count, 1, "windows docked in a dialog are used as it is")

    // An area split off between two others, which then are where they were
    _ = add_window(ctx, u, "two", "Two", docks, 2)
    driver.yield(ctx, 4)
    testing.expect(t, rect_of(app, "two").min.y > rect_of(app, "three").max.y, "under both that were over it")
    _ = add_window(ctx, u, "with", "With", docks, 1)
    driver.yield(ctx, 4)
    testing.expect_eq(t, docked_in(app, g, "with"), docked_in(app, g, "one"), "and the first is still the first")
    testing.expect_ok(t, ui.remove(u, three), "removed")
    driver.yield(ctx, 4)

    // What's attached is over what it's attached to, whichever's in the higher layer
    note :: must(ctx, ui.add_surface(u, "note", ui.Placement.{attached = docks}, ui.Spec.{}))
    _ = must(ctx, ui.add(u, note, "says", ui.Spec.{kind = .Label, text = "Here"}))
    driver.yield(ctx, 3)
    over :: window_of(app, g, "note") or_return .Error(.Failed)
    under :: window_of(app, g, "asks") or_return .Error(.Failed)
    testing.expect(
        t,
        imgui.find_window_display_index(g, over) > imgui.find_window_display_index(g, under),
        "an attached surface is on top"
    )
    low :: must(ctx, ui.add_surface(u, "low", ui.Placement.{layer = .Background}, ui.Spec.{}))
    menu :: must(ctx, ui.add_surface(u, "menu", ui.Placement.{layer = .Front, attached = low}, ui.Spec.{}))
    other :: must(ctx, ui.add_surface(u, "other", ui.Placement.{}, ui.Spec.{}))
    testing.expect(t, ui.rank_of(u, menu.index) > ui.rank_of(u, other.index), "in its own layer if that's higher")
    return .Ok
}

docks_in_a_modal #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, docks_in_a_modal_test)
}

needs_docking_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    ctx.ui_context.io.config_flags &= ~imgui.ImGuiConfigFlags_DockingEnable
    app :: make_docks(ctx)
    driver.yield(ctx, 2)
    testing.expect(&ctx.t, app.ui.dock_warned, "it's said that ImGui's docking isn't on")
    testing.expect_eq(&ctx.t, docked_in(app, ctx.ui_context, "log"), 0, "and windows float")
    testing.expect(&ctx.t, wide(rect_of(app, "log/text")) > 0, "but are shown")
    return .Ok
}

needs_docking #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, needs_docking_test)
}
