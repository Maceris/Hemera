/**
 * vendor:ui_retained/scripts' tests, run with hemera --test here. Most need no input, and work the nodes and scripts
 * alone, with no ImGui; the rest are driven as a user would.
 */
package ui_retained_scripts_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import tiers from "std:tiers"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import lua from "vendor:lua"
import lua_host from "vendor:lua/host"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_bindings as bindings from "vendor:ui_retained/bindings"
import ui_retained_inspector as inspecting from "vendor:ui_retained/inspector"
import ui_retained_markup as markup from "vendor:ui_retained/markup"
import ui_retained_scripts as scripts from "vendor:ui_retained/scripts"
import ui_retained_scripts_automation as lua_tests from "vendor:ui_retained/scripts/automation"

/** The package's tier: Allocating, as what it tests is. */
PACKAGE_TIER :: tiers.Tier.Allocating

// ---- A program: a shop

Mood :: enum {
    Calm,
    Busy,
}

Tool :: struct {
    id : string,
    price : f32,
    tags : string[..],
}

Owner :: struct {
    name : string = "Ada",
    age : i32? = null,
}

Shop :: struct {
    gold    : f32  = 10,
    level   : u8   = 3,
    open    : bool = true,
    mood    : Mood = .Busy,
    owner   : Owner,
    partner : ptr[Owner]?,
    tools   : Tool[..],
    grid    : i32[3][2],
    /** Of no type scripts read. */
    raw : rawptr,
    // What was done to it
    bought : string[..],
    said : string,
    ended : string[..],
}

App :: struct {
    ui      : ui.Ui,
    actions : ui.Actions,
    shop    : Shop,
    scripts : ptr[mut scripts.Scripts]?,
    markup  : ptr[mut markup.Markup]?,
    tests   : ptr[mut lua_tests.ScriptTests]?,
    /** Shown over it, for the tests of that. */
    inspector : ptr[mut inspecting.Inspector]?,
    /** Whether shop.buy can run. */
    closed : bool,
}

app_of :: fn(data : rawptr) -> ptr[mut App] {
    return cast[ptr[mut App]](data)
}

Buy :: struct {
    id    : string = "nothing",
    count : i32    = 1,
    mood  : Mood,
    extra : i32?   = null,
}

buy :: fn(call : ptr[mut ui.Call], params : ptr[Buy]) -> ui.ActionError? {
    app :: app_of(call.app)
    if params.count > 9 {
        return ui.action_error("only % left of %", 9, params.id)
    }
    for each in 0..<params.count {
        runtime.array_add(&app.shop.bought, ui.copy_text(params.id))
    }
    app.shop.gold -= cast[f32](params.count)
    return null
}

Say :: struct {
    text : string,
}

say :: fn(call : ptr[mut ui.Call], params : ptr[Say]) -> ui.ActionError? {
    app :: app_of(call.app)
    joined : u8[..]
    defer runtime.array_free(&joined)
    for part in string.[app.shop.said, if app.shop.said.count > 0 { " " } else { "" }, params.text] {
        for byte in string_bytes(part) {
            runtime.array_add(&joined, byte)
        }
    }
    ui.free_text(app.shop.said)
    app.shop.said = ui.copy_text(string_of_bytes(joined))
    return null
}

Nothing :: struct {}

Receipt :: struct {
    number : i32 = 7,
    by : string = "Ada",
}

receipt :: fn(call : ptr[mut ui.Call], params : ptr[Buy], result : ptr[mut Receipt]) -> ui.ActionError? {
    if params.count > 1 {
        result.number = params.count
    }
    return if params.count < 0 { ui.action_error("no receipt") } else { null }
}

/** Reloads the running script's source, which isn't allowed, and stops everything called quits.lua. */
meddle :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    made :: app_of(call.app).scripts or_return null
    if scripts.set_source(made, "main.lua", "") {
        return ui.action_error("it was taken")
    }
    _ = scripts.stop_named(made, "quits.lua")
    return null
}

is_open :: fn(data : rawptr) -> bool {
    return !app_of(data).closed
}

note_ended :: fn(user : rawptr, script : scripts.Script, name : string, error : string) {
    app :: app_of(user)
    made :: app.scripts or_return void
    if scripts.is_running(made, script) {
        runtime.array_add(&app.shop.ended, ui.copy_text(name))
    }
    if error.count > 0 {
        runtime.array_add(&app.shop.ended, ui.copy_text("failed"))
    }
}

add_tool :: fn(app : ptr[mut App], id #escaping : string, price : f32) {
    runtime.array_add(&app.shop.tools, Tool.{id = id, price = price})
}

start_app :: fn(app : ptr[mut App], data #escaping : rawptr, options : scripts.Options = scripts.Options.{}) {
    kept :: app_of(data)
    app.actions.app = data
    app.ui = ui.make(&kept.actions)
    _ = ui.register(&app.actions, "shop.buy", buy, is_open)
    _ = ui.register(&app.actions, "shop.say", say)
    _ = ui.register(&app.actions, "quit", meddle)
    _ = ui.register_with_result(&app.actions, "shop.receipt", receipt)
    add_tool(app, "hammer", 2.5)
    add_tool(app, "saw", 4)
    for &tool in app.shop.tools {
        if strings.equal(tool.id, "saw") {
            runtime.array_add(&tool.tags, "sharp")
        }
    }
    count : i32 = 0
    for &row in app.shop.grid {
        for &cell in row^ {
            count += 1
            cell^ = count
        }
    }
    made :: scripts.make(&kept.ui, &kept.shop, options) or_return void
    made.ended = note_ended
    made.ended_user = data
    app.scripts = made
    written :: markup.make(&kept.ui, &kept.shop, "test.kdl")
    app.markup = written
    scripts.connect(made, written)
}

free_texts :: fn(list : ptr[mut string[..]]) {
    for text in list^ {
        ui.free_text(text)
    }
    runtime.array_free(list)
}

free_app :: fn(app : ptr[mut App]) {
    match app.inspector {
        case Some(made) => inspecting.free_inspector(made)
        case None => {}
    }
    match app.markup {
        case Some(made) => markup.free_markup(made)
        case None => {}
    }
    match app.scripts {
        case Some(made) => scripts.free_scripts(made)
        case None => {}
    }
    match app.tests {
        case Some(made) => lua_tests.free_script_tests(made)
        case None => {}
    }
    ui.free_ui(&app.ui)
    ui.free_actions(&app.actions)
    free_texts(&app.shop.bought)
    free_texts(&app.shop.ended)
    for &tool in app.shop.tools {
        runtime.array_free(&tool.tags)
    }
    runtime.array_free(&app.shop.tools)
    ui.free_text(app.shop.said)
}

begin :: fn(options : scripts.Options = scripts.Options.{}) -> ptr[mut App] {
    app :: new(App)
    start_app(app, app, options)
    return app
}

finish :: fn(app : ptr[mut App]) {
    free_app(app)
    free(app)
}

its :: fn(app : ptr[mut App]) -> ptr[mut scripts.Scripts] {
    match app.scripts {
        case Some(made) => return made
        case None => context.assertion_handler(#source_location, "Lua didn't open")
    }
}

/** Give main.lua a text and start it, entry and all; it runs in the next update. */
run :: fn(
    t : ptr[mut testing.T],
    app : ptr[mut App],
    text : string,
    name : string = "main.lua",
    location := #caller_location
) -> scripts.Script {
    testing.expect(t, scripts.set_source(its(app), "main.lua", text), "the source compiles", location)
    match scripts.start(its(app), name) {
        case Ok(script) => return script
        case Error => {
            testing.fail(t, "the script's source is there", location)
            return scripts.Script.{}
        }
    }
}

/** Run a text that ends in its first update, and check what it said with shop.say. */
expect_says :: fn(
    t : ptr[mut testing.T],
    app : ptr[mut App],
    text : string,
    said : string,
    location := #caller_location
) {
    ui.free_text(app.shop.said)
    app.shop.said = ""
    script :: run(t, app, text, "main.lua", location)
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, said, text, location)
    testing.expect(t, !scripts.is_running(its(app), script), "it ended", location)
    for each in its(app).problems {
        testing.note(t, "%", each)
        testing.fail(t, "nothing's wrong", location)
    }
    scripts.clear_problems(its(app))
}

/** Run a text that fails in its first update, and check why. */
expect_fails :: fn(
    t : ptr[mut testing.T],
    app : ptr[mut App],
    text : string,
    why : string,
    location := #caller_location
) {
    _ = run(t, app, text, "main.lua", location)
    scripts.update(its(app), 0)
    expect_problem(t, app, why, location)
}

/** Check that a problem with this in it was reported, and forget them. */
expect_problem :: fn(t : ptr[mut testing.T], app : ptr[mut App], why : string, location := #caller_location) {
    found := false
    for each in its(app).problems {
        found |= strings.find(each, why) is_some
    }
    if !testing.expect(t, found, why, location) {
        for each in its(app).problems {
            testing.note(t, "reported: %", each)
        }
    }
    scripts.clear_problems(its(app))
}

add_surface :: fn(app : ptr[mut App], id : string) -> ui.Handle {
    return ui.add_surface(&app.ui, id, ui.Placement.{}, ui.Spec.{}) or_else ui.Handle.{}
}

add_node :: fn(app : ptr[mut App], parent : ui.Handle, id #escaping : string, kind : ui.NodeKind) -> ui.Handle {
    return ui.add(&app.ui, parent, id, ui.Spec.{kind = kind, text = id}) or_else ui.Handle.{}
}

/** An event of a node's, and the update after it. */
act :: fn(app : ptr[mut App], node : ui.Handle, kind : ui.EventKind = .Clicked) {
    ui.emit(&app.ui, node, kind)
    ui.dispatch(&app.ui)
    runtime.array_reset(&app.ui.events)
    scripts.update(its(app), 0)
}

// ---- Actions

actions_are_called #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    expect_says(t, app, "shop.buy{id = 'saw', count = 2} shop.say{text = 'done'}", "done")
    testing.expect(t, app.shop.bought.count == 2 && app.shop.gold == 8, "with its parameters")
    expect_says(t, app, "shop.buy{} shop.buy() shop.say{text = 'ok'}", "ok")
    if testing.expect_eq(t, app.shop.bought.count, 4, "each with the defaults") && app.shop.bought.count > 2 {
        testing.expect_eq(t, app.shop.bought[2], "nothing", "the action's own")
    }
    expect_says(t, app, "local r = shop.receipt{count = 3} shop.say{text = r.number .. r.by}", "3Ada")
    expect_says(t, app, "shop.say{text = shop.receipt().number .. ''}", "7")
    expect_says(t, app, "shop.say{text = tostring(select('#', shop.buy{}))}", "0")
    expect_says(t, app, "shop.say{text = tostring(ui.can('shop.buy'))}", "true")
    app.closed = true
    expect_says(t, app, "shop.say{text = tostring(ui.can('shop.buy'))}", "false")
    count :: app.shop.bought.count
    expect_fails(t, app, "shop.buy{}", "main.lua:1: shop.buy can't run now")
    testing.expect_eq(t, app.shop.bought.count, count, "one that's disabled isn't run")
    app.closed = false
    expect_fails(t, app, "\nshop.buy{idd = 'saw'}", "main.lua:2: shop.buy: ")
    expect_fails(t, app, "shop.buy{count = 'x'}", "count: expected")
    expect_fails(t, app, "shop.buy{mood = 'Glum'}", "Calm")
    expect_fails(t, app, "shop.buy('saw')", "takes one table")
    expect_fails(t, app, "shop.buy({}, 2)", "takes one table")
    expect_fails(t, app, "shop.receipt{count = -1}", "shop.receipt: no receipt")
    expect_fails(t, app, "ui.can('shop.fly')", "no action shop.fly")
    expect_fails(t, app, "shop.fly{}", "field 'fly'")
    testing.expect_eq(t, app.shop.bought.count, count, "none of them ran")
    expect_says(
        t,
        app,
        "local ok, why = pcall(shop.buy, {count = 10, id = 'saw'}) shop.say{text = why}",
        "shop.buy: only 9 left of saw"
    )
    scripts.clear_problems(its(app))
    // Registered later, and one that can't be had
    _ = ui.register(&app.actions, "late.say", say)
    _ = ui.register(&app.actions, "string.say", say)
    _ = ui.register(&app.actions, "ui.text", say)
    _ = run(t, app, "late.say{text = string.rep('a', 3)} shop.say{text = ui.text and 'b'}")
    ui.free_text(app.shop.said)
    app.shop.said = ""
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "aaa b", "one registered since")
    testing.expect_eq(t, its(app).problems.count, 2, "those whose names are taken are reported")
    expect_problem(t, app, "string is a name of their own")
    return .Ok
}

an_action_can_meddle #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    testing.expect(t, scripts.set_source(its(app), "quits.lua", "shop.say{text = 'never'}"), "it compiles")
    _ = run(t, app, "actions.quit{} shop.say{text = 'on'}")
    _ = scripts.start(its(app), "quits.lua")
    testing.expect(t, scripts.set_source(its(app), "after.lua", "shop.say{text = 'after'}"), "it compiles")
    _ = scripts.start(its(app), "after.lua")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "on after", "one stopped before its turn doesn't run, and those after it do")
    expect_problem(t, app, "a source can't be changed by a script")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.ended.count, 3, "all ended")
    return .Ok
}

// ---- Data

data_is_read #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    Says :: struct {
        text : string,
        said : string,
    }
    for each in Says.[
        Says.{text = "data.gold", said = "10.0"},
        Says.{text = "math.type(data.level) .. data.level", said = "integer3"},
        Says.{text = "data.open", said = "true"},
        Says.{text = "data.mood", said = "Busy"},
        Says.{text = "data.owner.name", said = "Ada"},
        Says.{text = "data.owner.age", said = "nil"},
        Says.{text = "data.partner", said = "nil"},
        Says.{text = "#data.tools", said = "2"},
        Says.{text = "data.tools[2].id", said = "saw"},
        Says.{text = "data.tools[2].tags[1]", said = "sharp"},
        Says.{text = "data.tools[0]", said = "nil"},
        Says.{text = "data.tools[3]", said = "nil"},
        Says.{text = "#data.grid .. #data.grid[1] .. data.grid[3][2]", said = "326"},
        Says.{text = "type(data.tools)", said = "userdata"},
        Says.{text = "getmetatable", said = "nil"}
    ] {
        text :: strings.format("shop.say{text = tostring(%)}", each.text) or_else ""
        expect_says(t, app, text, each.said)
        strings.free_string(text)
    }
    expect_says(t, app, "for i, tool in ipairs(data.tools) do shop.say{text = i .. tool.id} end", "1hammer 2saw")
    expect_says(t, app, "for i, tool in pairs(data.tools) do shop.say{text = i .. tool.id} end", "1hammer 2saw")
    expect_says(
        t,
        app,
        "for name, v in pairs(data.owner) do shop.say{text = name .. tostring(v)} end",
        "nameAda agenil"
    )
    expect_says(t, app, "for name in pairs(data) do if name == 'raw' then shop.say{text = 'raw'} end end", "")
    app.shop.owner.age = 40
    app.shop.partner = &app.shop.owner
    expect_says(t, app, "shop.say{text = data.partner.age + 1 .. ''}", "41")
    expect_fails(t, app, "local x = data.golds", "Shop has no field golds")
    expect_fails(t, app, "local x = data.raw", "a type scripts can't read")
    expect_fails(t, app, "local x = data.tools.id", "indexed by whole numbers from 1, not a string")
    expect_fails(t, app, "local x = data[1]", "indexed by its fields' names, not a number")
    expect_fails(t, app, "data.gold = 5", "data can't be changed by a script")
    expect_fails(t, app, "local x = #data", "Shop isn't a list")
    return .Ok
}

/** What a script keeps of data is the way to it, so it's as it is when it's read. */
data_is_live #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = run(
        t,
        app,
        "local last = data.tools[2] coroutine.yield() shop.say{text = tostring(last.id)} coroutine.yield() shop.say{text = tostring(last.id) .. #last}"
    )
    scripts.update(its(app), 0)
    for &tool in app.shop.tools {
        if strings.equal(tool.id, "saw") {
            tool.id = "axe"
        }
    }
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "axe", "what's there now")
    for &tool in app.shop.tools {
        runtime.array_free(&tool.tags)
    }
    runtime.array_remove(&app.shop.tools, 1)
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "axe nil0", "or nothing, once it's gone")
    return .Ok
}

// ---- Nodes

nodes_are_changed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    s :: add_surface(app, "s")
    label :: add_node(app, s, "label", .Label)
    box :: add_node(app, s, "box", .Checkbox)
    input :: add_node(app, s, "input", .TextInput)
    expect_says(
        t,
        app,
        "ui.set_text('s/label', 'Hi') ui.set_text('s/input', 'typed') shop.say{text = ui.text('s/label') .. ui.text('//input')}",
        "Hityped"
    )
    expect_says(t, app, "ui.set_checked('s/box', true) shop.say{text = tostring(ui.is('s/box', 'checked'))}", "true")
    expect_says(t, app, "ui.set_checked('s/box', false) shop.say{text = tostring(ui.is('s/box', 'unchecked'))}", "true")
    expect_says(t, app, "shop.say{text = ui.count('s/*') .. ui.count('x')}", "30")
    expect_says(
        t,
        app,
        "shop.say{text = tostring(ui.is('x', 'absent')) .. tostring(ui.is('s', 'absent'))}",
        "truefalse"
    )
    expect_says(t, app, "ui.hide('s/label') ui.set_enabled('s/box', false) ui.set_class('s/input', 'big')", "")
    testing.expect(t, ui.node_at(&app.ui, label.index).hidden, "hidden")
    testing.expect(t, ui.node_at(&app.ui, box.index).disabled, "disabled")
    testing.expect_eq(t, ui.node_at(&app.ui, input.index).class, "big", "of a class")
    expect_says(t, app, "ui.show('s/label') ui.set_enabled('s/box', true)", "")
    testing.expect(t, !ui.node_at(&app.ui, label.index).hidden && !ui.node_at(&app.ui, box.index).disabled, "and back")
    expect_fails(t, app, "ui.set_text('s/lable', 'x')", "main.lua:1: there's no node s/lable")
    expect_fails(t, app, "ui.hide('s/*')", "s/* names 3 nodes, not one")
    expect_fails(t, app, "ui.is('s', 'open')", "invalid option 'open'")
    expect_fails(t, app, "ui.set_checked('s/box', 'no')", "boolean expected")
    expect_fails(t, app, "ui.text = nil", "read-only")
    expect_fails(t, app, "ui.after(-1)", "seconds from 0")
    expect_fails(t, app, "ui.after(0/0)", "seconds from 0")
    expect_fails(t, app, "ui.ask('s/box')", "isn't a surface")
    return .Ok
}

// ---- Waiting

time_is_waited_for #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    script :: run(
        t,
        app,
        "shop.say{text = 'a'} await(ui.after(1)) shop.say{text = 'b'} await(ui.after(0)) shop.say{text = 'c'}"
    )
    testing.expect_eq(t, app.shop.said, "", "nothing runs until an update")
    scripts.update(its(app), 5)
    testing.expect_eq(t, app.shop.said, "a", "then up to the wait")
    scripts.update(its(app), 0.75)
    testing.expect_eq(t, app.shop.said, "a", "not before its time")
    scripts.update(its(app), 0.25)
    testing.expect_eq(t, app.shop.said, "a b", "once it's come")
    testing.expect(t, scripts.is_running(its(app), script), "it's still running")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "a b c", "the next frame")
    testing.expect(t, !scripts.is_running(its(app), script), "and it's ended")
    testing.expect_eq(t, its(app).waits.count, 0, "no wait's left")
    return .Ok
}

events_are_waited_for #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    s :: add_surface(app, "s")
    ok :: add_node(app, s, "ok", .Button)
    other :: add_node(app, s, "other", .Button)
    box :: add_node(app, s, "box", .Checkbox)
    input :: add_node(app, s, "input", .TextInput)
    _ = run(t, app,
        \\shop.say{text = tostring(await(ui.on("s/ok")))}
        \\shop.say{text = tostring(await(ui.on("s/box", "changed")))}
        \\shop.say{text = await(ui.on("s/input", "submitted"))}
        \\shop.say{text = tostring(await(ui.on("s", "closed")))}
    )
    scripts.update(its(app), 0)
    act(app, other)
    act(app, ok, .Changed)
    testing.expect_eq(t, app.shop.said, "", "not another's, or of another kind")
    act(app, ok)
    testing.expect_eq(t, app.shop.said, "true", "a click")
    act(app, box, .Changed)
    testing.expect_eq(t, app.shop.said, "true false", "a checkbox's state")
    _ = ui.set_text(&app.ui, input, "typed")
    act(app, input, .Submitted)
    testing.expect_eq(t, app.shop.said, "true false typed", "a text input's text")
    act(app, s, .Closed)
    testing.expect_eq(t, app.shop.said, "true false typed true", "a surface's closing")
    // Kept in its token, though it came before the await
    ui.free_text(app.shop.said)
    app.shop.said = ""
    _ = run(
        t,
        app,
        "local clicked = ui.on('s/ok') coroutine.yield() coroutine.yield() shop.say{text = tostring(await(clicked))}"
    )
    scripts.update(its(app), 0)
    act(app, ok)
    testing.expect_eq(t, app.shop.said, "", "not asked for yet")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "true", "and there when it is")
    // One whose action removes its node
    _ = run(t, app, "await(ui.on('s/ok')) shop.say{text = 'gone'}")
    scripts.update(its(app), 0)
    _ = ui.register(&app.actions, "test.remove", remove_node)
    _ = ui.bind(&app.ui, ok, .Clicked, "test.remove", Nothing.{})
    act(app, ok)
    testing.expect_eq(t, app.shop.said, "true gone", "though its node's gone")
    testing.expect_eq(t, ui.find(&app.ui, "s/ok").count, 0, "which it is")
    return .Ok
}

remove_node :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    _ = ui.remove(call.ui or_return null, call.event.node)
    return null
}

conditions_are_waited_for #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = run(t, app,
        \\shop.say{text = tostring(await(ui.becomes("s/box", "checked")))}
        \\shop.say{text = tostring(await(ui.becomes("s", "present", 1)))}
        \\shop.say{text = tostring(await(ui.becomes("s", "absent", 1)))}
    )
    scripts.update(its(app), 100)
    testing.expect_eq(t, app.shop.said, "", "for as long as it takes")
    s :: add_surface(app, "s")
    box :: add_node(app, s, "box", .Checkbox)
    scripts.update(its(app), 100)
    testing.expect_eq(t, app.shop.said, "", "still not")
    _ = ui.set_checked(&app.ui, box, true)
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "true", "now")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "true true", "one that holds already")
    scripts.update(its(app), 0.5)
    testing.expect_eq(t, app.shop.said, "true true", "not given up yet")
    scripts.update(its(app), 0.5)
    testing.expect_eq(t, app.shop.said, "true true false", "given up")
    return .Ok
}

surfaces_are_asked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    s :: add_surface(app, "s")
    out :: add_node(app, s, "out", .Button)
    ask :: add_surface(app, "ask")
    row :: add_node(app, ask, "row", .Box)
    yes :: add_node(app, row, "yes", .Button)
    box :: add_node(app, row, "box", .Checkbox)
    _ = ui.set_hidden(&app.ui, ask, true)
    text :: "shop.say{text = tostring(await(ui.ask('ask')))}"
    asking :: run(t, app, text)
    scripts.update(its(app), 0)
    hidden :: fn(app : ptr[mut App], node : ui.Handle) -> bool {
        return ui.node_at(&app.ui, node.index).hidden
    }
    testing.expect(t, !hidden(app, ask), "it's shown")
    act(app, out)
    act(app, box, .Clicked)
    testing.expect_eq(t, app.shop.said, "", "only a button in it answers")
    act(app, yes)
    testing.expect_eq(t, app.shop.said, "yes", "with its id")
    testing.expect(t, hidden(app, ask) && !scripts.is_running(its(app), asking), "and it's hidden")
    // Closed without an answer
    _ = run(t, app, text)
    scripts.update(its(app), 0)
    _ = ui.set_hidden(&app.ui, ask, true)
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "yes nil", "nil once it's hidden")
    // Whoever asked is stopped
    stopped :: run(t, app, text)
    scripts.update(its(app), 0)
    testing.expect(t, !hidden(app, ask), "asked again")
    scripts.stop(its(app), stopped)
    scripts.update(its(app), 0)
    testing.expect(t, hidden(app, ask), "hidden with who asked")
    // Two ask, and one is stopped
    first :: run(t, app, text)
    _ = run(t, app, text)
    scripts.update(its(app), 0)
    scripts.stop(its(app), first)
    scripts.update(its(app), 0)
    testing.expect(t, !hidden(app, ask), "another still asks")
    _ = ui.remove(&app.ui, ask)
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "yes nil nil", "nil once it's gone")
    return .Ok
}

tags_are_posted #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    testing.expect_eq(t, scripts.post(its(app), "turn", 1), 0, "nobody waits")
    for i in 0..<2 {
        _ = run(t, app, "local owner = await('turn') shop.say{text = owner.name}")
    }
    scripts.update(its(app), 0)
    listed : scripts.Listed[..]
    defer runtime.array_free(&listed)
    scripts.list(its(app), &listed)
    for &each in listed {
        testing.expect(t, each.state == .Waiting && strings.equal(each.tag, "turn"), "it's said to wait for it")
    }
    testing.expect_eq(t, listed.count, 2, "both are listed")
    testing.expect_eq(t, scripts.post(its(app), "turn", Owner.{name = "Bob"}), 2, "both get it")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "Bob Bob", "a struct")
    return .Ok
}

// ---- Starting, stopping and failing

entries_are_found #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\shop.say{text = "top"}
        \\function greet() shop.say{text = "greet"} coroutine.yield() shop.say{text = "more"} end
        \\::late::
        \\shop.say{text = "late"}
    _ = run(t, app, text, "main.lua#late")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "late", "a label skips what's before it")
    _ = run(t, app, text, "main.lua#greet")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "late top late greet", "a function's called once the file's run")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "late top late greet more", "and may wait")
    _ = run(t, app, text, "main.lua#nobody")
    scripts.update(its(app), 0)
    expect_problem(t, app, "main.lua has no label or function nobody")
    _ = run(t, app, "local x = 1 ::here:: shop.say{text = x}", "main.lua#here")
    scripts.update(its(app), 0)
    expect_problem(t, app, "jumps into the scope of")
    testing.expect(t, scripts.start(its(app), "other.lua") is_error, "there's no such source")
    testing.expect(t, !scripts.set_source(its(app), "main.lua", "x = = 1"), "it doesn't compile")
    expect_problem(t, app, "main.lua:1:")
    testing.expect(t, scripts.start(its(app), "main.lua") is_ok, "what was there stays")
    return .Ok
}

failures_are_reported #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    expect_fails(t, app, "\n\nerror('oops')", "main.lua:3: oops")
    testing.expect_eq(t, app.shop.ended.count, 2, "whoever watches is told")
    expect_fails(t, app, "local f = io.open", "global 'io'")
    // Stops what's open, wherever it was
    _ = run(t, app, "shop.say{text = 'a'} await('never')")
    again :: run(t, app, "shop.say{text = 'b'} await('never')")
    testing.expect_eq(t, scripts.stop_named(its(app), "main.lua"), 2, "both are to stop")
    testing.expect_eq(t, scripts.stop_named(its(app), "main.lua"), 0, "which they are already")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "", "before they ran at all")
    testing.expect(t, !scripts.is_running(its(app), again), "it's ended")
    scripts.stop(its(app), again)
    testing.expect_eq(t, scripts.stop_named(its(app), "main.lua"), 0, "none is left")
    // Its place is taken, and the old name finds nothing
    fresh :: run(t, app, "await('never')")
    testing.expect(t, fresh.index == 0 && fresh.generation > 1, "in the first place")
    testing.expect(t, !scripts.is_running(its(app), scripts.Script.{index = 0, generation = 1}), "which was another's")
    return .Ok
}

each_has_its_own_globals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = run(t, app, "x = 1 string.rep = nil coroutine.yield() shop.say{text = tostring(x) .. tostring(string.rep)}")
    scripts.update(its(app), 0)
    _ = run(t, app, "shop.say{text = tostring(x) .. string.rep('b', 2)}")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "1nil nilbb", "apart")
    return .Ok
}

budgets_are_kept #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin(scripts.Options.{budget = 10_000, busy = 2})
    defer finish(app)
    // Endless ones, more than may be busy in a frame, before one that isn't
    testing.expect(t, scripts.set_source(its(app), "endless.lua", "while true do end"), "it compiles")
    for i in 0..<3 {
        _ = scripts.start(its(app), "endless.lua")
    }
    _ = run(t, app, "shop.say{text = 'mine'}")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "", "too many are busy")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "mine", "but it has its turn")
    testing.expect_eq(t, scripts.stop_named(its(app), "endless.lua"), 3, "the rest go on")
    scripts.update(its(app), 0)
    expect_says(t, app, "shop.say{text = ' too'}", " too")
    return .Ok
}

memory_is_capped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin(scripts.Options.{budget = 1_000_000, memory_cap = 1024 * 1024})
    defer finish(app)
    hoarding :: run(t, app, "local t = {} while true do t[#t + 1] = string.rep('x', 1000) .. #t end")
    for i in 0..<100 {
        scripts.update(its(app), 0)
        if !scripts.is_running(its(app), hoarding) {
            break
        }
    }
    expect_problem(t, app, "not enough memory")
    expect_says(t, app, "shop.say{text = 'fine'}", "fine")
    return .Ok
}

too_little_memory_is_no_scripts #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: new(App)
    defer free(app)
    testing.expect(t, scripts.make(&app.ui, &app.shop, scripts.Options.{memory_cap = 1000}) is_none, "Lua doesn't fit")
    testing.expect(t, app.ui.watchers.count == 0, "and nothing's changed")
    return .Ok
}

double_it :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    app :: app_of(lua.lua_touserdata(L, lua.lua_upvalueindex(1)))
    lua.lua_pushnumber(L, cast[f64](app.shop.gold) * 2)
    return .Ok(1)
}

functions_are_added #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    functions :: lua.luaL_Reg.[.{name = "double", func = double_it}]
    testing.expect(t, scripts.add_functions(its(app), "bank", functions, app), "added")
    testing.expect(t, scripts.add_functions(its(app), "ui", functions, app), "to one there is")
    expect_says(t, app, "shop.say{text = bank.double() + ui.double() + ui.count('x') .. ''}", "40.0")
    return .Ok
}

// ---- Markup

markups_scripts_run #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    made :: app.markup or_return .Error(.Failed)
    said :: fn(app : ptr[mut App]) -> string {
        return app.shop.said
    }
    // Loaded before its source is there, as files may be
    text :: "surface s { for tool in=tools key=\"tool.id\" { row id=row script=\"row.lua#main\" { button x id=go } } }"
    testing.expect(t, markup.load(made, text), "it loads")
    expect_problem(t, app, "there's no source for the script row.lua#main")
    row ::
        \\function main()
        \\    while true do
        \\        await(ui.on(self .. "/go." .. "x"))
        \\    end
        \\end
        \\shop.say{text = self .. ui.count(self .. "/go")}
    testing.expect(t, scripts.set_source(its(app), "row.lua", row), "its source comes")
    scripts.update(its(app), 0)
    testing.expect_eq(t, said(app), "s/row.hammer1 s/row.saw1", "each starts, with its node")
    // Loaded again as it was, and with something else changed
    testing.expect(t, markup.load(made, text), "again")
    scripts.update(its(app), 0)
    testing.expect_eq(t, said(app), "s/row.hammer1 s/row.saw1", "they go on")
    testing.expect_eq(t, app.shop.ended.count, 0, "none ended")
    // A node goes, and with it its script
    runtime.array_remove(&app.shop.tools, 0)
    markup.refresh(made)
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.ended.count, 1, "the one of the node that's gone")
    // The source changes
    testing.expect(t, scripts.set_source(its(app), "row.lua", "function main() shop.say{text = 'new'} end"), "changed")
    scripts.update(its(app), 0)
    testing.expect_eq(t, said(app), "s/row.hammer1 s/row.saw1 new", "it starts again")
    testing.expect_eq(t, app.shop.ended.count, 3, "the old one ended, and then the new")
    testing.expect(t, markup.load(made, text), "loaded again")
    scripts.update(its(app), 0)
    testing.expect_eq(t, said(app), "s/row.hammer1 s/row.saw1 new", "one that ended by itself isn't started again")
    // The markup gives it another, and then none
    testing.expect(t, scripts.set_source(its(app), "b.lua", "shop.say{text = 'b'} await('never')"), "another")
    other :: "surface s { for tool in=tools key=\"tool.id\" { row id=row script=\"b.lua\" { button x id=go } } }"
    testing.expect(t, markup.load(made, other), "another script")
    scripts.update(its(app), 0)
    testing.expect_eq(t, said(app), "s/row.hammer1 s/row.saw1 new b", "it's started")
    none :: "surface s { for tool in=tools key=\"tool.id\" { row id=row { button x id=go } } }"
    testing.expect(t, markup.load(made, none), "no script")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.ended.count, 4, "it's stopped")
    testing.expect_eq(t, its(app).node_scripts.count, 0, "and forgotten")
    // A program with none
    made.start_script = null
    testing.expect(t, !markup.load(made, text), "it runs no scripts")
    return .Ok
}

scripts_are_actions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    made :: app.markup or_return .Error(.Failed)
    testing.expect(t, scripts.register_actions(its(app), &app.actions) is_ok, "registered")
    testing.expect(t, scripts.set_source(its(app), "a.lua", "shop.say{text = 'a'} await('never')"), "a source")
    text :: "surface s { button x id=go on-click=\"script.start(name: 'a.lua')\"; button y id=stop on-click=\"script.stop(name: 'a.lua')\" }"
    testing.expect(t, markup.load(made, text), "it loads")
    act(app, ui.find(&app.ui, "s/go").node)
    testing.expect_eq(t, app.shop.said, "a", "a button starts it")
    expect_says(t, app, "script.start{name = 'a.lua'}", "")
    scripts.update(its(app), 0)
    testing.expect_eq(t, app.shop.said, "a", "a script starts it, for the next update")
    testing.expect_eq(t, app.shop.ended.count, 1, "both are running")
    act(app, ui.find(&app.ui, "s/stop").node)
    testing.expect_eq(t, app.shop.ended.count, 3, "and stopped")
    expect_fails(t, app, "script.start{name = 'z.lua'}", "no source for the script z.lua")
    return .Ok
}

/** Expect the one script to be stopped at a line of a source, or with line 0, no script stopped. */
expect_stopped :: fn(
    t : ptr[mut testing.T],
    app : ptr[mut App],
    source : string,
    line : u32,
    location := #caller_location
) {
    listed : scripts.Listed[..]
    defer runtime.array_free(&listed)
    scripts.list(its(app), &listed)
    at : u32 = 0
    for &each in listed {
        testing.expect_eq(t, each.state == .Stopped, each.line != 0, "stopped if it has a line", location)
        if each.line != 0 {
            at = each.line
            testing.expect_eq(t, each.source, source, "its source", location)
        }
    }
    testing.expect_eq(t, at, line, "the line it's stopped at", location)
}

scripts_stop_at_breakpoints #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    made :: its(app)
    testing.expect(
        t,
        scripts.set_source(
            made,
            "main.lua",
            "function greet()\nlocal who = 'Ada'\nshop.say{text = who}\nshop.say{text = 'bye'}\nend"
        ),
        "it compiles"
    )
    scripts.set_breakpoint(made, "main.lua", 3, true)
    scripts.set_breakpoint(made, "main.lua", 3, true)
    testing.expect_eq(t, made.breakpoints.count, 1, "one a line")
    script :: scripts.start(made, "main.lua#greet") or_else scripts.Script.{}
    other :: scripts.start(made, "main.lua") or_else scripts.Script.{}
    scripts.update(made, 0)
    expect_stopped(t, app, "main.lua", 3)
    testing.expect_eq(t, app.shop.said, "", "the line hasn't run")
    testing.expect(t, scripts.is_running(made, script), "it's still running")
    testing.expect(t, !scripts.is_running(made, other), "the others go on")
    scripts.update(made, 0)
    scripts.update(made, 0)
    expect_stopped(t, app, "main.lua", 3)
    locals : lua_host.LocalVariable[..]
    scripts.locals_of(made, script, &locals)
    testing.expect_eq(t, locals.count, 1, "it has a local")
    for each in locals {
        testing.expect_eq(t, each.name, "who", "its name")
        testing.expect_eq(t, each.value, "\"Ada\"", "its value")
    }
    lua_host.free_locals(&locals)
    scripts.resume(made, script, true)
    expect_stopped(t, app, "", 0)
    scripts.update(made, 0)
    expect_stopped(t, app, "main.lua", 4)
    testing.expect_eq(t, app.shop.said, "Ada", "a step ran a line")
    scripts.resume(made, script)
    scripts.update(made, 0)
    testing.expect(t, !scripts.is_running(made, script), "it went on to its end")
    testing.expect_eq(t, app.shop.said, "Ada bye", "saying the rest")
    scripts.resume(made, script)
    // Stopped by the program while it's stopped at a line, and with no breakpoint
    again :: scripts.start(made, "main.lua#greet") or_else scripts.Script.{}
    scripts.update(made, 0)
    expect_stopped(t, app, "main.lua", 3)
    scripts.stop(made, again)
    scripts.update(made, 0)
    testing.expect(t, !scripts.is_running(made, again), "one that's stopped at a line can be ended")
    scripts.set_breakpoint(made, "main.lua", 3, false)
    testing.expect(t, !scripts.has_breakpoint(made, "main.lua", 3), "it's gone")
    _ = scripts.start(made, "main.lua#greet")
    scripts.update(made, 0)
    expect_stopped(t, app, "", 0)
    testing.expect_eq(t, made.problems.count, 0, "nothing went wrong")
    return .Ok
}

running_scripts_are_listed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    s :: add_surface(app, "s")
    _ = run(t, app, "await(ui.on('s/ok', 'submitted'))")
    scripts.update(its(app), 0)
    _ = run(t, app, "while true do coroutine.yield() end")
    scripts.update(its(app), 0)
    scripts.update(its(app), 2)
    match scripts.start(its(app), "main.lua", s) {
        case Ok(script) => {}
        case Error => testing.fail(t, "it starts")
    }
    listed : scripts.Listed[..]
    defer runtime.array_free(&listed)
    scripts.list(its(app), &listed)
    if !testing.expect_eq(t, listed.count, 3, "all three") || listed.count < 3 {
        return .Error(.Failed)
    }
    waiting :: listed[0]
    going :: listed[1]
    starting :: listed[2]
    testing.expect(t, waiting.state == .Waiting && waiting.age == 2, "one that waits")
    match waiting.wait {
        case Some(wait) => {
            testing.expect_eq(t, wait.selector, "s/ok", "for a node")
            testing.expect(t, wait.kind == .Event && wait.event == .Submitted, "for an event")
        }
        case None => testing.fail(t, "what it waits for is known")
    }
    testing.expect(t, going.state == .Ready && going.wait is_none, "one that has more to do")
    testing.expect(
        t,
        starting.state == .Starting && starting.node.index == s.index,
        "one that hasn't started, of a node"
    )
    return .Ok
}

// ---- Driven through ImGui

gui :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: driver.get_vars[App](ctx)
    match app.markup {
        case Some(made) => markup.refresh(made)
        case None => {}
    }
    ui.frame(&app.ui, ctx.ui_context)
    match bindings.bindings_of(&app.ui) {
        case Some(keys) => bindings.update(keys, ctx.ui_context)
        case None => {}
    }
    match app.inspector {
        case Some(made) => inspecting.frame(made, ctx.ui_context)
        case None => {}
    }
    match app.scripts {
        case Some(made) => scripts.update(made, ctx.frame_delta_time)
        case None => {}
    }
    return .Ok
}

/** Run a test over a shop, in a driver context of its own. */
drive :: fn(t : ptr[mut testing.T], test : driver.ImGuiTestFunc) -> testing.Outcome {
    return driver.run_test_with_vars(
        t,
        driver.ImGuiTest.{category = "ui_retained", name = "scripts", gui_func = gui, test_func = test},
        App.{},
        free_app
    )
}

SHOP ::
    \\surface shop width=300 {
    \\    label "Gold: {gold}" id=gold
    \\    for tool in=tools key="tool.id" {
    \\        button "{tool.id}" id=buy on-click="shop.buy(id: tool.id)"
    \\    }
    \\    label "" id=said script="shop.lua#greeter"
    \\    text-input "" id=name
    \\    checkbox Loud id=loud
    \\    button Quit id=quit on-click="script.start(name: 'shop.lua#quit')"
    \\}
    \\surface confirm layer=front visible=#false {
    \\    label "Sure?"
    \\    button Yes id=yes
    \\    button No id=no
    \\}

SHOP_SCRIPT ::
    \\function greeter()
    \\    while true do
    \\        local name = await(ui.on("shop/name", "submitted"))
    \\        for i = 1, ui.is("shop/loud", "checked") and 2 or 1 do
    \\            ui.set_text(self, ui.text(self) .. "Hello " .. name .. "!")
    \\            await(ui.after(0.2))
    \\        end
    \\    end
    \\end
    \\function quit()
    \\    if await(ui.ask("confirm")) == "yes" then
    \\        shop.say{text = "bye"}
    \\    end
    \\end

SHOP_TEST ::
    \\function buys()
    \\    test.click("shop//buy.saw")
    \\    test.wait_text("shop/gold", "Gold: 9")
    \\    test.expect_eq(data.gold, 9, "it cost one")
    \\    test.expect(ui.count("shop/confirm") == 0, "nothing's asked")
    \\end
    \\function greets()
    \\    test.click("shop/loud")
    \\    test.type_into("shop/name", "Bo")
    \\    test.press("Enter")
    \\    test.wait_text("shop/said", "Hello Bo!Hello Bo!")
    \\    test.hover("shop/quit")
    \\end
    \\function quits()
    \\    test.click("shop/quit")
    \\    test.click("confirm/no")
    \\    test.wait("confirm", "hidden")
    \\    test.click("shop/quit")
    \\    test.click("confirm/yes")
    \\    test.wait("confirm", "hidden")
    \\    test.wait_count("shop//*", 7)
    \\end

/** The driven app, started, with the shop's markup and scripts, and test. */
begin_driven :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: driver.get_vars[App](ctx)
    t :: &ctx.t
    start_app(app, ctx.vars)
    _ = scripts.register_actions(its(app), &app.actions)
    app.tests = lua_tests.make(its(app))
    testing.expect(t, scripts.set_source(its(app), "shop.lua", SHOP_SCRIPT), "the scripts compile")
    testing.expect(t, scripts.set_source(its(app), "test.lua", SHOP_TEST), "the tests compile")
    match app.markup {
        case Some(made) => {
            testing.expect(t, markup.load(made, SHOP), "the markup loads")
            markup.log_issues(made)
        }
        case None => {}
    }
    return app
}

driven_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx)
    t :: &ctx.t
    tests :: app.tests or_return .Error(.Failed)
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    lua_tests.run(&steps, tests, "test.lua#buys")?
    lua_tests.run(&steps, tests, "test.lua#greets")?
    lua_tests.run(&steps, tests, "test.lua#quits")?
    testing.expect_eq(t, app.shop.said, "bye", "only yes quits")
    testing.expect_eq(t, its(app).problems.count, 0, "nothing's wrong")
    return .Ok
}

scripts_drive_a_ui #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, driven_test)
}

/** A script that's to fail as a test, and what's to be said of it. */
Fails :: struct {
    text : string,
    /** How many failures it records. */
    count : usize,
    /** In one of its notes. */
    said : string,
}

failing_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx)
    t :: &ctx.t
    tests :: app.tests or_return .Error(.Failed)
    steps := auto.Steps.{ctx = ctx, ui = &app.ui, patience = 0.2}
    for each in Fails.[
        Fails.{text = "\n\ntest.click('shop/nothing')", count = 1, said = "asked for at fails.lua:3"},
        Fails.{text = "\ntest.expect(1 > 2, 'less')", count = 1, said = "fails.lua:2: less"},
        Fails.{text = "test.expect(nil, 'a') test.expect_eq(1, 2, 'b')", count = 2, said = "b: expected 2, got 1"},
        Fails.{text = "test.expect(false, 'a') test.wait('shop/loud', 'checked')", count = 2, said = "fails.lua:1: a"},
        Fails.{text = "error('oh no')", count = 1, said = "fails.lua:1: oh no"},
        Fails.{text = "test.press('Entre')", count = 1, said = "there's no key Entre"},
        Fails.{text = "test.wait('shop', 'shut')", count = 1, said = "invalid option 'shut'"},
        Fails.{text = "await('never')", count = 1, said = "for something other than a step"},
        Fails.{text = "test.wait_text('shop/loud', 'x')", count = 1, said = "fails.lua:1"},
        Fails.{text = "test.wait_count('shop', 2)", count = 1, said = "fails.lua:1"}
    ] {
        testing.expect(t, scripts.set_source(its(app), "fails.lua", each.text), each.text)
        failures :: t.failure_count
        notes :: t.note_count
        failed :: lua_tests.run(&steps, tests, "fails.lua") is_error
        recorded :: t.failure_count - failures
        said := false
        for &note, i in t.notes {
            if i >= notes && i < t.note_count {
                said |= strings.find(testing.text_of(note), each.said) is_some
            }
        }
        // Those were to be, so they're taken back
        t.failure_count = failures
        t.note_count = notes
        testing.expect(t, failed, each.text)
        testing.expect_eq(t, recorded, each.count, each.text)
        testing.expect(t, said, each.said)
    }
    // One that notes something passes; and there's nothing left of any
    testing.expect(
        t,
        scripts.set_source(its(app), "fine.lua", "test.note('fine') test.hover('shop/quit')"),
        "it compiles"
    )
    lua_tests.run(&steps, tests, "fine.lua")?
    testing.expect(t, tests.requests.count == 0 && its(app).ended_user == ctx.vars, "all put back")
    failures :: t.failure_count
    testing.expect(t, lua_tests.run(&steps, tests, "none.lua") is_error, "there's no such source")
    t.failure_count = failures
    return .Ok
}

failing_scripts_fail #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, failing_test)
}

/** An allocator passing on to another, counting the bytes had. */
Counting :: struct {
    under : runtime.Allocator,
    held : i64,
}

counted : runtime.AllocatorFn : fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counting :: cast[ptr[mut Counting]](allocator_data)
    memory, error :: counting.under.function(counting.under.data, size, alignment, old_memory, old_size, location)
    if error is_none {
        counting.held += cast[i64](size)
        if old_memory != null {
            counting.held -= cast[i64](old_size)
        }
    }
    return memory, error
}

nothing_is_leaked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counting :: new(Counting)
    defer free(counting)
    counting.under = context.allocator
    push_context watched (allocator = runtime.Allocator.{function = counted, data = counting}) {
        app :: begin()
        s :: add_surface(app, "s")
        _ = add_node(app, s, "yes", .Button)
        node :: add_node(app, s, "row", .Box)
        before : i64 = 0
        for round in 0..<20 {
            for text in string.[
                "shop.buy{id = 'saw', mood = 'Calm'} local r = shop.receipt{count = 2} shop.say{text = r.by}",
                "shop.buy{id = 'saw', count = 'x'}", "shop.buy{count = 10, id = 'saw'}", "error('oh')",
                "ui.after(5) ui.on('s/yes') await(ui.on('s/yes', 'changed'))", "await(ui.ask('s'))",
                "for _, tool in pairs(data.tools) do coroutine.yield(tool.id) end", "x = = 1", "await('never')",
                "await(ui.becomes('s/yes', 'checked', 0))"
            ] {
                _ = scripts.set_source(its(app), "main.lua", text)
                _ = scripts.start(its(app), "main.lua")
                _ = scripts.start(its(app), "main.lua#nobody")
                scripts.start_for_node(its(app), node, if round % 2 == 0 { "main.lua" } else { "other.lua" })
                scripts.update(its(app), 0.1)
                scripts.update(its(app), 0.1)
                _ = scripts.post(its(app), "never", Owner.{name = "Bob"})
                scripts.update(its(app), 0.1)
                _ = scripts.stop_named(its(app), "main.lua")
                _ = scripts.stop_named(its(app), "main.lua#nobody")
                scripts.update(its(app), 0.1)
            }
            scripts.clear_problems(its(app))
            free_texts(&app.shop.bought)
            free_texts(&app.shop.ended)
            testing.expect(t, lua_host.collect_garbage(scripts.vm_in(its(app))) is_ok, "collected")
            if round == 9 {
                before = counting.held
            }
        }
        testing.expect(t, counting.held <= before + 4096, "rounds of it keep no more memory")
        testing.note(t, "held % after half, % at the end", before, counting.held)
        testing.expect_eq(t, its(app).waits.count, 0, "nor waits")
        _ = scripts.start(its(app), "main.lua")
        finish(app)
    }
    testing.expect_eq(t, counting.held, 0, "everything's freed")
    return .Ok
}
