/**
 * vendor:ui_retained/markup's tests, run with hemera --test here. Those that need no input work the nodes alone, with
 * no ImGui; those that do are driven as a user would (vendor:ui_retained/automation).
 */
package ui_retained_markup_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import tiers from "std:tiers"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

/** The package's tier: Allocating, as what it tests is. */
PACKAGE_TIER :: tiers.Tier.Allocating

// ---- A program: a shop

Mood :: enum {
    Calm,
    Busy,
}

Maker :: struct {
    name : string,
    stars : u8,
}

Tool :: struct {
    id    : string,
    name  : string,
    price : f32,
    maker : ptr[Maker]?,
}

Base :: struct {
    /** Reached as Shop's own. */
    version : i32 = 3,
}

Shop :: struct {
    using base : Base,
    gold   : i32    = 10,
    title  : string = "Shop",
    mood   : Mood   = .Busy,
    tools  : Tool[..],
    chosen : u32?,
    grid   : i32[3][2],
    levels : u8[],
    ratio  : f64    = 0.5,
    /** Which no f32 is. */
    tenth    : f32    = 0.1,
    least    : i64    = -9223372036854775808,
    big      : u64    = 0xffff_ffff_ffff_ffff,
    small    : i8     = -5,
    chips    : u128   = cast[u128](12345678901234567890) * 10000000000 + 1234567890,
    most     : u128   = ~cast[u128](0),
    debt     : i128   = 0 - (cast[i128](10000000000) * 10000000000 - 1),
    open     : bool,
    music    : bool,
    name     : string = "Ada",
    raw      : cstring?,
    progress : f32    = 25,
    /** What actions did. */
    bought      : string[..],
    said        : string,
    chosen_mood : Mood,
    level       : u8,
    rate        : f64,
    maybe       : i32?,
    runs        : i32,
}

App :: struct {
    ui      : ui.Ui,
    actions : ui.Actions,
    shop    : Shop,
    markup  : ptr[mut markup.Markup]?,
    maker   : Maker = .{name = "Vulcan", stars = 5},
}

LEVELS : u8[] : u8.[7, 8]

Buy :: struct {
    id : string,
    count : i32 = 1,
}

Set :: struct {
    mood  : Mood,
    level : u8     = 1,
    rate  : f64    = 1.5,
    maybe : i32?,
    on    : bool,
    text  : string = "none",
}

Nothing :: struct {}

app_of :: fn(data : rawptr) -> ptr[mut App] {
    return cast[ptr[mut App]](data)
}

buy_run :: fn(call : ptr[mut ui.Call], params : ptr[Buy]) -> ui.ActionError? {
    shop :: &app_of(call.app).shop
    shop.gold -= params.count
    runtime.array_add(&shop.bought, ui.copy_text(params.id))
    return null
}

/** Takes the first tool out, wherever it's from. */
sell_run :: fn(call : ptr[mut ui.Call], params : ptr[Buy]) -> ui.ActionError? {
    shop :: &app_of(call.app).shop
    runtime.array_add(&shop.bought, ui.copy_text(params.id))
    if shop.tools.count > 0 {
        runtime.array_remove(&shop.tools, 0)
    }
    return null
}

set_run :: fn(call : ptr[mut ui.Call], params : ptr[Set]) -> ui.ActionError? {
    shop :: &app_of(call.app).shop
    shop.runs += 1
    shop.chosen_mood = params.mood
    shop.level = params.level
    shop.rate = params.rate
    shop.maybe = params.maybe
    shop.music = params.on
    ui.free_text(shop.said)
    shop.said = ui.copy_text(params.text)
    return null
}

open_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    app_of(call.app).shop.open = !app_of(call.app).shop.open
    return null
}

/** Empties the input it's from, then keeps what it was given. */
clear_run :: fn(call : ptr[mut ui.Call], params : ptr[Set]) -> ui.ActionError? {
    app :: app_of(call.app)
    _ = ui.set_text(&app.ui, call.event.node, "-----")
    ui.free_text(app.shop.said)
    app.shop.said = ui.copy_text(params.text)
    return null
}

/** Loads other markup, from an event of the markup it replaces. */
reload_run :: fn(call : ptr[mut ui.Call], params : ptr[Set]) -> ui.ActionError? {
    app :: app_of(call.app)
    m :: app.markup or_return ui.action_error("no markup")
    if !markup.load(m, "surface shop { label \"Loaded\" }") {
        return ui.action_error("not loaded")
    }
    // Good for the call, though the markup it's from is gone
    ui.free_text(app.shop.said)
    app.shop.said = ui.copy_text(params.text)
    return null
}

view_run :: fn(g : ptr[mut imgui.ImGuiContext], u : ptr[mut ui.Ui], node : ui.Handle, user : rawptr) {
    app_of(user).shop.runs += 1
}

add_tool :: fn(app : ptr[mut App], id #escaping : string, name #escaping : string, price : f32) {
    runtime.array_add(&app.shop.tools, Tool.{id = id, name = name, price = price})
}

/** Fill in an App that stays where it is, with a hammer and a saw. */
start :: fn(app : ptr[mut App], data #escaping : rawptr) -> ptr[mut markup.Markup] {
    kept :: app_of(data)
    app.actions.app = data
    app.ui = ui.make(&kept.actions)
    _ = ui.register(&app.actions, "shop.buy", buy_run)
    _ = ui.register(&app.actions, "shop.sell", sell_run)
    _ = ui.register(&app.actions, "shop.set", set_run)
    _ = ui.register(&app.actions, "shop.open", open_run)
    _ = ui.register(&app.actions, "shop.reload", reload_run)
    _ = ui.register(&app.actions, "shop.clear", clear_run)
    app.shop.levels = LEVELS
    cells : i32 = 0
    for &row in app.shop.grid {
        for &cell in row^ {
            cells += 1
            cell^ = cells
        }
    }
    add_tool(app, "hammer", "Hammer", 2.5)
    add_tool(app, "saw", "Saw", 4)
    made :: markup.make(&kept.ui, &kept.shop, "test.kdl")
    app.markup = made
    markup.register_view(made, "plot", view_run, data)
    return made
}

free_app :: fn(app : ptr[mut App]) {
    match app.markup {
        case Some(made) => markup.free_markup(made)
        case None => {}
    }
    ui.free_ui(&app.ui)
    ui.free_actions(&app.actions)
    for text in app.shop.bought {
        ui.free_text(text)
    }
    runtime.array_free(&app.shop.bought)
    runtime.array_free(&app.shop.tools)
    ui.free_text(app.shop.said)
}

/** An app of its own, for a test with no ImGui; end it with finish. */
begin :: fn() -> ptr[mut App] {
    app :: new(App)
    _ = start(app, app)
    return app
}

finish :: fn(app : ptr[mut App]) {
    free_app(app)
    free(app)
}

/** Its markup. */
its :: fn(app : ptr[mut App]) -> ptr[mut markup.Markup] {
    match app.markup {
        case Some(made) => return made
        case None => return start(app, app.actions.app)
    }
}

/** Load a text that's to be right, and say what isn't. */
load :: fn(t : ptr[mut testing.T], app : ptr[mut App], text : string, location := #caller_location) -> bool {
    loaded :: markup.load(its(app), text)
    for &issue in its(app).issues {
        testing.note(t, "%:%: %", issue.line, issue.column, issue.message)
    }
    return testing.expect(t, loaded, "the markup's loaded", location)
}

/** A node's text, by its selector; "?" for none or several. */
text_at :: fn(app : ptr[mut App], selector : string) -> string {
    found :: ui.find(&app.ui, selector)
    return if found.count == 1 { ui.text_of(&app.ui, found.node) } else { "?" }
}

/** Whether a problem with this in it was reported. */
was_said :: fn(m : ptr[markup.Markup], part : string) -> bool {
    for each in m.problems {
        if strings.find(each, part) is_some {
            return true
        }
    }
    return false
}

/** The one node a selector finds; a scratch one for none. */
node_of :: fn(app : ptr[mut App], selector : string) -> ptr[ui.Node] {
    return ui.node_at(&app.ui, ui.index_of(&app.ui, ui.find(&app.ui, selector).node))
}

/** The ids of what's in a node, in order, a space after each. */
ids_in :: fn(app : ptr[mut App], selector : string, into : ptr[mut u8[..]]) -> string {
    runtime.array_reset(into)
    child := node_of(app, selector).first
    loop {
        if child == ui.NO_NODE {
            break
        }
        for byte in string_bytes(ui.node_at(&app.ui, child).id) {
            runtime.array_add(into, byte)
        }
        runtime.array_add(into, ' ')
        child = ui.node_at(&app.ui, child).next
    }
    return string_of_bytes(into^)
}

// ---- Expressions

/** Text with an expression in it, and what it's shown as. */
Shown :: struct {
    text : string,
    shown : string,
}

expressions_work_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    if app.shop.tools.count > 0 {
        app.shop.tools[0].maker = &app.maker
    }
    cases :: Shown.[
        Shown.{text = "{1 + 2 * 3}", shown = "7"},
        Shown.{text = "{(1 + 2) * 3}", shown = "9"},
        Shown.{text = "{10 - 3 - 2}", shown = "5"},
        Shown.{text = "{7 / 2} {7 % 4} {-7 / 2}", shown = "3 3 -3"},
        Shown.{text = "{7.0 / 2}", shown = "3.5"},
        Shown.{text = "[{1 / 0}] [{1 % 0}]", shown = "[] []"},
        Shown.{text = "{least / -1} {least % -1}", shown = "9223372036854775808 0"},
        Shown.{text = "{big} {small} {-small}", shown = "18446744073709551615 -5 5"},
        // A u128 is shown, compared and worked with whole, to an i128's largest, which it reads as past it
        Shown.{text = "{chips} {chips:.2}", shown = "123456789012345678901234567890 123456789012345678901234567890.00"},
        Shown.{
            text = "{chips > 123456789012345678901234567889} {chips == big} {big < chips}",
            shown = "true false true",
        },
        Shown.{text = "{chips / 1000 % 1000} {chips / 10000000000000000000000000000.0}", shown = "567 12.345679"},
        Shown.{text = "{most} {debt}", shown = "170141183460469231731687303715884105727 -99999999999999999999"},
        Shown.{text = "{gold > 5 ? 'rich' : 'poor'}", shown = "rich"},
        Shown.{text = "{gold > 50 ? 'rich' : gold > 5 ? 'fine' : 'poor'}", shown = "fine"},
        Shown.{text = "{true || false && false}", shown = "true"},
        Shown.{text = "{!true || !false}", shown = "true"},
        Shown.{text = "{gold >= 10} {gold > 10} {gold <= 10} {gold < 10}", shown = "true false true false"},
        Shown.{text = "{gold == 10} {gold != 10} {gold == 10.0}", shown = "true false true"},
        Shown.{text = "{ratio < 1} {1 > ratio} {ratio * 3}", shown = "true true 1.5"},
        // An f32 and what's written the same are equal, and shown as short as an f32
        Shown.{text = "{tools[0].price == 2.5} {tools[0].price * 0.1}", shown = "true 0.25"},
        Shown.{text = "{tenth} {tenth == 0.1} {tenth < 0.1} {tenth * 3}", shown = "0.1 true false 0.3"},
        Shown.{text = "{gold / -1} {gold % -1}", shown = "-10 0"},
        Shown.{text = "{progress / 100 == 0.25}", shown = "true"},
        Shown.{text = "{tools[0].price:.2} {gold:.1} {gold:.0} {ratio:.0}", shown = "2.50 10.0 10 0"},
        Shown.{text = "{title} {title.count} {'it\\'s' }", shown = "Shop 4 it's"},
        Shown.{text = "{mood} {mood == 'Busy'} {mood == 'Calm'}", shown = "Busy true false"},
        Shown.{text = "{tools.count} {tools[1].name} [{tools[2].name}] [{tools[-1].name}]", shown = "2 Saw [] []"},
        Shown.{text = "{tools[0].maker.name} {tools[0].maker.stars}", shown = "Vulcan 5"},
        Shown.{
            text = "[{tools[1].maker.name}] {tools[1].maker == null} {tools[0].maker == null}",
            shown = "[] true false",
        },
        Shown.{
            text = "[{chosen}] {chosen == null} {chosen ?? 4} {chosen < 3} {!(chosen > 1)}",
            shown = "[] true 4 false true",
        },
        Shown.{text = "{grid[1][0]} {grid[2][1]} [{grid[0][2]}] {grid.count} {grid[1].count}", shown = "3 6 [] 3 2"},
        Shown.{text = "{levels[1]} {levels.count} {version}", shown = "8 2 3"},
        Shown.{text = "{{{gold}}}", shown = "{10}"},
        Shown.{text = "no values", shown = "no values"},
        Shown.{text = "", shown = ""},
        Shown.{text = "Zażółć {title}", shown = "Zażółć Shop"}
    ]
    for each in cases {
        line :: strings.format("surface s { label #\"%\"# id=l }", each.text) or_else ""
        defer runtime.free_array(string_bytes(line))
        if !load(t, app, line) {
            testing.note(t, "it was %", each.text)
            continue
        }
        testing.expect_eq(t, text_at(app, "s/l"), each.shown, each.text)
    }
    app.shop.chosen = 2
    if load(t, app, "surface s { label \"{chosen} {chosen < 3} {chosen ?? 4}\" id=l }") {
        testing.expect_eq(t, text_at(app, "s/l"), "2 true 2", "an optional that isn't null")
    }
    return .Ok
}

// ---- What's wrong is said

/** Markup, and part of what's to be said of it. */
Wrong :: struct {
    text : string,
    /** The line it's to be on. */
    line : usize,
    said : string,
}

mistakes_are_reported #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    if !load(t, app, "surface kept { label \"{gold}\" id=l }") {
        return .Error(.Failed)
    }
    kept :: ui.find(&app.ui, "kept/l").node
    cases :: Wrong.[
        Wrong.{text = "surface s {", line = 1, said = ""},
        Wrong.{text = "surface s { row on-drop=\"shop.open\" }", line = 1, said = "on-drop needs drop"},
        Wrong.{text = "surface s { row drag-value=x }", line = 1, said = "drag-value needs drag"},
        Wrong.{text = "surface s { scroll drag=x }", line = 1, said = "scroll has no attribute drag"},
        Wrong.{text = "label \"x\"", line = 1, said = "label isn't in a surface"},
        Wrong.{text = "surface {}", line = 1, said = "a surface needs an id"},
        Wrong.{text = "surface \"a b\"", line = 1, said = "an id has only"},
        Wrong.{text = "surface s {\n  lable x\n}", line = 2, said = "there's no element or template called lable"},
        Wrong.{text = "surface s {\n  label x colour=red\n}", line = 2, said = "label has no attribute colour"},
        Wrong.{
            text = "surface s {\n  label x on-click=\"shop.open\"\n}",
            line = 2,
            said = "label has no attribute on-click",
        },
        Wrong.{text = "surface s {\n  label \"{gld}\"\n}", line = 2, said = "Shop has no field gld"},
        Wrong.{text = "surface s { label \"{tools[0].nme}\" }", line = 1, said = "Tool has no field nme"},
        Wrong.{text = "surface s { label \"{gold.x}\" }", line = 1, said = "a whole number has no x"},
        Wrong.{text = "surface s { label \"{raw}\" }", line = 1, said = "Shop.raw is of a type that can't be read"},
        Wrong.{text = "surface s { label \"{tools}\" }", line = 1, said = "a list can't be shown"},
        Wrong.{text = "surface s { label \"{gold\" }", line = 1, said = "there's no } to end the value"},
        Wrong.{text = "surface s { label \"gold}\" }", line = 1, said = "there's a } with no {"},
        Wrong.{text = "surface s { label \"{gold +}\" }", line = 1, said = "there's a } where a value should be"},
        Wrong.{text = "surface s { label \"{title:.2}\" }", line = 1, said = "only a number has decimals"},
        Wrong.{text = "surface s { label \"{gold:2}\" }", line = 1, said = "goes a point and one digit"},
        Wrong.{text = "surface s { label \"{mood == 'Bsy'}\" }", line = 1, said = "Mood has no member Bsy"},
        Wrong.{
            text = "surface s { label \"{gold == title}\" }",
            line = 1,
            said = "a whole number can't be equal to text",
        },
        Wrong.{
            text = "surface s { label \"{gold && true}\" }",
            line = 1,
            said = "&& should be true or false, not a whole number",
        },
        Wrong.{text = "surface s { label \"{title + 1}\" }", line = 1, said = "+ should be a number, not text"},
        Wrong.{text = "surface s { label \"{gold ? 1 : 2}\" }", line = 1, said = "before ? should be true or false"},
        Wrong.{
            text = "surface s { label \"{open ? 1 : 'a'}\" }",
            line = 1,
            said = "it's either a whole number or text",
        },
        Wrong.{
            text = "surface s { label \"{999999999999999999999999999999999999999}\" }",
            line = 1,
            said = "is too large",
        },
        Wrong.{text = "surface s { label x visible=gold }", line = 1, said = "visible: it should be true or false"},
        Wrong.{text = "surface s { label x visible=\"open open\" }", line = 1, said = "there's more after the value"},
        Wrong.{
            text = "surface s { button x on-click=\"shop.by\" }",
            line = 1,
            said = "there's no action called shop.by",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.buy(ids: 1)\" }",
            line = 1,
            said = "shop.buy has no parameter ids",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.buy(id: 1)\" }",
            line = 1,
            said = "shop.buy's id can't be a whole number",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.set(mood: 'Bsy')\" }",
            line = 1,
            said = "Mood has no member Bsy",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.buy(id: 'a', id: 'b')\" }",
            line = 1,
            said = "id is given twice",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.buy(id: 'a'\" }",
            line = 1,
            said = "there should be a , or )",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.buy('a')\" }",
            line = 1,
            said = "should be like name: value",
        },
        Wrong.{
            text = "surface s { button x on-click=\"shop.set(on: true)\"; label \"{event.text}\" }",
            line = 1,
            said = "Shop has no field event",
        },
        Wrong.{text = "surface s { label \"{event.text}\" }", line = 1, said = "Shop has no field event"},
        Wrong.{text = "surface s { label x width=wide }", line = 1, said = "it should be a number, fit, grow"},
        Wrong.{text = "surface s { label x width=-4 }", line = 1, said = "it should be a number, fit, grow"},
        Wrong.{text = "surface s { row gap=big }", line = 1, said = "it should be a number, not below 0"},
        Wrong.{text = "surface s { row align-x=left }", line = 1, said = "start, center or end, not left"},
        Wrong.{text = "surface s layer=top", line = 1, said = "background, normal or front, not top"},
        Wrong.{text = "surface s modal=yes", line = 1, said = "it should be #true or #false"},
        Wrong.{text = "surface s { view graph }", line = 1, said = "no view called graph"},
        Wrong.{text = "surface s { label x { label y } }", line = 1, said = "a label can't have anything in it"},
        Wrong.{text = "surface s { label x y }", line = 1, said = "only one value without a name"},
        Wrong.{
            text = "surface s {\n  label x id=a\n  label y id=a\n}",
            line = 3,
            said = "the id a is already that of line 2's",
        },
        Wrong.{text = "surface s\nsurface s", line = 2, said = "the id s is already"},
        Wrong.{text = "surface mine", line = 1, said = "there's already a surface mine, not from here"},
        Wrong.{text = "surface s { for tool }", line = 1, said = "for should be like"},
        Wrong.{
            text = "surface s { for tool in=gold { label x } }",
            line = 1,
            said = "it should be a list, not a whole number",
        },
        Wrong.{
            text = "surface s { for tool in=tools key=tool { label x } }",
            line = 1,
            said = "it should be text or a number",
        },
        Wrong.{
            text = "surface s { for tool in=tools { label x }; label \"{tool.id}\" }",
            line = 1,
            said = "no field tool",
        },
        Wrong.{text = "surface s { label @NOPE }", line = 1, said = "there's no text for @NOPE"},
        Wrong.{text = "surface s { label \"$x\" }", line = 1, said = "there's no template parameter x here"},
        Wrong.{text = "surface s { children }", line = 1, said = "children is only for templates"},
        Wrong.{text = "template button", line = 1, said = "can't be called button"},
        Wrong.{text = "template a\ntemplate a", line = 2, said = "there's already a template called a"},
        Wrong.{text = "template a x x", line = 1, said = "two parameters called x"},
        Wrong.{text = "template a x x=1", line = 1, said = "two parameters called x"},
        Wrong.{
            text = "template a { b }\ntemplate b { a }\nsurface s { a }",
            line = 2,
            said = "the template a uses itself",
        },
        Wrong.{text = "template a x { label $x }\nsurface s { a }", line = 2, said = "the template a needs x"},
        Wrong.{text = "template a x { label $x }\nsurface s { a 1 2 }", line = 2, said = "takes 1 parameters, not 2"},
        Wrong.{text = "template a x { label $x }\nsurface s { a 1 y=2 }", line = 2, said = "has no parameter y"},
        Wrong.{
            text = "template a x { label \"{$x}\" }\nsurface s { a gld }",
            line = 1,
            said = "(in the template a, used at line 2)",
        }
    ]
    _ = ui.add_surface(&app.ui, "mine")
    for each in cases {
        testing.expect(t, !markup.load(its(app), each.text), each.text)
        found := false
        for &issue in its(app).issues {
            if issue.line == each.line && strings.find(issue.message, each.said) is_some {
                found = true
            }
        }
        if !testing.expect(t, found, each.text) {
            for &issue in its(app).issues {
                testing.note(t, "%:%: %", issue.line, issue.column, issue.message)
            }
        }
    }
    // Each time, what was there still is, and still works
    app.shop.gold = 11
    markup.refresh(its(app))
    testing.expect_eq(t, ui.text_of(&app.ui, kept), "11", "markup that's wrong changes nothing")
    testing.expect_eq(t, ui.find(&app.ui, "//*").count, 3, "and leaves nothing")
    // Everything wrong at once
    _ = markup.load(its(app), "surface s {\n label \"{a}\"\n label \"{b}\"\n lable\n}")
    testing.expect_eq(t, its(app).issues.count, 3, "each mistake is reported")
    issues :: &its(app).issues
    if issues.count > 1 {
        testing.expect_eq(t, issues[1].column, 8, "at its column")
    }
    return .Ok
}

/** Deep and long markup is refused, rather than ending the program. */
too_much_is_refused #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text : u8[..]
    defer runtime.array_free(&text)
    put :: fn(into : ptr[mut u8[..]], what : string, times : usize = 1) {
        for each in cast[usize](0)..<times {
            for byte in string_bytes(what) {
                runtime.array_add(into, byte)
            }
        }
    }
    said :: fn(app : ptr[mut App], text : string, what : string) -> bool {
        if markup.load(its(app), text) {
            return false
        }
        for &issue in its(app).issues {
            if strings.find(issue.message, what) is_some {
                return true
            }
        }
        return false
    }
    put(&text, "surface s { label \"{")
    put(&text, "(", 5000)
    put(&text, "1}\" }")
    testing.expect(t, said(app, string_of_bytes(text), "nested too deeply"), "parentheses")
    runtime.array_reset(&text)
    put(&text, "surface s { label \"{")
    put(&text, "-", 5000)
    put(&text, "1}\" }")
    testing.expect(t, said(app, string_of_bytes(text), "nested too deeply"), "minuses")
    runtime.array_reset(&text)
    put(&text, "surface s { label \"{1")
    put(&text, "+1", 5000)
    put(&text, "}\" }")
    testing.expect(t, said(app, string_of_bytes(text), "too long"), "a sum")
    runtime.array_reset(&text)
    put(&text, "surface s { ")
    put(&text, "row { ", 70)
    put(&text, "}", 71)
    testing.expect(t, said(app, string_of_bytes(text), "more than 64 deep"), "rows")
    // Each template uses the one before ten times: a hundred million labels
    runtime.array_reset(&text)
    put(&text, "template t0 { label x }\n")
    for i in 1..=8 {
        line :: strings.format("template t% { ", i) or_else ""
        put(&text, line)
        runtime.free_array(string_bytes(line))
        inner :: strings.format("t%; ", i - 1) or_else ""
        put(&text, inner, 10)
        runtime.free_array(string_bytes(inner))
        put(&text, "}\n")
    }
    put(&text, "surface s { t8 }")
    testing.expect(t, said(app, string_of_bytes(text), "more than 10000 elements"), "templates")
    // And with nothing in them
    runtime.array_reset(&text)
    put(&text, "template t0 { }\n")
    for i in 1..=8 {
        line :: strings.format("template t% { ", i) or_else ""
        put(&text, line)
        runtime.free_array(string_bytes(line))
        inner :: strings.format("t%; ", i - 1) or_else ""
        put(&text, inner, 10)
        runtime.free_array(string_bytes(inner))
        put(&text, "}\n")
    }
    put(&text, "surface s { t8 }")
    testing.expect(t, said(app, string_of_bytes(text), "more than 10000 elements"), "empty templates")
    return .Ok
}

// ---- Nodes

attributes_are_read #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface early attach="s//go"
        \\surface s x=center y=end layer=front modal=#true width="50%-20" max-width=300 padding=4 padding-x=6 class=panel {
        \\    row gap=3 align-x=end align-y=center height="grow(2)" min-height=10 {
        \\        button Go id=go class="{mood}" enabled=#false shift-x=-2 anchor-y=end
        \\    }
        \\    overlay; scroll height=40; spacer; text-input Bob capacity=8; checkbox Music checked=#true; view plot
        \\    column id=late padding-x=1 padding=2
        \\}
        \\surface menu attach="s//go" closes=#true at-x=end at-y=start from-x=end from-y=end shift-y=-4 visible=#false
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    s :: node_of(app, "s")
    testing.expect(t, s.placement.x == .Center && s.placement.y == .End, "a surface's place")
    testing.expect(t, s.placement.layer == .Front && s.placement.modal && !s.placement.closes, "a surface's flags")
    testing.expect(t, s.spec.width.kind == .Percent && s.spec.width.value == 50, "a percentage")
    testing.expect_eq(t, s.spec.width.offset, -20, "less some pixels")
    testing.expect_eq(t, s.spec.width.max, 300, "with a most")
    testing.expect_eq(t, s.spec.padding_x or_else 0, 6, "the narrower padding wins")
    testing.expect_eq(t, s.spec.padding_y or_else 0, 4, "over the wider")
    testing.expect_eq(t, s.class, "panel", "a class")
    testing.expect_eq(t, node_of(app, "s/late").spec.padding_x or_else 0, 1, "whichever's written first")
    row :: node_of(app, "s/row-1")
    testing.expect(t, row.spec.direction == .Row && row.spec.align_x == .End && row.spec.align_y == .Center, "a row")
    testing.expect(t, row.spec.height.kind == .Grow && row.spec.height.value == 2, "that grows")
    testing.expect_eq(t, row.spec.height.min, 10, "from a least")
    testing.expect_eq(t, row.spec.gap or_else 0, 3, "with a gap")
    go :: node_of(app, "s/row-1/go")
    testing.expect(t, go.spec.kind == .Button && go.disabled, "a disabled button")
    testing.expect_eq(t, go.text, "Go", "its text")
    testing.expect_eq(t, go.class, "Busy", "a class with a value")
    testing.expect_eq(t, go.spec.shift_x, -2, "moved")
    testing.expect(t, (go.spec.anchor_y or_else .Start) == .End, "anchored")
    testing.expect(t, node_of(app, "s/overlay-1").spec.direction == .Overlay, "an overlay")
    testing.expect(t, node_of(app, "s/scroll-1").spec.kind == .Scroll, "a scroll")
    testing.expect(t, node_of(app, "s/spacer-1").spec.width.kind == .Grow, "a spacer")
    testing.expect_eq(t, text_at(app, "s/text-input-1"), "Bob", "an input's first text")
    testing.expect_eq(t, node_of(app, "s/text-input-1").spec.capacity, 8, "its room")
    testing.expect(t, node_of(app, "s/checkbox-1").checked, "checked")
    testing.expect(t, node_of(app, "s/view-1").spec.kind == .Immediate, "a view")
    early :: node_of(app, "early")
    testing.expect_eq(
        t,
        early.placement.attached.index,
        ui.find(&app.ui, "s//go").node.index,
        "attached to a later one"
    )
    testing.expect_eq(t, early.class, "surface", "a surface's class when none's given")
    menu :: node_of(app, "menu")
    testing.expect(t, menu.hidden && menu.placement.closes, "a menu starts hidden")
    testing.expect_eq(t, menu.placement.attached.index, ui.find(&app.ui, "s//go").node.index, "on its button")
    testing.expect(t, menu.placement.float.at_x == .End && menu.placement.float.at_y == .Start, "where")
    testing.expect(t, menu.placement.float.from_x == .End && menu.placement.float.shift_y == -4, "and from where")
    return .Ok
}

templates_expand #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    tool-row Hammer price=3
        \\    tool-row "{title}" note="$$5"
        \\    card card-title=Outer {
        \\        card card-title=Inner { label deep id=deep }
        \\    }
        \\}
        \\template tool-row name price=1 note="" {
        \\    row {
        \\        label $name
        \\        label "costs $price, $note"
        \\        button Buy width=$price on-click="shop.buy(id: '$name', count: $price)"
        \\    }
        \\}
        \\template card card-title {
        \\    column id=$card-title { label $card-title id=title; children }
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    testing.expect_eq(t, text_at(app, "s/row-1/label-1"), "Hammer", "a parameter alone")
    testing.expect_eq(t, text_at(app, "s/row-1/label-2"), "costs 3, ", "in text, and one left out")
    testing.expect_eq(t, node_of(app, "s/row-1/button-1").spec.width.value, 3, "a number stays one")
    testing.expect_eq(t, text_at(app, "s/row-2/label-1"), "Shop", "one with a value in it")
    testing.expect_eq(t, text_at(app, "s/row-2/label-2"), "costs 1, $5", "a default")
    testing.expect_eq(t, text_at(app, "s/Outer/Inner/title"), "Inner", "one in another's children")
    testing.expect_eq(t, text_at(app, "s/Outer/Inner/deep"), "deep", "and its own")
    return .Ok
}

translate :: fn(user : rawptr, key : string) -> string? {
    return if strings.equal(key, "HELLO") { "Bonjour, {name}" } else { null }
}

images_are_named #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    image "mood-{mood}" id=mood fit=cover width=40 padding=2
        \\    image plain
        \\    button Buy id=buy icon="{gold > 5 ? 'coin' : 'none'}"
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    testing.expect_eq(t, text_at(app, "s/mood"), "mood-Busy", "an image's name, with a value")
    testing.expect(t, node_of(app, "s/mood").spec.fit == .Cover, "how it fits")
    testing.expect_eq(t, ui.find(&app.ui, "s/kind=image").count, 2, "found by their kind")
    testing.expect_eq(t, node_of(app, "s/buy").icon, "coin", "a button's icon")
    app.shop.gold = 0
    markup.refresh(its(app))
    testing.expect_eq(t, node_of(app, "s/buy").icon, "none", "as its value changes")
    testing.expect(t, markup.load_theme(its(app), "style button image=\"frame\" tint=\"#ff0000\""), "a theme's")
    look :: ui.look_of(&app.ui.theme, .Button, "", ui.States_None)
    testing.expect_eq(t, look.image, "frame", "a background's name")
    testing.expect_eq(t, look.tint, imgui.im_col32(255, 0, 0, 255), "and its tint")
    for wrong in string.["surface s { image }", "surface s { image a fit=tile }", "surface s { label a icon=b }"] {
        testing.expect(t, !markup.load(its(app), wrong), wrong)
    }
    return .Ok
}

texts_are_translated #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    its(app).translate = translate
    if load(t, app, "surface s { label @HELLO id=a tooltip=@HELLO; label \"@@HELLO\" id=b }") {
        testing.expect_eq(t, text_at(app, "s/a"), "Bonjour, Ada", "the program's text, with values")
        testing.expect_eq(t, text_at(app, "s/b"), "@HELLO", "@@ is an @")
        testing.expect_eq(t, ui.find(&app.ui, "text=Bonjour, Ada").count, 0, "a selector's first step is a surface")
        testing.expect_eq(t, ui.find(&app.ui, "//text=Bonjour, Ada").count, 2, "the label and its tooltip")
    }
    return .Ok
}

lists_follow_their_data #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    label first id=first
        \\    for tool i in=tools key="tool.id" {
        \\        button "{i} {tool.name}" id=buy
        \\        row { label "{tool.price}" id=price }
        \\    }
        \\    for level in=levels { label "{level}" }
        \\    label last id=last visible="tools.count > 0"
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    m :: its(app)
    ids : u8[..]
    defer runtime.array_free(&ids)
    testing.expect_eq(
        t,
        ids_in(app, "s", &ids),
        "first buy.hammer row-1.hammer buy.saw row-1.saw label-2.0 label-2.1 last ",
        "each element's nodes, between their neighbours"
    )
    testing.expect_eq(t, text_at(app, "s/buy.saw"), "1 Saw", "with its values")
    testing.expect_eq(t, text_at(app, "s/row-1.saw/price"), "4", "and those further in")
    saw :: ui.find(&app.ui, "s/buy.saw").node
    // One before, one between, and the others the other way around
    add_tool(app, "axe", "Axe", 9)
    tools :: &app.shop.tools
    if tools.count == 3 {
        hammer :: tools[0]
        tools[0] = tools[2]
        if tools.count == 3 {
            tools[2] = hammer
        }
    }
    markup.refresh(m)
    testing.expect_eq(
        t,
        ids_in(app, "s", &ids),
        "first buy.axe row-1.axe buy.saw row-1.saw buy.hammer row-1.hammer label-2.0 label-2.1 last ",
        "nodes go where their elements do"
    )
    testing.expect_eq(t, ui.text_of(&app.ui, saw), "1 Saw", "and are the same ones")
    testing.expect_eq(t, text_at(app, "s/buy.hammer"), "2 Hammer", "with new indexes")
    if tools.count > 0 {
        runtime.array_remove(tools, 0)
    }
    if app.shop.levels.count > 1 {
        app.shop.levels = app.shop.levels[0..<1]
    }
    markup.refresh(m)
    testing.expect_eq(
        t,
        ids_in(app, "s", &ids),
        "first buy.saw row-1.saw buy.hammer row-1.hammer label-2.0 last ",
        "nodes go with their elements"
    )
    testing.expect_eq(t, ui.text_of(&app.ui, saw), "0 Saw", "the rest stay")
    // Two of a key: one's shown, and it's said once
    add_tool(app, "saw", "Other", 1)
    markup.refresh(m)
    markup.refresh(m)
    testing.expect(t, was_said(m, "there are two of the id"), "a key used twice is reported")
    testing.expect_eq(t, m.problems.count, 2, "once for each node")
    testing.expect_eq(t, text_at(app, "s/buy.saw"), "0 Saw", "and the first has it")
    if tools.count > 0 {
        runtime.array_remove(tools, 0)
    }
    markup.refresh(m)
    markup.refresh(m)
    testing.expect_eq(t, text_at(app, "s/buy.saw"), "1 Other", "until it's gone")
    runtime.array_reset(tools)
    markup.refresh(m)
    testing.expect_eq(t, ids_in(app, "s", &ids), "first label-2.0 last ", "none")
    testing.expect(t, node_of(app, "s/last").hidden, "and what depends on it")
    // Keys ids can't have
    add_tool(app, "a b/ç", "Odd", 1)
    markup.refresh(m)
    testing.expect_eq(t, text_at(app, "s/buy.a_20b_2fç"), "0 Odd", "a key's odd bytes are written in hexadecimal")
    return .Ok
}

nested_lists #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    for tool in=tools key="tool.id" {
        \\        for level in=levels key=level { button "{tool.name} {level}" id=b on-click="shop.buy(id: tool.id, count: level)" }
        \\    }
        \\    for tool in=tools key="tool.id" { button "{tool.name}" }
        \\    for tool in=tools { label x id="own-{tool.id}" }
        \\    for a in=tools { for a in=levels key=a { label "{a}" id=near } }
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    testing.expect_eq(t, text_at(app, "s/b.saw.8"), "Saw 8", "a list in a list has both keys")
    testing.expect_eq(t, text_at(app, "s/button-2.saw"), "Saw", "one beside it isn't mistaken for it")
    testing.expect_eq(t, text_at(app, "s/near.0.8"), "8", "the nearer of two of a name is meant")
    testing.expect_eq(t, text_at(app, "s/own-hammer"), "x", "an id with values is as it's written")
    testing.expect_eq(t, its(app).problems.count, 0, "nothing's wrong")
    ui.emit(&app.ui, ui.find(&app.ui, "s/b.saw.8").node, .Clicked)
    ui.dispatch(&app.ui)
    testing.expect_eq(t, app.shop.gold, 2, "an event has both lists' elements")
    for id in app.shop.bought {
        testing.expect_eq(t, id, "saw", "and the outer's id")
    }
    return .Ok
}

refresh_brings_changes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    label "Gold: {gold}" id=gold class="{gold > 5 ? 'rich' : 'poor'}" tooltip="{title}"
        \\    checkbox Music id=music checked=music enabled="gold > 5"
        \\    row id=bar width="{progress}%" min-width=2 { label "$$" id=fixed }
        \\    text-input "{name}" id=name
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    m :: its(app)
    u :: &app.ui
    testing.expect_eq(t, node_of(app, "s/gold").class, "rich", "a class")
    testing.expect_eq(t, node_of(app, "s/bar").spec.width.value, 25, "a size")
    u.dirty = false
    markup.refresh(m)
    testing.expect(t, !u.dirty, "what hasn't changed isn't laid out again")
    app.shop.gold = 3
    app.shop.music = true
    app.shop.progress = 75
    app.shop.title = "Tip"
    markup.refresh(m)
    testing.expect_eq(t, text_at(app, "s/gold"), "Gold: 3", "text")
    testing.expect_eq(t, node_of(app, "s/gold").class, "poor", "its class")
    testing.expect_eq(t, ui.find(u, "//text=Tip").count, 1, "its tooltip")
    testing.expect(t, node_of(app, "s/music").checked && node_of(app, "s/music").disabled, "a checkbox")
    testing.expect_eq(t, node_of(app, "s/bar").spec.width.value, 75, "a size")
    testing.expect_eq(t, node_of(app, "s/bar").spec.width.min, 2, "and its least")
    // A checkbox is as its data is
    _ = ui.set_checked(u, ui.find(u, "s/music").node, false)
    markup.refresh(m)
    testing.expect(t, node_of(app, "s/music").checked, "a checkbox no action answers goes back")
    // What's typed stays until the data changes
    name :: ui.find(u, "s/name").node
    _ = ui.set_text(u, name, "typed")
    markup.refresh(m)
    testing.expect_eq(t, ui.text_of(u, name), "typed", "what's typed is left")
    app.shop.name = "Grace"
    markup.refresh(m)
    testing.expect_eq(t, ui.text_of(u, name), "Grace", "until its value changes")
    // A size that isn't one
    app.shop.progress = -1
    markup.refresh(m)
    testing.expect(t, was_said(m, "isn't a size"), "a bad size is reported")
    testing.expect_eq(t, node_of(app, "s/bar").spec.width.value, 75, "and not used")
    // What the program removed stays so
    _ = ui.remove(u, ui.find(u, "s/gold").node)
    markup.refresh(m)
    testing.expect_eq(t, ui.find(u, "s/gold").count, 0, "a node the program removed isn't made again")
    return .Ok
}

// ---- Loading again

loading_again_keeps_nodes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    text-input Bob id=name
        \\    checkbox Music id=music tooltip=Tip
        \\    for tool in=tools key="tool.id" { button "{tool.name}" id=buy on-click="shop.buy(id: tool.id)" }
        \\    label Gone id=gone
        \\    row id=was { label in }
        \\}
        \\surface menu visible=#false { label Menu }
        \\surface other
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    u :: &app.ui
    m :: its(app)
    s :: ui.find(u, "s").node
    name :: ui.find(u, "s/name").node
    music :: ui.find(u, "s/music").node
    saw :: ui.find(u, "s/buy.saw").node
    was :: ui.find(u, "s/was").node
    menu :: ui.find(u, "menu").node
    gone :: ui.find(u, "s/gone").node
    // What a user and the program did
    _ = ui.set_text(u, name, "typed")
    _ = ui.set_checked(u, music, true)
    _ = ui.set_hidden(u, menu, false)
    own :: ui.add(u, s, "own", ui.Spec.{kind = .Label, text = "the program's"}) or_else ui.Handle.{}
    again ::
        \\surface s class=wide width=300 {
        \\    for tool in=tools key="tool.id" { button "Buy {tool.name}" id=buy }
        \\    checkbox Sound id=music
        \\    text-input Bob id=name width=grow
        \\    column id=new { label new }
        \\    label x id=was
        \\}
        \\surface menu visible=#false { label Menu; label More }
    if !load(t, app, again) {
        return .Error(.Failed)
    }
    testing.expect_eq(t, ui.find(u, "s").node.generation, s.generation, "the surface is the same")
    testing.expect_eq(t, node_of(app, "s").class, "wide", "with its new class")
    testing.expect_eq(t, node_of(app, "s").spec.width.value, 300, "and size")
    testing.expect_eq(t, ui.text_of(u, name), "typed", "what's typed is kept")
    testing.expect(t, ui.node_at(u, name.index).spec.width.kind == .Grow, "in what's laid out anew")
    testing.expect(t, ui.node_at(u, music.index).checked, "what's checked is kept")
    testing.expect_eq(t, ui.text_of(u, music), "Sound", "under its new text")
    testing.expect_eq(t, ui.text_of(u, saw), "Buy Saw", "a list's nodes are kept by key")
    testing.expect(t, !ui.node_at(u, menu.index).hidden, "a menu the program opened stays open")
    testing.expect(t, ui.get(u, gone) is_none, "what's gone from the markup is gone")
    testing.expect(t, ui.get(u, was) is_none, "what's another kind now is made anew")
    testing.expect_eq(t, text_at(app, "s/was"), "x", "as that")
    testing.expect_eq(t, ui.find(u, "other").count, 0, "a surface too")
    testing.expect_eq(t, ui.find(u, "//text=Tip").count, 0, "and a tooltip that isn't said any more")
    testing.expect_eq(t, ui.text_of(u, own), "the program's", "the program's own node stays")
    ids : u8[..]
    defer runtime.array_free(&ids)
    testing.expect_eq(t, ids_in(app, "s", &ids), "buy.hammer buy.saw music name new was own ", "all in their new order")
    // An event that isn't bound any more
    ui.emit(u, saw, .Clicked)
    ui.dispatch(u)
    testing.expect_eq(t, app.shop.bought.count, 0, "what it did isn't done any more")
    // What the markup itself changes is changed
    if load(
        t,
        app,
        "surface s { text-input Eve id=name; checkbox x id=music checked=#true }\nsurface menu visible=#true"
    ) {
        testing.expect_eq(t, ui.text_of(u, name), "Eve", "another first text replaces what's typed")
    }
    if load(t, app, "surface s { text-input Eve id=name; checkbox x id=music }\nsurface menu visible=#false") {
        testing.expect(t, !ui.node_at(u, music.index).checked, "a constant that's changed is set")
        testing.expect(t, ui.node_at(u, menu.index).hidden, "for a surface too")
    }
    _ = load(t, app, "")
    testing.expect_eq(t, ui.find(u, "//*").count, 0, "nothing's left of nothing")
    testing.expect_eq(t, m.instances.count, 0, "nor of its instances")
    return .Ok
}

// ---- Events

parameters_are_given #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\surface s {
        \\    button A id=a on-click="shop.set(mood: 'Busy', level: gold, rate: gold, maybe: chosen, on: gold > 5, text: title)"
        \\    button B id=b on-click="shop.set"
        \\    button C id=c on-click="shop.set(level: gold * 100)"
        \\    button D id=d on-click="shop.set(level: chosen)"
        \\    button F id=f on-click="shop.set(maybe: gold * 1000000000)"
        \\    button E id=e on-click="shop.set(mood: mood, maybe: 4, rate: ratio)"
        \\    text-input T id=t on-change="shop.set(text: event.text)" on-submit="shop.set(text: 'sent')"
        \\    checkbox K id=k on-change="shop.set(on: event.checked)"
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    shop :: &app.shop
    u :: &app.ui
    act :: fn(app : ptr[mut App], selector : string, kind : ui.EventKind = .Clicked) {
        runtime.array_reset(&app.ui.events)
        ui.emit(&app.ui, ui.find(&app.ui, selector).node, kind)
        ui.dispatch(&app.ui)
    }
    act(app, "s/a")
    testing.expect(t, shop.chosen_mood == .Busy && shop.level == 10 && shop.rate == 10 && shop.music, "each kind")
    testing.expect(t, shop.maybe is_none, "null for an optional")
    testing.expect_eq(t, shop.said, "Shop", "and text")
    act(app, "s/b")
    testing.expect(t, shop.level == 1 && shop.rate == 1.5 && shop.maybe is_none, "the action's defaults")
    testing.expect_eq(t, shop.said, "none", "for text too")
    testing.expect_eq(t, shop.runs, 2, "both ran")
    act(app, "s/c")
    testing.expect_eq(t, shop.runs, 2, "one whose parameter doesn't fit isn't run")
    testing.expect(t, was_said(its(app), "its level can't hold"), "and it's reported")
    act(app, "s/f")
    testing.expect_eq(t, shop.runs, 2, "nor one past a signed number's range")
    act(app, "s/d")
    testing.expect_eq(t, shop.runs, 2, "nor one whose parameter is null")
    testing.expect(t, was_said(its(app), "its level is null"), "likewise")
    act(app, "s/e")
    testing.expect(t, shop.chosen_mood == .Busy && (shop.maybe or_else 0) == 4 && shop.rate == 0.5, "an enum's value")
    _ = ui.set_text(u, ui.find(u, "s/t").node, "typed")
    act(app, "s/t", .Changed)
    testing.expect_eq(t, shop.said, "typed", "what's typed")
    act(app, "s/t", .Submitted)
    testing.expect_eq(t, shop.said, "sent", "another event of it")
    _ = ui.set_checked(u, ui.find(u, "s/k").node, true)
    act(app, "s/k", .Changed)
    testing.expect(t, shop.music, "what's checked")
    return .Ok
}

/** Events find their elements as the list is when they're dispatched. */
events_after_a_change #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text :: "surface s { for tool in=tools key=\"tool.id\" { button x id=sell on-click=\"shop.sell(id: tool.id)\" } }"
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    add_tool(app, "axe", "Axe", 1)
    markup.refresh(its(app))
    /*
     * All in one frame, and each takes the first out: the saw is where the axe was, the hammer's gone, and the axe
     * moved
     */
    for id in string.["s/sell.hammer", "s/sell.saw", "s/sell.hammer", "s/sell.axe"] {
        ui.emit(&app.ui, ui.find(&app.ui, id).node, .Clicked)
    }
    ui.dispatch(&app.ui)
    bought :: &app.shop.bought
    testing.expect_eq(t, bought.count, 3, "one whose element is gone isn't run")
    names :: string.["hammer", "saw", "axe"]
    for id, i in bought^ {
        testing.expect_eq(t, id, if i < names.count { names[i] } else { "" }, "each by its key, moved or not")
    }
    return .Ok
}

/** An input's text is its own memory, which an action or a refresh can change. */
inputs_text_is_kept #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    if !load(t, app, "surface s { text-input \"{title}\" id=t on-submit=\"shop.clear(text: event.text)\" }") {
        return .Error(.Failed)
    }
    input :: ui.find(&app.ui, "s/t").node
    _ = ui.set_text(&app.ui, input, "typed")
    ui.node_at(&app.ui, input.index).reload = false
    app.shop.title = "typed"
    markup.refresh(its(app))
    testing.expect(t, !ui.node_at(&app.ui, input.index).reload, "given what's typed already, the cursor stays put")
    ui.emit(&app.ui, input, .Submitted)
    ui.dispatch(&app.ui)
    testing.expect_eq(t, app.shop.said, "typed", "a parameter is what it was, though the input's emptied")
    return .Ok
}

an_action_can_load #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    if !load(t, app, "surface shop { button Go id=go on-click=\"shop.reload(text: '{gone}')\" }") {
        return .Error(.Failed)
    }
    ui.emit(&app.ui, ui.find(&app.ui, "shop/go").node, .Clicked)
    ui.dispatch(&app.ui)
    testing.expect_eq(t, text_at(app, "shop/label-1"), "Loaded", "in place of what the event was in")
    testing.expect_eq(t, app.shop.said, "{gone}", "its parameters are good for the call")
    return .Ok
}

// ---- Themes

themes_load #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    m :: its(app)
    u :: &app.ui
    text ::
        \\token accent "#102030"
        \\token glass "#10203040"
        \\style button class=big background=glass text="#ffffff" corner=5 padding=3 padding-y=9 border=accent border-width=2
        \\style button class=big states="hovered held" background="#010203"
        \\style box class=menu time=0.5 ease=in-out
        \\style box class=menu states=appearing opacity=0 zoom=0.5 turn=-10 move-x=-4 move-y=8
    if !testing.expect(t, markup.load_theme(m, text), "a theme's loaded") {
        markup.log_issues(m)
        return .Error(.Failed)
    }
    look := ui.look_of(&u.theme, .Button, "big", ui.States_None)
    testing.expect_eq(t, look.background, imgui.im_col32(16, 32, 48, 64), "a token with alpha")
    testing.expect_eq(t, look.border, imgui.im_col32(16, 32, 48, 255), "one in place of the default's")
    testing.expect_eq(t, look.text, 0xffff_ffff, "a colour")
    testing.expect(
        t,
        look.corner == 5 && look.border_width == 2 && look.padding_x == 3 && look.padding_y == 9,
        "lengths"
    )
    held :: ui.States_Hovered | ui.States_Held
    testing.expect_eq(t, ui.look_of(&u.theme, .Button, "big", held).background, imgui.im_col32(1, 2, 3, 255), "states")
    testing.expect(
        t,
        ui.look_of(&u.theme, .Button, "big", ui.States_Hovered).background != imgui.im_col32(1, 2, 3, 255),
        "only all together"
    )
    testing.expect(t, ui.look_of(&u.theme, .Button, "primary", ui.States_None).background != 0, "over the default's")
    begins :: ui.look_of(&u.theme, .Box, "menu", ui.States_Appearing)
    testing.expect(t, begins.time == 0.5 && begins.ease == .InOut, "how it changes")
    testing.expect(
        t,
        ui.same_pose(begins.pose, ui.Pose.{opacity = 0, zoom = 0.5, turn = -10, move_x = -4, move_y = 8}),
        "and from what"
    )
    cases :: Wrong.[
        Wrong.{text = "style box ease=slow", line = 1, said = "it should be out, in"},
        Wrong.{text = "colour x", line = 1, said = "a theme has base, token and style, not colour"},
        Wrong.{text = "token x red", line = 1, said = "a token's colour should be like"},
        Wrong.{text = "token x \"#12345\"", line = 1, said = "a token's colour should be like"},
        Wrong.{text = "token x \"#-12345\"", line = 1, said = "a token's colour should be like"},
        Wrong.{text = "token \"#112233\"", line = 1, said = "a token should be like"},
        Wrong.{text = "\nstyle buton", line = 2, said = "no kind of node called buton"},
        Wrong.{text = "style button background=nope", line = 1, said = "there's no token called nope"},
        Wrong.{text = "style button states=hover", line = 1, said = "there's no state called hover"},
        Wrong.{text = "style button states=held gap=2", line = 1, said = "a style for states can't set gap"},
        Wrong.{text = "style button size=2", line = 1, said = "style has no attribute size"},
        Wrong.{text = "style button font=title", line = 1, said = "no font called title"},
        Wrong.{text = "token a \"#112233\"\nbase none", line = 2, said = "base should be first"},
        Wrong.{text = "base dark", line = 1, said = "default or none"},
        Wrong.{text = "style {", line = 1, said = ""}
    ]
    for each in cases {
        testing.expect(t, !markup.load_theme(m, each.text), each.text)
        found := false
        for &issue in m.issues {
            found = found || (issue.line == each.line && strings.find(issue.message, each.said) is_some)
        }
        testing.expect(t, found, each.text)
    }
    look = ui.look_of(&u.theme, .Button, "big", ui.States_None)
    testing.expect_eq(t, look.corner, 5, "a theme that's wrong changes nothing")
    if testing.expect(t, markup.load_theme(m, "base none\nstyle label text=\"#aabbcc\""), "another") {
        testing.expect_eq(t, u.theme.rules.count, 1, "over nothing")
        testing.expect_eq(t, u.theme.tokens.count, 0, "no tokens either")
    }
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
    return .Ok
}

/** Run a test over a shop, in a driver context of its own. */
drive :: fn(t : ptr[mut testing.T], test : driver.ImGuiTestFunc) -> testing.Outcome {
    return driver.run_test_with_vars(
        t,
        driver.ImGuiTest.{category = "ui_retained", name = "markup", gui_func = gui, test_func = test},
        App.{},
        free_app
    )
}

/** The driven app, started, with markup in it. */
begin_driven :: fn(ctx : ptr[mut driver.ImGuiTestContext], text : string) -> ptr[mut App] {
    app :: driver.get_vars[App](ctx)
    _ = start(app, ctx.vars)
    _ = load(&ctx.t, app, text)
    return app
}

SHOP ::
    \\surface shop width=300 {
    \\    label "Gold: {gold}" id=gold
    \\    scroll id=list height=60 width=grow {
    \\        for tool in=tools key="tool.id" {
    \\            button "{tool.name}" id=buy enabled="gold >= 4" on-click="shop.buy(id: tool.id, count: 3)"
    \\        }
    \\    }
    \\    checkbox Music id=music checked=music on-change="shop.set(on: event.checked)"
    \\    text-input "{name}" id=name on-change="shop.set(text: event.text)"
    \\    label "Said {said}" id=said
    \\    button Menu id=menu-button on-click="shop.open"
    \\}
    \\surface menu attach="shop/menu-button" layer=front closes=#true visible=open on-close="shop.open" {
    \\    button Item id=item tooltip="A tip" on-click="shop.buy(id: 'item')"
    \\}

driven_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx, SHOP)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.click(&steps, "shop//buy.saw")?
    auto.wait_text(&steps, "shop/gold", "Gold: 7")?
    auto.click(&steps, "shop//buy.hammer")?
    auto.wait_text(&steps, "shop/gold", "Gold: 4")?
    auto.click(&steps, "shop//buy.hammer")?
    auto.wait(&steps, "shop//buy.hammer", .Disabled)?
    testing.expect_eq(t, app.shop.bought.count, 3, "each click bought one")
    auto.click(&steps, "shop/music")?
    auto.wait(&steps, "shop/music", .Checked)?
    testing.expect(t, app.shop.music, "the action has what it's checked to")
    auto.type_into(&steps, "shop/name", "Grace")?
    auto.wait_text(&steps, "shop/said", "Said Grace")?
    // The menu, by its data: opened, used, tipped and closed
    auto.wait(&steps, "menu/item", .Hidden)?
    auto.click(&steps, "shop/menu-button")?
    auto.wait(&steps, "menu/item", .Shown)?
    auto.hover(&steps, "menu/item")?
    auto.wait(&steps, "//text=A tip", .Shown)?
    auto.click(&steps, "menu/item")?
    testing.expect_eq(t, app.shop.bought.count, 4, "a menu's button")
    auto.press(&steps, .Escape)
    auto.wait(&steps, "menu/item", .Hidden)?
    testing.expect(t, !app.shop.open, "closing it is told to the data")
    return .Ok
}

markup_is_used #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, driven_test)
}

reload_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx, SHOP)
    t :: &ctx.t
    m :: its(app)
    for i in 0..<20 {
        add_tool(app, strings.format("tool%", i) or_else "", "Tool", 1)
    }
    defer {
        for &tool in app.shop.tools {
            if strings.starts_with(tool.id, "tool") {
                runtime.free_array(string_bytes(tool.id))
                tool.id = ""
            }
        }
        runtime.array_reset(&app.shop.tools)
    }
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.click(&steps, "shop//buy.tool19")?
    far :: node_of(app, "shop//buy.tool19").rect.min
    // Mid-edit, with the keyboard in the input
    auto.click(&steps, "shop/name")?
    auto.wait(&steps, "shop/name", .Focused)?
    driver.key_chars(ctx, "abc")
    auto.wait_text(&steps, "shop/name", "Adaabc")?
    rest :: strings.cut_prefix(SHOP, "surface shop width=300 {") or_else ""
    wider :: strings.format("surface shop width=340 { label New id=new; %", rest) or_else ""
    defer runtime.free_array(string_bytes(wider))
    if !testing.expect(t, markup.load(m, wider), "loaded as it runs") {
        return .Error(.Failed)
    }
    auto.wait(&steps, "shop/new", .Shown)?
    auto.wait(&steps, "shop/name", .Focused)?
    auto.wait_text(&steps, "shop/name", "Adaabc")?
    // Further down by the new label alone
    label :: node_of(app, "shop/new")
    gap :: label.rect.min[1] - node_of(app, "shop").rect.min[1]
    near :: node_of(app, "shop//buy.tool19").rect.min
    first :: node_of(app, "shop//buy.hammer").rect.min
    testing.expect(t, near[1] - far[1] < gap + label.h + 20 && first[1] < near[1] - 100, "the list is still scrolled")
    driver.key_chars(ctx, "d")
    auto.wait_text(&steps, "shop/name", "Adaabcd")?
    testing.expect(t, !markup.load(m, "surface shop {"), "a broken edit isn't loaded")
    driver.key_chars(ctx, "e")
    auto.wait_text(&steps, "shop/name", "Adaabcde")?
    return .Ok
}

loading_again_keeps_what_a_user_did #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, reload_test)
}

/** An allocator passing on to another, counting what's asked for and what's had. */
Counting :: struct {
    under : runtime.Allocator,
    /** Where it was last asked for memory from. */
    last : runtime.SourceCodeLocation,
    /** How many times it was asked for memory. */
    calls : i64,
    /** How many bytes are had. */
    held : i64,
}

counted :: fn(
    data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    counting :: cast[ptr[mut Counting]](data)
    if size > 0 {
        counting.calls += 1
        counting.last = location
    }
    counting.held += cast[i64](size)
    if old_memory != null {
        counting.held -= cast[i64](old_size)
    }
    return counting.under.function(counting.under.data, size, alignment, old_memory, old_size, location)
}

steady_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx, SHOP)
    driver.yield(ctx, 5)
    layouts :: app.ui.layouts
    counting :: new(Counting)
    defer free(counting)
    counting.under = context.allocator
    push_context watched (allocator = runtime.Allocator.{function = counted, data = counting}) {
        driver.yield(ctx, 20)
    }
    if counting.calls > 0 {
        testing.note(&ctx.t, "it was asked by %, line %", counting.last.function, counting.last.line)
    }
    testing.expect_eq(&ctx.t, counting.calls, 0, "a frame that changes nothing allocates nothing")
    testing.expect_eq(&ctx.t, app.ui.layouts, layouts, "nor lays anything out")
    return .Ok
}

steady_frames_cost_little #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, steady_test)
}

nothing_is_leaked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counting :: new(Counting)
    defer free(counting)
    counting.under = context.allocator
    push_context watched (allocator = runtime.Allocator.{function = counted, data = counting}) {
        app :: begin()
        m :: its(app)
        m.import_file = import_test_file
        for text in string.[
            SHOP, "surface s { for a in=tools { for b in=levels { label \"{a.name} {b}\" id=\"x{b}\" } } }",
            "surface s {",
            "template t a b=\"$$\" { label \"$a {'q'}\" }\nsurface s { t 1; t 2 b=3; t; row { t \"{gold}\" } }",
            "import \"parts.kdl\"\nsurface s { for a in=tools key=\"a.id\" { row { surface x { part \"{a.id}\" } } } }",
            DOCKS, "window w; surface s { dock-space { dock left size=\"20%\" { dock up; window w { row } } } }",
            "import \"bad.kdl\"\nimport \"broken.kdl\"\nsurface s { bad }", SHOP
        ] {
            _ = markup.load(m, text)
            app.shop.gold += 1
            markup.refresh(m)
            ui.emit(&app.ui, ui.find(&app.ui, "shop//buy.saw").node, .Clicked)
            ui.dispatch(&app.ui)
            runtime.array_reset(&app.shop.tools)
            markup.refresh(m)
            add_tool(app, "saw", "Saw", 1)
            add_tool(app, "saw", "Saw", 1)
            markup.refresh(m)
        }
        _ = markup.load_theme(m, "token a \"#112233\"\nstyle button class=b background=a")
        _ = markup.load_theme(m, "token a \"#112233\"\nstyle button class=b background=c")
        _ = markup.load_theme(m, "base none\ntoken b \"#112233\"")
        finish(app)
    }
    testing.expect(t, counting.calls > 100, "it was counted")
    testing.expect_eq(t, counting.held, 0, "all that's had is given back")
    return .Ok
}
