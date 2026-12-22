package ui_retained_markup_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

/*
 * What tools use: actions as text (calls.hsc), what nodes are bound to (bindings.hsc), files in the program
 * (embedded.hsc)
 */

// ---- Actions as text

/** An action by its name. */
action_named :: fn(app : ptr[mut App], name : string) -> ui.Action {
    at :: cast[usize](ui.find_action(&app.actions, name))
    return if at < app.actions.list.count { app.actions.list[at] } else { ui.Action.{} }
}

/** Expect shop.set with these parameters to be written like this, and what markup's syntax gives to do the same. */
expect_call :: fn(
    t : ptr[mut testing.T],
    app #escaping : ptr[mut App],
    params #escaping : Set,
    syntax : markup.CallSyntax,
    expected : string,
    location := #caller_location
) {
    given :: new(Set)
    defer free(given)
    given^ = params
    action := action_named(app, "shop.set")
    text : u8[..]
    defer runtime.array_free(&text)
    testing.expect(t, markup.append_call(&text, &action, given, syntax), "it's whole", location)
    testing.expect_eq(t, string_of_bytes(text), expected, "the call", location)
    if syntax == .Lua {
        return void
    }
    why := ui.ActionError.{}
    if !testing.expect(t, markup.run_call(&app.ui, string_of_bytes(text), &why), "it runs", location) {
        testing.note(t, "%", ui.error_message(&why))
    }
    testing.expect_eq(t, app.shop.said, params.text, "with its text", location)
    testing.expect_eq(t, app.shop.chosen_mood, params.mood, "its enum", location)
    testing.expect_eq(t, app.shop.level, params.level, "its whole number", location)
    testing.expect_eq(t, app.shop.rate, params.rate, "its number", location)
    testing.expect_eq(t, app.shop.maybe or_else -1, params.maybe or_else -1, "its optional", location)
    testing.expect_eq(t, app.shop.music, params.on, "and its bool", location)
}

calls_are_text_both_ways #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    expect_call(t, app, Set.{}, .Markup, "shop.set()")
    expect_call(
        t,
        app,
        Set.{mood = .Busy, level = 7, rate = -0.25, maybe = 0, on = true, text = "it's a \\ here"},
        .Markup,
        "shop.set(mood: 'Busy', level: 7, rate: -0.25, maybe: 0, on: true, text: 'it\\'s a \\\\ here')"
    )
    expect_call(t, app, Set.{text = ""}, .Markup, "shop.set(text: '')")
    expect_call(t, app, Set.{text = "Zoë\n"}, .Markup, "shop.set(text: 'Zoë\n')")
    expect_call(t, app, Set.{}, .Lua, "shop.set{}")
    expect_call(
        t,
        app,
        Set.{mood = .Busy, maybe = 3, text = "a \"b\"\\\n\t1é"},
        .Lua,
        "shop.set{mood = \"Busy\", maybe = 3, text = \"a \\\"b\\\"\\\\\\010\\0091é\"}"
    )
    return .Ok
}

Listing :: struct {
    using where : Where,
    ids : u32[2],
    count : i32 = 1,
}

Where :: struct {
    page : u32,
}

/** Given a list, which text can't say. */
list_run :: fn(call : ptr[mut ui.Call], params : ptr[Listing]) -> ui.ActionError? {
    return if params.page > 1 { ui.action_error("page %'s past the end", params.page) } else { null }
}

calls_say_what_they_leave_out #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = ui.register(&app.actions, "list", list_run, is_shut)
    action := action_named(app, "list")
    text : u8[..]
    defer runtime.array_free(&text)
    params := Listing.{count = 2}
    params.page = 1
    testing.expect(t, markup.append_call(&text, &action, &params, .Lua), "a list that's its default is no loss")
    testing.expect_eq(t, string_of_bytes(text), "actions.list{page = 1, count = 2}", "those of what it's using too")
    runtime.array_reset(&text)
    params.ids[1] = 5
    testing.expect(t, !markup.append_call(&text, &action, &params), "one that isn't is left out")
    testing.expect_eq(t, string_of_bytes(text), "list(page: 1, count: 2)", "alone")
    runtime.array_reset(&text)
    markup.append_parameters(&text, &action)
    testing.expect_eq(t, string_of_bytes(text), "page: whole number, count: whole number", "what it takes")
    runtime.array_reset(&text)
    action = action_named(app, "shop.set")
    markup.append_parameters(&text, &action)
    testing.expect_eq(
        t,
        string_of_bytes(text),
        "mood: 'Calm' or 'Busy', level: whole number, rate: number, maybe: whole number, on: true or false, text: text",
        "each kind"
    )
    return .Ok
}

is_shut :: fn(data : rawptr) -> bool {
    return !app_of(data).shop.open
}

/** Expect a call not to run, and why. */
expect_no_call :: fn(
    t : ptr[mut testing.T],
    app #escaping : ptr[mut App],
    text : string,
    why : string,
    location := #caller_location
) {
    error := ui.ActionError.{}
    testing.expect(t, !markup.run_call(&app.ui, text, &error), text, location)
    if !testing.expect(t, strings.find(ui.error_message(&error), why) is_some, "saying why", location) {
        testing.note(t, "it said: %", ui.error_message(&error))
    }
    testing.expect(t, !markup.run_call(&app.ui, text), "nor with nowhere to say it", location)
}

calls_that_cannot_run_say_why #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = ui.register(&app.actions, "list", list_run, is_shut)
    expect_no_call(t, app, "", "there's no action called")
    expect_no_call(t, app, "shop.nothing", "there's no action called shop.nothing")
    expect_no_call(t, app, "shop.set(", "name: value")
    expect_no_call(t, app, "shop.set(nope: 1)", "shop.set has no parameter nope")
    expect_no_call(t, app, "shop.set(level: 'x')", "can't be text")
    expect_no_call(t, app, "shop.set(level: 256)", "level can't be what it's given")
    expect_no_call(t, app, "shop.set(text: event.text)", "there's no event")
    expect_no_call(t, app, "shop.set(text: title)", "there's no title")
    expect_no_call(t, app, "list(page: 2)", "page 2's past the end")
    app.shop.open = true
    expect_no_call(t, app, "list", "it can't run now")
    testing.expect_eq(t, app.shop.runs, 0, "shop.set never ran")
    testing.expect(t, markup.run_call(&app.ui, " shop.set (level: 1 + 2) "), "spaces and sums are fine")
    testing.expect_eq(t, app.shop.level, 3, "worked out")
    app.ui.actions = null
    expect_no_call(t, app, "shop.set", "no action")
    return .Ok
}

// ---- What a node's bound to

nodes_say_where_they_are_from #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    if !load(t, app,
        \\surface shop {
        \\    for tool in=tools key="tool.id" {
        \\        button "{tool.name}: {tool.price:.2}" id=buy class=big visible="tool.price > 1" on-click="shop.buy(id: tool.id)"
        \\    }
        \\    label Plain width=20
        \\}
    ) {
        return .Error(.Failed)
    }
    saw :: ui.find(&app.ui, "shop/buy.saw").node
    match markup.origin_of(its(app), saw) {
        case Some(origin) => {
            testing.expect_eq(t, origin.line, 3, "its line")
            testing.expect_eq(t, origin.file, "test.kdl", "and file")
        }
        case None => testing.fail(t, "it's the markup's")
    }
    bindings : markup.Binding[..]
    markup.add_bindings(its(app), saw, &bindings)
    expected :: markup.Binding.[
        .{attribute = "text", source = "{tool.name}: {tool.price:.2}", value = "Saw: 4.00"},
        .{attribute = "id", source = "buy"},
        .{attribute = "class", source = "big"},
        .{attribute = "visible", source = "tool.price > 1", value = "true"},
        .{attribute = "on-click", source = "shop.buy(id: tool.id)"}
    ]
    testing.expect_eq(t, bindings.count, expected.count, "every attribute given text")
    for each, i in expected {
        if i < bindings.count {
            found :: bindings[i]
            testing.expect_eq(t, found.attribute, each.attribute, "in order")
            testing.expect_eq(t, found.source, each.source, each.attribute)
            testing.expect_eq(t, found.value, each.value, each.attribute)
        }
    }
    markup.free_bindings(&bindings)
    own :: ui.add_surface(&app.ui, "own", ui.Placement.{}, ui.Spec.{}) or_else ui.Handle.{}
    testing.expect(t, markup.origin_of(its(app), own) is_none, "the program's own has no line")
    markup.add_bindings(its(app), own, &bindings)
    testing.expect_eq(t, bindings.count, 0, "nor bindings")
    return .Ok
}

// ---- Files in the program

FILES :: markup.EmbeddedFile.[
    .{name = "ui/shop.kdl", data = string_bytes(SHOP_FILE)},
    .{name = "shared/parts.kdl", data = string_bytes(PARTS_FILE)},
    .{name = "ui/theme.kdl", data = string_bytes(THEME_FILE)},
    .{name = "ui/bad.kdl", data = string_bytes("surface shop {\n    label x\n    button Go on-click=\"shop.byu\"\n}")},
    .{name = "ui/bad_theme.kdl", data = string_bytes("style nothing\n")},
    .{name = "ui/lost.kdl", data = string_bytes("import \"parts.kdl\"\n")}
]
SHOP_FILE ::
    \\import "../shared/./parts.kdl"
    \\surface shop {
    \\    big "Gold: {gold}"
    \\    label @GREETING
    \\    button Buy id=buy on-click="shop.buy(id: 'saw')"
    \\}
PARTS_FILE ::
    \\template big text {
    \\    label $text id=big
    \\}
THEME_FILE ::
    \\token accent "#102030"

set_up_shop :: fn(actions : ptr[mut ui.Actions], made : ptr[mut markup.Markup]) {
    _ = ui.register(actions, "shop.buy", buy_run)
    markup.register_view(made, "plot", view_run)
}

greet :: fn(user : rawptr, key : string) -> string? {
    return if strings.equal(key, "GREETING") { "Hello" } else { null }
}

// Checked as this is compiled: wrong markup here fails the build
#run markup.check[Shop](FILES, "ui/shop.kdl", "ui/theme.kdl", set_up_shop)

embedded_markup_loads #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    m :: its(app)
    m.translate = greet
    testing.expect(t, markup.load_embedded(m, FILES, "ui/shop.kdl", "ui/theme.kdl"), "it loads")
    markup.log_issues(m)
    testing.expect_eq(t, text_at(app, "shop/big"), "Gold: 10", "with what it imports")
    testing.expect_eq(t, text_at(app, "shop/text=Hello"), "Hello", "and the program's texts")
    testing.expect_eq(t, ui.colour_in(&app.ui.theme, ui.token("accent")), 0xff302010, "and the theme")
    testing.expect(t, m.import_file is_none, "it's left with no files to import")
    testing.expect(t, !markup.load_embedded(m, FILES, "ui/none.kdl"), "one that isn't there")
    expect_issue(t, m, "ui/none.kdl", 0, "isn't one of the files")
    testing.expect(t, !markup.load_embedded(m, FILES, "ui/shop.kdl", "none.kdl"), "nor a theme that isn't")
    expect_issue(t, m, "none.kdl", 0, "isn't one of the files")
    testing.expect(t, !markup.load_embedded(m, FILES, "ui/lost.kdl"), "an import is from its own folder")
    testing.expect_eq(t, text_at(app, "shop/big"), "Gold: 10", "what was loaded stays")
    return .Ok
}

/** Expect the first issue to be of a file and line, with this in it. */
expect_issue :: fn(
    t : ptr[mut testing.T],
    m : ptr[mut markup.Markup],
    file : string,
    line : usize,
    part : string,
    location := #caller_location
) {
    if m.issues.count == 0 {
        testing.fail(t, "an issue", location)
        return void
    }
    issue :: m.issues[0]
    testing.expect_eq(t, issue.file, file, "its file", location)
    testing.expect_eq(t, issue.line, line, "its line", location)
    testing.expect(t, strings.find(issue.message, part) is_some, issue.message, location)
}

checking_reports_and_loads_nothing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    right :: markup.check_files[Shop](FILES, "ui/shop.kdl", "ui/theme.kdl", set_up_shop)
    testing.expect_eq(t, right.issues.count, 0, "what's right has no issues, any key taken as there")
    testing.expect_eq(t, right.ui.surfaces.count, 0, "and nothing's made")
    markup.free_check(right)
    wrong :: markup.check_files[Shop](FILES, "ui/bad.kdl", "", set_up_shop)
    expect_issue(t, wrong, "", 3, "there's no action called shop.byu")
    markup.free_check(wrong)
    theme :: markup.check_files[Shop](FILES, "ui/shop.kdl", "ui/bad_theme.kdl", set_up_shop)
    expect_issue(t, theme, "ui/bad_theme.kdl", 1, "nothing")
    markup.free_check(theme)
    return .Ok
}

/** A file, a name in it, and what that is. */
Named :: struct {
    from : string,
    name : string,
    path : string,
}

names_are_from_their_folder #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for each in Named.[
        .{from = "a.kdl", name = "b.kdl", path = "b.kdl"},
        .{from = "x/a.kdl", name = "b.kdl", path = "x/b.kdl"},
        .{from = "x/a.kdl", name = "y/b.kdl", path = "x/y/b.kdl"},
        .{from = "x/y/a.kdl", name = "../b.kdl", path = "x/b.kdl"},
        .{from = "x/a.kdl", name = "../../b.kdl", path = "b.kdl"},
        .{from = "x/a.kdl", name = "./z//b.kdl", path = "x/z/b.kdl"},
        .{from = "", name = "b.kdl", path = "b.kdl"}
    ] {
        path :: markup.resolve_name(each.from, each.name)
        testing.expect_eq(t, path, each.path, each.name)
        ui.free_text(path)
    }
    return .Ok
}
