/** vendor:ui_retained/bindings' tests, run with hemera --test here. They press keys as a user does. */
package ui_retained_bindings_tests

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import tiers from "std:tiers"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_bindings as bindings from "vendor:ui_retained/bindings"
import ui_retained_bindings_files as files from "vendor:ui_retained/bindings/files"
import ui_retained_bindings_screen as screens from "vendor:ui_retained/bindings/screen"
import ui_retained_markup from "vendor:ui_retained/markup"

/** The package's tier: Os, as bindings/files is. */
PACKAGE_TIER :: tiers.Tier.Os

App :: struct {
    ui : ui.Ui,
    actions : ui.Actions,
    bindings : ptr[mut bindings.Bindings]?,
    /** What's run, a word for each: "roll hold:2 ". */
    log : u8[..],
    /** Whether hold can run. */
    locked : bool,
    /** Where files are written. */
    folder : string,
    /** Whether to open a popup of ImGui's own; false once it's open. */
    popup : bool,
    /** What markup shows, for the tests of that. */
    data : Data,
    /** Whether Q going down picks a key for the roll in the same frame, as a button of the program's own might. */
    picks : bool,
    markup : ptr[mut ui_retained_markup.Markup]?,
    /** The screen that changes them, likewise. */
    screen : ptr[mut screens.Screen]?,
    /** Whether the reload action's load was refused. */
    refused : bool,
}

app_of :: fn(data : rawptr) -> ptr[mut App] {
    return cast[ptr[mut App]](data)
}

/** Add a word to what's run. */
note :: fn(call : ptr[mut ui.Call], format : string, values : any...) {
    word := ui.action_error(format, values)
    bindings.append_bytes(&app_of(call.app).log, ui.error_message(&word))
}

Nothing :: struct {}

Slot :: struct {
    slot : i32 = 1,
}

roll_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    note(call, "roll ")
    return null
}

hold_run :: fn(call : ptr[mut ui.Call], params : ptr[Slot]) -> ui.ActionError? {
    note(call, "hold:% ", params.slot)
    return null
}

undo_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    note(call, "undo ")
    return null
}

buy_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    note(call, "buy ")
    return null
}

/** Tries to load bindings from one of their calls. */
reload_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    made :: app_of(call.app).bindings or_return null
    app_of(call.app).refused = !bindings.load(made, "bind other key=o")
    return null
}

is_unlocked :: fn(app : rawptr) -> bool {
    return !app_of(app).locked
}

/** Register the actions. */
set_up_actions :: fn(actions : ptr[mut ui.Actions]) {
    _ = ui.register_surface_actions(actions)
    _ = ui.register(actions, "dice.roll", roll_run)
    _ = ui.register(actions, "dice.hold", hold_run, is_unlocked)
    _ = ui.register(actions, "game.undo", undo_run)
    _ = ui.register(actions, "shop.buy", buy_run)
    _ = ui.register(actions, "reload", reload_run)
}

free_app :: fn(app : ptr[mut App]) {
    match app.screen {
        case Some(made) => screens.free_screen(made)
        case None => {}
    }
    match app.markup {
        case Some(made) => ui_retained_markup.free_markup(made)
        case None => {}
    }
    runtime.array_free(&app.data.dice)
    match app.bindings {
        case Some(made) => bindings.free_bindings(made)
        case None => {}
    }
    ui.free_ui(&app.ui)
    ui.free_actions(&app.actions)
    runtime.array_free(&app.log)
    remove_folder(app)
}

/** Remove the folder files were written in, if there is one. */
remove_folder :: fn(app : ptr[mut App]) {
    if app.folder.count == 0 {
        return void
    }
    path :: file_in(app)
    _ = os.delete_file(path)
    ui.free_text(path)
    _ = os.remove_directory(app.folder)
    ui.free_text(app.folder)
    app.folder = ""
}

/** The player's file; for free_text. */
file_in :: fn(app : ptr[App]) -> string {
    return os.path_join(app.folder, "keys.kdl") or_else ""
}

gui :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: driver.get_vars[App](ctx)
    g :: ctx.ui_context
    _ = imgui.begin(g, "own")
    if app.popup {
        app.popup = false
        imgui.open_popup(g, "choices")
    }
    if imgui.begin_popup(g, "choices") {
        imgui.text_unformatted(g, "One")
        imgui.end_popup(g)
    }
    imgui.end(g)
    match app.markup {
        case Some(made) => ui_retained_markup.refresh(made)
        case None => {}
    }
    ui.frame(&app.ui, g)
    match app.bindings {
        case Some(made) => {
            if app.picks && imgui.is_key_pressed(g, .Q, false) {
                _ = bindings.pick(made, "game.roll")
            }
            bindings.update(made, g)
        }
        case None => {}
    }
    match app.screen {
        case Some(made) => screens.frame(made, g)
        case None => {}
    }
    return .Ok
}

drive :: fn(t : ptr[mut testing.T], test : driver.ImGuiTestFunc) -> testing.Outcome {
    return driver.run_test_with_vars(
        t,
        driver.ImGuiTest.{category = "ui_retained", name = "bindings", gui_func = gui, test_func = test},
        App.{},
        free_app
    )
}

KEYS :: #file_data("keys.kdl")

/** set_up_actions, as a check has it: ui_retained_markup.SetupFn. */
set_up :: fn(actions : ptr[mut ui.Actions], made : ptr[mut ui_retained_markup.Markup]) {
    set_up_actions(actions)
}

#run bindings.check(KEYS, "keys.kdl", set_up)

/** An app with a table, a hidden shop, a hidden modal question, and KEYS. */
begin :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: app_of(ctx.vars)
    app.actions.app = ctx.vars
    app.ui = ui.make(&app.actions)
    set_up_actions(&app.actions)
    table :: ui.add_surface(&app.ui, "table", ui.Placement.{}, ui.Spec.{}) or_else ui.Handle.{}
    roll :: ui.add(&app.ui, table, "roll", ui.Spec.{kind = .Button, text = "Roll"}) or_else ui.Handle.{}
    _ = ui.bind(&app.ui, roll, .Clicked, "dice.hold", Slot.{slot = 77})
    _ = ui.add(&app.ui, table, "name", ui.Spec.{kind = .TextInput, text = "Ada"})
    shop :: ui.add_surface(&app.ui, "shop", ui.Placement.{x = .End}, ui.Spec.{}) or_else ui.Handle.{}
    _ = ui.add(&app.ui, shop, "saw", ui.Spec.{kind = .Label, text = "A saw"})
    question :: ui.add_surface(&app.ui, "question", ui.Placement.{y = .End, modal = true}, ui.Spec.{})
        or_else ui.Handle.{}
    _ = ui.add(&app.ui, question, "sure", ui.Spec.{kind = .Label, text = "Sure?"})
    _ = ui.set_hidden(&app.ui, shop, true)
    _ = ui.set_hidden(&app.ui, question, true)
    made :: bindings.make(&app.ui)
    app.bindings = made
    if !bindings.load(made, string_of_bytes(KEYS)) {
        bindings.log_issues(made, "KEYS")
    }
    driver.yield(ctx, 2)
    return app
}

/** Show or hide a surface, and have it so. */
show :: fn(ctx : ptr[mut driver.ImGuiTestContext], app : ptr[mut App], id : string, shown : bool = true) {
    _ = ui.set_hidden(&app.ui, ui.find(&app.ui, id).node, !shown)
    driver.yield(ctx, 2)
}

/** Press a chord as text and let it go, and expect what it runs. */
expect_press :: fn(
    ctx : ptr[mut driver.ImGuiTestContext],
    app : ptr[mut App],
    chord : string,
    expected : string,
    location := #caller_location
) {
    runtime.array_reset(&app.log)
    given :: bindings.parse_chord(chord) or_else bindings.NO_CHORD
    testing.expect(&ctx.t, given != bindings.NO_CHORD, "a chord", location)
    driver.key_press(ctx, given)
    driver.yield(ctx)
    testing.expect_eq(&ctx.t, string_of_bytes(app.log), expected, chord, location)
}

// ---- Chords

/** Expect a chord to be written so, and read as itself. */
expect_round :: fn(
    t : ptr[mut testing.T],
    chord : bindings.Chord,
    mac : bool,
    expected : string,
    label : string,
    location := #caller_location
) {
    text : u8[..]
    defer runtime.array_free(&text)
    bindings.append_chord(&text, chord, mac)
    if expected.count > 0 {
        testing.expect_eq(t, string_of_bytes(text), expected, "in a file", location)
    }
    read :: bindings.parse_chord(string_of_bytes(text), mac)
    if !testing.expect(t, read is_some, "it's read", location) {
        testing.note(t, "%", string_of_bytes(text))
    }
    testing.expect_eq(t, cast[u32](read or_else bindings.NO_CHORD), cast[u32](chord), "as itself", location)
    if label.count > 0 {
        runtime.array_reset(&text)
        bindings.append_label(&text, chord, mac)
        testing.expect_eq(t, string_of_bytes(text), label, "for people", location)
    }
}

every_key_goes_both_ways #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Every key ImGui has, but its two for the wheel, and those that stand for modifiers
    last :: cast[u32](imgui.ImGuiKey.MouseX2)
    for key in cast[u32](imgui.ImGuiKey.Tab)..=last {
        for mac in bool.[false, true] {
            expect_round(t, cast[bindings.Chord](key), mac, "", "")
            if !bindings.is_pad(key) {
                expect_round(t, cast[bindings.Chord](key) | imgui.ImGuiMod_Mask_, mac, "", "")
            }
        }
    }
    for key in bindings.WHEEL_UP..=bindings.WHEEL_RIGHT {
        expect_round(t, cast[bindings.Chord](key) | imgui.ImGuiMod_Alt, false, "", "")
    }
    for mods in cast[u32](1)..<16 {
        for mac in bool.[false, true] {
            expect_round(t, cast[bindings.Chord](mods << 12), mac, "", "")
        }
    }
    // No two the same
    for a, i in bindings.KEYS {
        for b, j in bindings.KEYS {
            if i < j && (strings.equal(a.name, b.name) || strings.equal(a.label, b.label) || a.key == b.key) {
                testing.fail(t, a.name)
            }
        }
    }
    return .Ok
}

chords_are_said_as_each_system_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ctrl :: imgui.ImGuiMod_Ctrl
    shift :: imgui.ImGuiMod_Shift
    expect_round(t, bindings.chord_of(.F3, ctrl | shift), false, "ctrl+shift+f3", "Ctrl+Shift+F3")
    expect_round(t, bindings.chord_of(.F3, ctrl | shift), true, "cmd+shift+f3", "Cmd+Shift+F3")
    expect_round(t, bindings.chord_of(.Z, imgui.ImGuiMod_Super), true, "ctrl+z", "Ctrl+Z")
    expect_round(t, bindings.chord_of(.LeftSuper), false, "left-super", "Left Super")
    expect_round(t, bindings.chord_of(.RightCtrl), true, "right-cmd", "Right Cmd")
    expect_round(t, bindings.chord_of(.GamepadL1), false, "left-shoulder", "Left Shoulder")
    expect_round(t, bindings.chord_of(.Slash, imgui.ImGuiMod_Alt), true, "alt+slash", "Option+/")
    expect_round(t, shift, false, "shift", "Shift")
    expect_round(t, bindings.NO_CHORD, false, "none", "")
    return .Ok
}

chords_are_read_as_people_write_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    z :: bindings.chord_of(.Z, imgui.ImGuiMod_Ctrl)
    testing.expect(t, bindings.parse_chord(" Ctrl + Z ", false) == z, "any case, and spaces")
    testing.expect(t, bindings.parse_chord("cmd-or-ctrl+z", false) == z, "Ctrl here")
    testing.expect(t, bindings.parse_chord("cmd-or-ctrl+z", true) == z, "and Command on a Mac")
    testing.expect(t, bindings.parse_chord("control+z", true) != z, "whose Control's another")
    testing.expect(t, bindings.parse_chord("ctrl+;", false) == bindings.chord_of(.Semicolon, imgui.ImGuiMod_Ctrl), ";")
    for wrong in string.[
        "",
        "+",
        "ctrl+",
        "+z",
        "z+ctrl",
        "a+b",
        "ctrl+ctrl+z",
        "f25",
        "shift+face-down",
        "left-",
        "ctrl+none"
    ] {
        if !testing.expect(t, bindings.parse_chord(wrong) is_none, "no chord") {
            testing.note(t, "\"%\"", wrong)
        }
    }
    return .Ok
}

// ---- Pressing

presses_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    testing.expect_eq(t, made.issues.count, 0, "KEYS is right")
    expect_press(ctx, app, "space", "roll ")
    expect_press(ctx, app, "1", "hold:1 ")
    expect_press(ctx, app, "2", "hold:2 ")
    // More modifiers win, and one with none works whatever's held
    expect_press(ctx, app, "cmd-or-ctrl+z", "undo ")
    expect_press(ctx, app, "z", "hold:26 ")
    expect_press(ctx, app, "alt+z", "hold:26 ")
    expect_press(ctx, app, "q", "")
    // Held, it's one press
    runtime.array_reset(&app.log)
    driver.key_hold(ctx, bindings.chord_of(.Space), 1)
    testing.expect_eq(t, string_of_bytes(app.log), "roll ", "one press, however long")
    // An action that can't run now isn't
    app.locked = true
    expect_press(ctx, app, "1", "")
    app.locked = false
    made.suspended = true
    expect_press(ctx, app, "1", "")
    made.suspended = false
    return .Ok
}

presses_run_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, presses_steps)
}

held_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    tab :: bindings.chord_of(.Tab)
    testing.expect(t, !bindings.is_down(made, "game.peek"), "up to begin with")
    driver.key_down(ctx, tab)
    testing.expect(t, bindings.is_down(made, "game.peek"), "down")
    testing.expect(t, bindings.was_pressed(made, "game.peek"), "just now")
    driver.yield(ctx)
    testing.expect(t, bindings.is_down(made, "game.peek"), "still down")
    testing.expect(t, !bindings.was_pressed(made, "game.peek"), "but not again")
    driver.key_up(ctx, tab)
    testing.expect(t, !bindings.is_down(made, "game.peek"), "up")
    // Told of for one update
    driver.key_down(ctx, tab)
    show(ctx, app, "table", false)
    testing.expect(t, !bindings.is_down(made, "game.peek"), "nor held once its surface is hidden")
    show(ctx, app, "table")
    testing.expect(t, !bindings.is_down(made, "game.peek"), "nor when it's back, until it's pressed again")
    driver.key_up(ctx, tab)
    driver.key_down(ctx, tab)
    made.suspended = true
    driver.yield(ctx)
    testing.expect(t, !bindings.is_down(made, "game.peek"), "nor when suspended")
    testing.expect(t, bindings.was_released(made, "game.peek"), "which lets go")
    made.suspended = false
    driver.yield(ctx)
    testing.expect(t, !bindings.is_down(made, "game.peek"), "still not, after")
    testing.expect(t, !bindings.was_released(made, "game.peek"), "let go of once")
    driver.key_up(ctx, tab)
    // A modifier alone
    driver.key_down(ctx, imgui.ImGuiMod_Shift)
    testing.expect(t, bindings.is_down(made, "game.sprint"), "sprinting")
    driver.key_down(ctx, tab)
    testing.expect(t, bindings.is_down(made, "game.peek"), "and looking")
    driver.key_up(ctx, tab)
    driver.key_up(ctx, imgui.ImGuiMod_Shift)
    testing.expect(t, !bindings.is_down(made, "game.sprint"), "stopped")
    testing.expect(t, !bindings.is_down(made, "game.none"), "there's no such input")
    // Letting go of the modifier first doesn't let go of the input
    driver.key_down(ctx, imgui.ImGuiMod_Ctrl)
    driver.key_down(ctx, bindings.chord_of(.Z, imgui.ImGuiMod_Ctrl))
    imgui.io_add_key_event(&ctx.ui_context.io, .ReservedForModCtrl, false)
    imgui.io_add_key_event(&ctx.ui_context.io, .LeftCtrl, false)
    driver.yield(ctx, 2)
    testing.expect(t, bindings.is_down(made, "undo"), "held by its key")
    testing.expect_eq(t, string_of_bytes(app.log), "undo ", "and Z isn't pressed too")
    driver.key_up(ctx, bindings.chord_of(.Z))
    testing.expect(t, !bindings.is_down(made, "undo"), "let go")
    return .Ok
}

inputs_are_held #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, held_steps)
}

places_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    expect_press(ctx, app, "enter", "hold:13 ")
    show(ctx, app, "shop")
    // The narrower place wins, though it's later in the file
    expect_press(ctx, app, "enter", "buy ")
    expect_press(ctx, app, "space", "roll ")
    // surface.close closes the one the input's in
    expect_press(ctx, app, "escape", "")
    testing.expect(t, ui.holds(&app.ui, "shop", .Hidden), "closed")
    expect_press(ctx, app, "enter", "hold:13 ")
    // A modal keeps out what's behind it, but not what works everywhere
    show(ctx, app, "question")
    expect_press(ctx, app, "space", "")
    expect_press(ctx, app, "cmd-or-ctrl+z", "undo ")
    show(ctx, app, "question", false)
    expect_press(ctx, app, "space", "roll ")
    show(ctx, app, "table", false)
    expect_press(ctx, app, "space", "")
    return .Ok
}

places_say_where_they_work #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, places_steps)
}

typing_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.click(&steps, "table/name")?
    auto.wait(&steps, "table/name", .Focused)?
    expect_press(ctx, app, "1", "")
    expect_press(ctx, app, "cmd-or-ctrl+z", "")
    expect_press(ctx, app, "cmd-or-ctrl+s", "hold:19 ")
    expect_press(ctx, app, "f1", "hold:100 ")
    // Held as the field's left, it's not a press; nor is the Enter that leaves it
    driver.key_down(ctx, bindings.chord_of(.Key1))
    runtime.array_reset(&app.log)
    driver.key_press(ctx, bindings.chord_of(.Enter))
    driver.yield(ctx, 2)
    testing.expect(t, !ui.holds(&app.ui, "table/name", .Focused) || ctx.ui_context.active_id == 0, "left")
    testing.expect_eq(t, string_of_bytes(app.log), "", "nothing was pressed")
    testing.expect(t, !ctx.ui_context.nav_cursor_visible, "and not for the cursor's sake")
    driver.key_up(ctx, bindings.chord_of(.Key1))
    expect_press(ctx, app, "1", "hold:1 ")
    // ImGui's own popups have it too, and the Escape that closes one is theirs
    ctx.ui_context.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard
    made :: app.bindings or_return .Error(.Failed)
    _ = bindings.set_chord(made, "out", bindings.chord_of(.Escape))
    app.popup = true
    driver.yield(ctx, 2)
    expect_press(ctx, app, "1", "")
    expect_press(ctx, app, "escape", "")
    testing.expect_eq(t, ctx.ui_context.open_popup_stack.count, 0, "it's closed")
    expect_press(ctx, app, "escape", "hold:13 ")
    return .Ok
}

fields_keep_what_types #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, typing_steps)
}

navigation_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    ctx.ui_context.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard
    auto.click(&steps, "table/roll")?
    // Space is the input's, not the button's that was clicked
    expect_press(ctx, app, "space", "roll ")
    // Until the player goes about with the keyboard
    driver.key_press(ctx, bindings.chord_of(.DownArrow))
    driver.key_press(ctx, bindings.chord_of(.UpArrow))
    testing.expect(t, ctx.ui_context.nav_cursor_visible, "the cursor's shown")
    expect_press(ctx, app, "space", "hold:77 ")
    expect_press(ctx, app, "1", "hold:1 ")
    return .Ok
}

navigation_has_its_keys_while_shown #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, navigation_steps)
}

mouse_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    driver.mouse_move_to_pos(ctx, ctx.ui_context.io.display_size * 0.5)
    driver.mouse_click(ctx, .Right)
    driver.yield(ctx)
    testing.expect_eq(t, string_of_bytes(app.log), "hold:200 ", "the right button")
    runtime.array_reset(&app.log)
    driver.mouse_wheel_y(ctx, 1)
    driver.yield(ctx)
    testing.expect_eq(t, string_of_bytes(app.log), "", "the wheel the other way")
    driver.mouse_wheel_y(ctx, -1)
    driver.yield(ctx, 2)
    testing.expect_eq(t, string_of_bytes(app.log), "hold:300 ", "the wheel")
    testing.expect(t, !bindings.is_down(made, "next"), "which isn't held")
    // The left button's an item's, if it's over one
    _ = bindings.set_chord(made, "menu", bindings.chord_of(.MouseLeft))
    runtime.array_reset(&app.log)
    auto.click(&steps, "table/roll")?
    testing.expect_eq(t, string_of_bytes(app.log), "hold:77 ", "only the button")
    _ = ui.set_disabled(&app.ui, ui.find(&app.ui, "table/roll").node, true)
    driver.yield(ctx, 2)
    runtime.array_reset(&app.log)
    driver.mouse_click(ctx)
    driver.yield(ctx)
    testing.expect_eq(t, string_of_bytes(app.log), "", "nor is one that's disabled let through")
    return .Ok
}

mouse_is_a_key #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, mouse_steps)
}

// ---- Files

/** Expect the player's file to be this. */
expect_changes :: fn(
    t : ptr[mut testing.T],
    made : ptr[mut bindings.Bindings],
    expected : string,
    location := #caller_location
) {
    text : u8[..]
    defer runtime.array_free(&text)
    bindings.append_changes(&text, made)
    testing.expect_eq(t, string_of_bytes(text), expected, "the player's file", location)
}

changes_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    expect_changes(t, made, "")
    testing.expect(t, !made.unsaved, "nothing to save")
    testing.expect(t, bindings.set_chord(made, "game.roll", bindings.chord_of(.R)), "changed")
    testing.expect(t, made.unsaved, "to be saved")
    expect_press(ctx, app, "space", "")
    expect_press(ctx, app, "r", "roll ")
    testing.expect(t, bindings.set_chord(made, "game.roll", bindings.chord_of(.GamepadFaceUp), true), "and its button")
    testing.expect(t, !bindings.set_chord(made, "game.roll", bindings.chord_of(.GamepadFaceUp)), "which isn't a key")
    testing.expect(t, !bindings.set_chord(made, "game.no", bindings.chord_of(.R)), "there's none of that name")
    testing.expect(t, bindings.set_chord(made, "undo", bindings.NO_CHORD), "one with none")
    expect_changes(t, made, "bind game.roll key=r pad=face-up\nbind undo key=none\n")
    expect_press(ctx, app, "cmd-or-ctrl+z", "hold:26 ")
    // Back to what it was isn't a change
    _ = bindings.set_chord(made, "undo", bindings.chord_of(.Z, imgui.ImGuiMod_Ctrl))
    expect_changes(t, made, "bind game.roll key=r pad=face-up\n")
    testing.expect(t, bindings.reset(made, "game.roll"), "reset")
    expect_changes(t, made, "")
    expect_press(ctx, app, "space", "roll ")
    // What another version has is kept, and what's wrong is said and left out
    right :: bindings.load_changes(
        made,
        "bind old.thing key=\"ctrl+shift+q\"\nbind game.roll key=nope\nbind undo pad=space\nbind game.hold-1 key=9 loud=#true\nbind game.hold-2 key=8\n"
    )
    testing.expect(t, !right, "some of it's wrong")
    testing.expect_eq(t, made.issues.count, 3, "three lines")
    testing.expect_eq(t, if made.issues.count > 0 { made.issues[0].line } else { 0 }, 2, "the first of them")
    testing.expect_eq(t, if made.issues.count > 0 { made.issues[0].message } else { "" }, "there's no key nope", "why")
    expect_changes(t, made, "bind old.thing key=ctrl+shift+q\nbind game.hold-2 key=\"8\"\n")
    expect_press(ctx, app, "8", "hold:2 ")
    expect_press(ctx, app, "1", "hold:1 ")
    testing.expect(t, !bindings.load_changes(made, "bind {"), "not KDL at all")
    expect_changes(t, made, "bind old.thing key=ctrl+shift+q\nbind game.hold-2 key=\"8\"\n")
    // They stay as the program's own are loaded again
    testing.expect(t, bindings.load(made, "group game { bind hold-2 key=5 do=\"dice.hold(slot: 5)\"; }"), "loaded")
    expect_press(ctx, app, "8", "hold:5 ")
    bindings.reset_all(made)
    expect_changes(t, made, "")
    expect_press(ctx, app, "5", "hold:5 ")
    return .Ok
}

players_change_them #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, changes_steps)
}

files_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    app.folder = os.make_temporary_directory() or_else ""
    path :: file_in(app)
    defer ui.free_text(path)
    testing.expect(t, files.read(made, path) == null, "there needn't be one")
    // Twice, the second over the first
    for key in imgui.ImGuiKey.[.R, .T] {
        _ = bindings.set_chord(made, "game.roll", bindings.chord_of(key))
        testing.expect(t, files.save(made, path) == null, "saved")
        testing.expect(t, !made.unsaved, "so there's nothing to save")
    }
    bindings.reset_all(made)
    testing.expect(t, files.read(made, path) == null, "read")
    expect_changes(t, made, "bind game.roll key=t\n")
    made.unsaved = true
    testing.expect(t, files.save(made, app.folder) != null, "a folder isn't a file")
    testing.expect(t, made.unsaved, "so it's still to save")
    return .Ok
}

changes_are_kept_in_a_file #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, files_steps)
}

wrong_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    made :: app.bindings or_return .Error(.Failed)
    t :: &ctx.t
    cases :: string[2].[
        string.["bind", "a bind needs an id"],
        string.["bind \"a/b\"", "a/b can't be an id, which is letters, digits, _, - and ."],
        string.["bind a key=hyper+z", "there's no key hyper+z"],
        string.["bind a key=face-down", "face-down is a pad's button, for pad="],
        string.["bind a pad=q", "q isn't a pad's button"],
        string.["bind a do=nothing.like.it", "do: there's no action called nothing.like.it"],
        string.["bind a do=\"dice.hold(slot: 'x')\"", "do: dice.hold's slot can't be text"],
        string.["bind a; bind a", "there's already a bind a"],
        string.["group a; group a", "there's already a group a"],
        string.["group a key=q", "a group has no key"],
        string.["bind a colour=red", "a bind has no colour"],
        string.["group a { group b; }", "there should be a bind here, not group"],
        string.["bind a { bind b; }", "a bind has nothing in it"],
        string.["bind a \"@WHAT\"", "there's no text WHAT"],
        string.["bind a in=#true", "this should be text"],
        string.["bind a b c", "a bind has only an id and a label"],
        string.["roll", "there should be a bind here, not roll"]
    ]
    for each in cases {
        testing.expect(t, !bindings.load(made, each[0]), "it isn't loaded")
        testing.expect_eq(t, made.issues.count, 1, each[0])
        testing.expect_eq(t, if made.issues.count > 0 { made.issues[0].message } else { "" }, each[1], each[0])
    }
    // What was there still works
    expect_press(ctx, app, "space", "roll ")
    testing.expect(t, bindings.load(made, "bind again key=a do=reload"), "loaded")
    expect_press(ctx, app, "a", "")
    testing.expect(t, app.refused, "not by one of its own calls")
    testing.expect_eq(t, made.inputs.count, 1, "which left them alone")
    return .Ok
}

what_is_wrong_is_said #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, wrong_steps)
}
