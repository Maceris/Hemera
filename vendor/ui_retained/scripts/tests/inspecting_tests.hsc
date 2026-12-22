package ui_retained_scripts_tests

import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_pictures as pictures from "vendor:ui_retained/automation/pictures"
import ui_retained_inspector as inspecting from "vendor:ui_retained/inspector"
import ui_retained_markup as markup from "vendor:ui_retained/markup"
import ui_retained_scripts as scripts from "vendor:ui_retained/scripts"
import ui_retained_scripts_inspecting as scripts_inspecting from "vendor:ui_retained/scripts/inspecting"

// The inspector (vendor:ui_retained/inspector), used as a person would, and with scripts connected

INSPECTED ::
    \\surface shop width=300 {
    \\    label "Gold: {gold}" id=gold class=heading
    \\    button Buy id=buy on-click="shop.buy(id: 'saw')"
    \\    button Greet id=greet on-click="script.start(name: 'shop.lua#greet')"
    \\    text-input "" id=name
    \\    column id=inner visible=#false { label Within id=within }
    \\}
    \\surface confirm layer=front modal=#true visible=#false {
    \\    button Yes id=yes on-click="shop.buy(id: 'hammer')"
    \\}

INSPECTED_SCRIPT ::
    \\function greet()
    \\    local who = "Ada"
    \\    shop.say{text = who}
    \\    shop.say{text = "bye"}
    \\end

HELD_CALLS ::
    \\function through()
    \\    pcall(shop.say, {text = "through"})
    \\end
    \\function inside()
    \\    coroutine.wrap(function() shop.say{text = "inside"} end)()
    \\end

INSPECTOR_TREE :: pictures.Picture.{name = "inspector_tree", png = #file_data("references/inspector_tree.png")}
INSPECTOR_SCRIPTS :: pictures.Picture.{name = "inspector_scripts", png = #file_data("references/inspector_scripts.png")}
INSPECTOR_HELD :: pictures.Picture.{name = "inspector_held", png = #file_data("references/inspector_held.png")}

/** What a test of the inspector uses. */
Inspected :: struct #scoped {
    app : ptr[mut App],
    inspector : ptr[mut inspecting.Inspector],
    /** Steps in the program's UI, and in the inspector's. */
    steps : auto.Steps,
    over : auto.Steps,
}

/** The app with INSPECTED and an inspector connected to all of it, opened by its key on a tab. */
inspect :: fn(ctx : ptr[mut driver.ImGuiTestContext], tab : string) -> Inspected {
    app :: begin_driven(ctx)
    t :: &ctx.t
    testing.expect(t, scripts.set_source(its(app), "shop.lua", INSPECTED_SCRIPT), "the script compiles")
    inspector :: inspecting.make(&app.ui)
    app.inspector = inspector
    scripts_inspecting.connect(inspector, its(app))
    match app.markup {
        case Some(made) => {
            testing.expect(t, markup.load(made, INSPECTED), "the markup loads")
            markup.log_issues(made)
            inspecting.add_markup(inspector, made)
        }
        case None => {}
    }
    used :: Inspected.{
        app = app,
        inspector = inspector,
        steps = auto.Steps.{ctx = ctx, ui = &app.ui},
        over = auto.Steps.{ctx = ctx, ui = &inspector.ui},
    }
    auto.press(&used.steps, .F12)
    _ = auto.click(&used.over, tab)
    return used
}

/** What a list of facts says of a name; "?" if it says nothing. */
fact :: fn(facts : inspecting.Fact[], name : string) -> string {
    for each in facts {
        if strings.equal(each.name, name) {
            return each.value
        }
    }
    return "?"
}

picks_a_node_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    used := inspect(ctx, "ui_retained-inspector//Tree")
    t :: &ctx.t
    app :: used.app
    view :: &used.inspector.view
    testing.expect(t, view.open, "its key opens it")
    testing.expect_eq(t, view.nodes.count, 2, "the surfaces, folded")
    auto.click(&used.over, "ui_retained-inspector//pick")?
    // A click there picks, and doesn't buy
    rect :: node_rect(app, "shop/buy")
    driver.mouse_move_to_pos(ctx, (rect.min + rect.max) * 0.5)
    driver.mouse_click(ctx)
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 0, "the button's not clicked")
    testing.expect(t, !view.picking, "one's picked")
    testing.expect_eq(t, fact(view.facts, "path"), "shop/buy", "the button")
    testing.expect_eq(t, fact(view.facts, "written"), "test.kdl line 3", "where it's written")
    testing.expect_eq(t, fact(view.facts, "kind"), "button, class none", "what it is")
    testing.expect_eq(t, fact(view.facts, "text"), "Buy", "its text")
    testing.expect_eq(t, fact(view.facts, "on-click"), "shop.buy", "what it runs")
    testing.expect_eq(t, view.nodes.count, 7, "the shop's unfolded for it to be seen")
    if testing.expect_eq(t, view.bindings.count, 3, "text, id and on-click") && view.bindings.count > 2 {
        testing.expect_eq(t, view.bindings[2].source, "shop.buy(id: 'saw')", "with what")
    }
    pictures.expect(&used.steps, "", INSPECTOR_TREE)?
    inspecting.set_unfolded(used.inspector, ui.find(&app.ui, "shop").node, false)
    inspecting.select(used.inspector, ui.find(&app.ui, "shop/inner/within").node)
    driver.yield(ctx, 2)
    testing.expect_eq(t, view.nodes.count, 8, "all it's in is unfolded")
    // Escape stops picking
    auto.click(&used.over, "ui_retained-inspector//pick")?
    testing.expect(t, view.picking, "picking again")
    auto.press(&used.steps, .Escape)
    driver.yield(ctx, 2)
    testing.expect(t, !view.picking, "not after Escape")
    // The filter shows those in what's folded and hidden
    auto.type_into(&used.over, "ui_retained-inspector//filter", "within")?
    driver.yield(ctx, 2)
    if testing.expect_eq(t, view.nodes.count, 1, "the one with that in its path") && view.nodes.count > 0 {
        row :: view.nodes[0]
        testing.expect_eq(t, row.text, "shop/inner/within", "by its path")
        testing.expect(t, !row.shown, "though it isn't shown")
    }
    auto.press(&used.steps, .F12)
    driver.yield(ctx, 2)
    testing.expect(t, !view.open, "its key closes it")
    auto.click(&used.steps, "shop/buy")?
    testing.expect_eq(t, app.shop.bought.count, 1, "and the program's its own")
    // A node that goes is no longer selected
    inspecting.select(used.inspector, ui.find(&app.ui, "shop/buy").node)
    view.open = true
    _ = ui.remove(&app.ui, ui.find(&app.ui, "shop").node)
    driver.yield(ctx, 2)
    testing.expect(t, !view.has_selected && view.facts.count == 0, "nothing's said of one that's gone")
    return .Ok
}

inspector_picks_a_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, picks_a_node_steps)
}

node_rect :: fn(app : ptr[mut App], selector : string) -> imgui.ImRect {
    return ui.node_at(&app.ui, ui.index_of(&app.ui, ui.find(&app.ui, selector).node)).rect
}

holds_actions_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    used := inspect(ctx, "ui_retained-inspector//Actions")
    t :: &ctx.t
    app :: used.app
    inspector :: used.inspector
    auto.click(&used.over, "ui_retained-inspector//action.shop.buy/break")?
    // Over a modal dialog, which keeps the program's other surfaces from the mouse, but not this
    _ = ui.set_hidden(&app.ui, ui.find(&app.ui, "confirm").node, false)
    auto.click(&used.steps, "confirm/yes")?
    auto.click(&used.steps, "confirm/yes")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 0, "neither ran")
    testing.expect_eq(t, inspector.view.held.count, 2, "both are held")
    testing.expect(t, !inspecting.let_go(inspector, 9, true), "there's no ninth")
    pictures.expect(&used.steps, "", INSPECTOR_HELD)?
    auto.click(&used.over, "ui_retained-inspector//one.1/go")?
    auto.wait_count(&used.over, "ui_retained-inspector//go", 1)?
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 1, "the one let go ran")
    auto.click(&used.over, "ui_retained-inspector//one.2/drop")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 1, "the other's dropped")
    testing.expect_eq(t, inspector.held.count, 0, "none are held")
    // Two at once: one goes a frame
    auto.click(&used.steps, "confirm/yes")?
    auto.click(&used.steps, "confirm/yes")?
    testing.expect(t, inspecting.let_go(inspector, 3, true), "the first")
    testing.expect(t, !inspecting.let_go(inspector, 4, true), "not the next yet")
    driver.yield(ctx, 2)
    testing.expect(t, inspecting.let_go(inspector, 4, true), "then the next")
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 3, "both ran, once each")
    // Held with its node gone: letting it go does nothing
    auto.click(&used.steps, "confirm/yes")?
    _ = ui.remove(&app.ui, ui.find(&app.ui, "confirm").node)
    testing.expect(t, inspecting.let_go(inspector, 5, true), "it's let go")
    driver.yield(ctx, 2)
    auto.click(&used.steps, "shop/buy")?
    testing.expect(t, inspecting.let_go(inspector, 6, true), "and isn't in the next one's way")
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 4, "which runs")
    // One let go, and the same done again in that frame
    auto.click(&used.steps, "shop/buy")?
    testing.expect(t, inspecting.let_go(inspector, 7, true), "it's let go")
    ui.emit(&app.ui, ui.find(&app.ui, "shop/buy").node, .Clicked)
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 5, "only the one let go runs")
    testing.expect(t, inspecting.let_go(inspector, 8, false), "the other's held")
    auto.click(&used.over, "ui_retained-inspector//action.shop.buy/break")?
    auto.click(&used.steps, "shop/buy")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.shop.bought.count, 6, "no breakpoint, no holding")
    // Freed, it leaves no trace, though it holds one
    inspecting.set_breakpoint(inspector, "shop.buy", true)
    auto.click(&used.steps, "shop/buy")?
    inspecting.free_inspector(inspector)
    app.inspector = null
    testing.expect_eq(t, app.ui.watchers.count, 1, "only the scripts watch")
    testing.expect_eq(t, app.actions.listeners.count, 0, "nothing listens")
    testing.expect_eq(t, app.ui.tools.count, 0, "nor is there a tool")
    auto.click(&used.steps, "shop/buy")?
    testing.expect_eq(t, app.shop.bought.count, 7, "it's as if there'd been none")
    return .Ok
}

inspector_holds_actions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, holds_actions_steps)
}

logs_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    used := inspect(ctx, "ui_retained-inspector//Log")
    t :: &ctx.t
    view :: &used.inspector.view
    testing.expect_eq(t, view.log.count, 0, "its own events aren't the program's")
    auto.click(&used.steps, "shop/buy")?
    driver.yield(ctx, 2)
    if testing.expect_eq(t, view.log.count, 2, "an event and an action") && view.log.count > 1 {
        last :: view.log[0]
        first :: view.log[1]
        testing.expect_eq(t, last.text, "shop.buy(id: 'saw')", "the last first")
        testing.expect_eq(t, first.text, "Clicked shop/buy", "of a click")
        testing.expect_eq(t, last.number, 2, "counted")
    }
    used.app.closed = true
    for each in 0..<inspecting.MAX_LOG {
        ui.emit(&used.app.ui, ui.find(&used.app.ui, "shop/greet").node, .Changed)
    }
    driver.yield(ctx, 3)
    testing.expect_eq(t, view.log.count, inspecting.MAX_LOG, "the oldest go")
    auto.click(&used.over, "ui_retained-inspector//clear")?
    driver.yield(ctx)
    testing.expect_eq(t, view.log.count, 0, "it's cleared")
    return .Ok
}

inspector_logs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, logs_steps)
}

stops_scripts_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    used := inspect(ctx, "ui_retained-inspector//Scripts")
    t :: &ctx.t
    app :: used.app
    inspector :: used.inspector
    view :: &inspector.view
    scripts.set_breakpoint(its(app), "shop.lua", 3, true)
    auto.click(&used.steps, "shop/greet")?
    auto.wait_count(&used.over, "ui_retained-inspector//step", 1)?
    testing.expect_eq(t, view.source_name, "shop.lua", "the source it's stopped in")
    testing.expect_eq(t, view.lines.count, 5, "line by line")
    testing.expect_eq(t, fact(view.locals, "who"), "\"Ada\"", "its locals")
    if view.lines.count > 2 {
        line :: view.lines[2]
        testing.expect(t, line.current && line.held, "at the line")
        testing.expect_eq(t, line.text, "    shop.say{text = who}", "as it's written")
    }
    pictures.expect(&used.steps, "", INSPECTOR_SCRIPTS)?
    auto.click(&used.over, "ui_retained-inspector//step")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada", "a step runs a line")
    if view.lines.count > 3 {
        testing.expect(t, view.lines[3].current, "and stops at the next")
    }
    auto.click(&used.over, "ui_retained-inspector//running//go")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada bye", "it goes on to its end")
    testing.expect_eq(t, view.scripts.count, 0, "none run")
    // The source is still there, to take the breakpoint off
    testing.expect(t, scripts.has_breakpoint(its(app), "shop.lua", 3), "it's there")
    auto.click(&used.over, "ui_retained-inspector//source/line.3")?
    testing.expect(t, !scripts.has_breakpoint(its(app), "shop.lua", 3), "a click takes it off")
    auto.click(&used.over, "ui_retained-inspector//source/line.4")?
    testing.expect(t, scripts.has_breakpoint(its(app), "shop.lua", 4), "or puts one on")
    auto.click(&used.steps, "shop/greet")?
    auto.click(&used.over, "ui_retained-inspector//end")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, view.scripts.count, 0, "one that's stopped can be ended")
    return .Ok
}

holds_calls_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    used := inspect(ctx, "ui_retained-inspector//Scripts")
    t :: &ctx.t
    app :: used.app
    view :: &used.inspector.view
    inspecting.set_breakpoint(used.inspector, "shop.say", true)
    auto.click(&used.steps, "shop/greet")?
    auto.wait_count(&used.over, "ui_retained-inspector//step", 1)?
    testing.expect_eq(t, app.shop.said, "", "it hasn't run")
    testing.expect_eq(t, fact(view.locals, "who"), "\"Ada\"", "the script's locals")
    if testing.expect_eq(t, view.scripts.count, 1, "one script") && view.scripts.count > 0 {
        row :: view.scripts[0]
        testing.expect_eq(t, row.state, "held before shop.say, at line 3", "where it is, and why")
        testing.expect_eq(t, row.source, "shop.lua", "and in what")
    }
    // The next call's another, held in turn, though the first ran with what it was given
    auto.click(&used.over, "ui_retained-inspector//running//go")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada", "let go, it runs, once")
    if testing.expect_eq(t, view.scripts.count, 1, "and goes on") && view.scripts.count > 0 {
        row :: view.scripts[0]
        testing.expect_eq(t, row.state, "held before shop.say, at line 4", "to the next")
    }
    // A step runs the call and stops at a line, if there's one left
    auto.click(&used.over, "ui_retained-inspector//step")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada bye", "it ran")
    testing.expect_eq(t, view.scripts.count, 1, "stopped at the function's end")
    auto.click(&used.over, "ui_retained-inspector//running//go")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, view.scripts.count, 0, "it's ended")
    // One called through Lua's own function, one where it can't stop, which runs, and one that's ended while it's held
    testing.expect(t, scripts.set_source(its(app), "calls.lua", HELD_CALLS), "the script compiles")
    _ = scripts.start(its(app), "calls.lua#through")
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada bye", "held in pcall")
    if testing.expect_eq(t, view.scripts.count, 1, "held") && view.scripts.count > 0 {
        row :: view.scripts[0]
        testing.expect_eq(t, row.state, "held before shop.say, at line 2", "at the script's own line")
    }
    auto.click(&used.over, "ui_retained-inspector//end")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada bye", "ended, it never runs")
    _ = scripts.start(its(app), "calls.lua#inside")
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada bye inside", "one in a coroutine of the script's runs")
    // Without a tool to let it go, nothing's held
    scripts_inspecting.disconnect(used.inspector)
    auto.click(&used.steps, "shop/greet")?
    driver.yield(ctx, 3)
    testing.expect_eq(t, app.shop.said, "Ada bye inside Ada bye", "nothing's held")
    return .Ok
}

inspector_holds_scripts_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, holds_calls_steps)
}

inspector_stops_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, stops_scripts_steps)
}

records_steps :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    used := inspect(ctx, "ui_retained-inspector//Record")
    t :: &ctx.t
    view :: &used.inspector.view
    inspecting.select(used.inspector, ui.find(&used.app.ui, "shop/gold").node)
    auto.click(&used.over, "ui_retained-inspector//test")?
    auto.click(&used.steps, "shop/buy")?
    auto.click(&used.over, "ui_retained-inspector//expect")?
    auto.click(&used.over, "ui_retained-inspector//stop")?
    auto.click(&used.steps, "shop/buy")?
    driver.yield(ctx, 2)
    expected :: "test.click(\"shop/buy\")\ntest.wait_text(\"shop/gold\", \"Gold: 9\")\n"
    testing.expect_eq(t, view.recorded, expected, "what was done between")
    auto.click(&used.over, "ui_retained-inspector//copy")?
    testing.expect_eq(t, imgui.get_clipboard_text(ctx.ui_context), expected, "it's copied")
    auto.click(&used.over, "ui_retained-inspector//macro")?
    driver.yield(ctx, 2)
    testing.expect_eq(t, view.recorded, "", "another starts afresh")
    return .Ok
}

inspector_records #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, records_steps)
}
