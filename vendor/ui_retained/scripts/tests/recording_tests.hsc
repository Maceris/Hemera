package ui_retained_scripts_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_bindings as bindings from "vendor:ui_retained/bindings"
import ui_retained_markup as markup from "vendor:ui_retained/markup"
import ui_retained_recording as recording from "vendor:ui_retained/recording"
import ui_retained_scripts as scripts from "vendor:ui_retained/scripts"
import ui_retained_scripts_automation as lua_tests from "vendor:ui_retained/scripts/automation"

// Recording what a user does, and running it again (vendor:ui_retained/recording)

RECORDED ::
    \\surface shop width=300 {
    \\    label "Gold: {gold}" id=gold
    \\    button Buy id=buy on-click="shop.buy(id: 'saw', count: 2)"
    \\    button Fail id=fail on-click="shop.buy(count: 50)"
    \\    text-input "" id=name on-submit="shop.say(text: event.text)"
    \\    text-input "" id=note
    \\    checkbox Loud id=loud
    \\    column id=box { spacer }
    \\    button Menu id=menu on-click="surface.toggle(surface: 'more')"
    \\    button Run id=run on-click="action.run(name: 'shop.receipt')"
    \\}
    \\surface more x=start y=end visible=#false closes=#true {
    \\    button Go id=go on-click="quit"
    \\}

/** What a user does, recorded: used twice. */
use_the_shop :: fn(steps : ptr[auto.Steps]) -> testing.Outcome {
    auto.click(steps, "shop/buy")?
    auto.click(steps, "shop/fail")?
    auto.type_into(steps, "shop/name", "Ada \"A\"")?
    auto.press(steps, .Enter)
    auto.type_into(steps, "shop/name", "Bo")?
    auto.type_into(steps, "shop/note", "x")?
    auto.click(steps, "shop/loud")?
    auto.click(steps, "shop/menu")?
    auto.wait(steps, "more", .Shown)?
    auto.press(steps, .Escape)
    auto.wait(steps, "more", .Hidden)?
    return auto.click(steps, "shop/run")
}

TEST_RECORDED ::
    \\test.click("shop/buy")
    \\test.click("shop/fail")
    \\test.type_into("shop/name", "Ada \"A\"")
    \\test.press("Enter")
    \\test.type_into("shop/name", "Bo")
    \\test.type_into("shop/note", "x")
    \\test.click("shop/loud")
    \\test.click("shop/menu")
    \\test.press("Escape")
    \\test.click("shop/run")
    \\test.wait_text("shop/gold", "Gold: 8")
    \\test.wait("shop/loud", "checked")
    \\test.wait("shop/box", "present")
    \\test.wait("shop", "shown")
    \\test.type_into("shop/note", "y")
    \\test.wait_text("shop/note", "y")
    \\

MACRO_RECORDED ::
    \\shop.buy{id = "saw", count = 2}
    \\shop.say{text = "Ada \"A\""}
    \\surface.toggle{surface = "more"}
    \\action.run{name = "shop.receipt"}
    \\

/** The app, with RECORDED loaded. */
begin_recorded :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: begin_driven(ctx)
    _ = ui.register_surface_actions(&app.actions)
    match app.markup {
        case Some(made) => {
            testing.expect(&ctx.t, markup.load(made, RECORDED), "the markup loads")
            markup.log_issues(made)
        }
        case None => {}
    }
    return app
}

records_and_replays_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_recorded(ctx)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    test :: recording.start(&app.ui, ctx.ui_context, .Test)
    macro :: recording.start(&app.ui, ctx.ui_context, .Macro)
    defer recording.free_recorder(test)
    defer recording.free_recorder(macro)
    use_the_shop(&steps)?
    for selector in string.["shop/gold", "shop/loud", "shop/box", "shop"] {
        node :: ui.find(&app.ui, selector).node
        testing.expect(t, recording.expect(test, node), "a test can expect it")
        testing.expect(t, !recording.expect(macro, node), "a macro can't")
    }
    testing.expect(t, !recording.expect(test, ui.Handle.{}), "nor a node that isn't")
    // What's still being typed comes before what's expected of it
    auto.type_into(&steps, "shop/note", "y")?
    driver.yield(ctx, 2)
    testing.expect(t, recording.expect(test, ui.find(&app.ui, "shop/note").node), "what's typed")
    testing.expect_eq(t, recording.text(test), TEST_RECORDED, "the test")
    testing.expect_eq(t, recording.text(macro), MACRO_RECORDED, "the macro, without what failed")
    testing.expect_eq(t, test.count, 16, "its steps")
    testing.expect_eq(t, macro.count, 4, "and actions")
    recording.stop(test)
    recording.stop(macro)

    // As a script a macro does the same without the UI, and isn't recorded, being stopped
    runtime.array_reset(&app.shop.bought)
    app.shop.gold = 10
    testing.expect(t, scripts.set_source(its(app), "macro.lua", recording.text(macro)), "the macro's Lua")
    _ = scripts.start(its(app), "macro.lua")
    auto.wait_text(&steps, "shop/gold", "Gold: 8")?
    auto.wait(&steps, "more", .Shown)?
    testing.expect_eq(t, app.shop.bought.count, 2, "it bought two")
    auto.press(&steps, .Escape)
    testing.expect_eq(t, macro.count, 4, "nothing after stop's recorded")

    // As a test it does it all again
    app.shop.gold = 10
    _ = ui.set_checked(&app.ui, ui.find(&app.ui, "shop/loud").node, false)
    testing.expect(t, scripts.set_source(its(app), "recorded.lua", recording.text(test)), "the test's Lua")
    match app.tests {
        case Some(tests) => lua_tests.run(&steps, tests, "recorded.lua")?
        case None => testing.fail(t, "there are tests")
    }
    testing.expect_eq(t, app.shop.gold, 8, "it bought them again")
    testing.expect(t, !ui.holds(&app.ui, "more", .Shown), "and closed the menu")
    return .Ok
}

KEYS_RECORDED ::
    \\test.type_into("shop/note", "z")
    \\test.press("f5")
    \\test.press("shift+f6")
    \\test.press("mouse-right")
    \\test.press("wheel-up")
    \\test.press("f7")
    \\

PRESSES ::
    \\function greet()
    \\    expect_error(ui.pressed, "nothing")
    \\    shop.say{text = ui.keys("buy")}
    \\    await(ui.pressed("look"))
    \\    shop.say{text = "one"}
    \\    await(ui.pressed("look"))
    \\    shop.say{text = "two"}
    \\end
    \\function expect_error(run, ...)
    \\    assert(not pcall(run, ...))
    \\end
    \\greet()
    \\

keys_are_recorded_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_recorded(ctx)
    t :: &ctx.t
    keys :: bindings.make(&app.ui)
    defer bindings.free_bindings(keys)
    testing.expect(
        t,
        bindings.load(
            keys,
            "bind buy key=f5 do=\"shop.buy(id: 'axe')\"\nbind look key=shift+f6\nbind fail key=f7 do=\"shop.buy(count: 50)\"\nbind say key=mouse-right do=\"shop.say(text: 'r')\"\nbind up key=wheel-up do=\"shop.say(text: 'u')\""
        ),
        "keys"
    )
    bindings.log_issues(keys, "keys")
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    test :: recording.start(&app.ui, ctx.ui_context, .Test)
    macro :: recording.start(&app.ui, ctx.ui_context, .Macro)
    defer recording.free_recorder(test)
    defer recording.free_recorder(macro)
    auto.type_into(&steps, "shop/note", "z")?
    for chord in string.["f5", "shift+f6", "mouse-right", "wheel-up", "f7"] {
        auto.press_chord(&steps, bindings.parse_chord(chord) or_else bindings.NO_CHORD)
    }
    testing.expect_eq(t, recording.text(test), KEYS_RECORDED, "keys are steps")
    testing.expect_eq(
        t,
        recording.text(macro),
        "shop.buy{id = \"axe\"}\nshop.say{text = \"r\"}\nshop.say{text = \"u\"}\n",
        "and what they ran is a macro's"
    )
    recording.stop(test)
    recording.stop(macro)
    app.shop.gold = 10
    runtime.array_reset(&app.shop.bought)
    testing.expect(t, scripts.set_source(its(app), "recorded.lua", recording.text(test)), "the test's Lua")
    match app.tests {
        case Some(tests) => lua_tests.run(&steps, tests, "recorded.lua")?
        case None => testing.fail(t, "there are tests")
    }
    testing.expect_eq(t, app.shop.gold, 9, "it bought it again")
    testing.expect_eq(t, recording.text(test), KEYS_RECORDED, "nothing after stop's recorded")

    // A script waits for one, each time it's pressed
    ui.free_text(app.shop.said)
    app.shop.said = ""
    testing.expect(t, scripts.set_source(its(app), "presses.lua", PRESSES), "the script's Lua")
    _ = scripts.start(its(app), "presses.lua")
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.said, "F5", "it waits")
    look :: bindings.parse_chord("shift+f6") or_else bindings.NO_CHORD
    auto.press_chord(&steps, look)
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.said, "F5 one", "for one press")
    auto.press_chord(&steps, look)
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.said, "F5 one two", "and another")
    return .Ok
}

keys_are_recorded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, keys_are_recorded_steps)
}

records_and_replays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, records_and_replays_steps)
}

a_macro_leaves_out_what_scripts_run_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_recorded(ctx)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    macro :: recording.start(&app.ui, ctx.ui_context, .Macro)
    defer recording.free_recorder(macro)
    _ = scripts.set_source(its(app), "other.lua", "shop.say{text = 'by a script'}")
    script :: scripts.start(its(app), "other.lua") or_else scripts.Script.{}
    auto.click(&steps, "shop/buy")?
    testing.expect(t, !scripts.is_running(its(app), script), "the script ran")
    testing.expect_eq(t, recording.text(macro), "shop.buy{id = \"saw\", count = 2}\n", "only the user's")
    return .Ok
}

a_macro_leaves_out_what_scripts_run #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, a_macro_leaves_out_what_scripts_run_steps)
}

CART ::
    \\surface shop {
    \\    label "Gold: {gold}" id=gold
    \\    row id=saw width=60 height=60 drag=tool
    \\    row id=cart width=90 height=90 drop=tool on-drop="shop.buy(id: event.value, count: 2)"
    \\}

drags_are_recorded_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_recorded(ctx)
    t :: &ctx.t
    match app.markup {
        case Some(made) => testing.expect(t, markup.load(made, CART), "the markup loads")
        case None => {}
    }
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    test :: recording.start(&app.ui, ctx.ui_context, .Test)
    defer recording.free_recorder(test)
    testing.expect(
        t,
        scripts.set_source(its(app), "on.lua", "shop.say{text = await(ui.on('shop/cart', 'dropped'))}"),
        ""
    )
    _ = scripts.start(its(app), "on.lua")
    driver.yield(ctx, 2)
    auto.drag(&steps, "shop/saw", "shop/cart")?
    auto.wait_text(&steps, "shop/gold", "Gold: 8")?
    testing.expect_eq(t, app.shop.said, "saw", "a script waits for a drop, and is told of what")
    testing.expect_eq(t, recording.text(test), "test.drag(\"shop/saw\", \"shop/cart\")\n", "a step")
    recording.stop(test)
    app.shop.gold = 10
    testing.expect(t, scripts.set_source(its(app), "drags.lua", recording.text(test)), "the test's Lua")
    match app.tests {
        case Some(tests) => lua_tests.run(&steps, tests, "drags.lua")?
        case None => testing.fail(t, "there are tests")
    }
    testing.expect_eq(t, app.shop.gold, 8, "it's dropped again")
    return .Ok
}

drags_are_recorded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, drags_are_recorded_steps)
}
