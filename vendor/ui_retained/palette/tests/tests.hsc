package ui_retained_palette_tests

import testing from "std:testing"
import tiers from "std:tiers"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_pictures as pictures from "vendor:ui_retained/automation/pictures"
import ui_retained_bindings as bindings from "vendor:ui_retained/bindings"
import ui_retained_palette as palettes from "vendor:ui_retained/palette"

/** The package's tier: Os, as pictures is. */
PACKAGE_TIER :: tiers.Tier.Os

App :: struct {
    ui : ui.Ui,
    actions : ui.Actions,
    palette : ptr[mut palettes.Palette]?,
    /** What's been done to it. */
    saved  : i32,
    water  : bool = true,
    layer  : string,
    locked : bool,
}

app_of :: fn(data : rawptr) -> ptr[mut App] {
    return cast[ptr[mut App]](data)
}

Nothing :: struct {}

save_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    app_of(call.app).saved += 1
    return null
}

Show :: struct {
    name : string = "all",
    shown : bool = true,
}

show_run :: fn(call : ptr[mut ui.Call], params : ptr[Show]) -> ui.ActionError? {
    app :: app_of(call.app)
    if params.name.count == 0 {
        return ui.action_error("a layer has a name")
    }
    ui.free_text(app.layer)
    app.layer = ui.copy_text(params.name)
    app.water = params.shown
    return null
}

is_unlocked :: fn(app : rawptr) -> bool {
    return !app_of(app).locked
}

free_app :: fn(app : ptr[mut App]) {
    match app.palette {
        case Some(made) => palettes.free_palette(made)
        case None => {}
    }
    ui.free_ui(&app.ui)
    ui.free_actions(&app.actions)
    ui.free_text(app.layer)
}

gui :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: driver.get_vars[App](ctx)
    ui.frame(&app.ui, ctx.ui_context)
    match app.palette {
        case Some(made) => palettes.frame(made, ctx.ui_context)
        case None => {}
    }
    return .Ok
}

drive :: fn(t : ptr[mut testing.T], test : driver.ImGuiTestFunc) -> testing.Outcome {
    return driver.run_test_with_vars(
        t,
        driver.ImGuiTest.{category = "ui_retained", name = "palette", gui_func = gui, test_func = test},
        App.{},
        free_app
    )
}

/** An app with a few actions, a modal dialog and a palette. */
begin :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: app_of(ctx.vars)
    app.actions.app = ctx.vars
    app.ui = ui.make(&app.actions)
    _ = ui.register(&app.actions, "graph.save", save_run, is_unlocked)
    _ = ui.register(&app.actions, "layer.show", show_run)
    _ = ui.register(&app.actions, "graph.save_all", save_run)
    _ = ui.describe(&app.actions, "graph.save", "Writes the graph to its file.")
    _ = ui.describe(&app.actions, "layer.show", "Shows a layer, or hides it.")
    dialog :: ui.add_surface(&app.ui, "dialog", ui.Placement.{modal = true}, ui.Spec.{}) or_else ui.Handle.{}
    _ = ui.add(&app.ui, dialog, "name", ui.Spec.{kind = .TextInput, text = "Ada"})
    // Closes by itself, as a menu does, but not for what's done to the palette
    _ = ui.add_surface(&app.ui, "menu", ui.Placement.{y = .End, closes = true, modal = true}, ui.Spec.{})
    made :: palettes.make(&app.ui)
    app.palette = made
    driver.yield(ctx, 2)
    return app
}

/** Press Ctrl+Shift+P, and the frames that show what it did. */
press_chord :: fn(ctx : ptr[mut driver.ImGuiTestContext]) {
    driver.key_press(ctx, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Shift | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.P))
    driver.yield(ctx, 3)
}

/** Type into whatever has the keyboard. */
type :: fn(ctx : ptr[mut driver.ImGuiTestContext], text : string) {
    driver.key_chars(ctx, text)
    driver.yield(ctx, 3)
}

press :: fn(ctx : ptr[mut driver.ImGuiTestContext], key : imgui.ImGuiKey) {
    driver.key_press(ctx, cast[imgui.ImGuiKeyChord](key))
    driver.yield(ctx, 4)
}

/** The name of a row; "?" for none. */
row :: fn(palette : ptr[palettes.Palette], at : usize) -> string {
    return if at < palette.view.rows.count { palette.view.rows[at].name } else { "?" }
}

PALETTE :: pictures.Picture.{name = "palette", png = #file_data("references/palette.png")}

runs_what_is_chosen_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    palette :: app.palette or_return .Error(.Failed)
    view :: &palette.view
    steps := auto.Steps.{ctx = ctx, ui = &palette.ui}
    // Over a modal, whose box has the keyboard until it opens
    keys :: bindings.make(&app.ui)
    defer bindings.free_bindings(keys)
    testing.expect(
        t,
        bindings.load(
            keys,
            "bind save key=shift+f5 do=\"graph.save\"\nbind one key=f6 do=\"layer.show(shown: false)\""
        ),
        "keys"
    )
    press_chord(ctx)
    testing.expect(t, view.open, "its keys open it")
    testing.expect_eq(t, view.rows.count, 3, "with every action")
    pictures.expect(&steps, "", PALETTE)?
    press(ctx, .DownArrow)
    testing.expect_eq(t, palette.chosen, 1, "down's the next")
    press(ctx, .DownArrow)
    press(ctx, .DownArrow)
    testing.expect_eq(t, palette.chosen, 2, "but not past the last")
    press(ctx, .UpArrow)
    press(ctx, .UpArrow)
    press(ctx, .UpArrow)
    testing.expect_eq(t, palette.chosen, 0, "nor before the first")
    type(ctx, "GSA")
    testing.expect_eq(t, view.rows.count, 2, "two have its letters")
    testing.expect_eq(t, row(palette, 0), "graph.save", "the shorter first")
    press(ctx, .Enter)
    testing.expect_eq(t, app.saved, 1, "Enter runs it")
    testing.expect(t, !view.open, "and it closes")
    // Nothing's kept of the last time
    press_chord(ctx)
    testing.expect_eq(t, view.rows.count, 3, "every action again")
    type(ctx, "xyz")
    testing.expect_eq(t, view.rows.count, 0, "none have these")
    press(ctx, .Enter)
    testing.expect(t, view.open, "so nothing runs")
    press(ctx, .Escape)
    testing.expect(t, !view.open, "Escape closes it")
    testing.expect(t, ui.holds(&app.ui, "menu", .Shown), "and nothing else")
    press_chord(ctx)
    press_chord(ctx)
    testing.expect(t, !view.open, "as its keys do")
    // A click runs one too, unless it can't run
    app.locked = true
    press_chord(ctx)
    auto.click(&steps, "ui_retained-palette//row.graph.save//run")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.saved, 1, "it didn't run")
    testing.expect_eq(t, view.error, "it can't run now", "saying why")
    app.locked = false
    auto.click(&steps, "ui_retained-palette//row.graph.save//run")?
    testing.expect_eq(t, app.saved, 2, "now it did")
    testing.expect(t, ui.holds(&app.ui, "menu", .Shown), "the clicks weren't the menu's")
    press_chord(ctx)
    driver.mouse_teleport_to_pos(ctx, f32.[20, 600])
    driver.mouse_click(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, !view.open, "a click outside closes it")
    testing.expect(t, ui.holds(&app.ui, "menu", .Shown), "alone")
    driver.mouse_click(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, !ui.holds(&app.ui, "menu", .Shown), "the next is the program's")
    return .Ok
}

runs_what_is_chosen #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, runs_what_is_chosen_steps)
}

takes_parameters_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    t :: &ctx.t
    palette :: app.palette or_return .Error(.Failed)
    view :: &palette.view
    press_chord(ctx)
    type(ctx, "show")
    press(ctx, .Enter)
    testing.expect_eq(t, palette.typed, "layer.show(", "it's to be given what it takes")
    testing.expect_eq(t, view.hint, "name: text, shown: true or false", "which is said")
    testing.expect_eq(t, app.layer, "", "it hasn't run")
    type(ctx, "name: 'Water', shown: false")
    testing.expect_eq(t, palette.typed, "layer.show(name: 'Water', shown: false", "after what's there")
    press(ctx, .Enter)
    testing.expect_eq(t, app.layer, "Water", "it ran, its bracket closed")
    testing.expect(t, !app.water && !view.open, "with all of it")
    // The defaults
    press_chord(ctx)
    type(ctx, "show")
    press(ctx, .Enter)
    press(ctx, .Enter)
    testing.expect_eq(t, app.layer, "all", "Enter again is the defaults")
    // What's wrong is said, and can be put right
    press_chord(ctx)
    type(ctx, "layer.show(name: '')")
    press(ctx, .Enter)
    testing.expect_eq(t, view.error, "a layer has a name", "why it failed")
    testing.expect(t, view.open, "it stays")
    press(ctx, .Backspace)
    testing.expect_eq(t, view.error, "", "until it's changed")
    press(ctx, .Backspace)
    type(ctx, "Sky'")
    press(ctx, .Enter)
    testing.expect_eq(t, app.layer, "Sky", "put right")
    press_chord(ctx)
    type(ctx, "nothing(")
    testing.expect_eq(t, view.hint, "There's no action called that.", "one that isn't")
    // Freed while it's open, it's gone
    palettes.free_palette(palette)
    app.palette = null
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.ui.tools.count, 0, "the program's as it was")
    return .Ok
}

takes_parameters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, takes_parameters_steps)
}

names_fit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, palettes.fit("graph.save", "gs") is_some, "its letters in order")
    testing.expect(t, palettes.fit("graph.save", "sg") is_none, "not in another")
    testing.expect(t, palettes.fit("graph.save", "SAVE") is_some, "in either case")
    testing.expect(t, palettes.fit("", "") is_some, "nothing's in anything")
    word :: palettes.fit("graph.save", "save") or_else -100
    spread :: palettes.fit("slab.vine", "save") or_else -100
    testing.expect(t, word > spread, "a word's better than letters here and there")
    return .Ok
}
