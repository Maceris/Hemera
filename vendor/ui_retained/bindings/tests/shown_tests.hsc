package ui_retained_bindings_tests

import runtime from "base:runtime"
import gamepad from "std:gamepad"
import testing from "std:testing"
import imgui from "vendor:imgui"
import imgui_impl_window from "vendor:imgui/backends/window"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_pictures as pictures from "vendor:ui_retained/automation/pictures"
import ui_retained_bindings as bindings from "vendor:ui_retained/bindings"
import ui_retained_bindings_screen as screens from "vendor:ui_retained/bindings/screen"
import ui_retained_markup from "vendor:ui_retained/markup"

// Showing the keys, and changing them by pressing others

Die :: struct {
    slot : i32,
}

/** What MENU is over. */
Data :: struct {
    dice : Die[..],
    held : i32 = 1,
    input : string = "help",
}

MENU ::
    \\surface menu x=start y=end class=menu {
    \\    label "Press {key_of('game.roll')} to roll, or {key_of(input)}" id=said
    \\    button Roll id=roll keys=#true width=200 on-click="dice.roll" tooltip="Rolls them all"
    \\    button Look id=look tooltip="Nothing does it" on-click="reload"
    \\    button Undo id=undo tooltip="Takes it back" on-click="action.run(name: 'dice.roll')"
    \\    button Hold id=held keys=#true on-click="dice.hold(slot: held)"
    \\    for die in=dice key="die.slot" {
    \\        button "Hold {die.slot}" id=hold keys=#true on-click="dice.hold(slot: die.slot)"
    \\    }
    \\}

MENU_PICTURE :: pictures.Picture.{name = "menu", png = #file_data("references/menu.png")}

/** begin, with MENU over it. */
begin_shown :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: begin(ctx)
    for slot in i32.[1, 2] {
        runtime.array_add(&app.data.dice, Die.{slot = slot})
    }
    made :: ui_retained_markup.make(&app.ui, &app.data, "MENU")
    app.markup = made
    testing.expect(&ctx.t, ui_retained_markup.load(made, MENU), "MENU's right")
    ui_retained_markup.log_issues(made)
    driver.yield(ctx, 2)
    return app
}

/** A node's hint. */
hint_of :: fn(app : ptr[mut App], selector : string) -> string {
    return ui.node_at(&app.ui, ui.find(&app.ui, selector).node.index).hint
}

/** The text of a node's tooltip. */
tooltip_of :: fn(app : ptr[mut App], selector : string) -> string {
    target :: ui.find(&app.ui, selector).node
    for index in app.ui.surfaces {
        made :: ui.node_at(&app.ui, index)
        if ui.is_tooltip(made) && made.placement.attached.index == target.index {
            return ui.node_at(&app.ui, made.first).text
        }
    }
    return ""
}

shown_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_shown(ctx)
    made :: app.bindings or_return .Error(.Failed)
    markup :: app.markup or_return .Error(.Failed)
    t :: &ctx.t
    said :: ui.find(&app.ui, "menu/said").node
    testing.expect_eq(t, ui.text_of(&app.ui, said), "Press Space to roll, or F1", "in text")
    testing.expect_eq(t, hint_of(app, "menu/roll"), "Space", "on a button")
    testing.expect_eq(t, tooltip_of(app, "menu/roll"), "Rolls them all (Space)", "in its tooltip")
    testing.expect_eq(t, tooltip_of(app, "menu/look"), "Nothing does it", "not for what isn't bound")
    testing.expect_eq(t, tooltip_of(app, "menu/undo"), "Takes it back (Space)", "through action.run")
    testing.expect_eq(t, hint_of(app, "menu/hold.1"), "1", "by its parameters")
    testing.expect_eq(t, hint_of(app, "menu/hold.2"), "2", "each its own")
    driver.mouse_teleport_to_pos(ctx, f32.[4, 4])
    driver.yield(ctx, 2)
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    pictures.expect(&steps, "menu", MENU_PICTURE)?
    // They follow what's changed
    _ = bindings.set_chord(made, "game.roll", bindings.chord_of(.R, imgui.ImGuiMod_Shift))
    _ = bindings.set_chord(made, "game.hold-1", bindings.NO_CHORD)
    app.data.input = "game.hold-1"
    app.data.held = 2
    if app.data.dice.count > 1 {
        app.data.dice[1].slot = 100
    }
    layouts :: app.ui.layouts
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.ui.layouts, layouts + 1, "laid out once")
    testing.expect_eq(t, ui.text_of(&app.ui, said), "Press Shift+R to roll, or ", "none is nothing")
    testing.expect_eq(t, hint_of(app, "menu/roll"), "Shift+R", "on the button")
    testing.expect_eq(t, tooltip_of(app, "menu/roll"), "Rolls them all (Shift+R)", "and its tooltip")
    testing.expect_eq(t, hint_of(app, "menu/hold.1"), "", "nothing for one with none")
    testing.expect_eq(t, hint_of(app, "menu/hold.100"), "F1", "as its data's changed")
    testing.expect_eq(t, hint_of(app, "menu/held"), "2", "and as a parameter has")
    _ = bindings.set_chord(made, "game.hold-1", bindings.chord_of(.GamepadFaceUp), true)
    driver.yield(ctx, 2)
    testing.expect_eq(t, hint_of(app, "menu/hold.1"), "Face Up", "the pad's, with no key")
    // What there isn't is wrong, once the inputs are there
    testing.expect(t, !ui_retained_markup.load(markup, "surface a { label \"{key_of('game.rol')}\"; }"), "not there")
    testing.expect_eq(t, markup.issues.count, 1, "an issue")
    testing.expect_eq(
        t,
        if markup.issues.count > 0 { markup.issues[0].message } else { "" },
        "there's no input game.rol that has keys",
        "saying so"
    )
    testing.expect(t, !ui_retained_markup.load(markup, "surface a { label \"{key_of(3)}\"; }"), "nor a number")
    return .Ok
}

keys_are_shown #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, shown_steps)
}

/** Pick an input's keys by pressing a chord, and expect it to have these. */
expect_picked :: fn(
    ctx : ptr[mut driver.ImGuiTestContext],
    app : ptr[mut App],
    id : string,
    pressed : string,
    expected : string,
    pad : bool = false,
    location := #caller_location
) {
    t :: &ctx.t
    made :: app.bindings or_return void
    testing.expect(t, bindings.pick(made, id, pad), "there's one", location)
    driver.yield(ctx, 2)
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    runtime.array_reset(&app.log)
    auto.press_chord(&steps, bindings.parse_chord(pressed) or_else bindings.NO_CHORD)
    driver.yield(ctx, 2)
    testing.expect_eq(t, string_of_bytes(app.log), "", "nothing's run by it", location)
    testing.expect_eq(t, made.view.picking, false, "it's over", location)
    input :: bindings.input_at(made, bindings.find_input(made, id))
    chord : u8[..]
    defer runtime.array_free(&chord)
    bindings.append_chord(&chord, if pad { input.pad } else { input.key })
    testing.expect_eq(t, string_of_bytes(chord), expected, pressed, location)
}

picking_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    ctx.ui_context.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard | imgui.ImGuiConfigFlags_NavEnableGamepad
    ctx.ui_context.io.backend_flags |= imgui.ImGuiBackendFlags_HasGamepad
    driver.mouse_move_to_pos(ctx, ctx.ui_context.io.display_size * 0.5)
    testing.expect(t, !bindings.pick(made, "nothing"), "there's none of that name")
    expect_picked(ctx, app, "game.roll", "r", "r")
    expect_press(ctx, app, "r", "roll ")
    // One another has: it's shown, and not refused
    expect_picked(ctx, app, "game.roll", "1", "1")
    roll :: bindings.input_at(made, bindings.find_input(made, "game.roll"))
    testing.expect_eq(t, bindings.conflict_of(made, roll), "Hold die 1", "whose it is")
    expect_picked(ctx, app, "game.roll", "f1", "f1")
    testing.expect_eq(t, bindings.conflict_of(made, roll), "", "one that works elsewhere isn't in its way")
    expect_picked(ctx, app, "game.roll", "shift+alt+f9", "alt+shift+f9")
    expect_picked(ctx, app, "game.roll", "shift", "shift")
    expect_picked(ctx, app, "game.roll", "wheel-down", "wheel-down")
    expect_picked(ctx, app, "game.roll", "mouse-right", "mouse-right")
    expect_picked(ctx, app, "game.roll", "tab", "tab")
    expect_picked(ctx, app, "game.roll", "escape", "tab")
    expect_picked(ctx, app, "game.roll", "right-shoulder", "right-shoulder", true)
    expect_picked(ctx, app, "game.roll", "escape", "right-shoulder", true)
    // A pad's button isn't a key, nor the other way: it goes on waiting
    _ = bindings.pick(made, "game.roll")
    driver.yield(ctx, 2)
    driver.key_press(ctx, bindings.chord_of(.GamepadFaceUp))
    testing.expect(t, made.view.picking, "still")
    bindings.cancel_pick(made)
    testing.expect(t, !made.view.picking, "until it's told to stop")
    // The press that begins it isn't it, however long it's held
    driver.yield(ctx, 2)
    app.picks = true
    driver.key_down(ctx, bindings.chord_of(.Q))
    driver.yield(ctx, 4)
    testing.expect(t, made.view.picking, "Q was down before")
    driver.key_up(ctx, bindings.chord_of(.Q))
    driver.yield(ctx, 2)
    testing.expect(t, made.view.picking, "and let go of")
    bindings.cancel_pick(made)
    driver.yield(ctx, 2)
    expect_press(ctx, app, "2", "hold:2 ")
    app.picks = false
    // A click that's picked isn't the button's under it, and Escape leaves what closes by it
    _ = bindings.pick(made, "game.roll")
    driver.yield(ctx, 2)
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    runtime.array_reset(&app.log)
    auto.click(&steps, "table/roll")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, string_of_bytes(app.log), "", "the button wasn't clicked")
    testing.expect_eq(t, roll.key_label, "Left Click", "but picked")
    auto.click(&steps, "table/roll")?
    testing.expect_eq(t, string_of_bytes(app.log), "hold:77 ", "the next click's its")
    // What closes by a press outside it, or Escape, doesn't by those
    more :: ui.add_surface(&app.ui, "more", ui.Placement.{x = .End, closes = true}, ui.Spec.{}) or_else ui.Handle.{}
    _ = ui.add(&app.ui, more, "one", ui.Spec.{kind = .Label, text = "One"})
    for chord in string.["mouse-left", "escape"] {
        _ = bindings.pick(made, "game.roll")
        driver.yield(ctx, 2)
        auto.press_chord(&steps, bindings.parse_chord(chord) or_else bindings.NO_CHORD)
        driver.yield(ctx, 2)
        testing.expect(t, !made.view.picking, "picked, or left")
        testing.expect(t, ui.holds(&app.ui, "more", .Shown), "and still open")
    }
    driver.mouse_click(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, !ui.holds(&app.ui, "more", .Shown), "the next press closes it")
    return .Ok
}

keys_are_picked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, picking_steps)
}

/** Have a pad be some way for two frames, as the window backend gives ImGui it. */
hold_pad :: fn(ctx : ptr[mut driver.ImGuiTestContext], pushed : ptr[mut u32], state : gamepad.State) {
    imgui_impl_window.feed_gamepad(&ctx.ui_context.io, state, pushed)
    driver.yield(ctx, 2)
}

pad_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_shown(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    io :: &ctx.ui_context.io
    io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard | imgui.ImGuiConfigFlags_NavEnableGamepad
    io.backend_flags |= imgui.ImGuiBackendFlags_HasGamepad
    pushed : u32 = 0
    still :: gamepad.State.{}
    a :: gamepad.State.{buttons = gamepad.button_bit(.FaceDown)}
    testing.expect_eq(t, hint_of(app, "menu/roll"), "Space", "the keyboard's to begin with")
    runtime.array_reset(&app.log)
    hold_pad(ctx, &pushed, a)
    hold_pad(ctx, &pushed, a)
    testing.expect_eq(t, string_of_bytes(app.log), "roll ", "once, however long it's held")
    testing.expect(t, bindings.is_down(made, "game.roll"), "and it's held")
    testing.expect_eq(t, hint_of(app, "menu/roll"), "Face Down", "it's the pad's that are shown now")
    testing.expect_eq(t, hint_of(app, "menu/hold.1"), "1", "but for what has none")
    hold_pad(ctx, &pushed, still)
    testing.expect(t, !bindings.is_down(made, "game.roll"), "let go of")
    hold_pad(ctx, &pushed, gamepad.State.{buttons = gamepad.button_bit(.LeftShoulder)})
    testing.expect(t, bindings.is_down(made, "game.peek"), "what the program asks about")
    hold_pad(ctx, &pushed, still)

    // A trigger and a stick are picked like a button, and are one from then on
    testing.expect(t, bindings.pick(made, "game.hold-1", true), "there's one")
    driver.yield(ctx, 2)
    hold_pad(ctx, &pushed, gamepad.State.{right_trigger = 0.05, left_x = 0.2})
    testing.expect(t, made.view.picking, "within their dead zones they aren't pressed")
    runtime.array_reset(&app.log)
    hold_pad(ctx, &pushed, gamepad.State.{right_trigger = 0.5})
    testing.expect(t, !made.view.picking, "picked")
    testing.expect_eq(t, hint_of(app, "menu/hold.1"), "Right Trigger", "and shown")
    testing.expect_eq(t, string_of_bytes(app.log), "", "nothing's run by it")
    hold_pad(ctx, &pushed, still)
    hold_pad(ctx, &pushed, gamepad.State.{right_trigger = 0.2})
    hold_pad(ctx, &pushed, gamepad.State.{right_trigger = 1})
    hold_pad(ctx, &pushed, still)
    testing.expect_eq(t, string_of_bytes(app.log), "hold:1 ", "one pull is one press")
    _ = bindings.pick(made, "game.hold-2", true)
    driver.yield(ctx, 2)
    hold_pad(ctx, &pushed, gamepad.State.{left_x = -0.1, left_y = 0.9})
    hold_pad(ctx, &pushed, still)
    second :: bindings.input_at(made, bindings.find_input(made, "game.hold-2"))
    testing.expect_eq(t, second.pad_label, "Left Stick Up", "a way a stick goes")

    // The keyboard's again, once a key's pressed
    expect_press(ctx, app, "1", "hold:1 ")
    testing.expect_eq(t, hint_of(app, "menu/roll"), "Space", "as they were")
    testing.expect_eq(t, hint_of(app, "menu/hold.1"), "1", "and what has both")
    return .Ok
}

a_pad_plays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, pad_steps)
}

// Without Ctrl, which a Mac calls something else
SCREEN_KEYS ::
    \\group game "The Game" in=table {
    \\    bind roll "Roll the dice" key=space pad=face-down do="dice.roll"
    \\    bind hold-1 "Hold die 1" key=1 do="dice.hold(slot: 1)"
    \\    bind peek "Look at the table" pad=left-shoulder
    \\}
    \\bind help "Help" key=f1 do="dice.hold(slot: 100)"

CHANGED :: pictures.Picture.{name = "screen", png = #file_data("references/screen.png")}

screen_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_shown(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    testing.expect(t, bindings.load(made, SCREEN_KEYS), "keys")
    screen :: screens.make(made, screens.Options.{pads = true})
    app.screen = screen
    steps := auto.Steps.{ctx = ctx, ui = &screen.ui}
    driver.yield(ctx, 2)
    testing.expect(t, !screen.shown.open, "closed to begin with")
    screens.open(screen)
    auto.click(&steps, "ui_retained-bindings//input.game.roll/key")?
    auto.wait_text(&steps, "ui_retained-bindings/said", "Press a key, or Escape to leave it as it was.")?
    auto.wait_text(&steps, "ui_retained-bindings//input.game.roll/key", "...")?
    // Escape leaves it, and the screen
    driver.key_press(ctx, bindings.chord_of(.Escape))
    auto.wait_text(&steps, "ui_retained-bindings//input.game.roll/key", "Space")?
    testing.expect(t, screen.shown.open, "still open")
    // A key another has, which would press the button the keyboard's on
    auto.click(&steps, "ui_retained-bindings//input.game.roll/key")?
    driver.key_press(ctx, bindings.chord_of(.Key1))
    auto.wait_text(&steps, "ui_retained-bindings//input.game.roll/key", "1")?
    auto.wait_text(&steps, "ui_retained-bindings//input.game.roll//conflict", "Also Hold die 1")?
    auto.click(&steps, "ui_retained-bindings//input.game.peek/key")?
    driver.mouse_teleport_to_pos(ctx, f32.[4, 4])
    driver.yield(ctx, 2)
    pictures.expect(&steps, "ui_retained-bindings", CHANGED)?
    driver.key_press(ctx, bindings.chord_of(.Enter))
    auto.wait_text(&steps, "ui_retained-bindings//input.game.peek/key", "Enter")?
    driver.yield(ctx, 4)
    testing.expect(t, !made.view.picking, "Enter didn't press it again")
    auto.click(&steps, "ui_retained-bindings//input.game.roll/reset")?
    auto.wait_text(&steps, "ui_retained-bindings//input.game.roll/key", "Space")?
    auto.click(&steps, "ui_retained-bindings/row-1/reset-all")?
    auto.wait_text(&steps, "ui_retained-bindings//input.game.peek/key", "None")?
    expect_changes(t, made, "")
    // Closed by Escape, and what's behind it works again
    expect_press(ctx, app, "space", "")
    driver.key_press(ctx, bindings.chord_of(.Escape))
    driver.yield(ctx, 2)
    testing.expect(t, !screen.shown.open, "closed")
    expect_press(ctx, app, "space", "roll ")
    // A press outside the screen can be picked, and doesn't close it
    screens.open(screen)
    auto.click(&steps, "ui_retained-bindings//input.game.roll/key")?
    driver.mouse_teleport_to_pos(ctx, f32.[4, 4])
    driver.mouse_click(ctx, .Middle)
    auto.wait_text(&steps, "ui_retained-bindings//input.game.roll/key", "Middle Click")?
    driver.yield(ctx, 2)
    testing.expect(t, screen.shown.open, "it's open")
    // Closed while picking, it stops
    auto.click(&steps, "ui_retained-bindings//input.game.roll/key")?
    screens.close(screen)
    testing.expect(t, !made.view.picking, "stopped")
    // The actions say what's wrong
    why := ui.ActionError.{}
    testing.expect(t, !ui_retained_markup.run_call(&screen.ui, "bindings.reset(id: 'x')", &why), "none of that name")
    testing.expect_eq(t, ui.error_message(&why), "there's no input x", "saying so")
    return .Ok
}

a_screen_changes_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, screen_steps)
}
