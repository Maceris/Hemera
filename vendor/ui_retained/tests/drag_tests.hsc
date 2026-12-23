package ui_retained_tests

import testing from "std:testing"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"

// Drag and drop (dragging.hsc)

/** What's been dropped, and clicked. */
Drops :: struct {
    drops   : u32,
    clicks  : u32,
    onto    : ui.Handle,
    dragged : ui.Handle,
}

note_drop :: fn(user : rawptr, u : ptr[mut ui.Ui], event : ui.Event) {
    drops :: cast[ptr[mut Drops]](user)
    if event.kind == .Dropped {
        drops.drops += 1
        drops.onto = event.node
        drops.dragged = event.dragged
    }
    if event.kind == .Clicked {
        drops.clicks += 1
    }
}

/** A square. */
square :: fn(size : f32) -> ui.Spec {
    return ui.Spec.{width = layout.fixed(size), height = layout.fixed(size)}
}

/** Whether something's a handle's. */
is_same :: fn(a : ui.Handle, b : ui.Handle) -> bool {
    return a.index == b.index && a.generation == b.generation
}

/** The states a node was in last frame. */
states_of :: fn(u : ptr[mut ui.Ui], node : ui.Handle) -> ui.States {
    return ui.node_at(u, node.index).states
}

/** A row with a "card" that has a button in it, a "chip" that's a button, a "tray" with a "slot" in it, and a "bin". */
Table :: struct {
    card : ui.Handle,
    chip : ui.Handle,
    tray : ui.Handle,
    slot : ui.Handle,
    bin  : ui.Handle,
}

lay_table :: fn(ctx : ptr[mut driver.ImGuiTestContext], u : ptr[mut ui.Ui]) -> Table {
    main :: must(ctx, ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{direction = .Row, gap = 20}))
    table := Table.{}
    table.card = must(ctx, ui.add(u, main, "card", square(80)))
    _ = must(ctx, ui.add(u, table.card, "flip", ui.Spec.{kind = .Button, text = "Flip"}))
    table.chip = must(ctx, ui.add(u, main, "chip", ui.Spec.{kind = .Button, text = "Chip"}))
    table.tray = must(ctx, ui.add(u, main, "tray", square(100)))
    table.slot = must(ctx, ui.add(u, table.tray, "slot", square(30)))
    table.bin = must(ctx, ui.add(u, main, "bin", square(60)))
    _ = ui.set_drag(u, table.card, "card", "7")
    _ = ui.set_drag(u, table.chip, "chip")
    _ = ui.set_drop(u, table.tray, "chip card")
    _ = ui.set_drop(u, table.slot, "card")
    _ = ui.set_drop(u, table.bin, "chips")
    return table
}

drags_by_mouse_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    u :: &app.ui
    table :: lay_table(ctx, u)
    drops := new(Drops)
    defer free(drops)
    ui.watch_events(u, note_drop, drops)
    defer ui.stop_watching(u, drops)
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.drag(&steps, "main/card", "main/tray")?
    testing.expect_eq(t, drops.drops, 1, "dropped")
    testing.expect(t, is_same(drops.onto, table.tray) && is_same(drops.dragged, table.card), "it, on that")
    testing.expect_eq(t, ui.drag_value(u, drops.dragged), "7", "what it says of itself")
    testing.expect_eq(t, ui.drag_value(u, table.chip), "chip", "or its id")
    testing.expect(t, ui.dragged(u).generation == 0, "it's over")
    auto.drag(&steps, "main/card", "main/tray/slot")?
    testing.expect(t, is_same(drops.onto, table.slot) && drops.drops == 2, "the smallest that takes it, alone")
    // A chip over the slot, which takes only cards
    auto.hover(&steps, "main/chip")?
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    slot :: ui.node_at(u, table.slot.index).rect
    driver.mouse_move_to_pos(ctx, (slot.min + slot.max) * 0.5)
    driver.yield(ctx, 2)
    driver.mouse_up(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, is_same(drops.onto, table.tray) && drops.drops == 3, "of those that take it")
    testing.expect_eq(t, drops.clicks, 0, "a button that's dragged isn't clicked")
    auto.click(&steps, "main/chip")?
    auto.click(&steps, "main/card/flip")?
    testing.expect_eq(t, drops.clicks, 2, "nor stopped from being, nor what's in what's draggable")
    // Held over one that doesn't take it, then one that does
    auto.hover(&steps, "main/card")?
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, is_same(ui.dragged(u), table.card), "it's held")
    testing.expect(t, (states_of(u, table.card) & ui.States_Dragged) != 0, "and says so")
    testing.expect_eq(t, states_of(u, table.tray) & ui.States_Accepting, ui.States_Accepting, "what'd take it does")
    testing.expect_eq(t, states_of(u, table.bin), ui.States_None, "what wouldn't, doesn't")
    bin :: ui.node_at(u, table.bin.index).rect
    driver.mouse_move_to_pos(ctx, (bin.min + bin.max) * 0.5)
    driver.mouse_up(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, drops.drops == 3 && ui.dragged(u).generation == 0, "let go of there, it's put back")
    // Escape
    auto.hover(&steps, "main/card")?
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    tray :: ui.node_at(u, table.tray.index).rect
    driver.mouse_move_to_pos(ctx, (tray.min + tray.max) * 0.5)
    driver.yield(ctx, 2)
    testing.expect(t, (states_of(u, table.tray) & ui.States_Targeted) != 0, "over it, it'd be dropped there")
    auto.press(&steps, .Escape)
    testing.expect(t, ui.dragged(u).generation == 0, "Escape puts it back")
    driver.mouse_up(ctx)
    driver.yield(ctx, 2)
    testing.expect_eq(t, drops.drops, 3, "so nothing's dropped")
    // The program
    auto.hover(&steps, "main/card")?
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, ui.dragged(u).generation != 0, "held again")
    ui.put_back(u)
    driver.yield(ctx, 2)
    testing.expect(t, ui.dragged(u).generation == 0, "put back, it stays there")
    driver.mouse_up(ctx)
    driver.yield(ctx, 2)
    // Not on what's disabled
    _ = ui.set_disabled(u, table.tray, true)
    testing.expect(t, ui.takes_drop(u, table.tray, table.card), "its kind's right")
    auto.hover(&steps, "main/card")?
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    driver.mouse_move_to_pos(ctx, (tray.min + tray.max) * 0.5)
    driver.yield(ctx, 2)
    driver.mouse_up(ctx)
    driver.yield(ctx, 2)
    testing.expect_eq(t, drops.drops, 3, "but it's disabled")
    _ = ui.set_drop(u, table.card, "card")
    testing.expect(t, !ui.takes_drop(u, table.card, table.card), "nothing's dropped on itself")
    testing.expect(t, !ui.set_drag(u, ui.find(u, "main").node, "card"), "a surface can't be dragged")
    // One that's removed as it's held
    auto.hover(&steps, "main/card")?
    driver.mouse_down(ctx)
    driver.mouse_lift_drag_threshold(ctx)
    driver.yield(ctx)
    testing.expect(t, ui.dragged(u).generation != 0, "held")
    _ = ui.remove(u, table.card)
    driver.yield(ctx, 2)
    testing.expect(t, ui.dragged(u).generation == 0, "gone, it isn't")
    driver.mouse_up(ctx)
    return .Ok
}

drags_by_mouse #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, drags_by_mouse_test)
}

carries_by_keys_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    u :: &app.ui
    ctx.ui_context.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard | imgui.ImGuiConfigFlags_NavEnableGamepad
    table :: lay_table(ctx, u)
    drops := new(Drops)
    defer free(drops)
    ui.watch_events(u, note_drop, drops)
    defer ui.stop_watching(u, drops)
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.wait(&steps, "main/card", .Shown)?
    ui.focus_on(u, table.card)
    auto.wait(&steps, "main/card", .Focused)?
    auto.press(&steps, .Enter)
    testing.expect(t, is_same(ui.dragged(u), table.card), "activated, it's picked up")
    // The chip's between, but takes nothing
    auto.press(&steps, .RightArrow)
    testing.expect(t, !ui.holds(u, "main/chip", .Focused), "only what takes it is moved to")
    first :: ui.holds(u, "main/tray", .Focused) || ui.holds(u, "main/tray/slot", .Focused)
    testing.expect(t, first, "one that does")
    onto :: if ui.holds(u, "main/tray", .Focused) { table.tray } else { table.slot }
    testing.expect(t, (states_of(u, onto) & ui.States_Targeted) != 0, "where it'd be dropped")
    auto.press(&steps, .Enter)
    testing.expect(t, drops.drops == 1 && is_same(drops.onto, onto), "activated, it's dropped there")
    testing.expect(t, ui.dragged(u).generation == 0, "it's over")
    auto.wait(&steps, "main/card", .Focused)?
    // Put back by itself, by Escape, and by a pad's cancel
    auto.press(&steps, .Enter)
    testing.expect(t, ui.dragged(u).generation != 0, "picked up")
    auto.press(&steps, .Enter)
    testing.expect(t, ui.dragged(u).generation == 0, "and put back")
    auto.press(&steps, .Enter)
    auto.press(&steps, .Escape)
    testing.expect(t, ui.dragged(u).generation == 0, "by Escape")
    auto.wait(&steps, "main/card", .Focused)?
    testing.expect_eq(t, drops.drops, 1, "dropped on nothing")
    // A button does what it does, if that's anything
    ui.focus_on(u, table.chip)
    auto.wait(&steps, "main/chip", .Focused)?
    auto.press(&steps, .Enter)
    testing.expect(t, is_same(ui.dragged(u), table.chip) && drops.clicks == 0, "one that does nothing's picked up")
    auto.press(&steps, .Escape)
    testing.expect_ok(t, ui.bind(u, table.chip, .Clicked, "tree.remove", Nothing.{}), "bound")
    auto.press(&steps, .Enter)
    testing.expect(t, ui.dragged(u).generation == 0 && drops.clicks == 1, "another's clicked")
    return .Ok
}

carries_by_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, carries_by_keys_test)
}

carries_between_surfaces_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    u :: &app.ui
    ctx.ui_context.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard
    drops := new(Drops)
    defer free(drops)
    ui.watch_events(u, note_drop, drops)
    defer ui.stop_watching(u, drops)
    hand :: must(ctx, ui.add_surface(u, "hand", ui.Placement.{closes = true}))
    card :: must(ctx, ui.add(u, hand, "card", square(60)))
    table :: must(ctx, ui.add_surface(u, "table", ui.Placement.{x = .End}, square(200)))
    _ = ui.set_drag(u, card, "card")
    _ = ui.set_drop(u, table, "card")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.wait(&steps, "hand/card", .Shown)?
    ui.focus_on(u, card)
    auto.wait(&steps, "hand/card", .Focused)?
    auto.press(&steps, .Enter)
    auto.wait(&steps, "table", .Focused)?
    auto.press(&steps, .Enter)
    testing.expect(t, drops.drops == 1 && is_same(drops.onto, table), "on another surface")
    auto.wait(&steps, "hand/card", .Focused)?
    auto.press(&steps, .Enter)
    auto.press(&steps, .Escape)
    testing.expect(t, ui.dragged(u).generation == 0, "Escape's the drag's")
    testing.expect(t, ui.holds(u, "hand", .Shown), "not the surface's")
    auto.drag(&steps, "hand/card", "table")?
    testing.expect_eq(t, drops.drops, 2, "by the mouse too")
    // By clicks alone, as an action's; a surface that closes would, at a click outside it
    _ = ui.set_placement(u, hand, ui.Placement.{})
    testing.expect_ok(t, ui.register_surface_actions(&app.actions), "the package's actions")
    index :: ui.find_action(&app.actions, "node.pick_up")
    call := ui.Call.{app = app.actions.app, ui = u}
    params := ui.PickUpParams.{node = "hand/card"}
    testing.expect(t, ui.run_action(&app.actions, index, &call, &params), "picked up")
    auto.click(&steps, "table")?
    testing.expect_eq(t, drops.drops, 3, "a click drops it")
    testing.expect(t, ui.run_action(&app.actions, index, &call, &params), "again")
    driver.mouse_move_to_pos(ctx, f32.[200, 400])
    driver.mouse_click(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, drops.drops == 3 && ui.dragged(u).generation == 0, "elsewhere, puts it back")
    params.node = "table"
    testing.expect(t, !ui.run_action(&app.actions, index, &call, &params), "what can't be dragged isn't")
    return .Ok
}

carries_between_surfaces #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, carries_between_surfaces_test)
}

draws_what_is_dragged #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    stage :: set_stage()
    defer strike(stage)
    u :: &stage.ui
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", states = ui.States_Dragged, style = ui.Style.{opacity = 0}})
    ui.add_rule(&u.theme, ui.Rule.{class = "cover", style = ui.Style.{background = ui.rgba(0, 0, 255)}})
    main :: ui.add_surface(u, "main") or_return .Error(.Failed)
    box :: ui.add(u, main, "box", chip(40)) or_return .Error(.Failed)
    cover :: ui.Spec.{class = "cover", width = layout.fixed(60), height = layout.fixed(100)}
    _ = ui.add_surface(u, "cover", ui.Placement.{x = .End}, cover) or_return .Error(.Failed)
    _ = ui.set_drag(u, box, "chip")
    g :: stage.g or_return .Error(.Failed)
    play(stage, 0.1)
    imgui.io_add_mouse_pos_event(&g.io, 10, 10)
    play(stage, 0.1)
    imgui.io_add_mouse_button_event(&g.io, 0, true)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 20, 20), RED, "pressed, it's where it was")
    imgui.io_add_mouse_pos_event(&g.io, 150, 40)
    play(stage, 0.1)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 20, 20), WHITE, "dragged, it's left its place, as the theme has it")
    testing.expect_eq(t, at(stage, 142, 32), RED, "it's held where it was taken hold of, over the rest")
    testing.expect_eq(t, at(stage, 178, 68), RED, "all of it")
    testing.expect_eq(t, at(stage, 185, 40), BLUE, "and no more")
    imgui.io_add_mouse_button_event(&g.io, 0, false)
    play(stage, 0.1)
    play(stage, 0.1)
    testing.expect_eq(t, at(stage, 20, 20), RED, "let go of, it's back")
    testing.expect_eq(t, at(stage, 160, 50), BLUE, "and nowhere else")
    // Over its look's time, if it has one
    ui.add_rule(&u.theme, ui.Rule.{class = "chip", style = ui.Style.{time = 1, ease = .Linear}})
    ui.invalidate(u)
    imgui.io_add_mouse_pos_event(&g.io, 10, 10)
    play(stage, 2)
    imgui.io_add_mouse_button_event(&g.io, 0, true)
    play(stage, 0.1)
    imgui.io_add_mouse_pos_event(&g.io, 110, 10)
    play(stage, 2)
    play(stage, 2)
    imgui.io_add_mouse_button_event(&g.io, 0, false)
    play(stage, 0.1)
    play(stage, 0.5)
    testing.expect(t, ui.node_at(u, box.index).pose.move_x == 50, "halfway back")
    play(stage, 0.6)
    testing.expect_eq(t, at(stage, 20, 20), RED, "back")
    return .Ok
}
