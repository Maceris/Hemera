package ui_retained_markup_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

/*
 * What components are made of: templates in files of their own, surfaces in templates and elements, slots, and the
 * package's own actions.
 */

/** Files as a program would give them: by name, wherever they're imported from. */
import_test_file :: fn(user : rawptr, name : string, from : string) -> markup.Imported? {
    match name {
        case "parts.kdl" => return markup.Imported.{
            name = "parts.kdl",
            text = "import \"more.kdl\"\ntemplate part text {\n  label $text id=part\n  more\n  children\n}",
        }
        // Around again, and by another name
        case "more.kdl" => return markup.Imported.{
            name = "more.kdl",
            text = "import \"parts.kdl\"\ntemplate more { label more id=more; }",
        }
        case "./parts.kdl" => return markup.Imported.{name = "parts.kdl", text = "never read"}
        case "bad.kdl" => return markup.Imported.{
            name = "bad.kdl",
            text = "template bad { \n label \"{gld}\"\n children }\ntemplate worse",
        }
        case "surface.kdl" => return markup.Imported.{name = "surface.kdl", text = "surface s"}
        case "broken.kdl" => return markup.Imported.{name = "broken.kdl", text = "\ntemplate {"}
        // Where it's asked from
        case "from.kdl" => return if from.count == 0 {
            markup.Imported.{name = "from", text = "import \"from.kdl\"\n import \"again\""}
        }
        else {
            markup.Imported.{name = "deeper", text = "template from { label ok id=ok }"}
        }
        case "again" => return if strings.equal(from, "from") {
            markup.Imported.{name = "again", text = ""}
        }
        else {
            null
        }
        case _ => return null
    }
}

/** Whether loading a text says this at a line of a file, "" for the text's own. */
expect_wrong :: fn(
    t : ptr[mut testing.T],
    app : ptr[mut App],
    text : string,
    file : string,
    line : usize,
    said : string,
    location := #caller_location
) {
    testing.expect(t, !markup.load(its(app), text), text, location)
    for &issue in its(app).issues {
        if issue.line == line && strings.equal(issue.file, file) && strings.find(issue.message, said) is_some {
            return void
        }
    }
    testing.fail(t, text, location)
    for &issue in its(app).issues {
        testing.note(t, "%:%: %", issue.file, issue.line, issue.message)
    }
}

templates_are_imported #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    expect_wrong(t, app, "import \"parts.kdl\"", "", 1, "the program imports no files")
    its(app).import_file = import_test_file
    text :: "import \"parts.kdl\"\nimport \"./parts.kdl\"\nsurface s { part Hello { label mine id=mine } }"
    if load(t, app, text) {
        testing.expect_eq(t, text_at(app, "s/part"), "Hello", "a template from a file")
        testing.expect_eq(t, text_at(app, "s/more"), "more", "with one from a file it imports")
        testing.expect_eq(t, text_at(app, "s/mine"), "mine", "and what it's used with")
    }
    if load(t, app, "import \"from.kdl\"\nsurface s { from }") {
        testing.expect_eq(t, text_at(app, "s/ok"), "ok", "an import is asked for with the file it's in")
    }
    expect_wrong(t, app, "import \"nope.kdl\"", "", 1, "there's no file nope.kdl to import")
    expect_wrong(t, app, "import", "", 1, "import should be like")
    expect_wrong(t, app, "import 2", "", 1, "import should be like")
    expect_wrong(t, app, "surface s { import \"parts.kdl\" }", "", 1, "no element or template called import")
    expect_wrong(t, app, "import \"surface.kdl\"", "surface.kdl", 1, "only import and template can be in a file")
    expect_wrong(t, app, "import \"broken.kdl\"", "broken.kdl", 2, "")
    expect_wrong(t, app, "\ntemplate part\nimport \"parts.kdl\"", "parts.kdl", 2, "already a template called part")
    expect_wrong(t, app, "import \"bad.kdl\"\n\nsurface s { bad }", "bad.kdl", 2, "used at line 3 of test.kdl)")
    // What it's used with is of the file that uses it
    expect_wrong(t, app, "import \"bad.kdl\"\nsurface s { bad {\n label \"{gldd}\" } }", "", 3, "no field gldd")
    expect_wrong(
        t,
        app,
        "import \"parts.kdl\"\n surface s { part x { label a id=part } }",
        "",
        2,
        "the id part is already"
    )
    // Said by the file, as it runs
    its(app).import_file = null
    return .Ok
}

slots_are_filled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\template box title foot=#null tip=#null {
        \\    column id=$title {
        \\        row id=head { children head { label $title id=title } }
        \\        row id=body tooltip=$tip { children }
        \\        row id=foot { children foot; label $foot id=note }
        \\    }
        \\}
        \\template twice a { box $a { slot foot { children foot }; children } }
        \\surface s {
        \\    box one { label x id=x; slot foot { label a id=a }; label y id=y; slot foot { label b id=b } }
        \\    box two tip="{title}" foot=note { slot head { label own id=own } }
        \\    twice three { slot foot { label deep id=deep }; label z id=z }
        \\}
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    ids : u8[..]
    defer runtime.array_free(&ids)
    testing.expect_eq(t, ids_in(app, "s/one/head", &ids), "title ", "a slot's own, when it isn't given")
    testing.expect_eq(t, ids_in(app, "s/one/body", &ids), "x y ", "the rest, without the slots")
    testing.expect_eq(t, ids_in(app, "s/one/foot", &ids), "a b note ", "a slot's, as often as it's given")
    testing.expect_eq(t, ids_in(app, "s/two/head", &ids), "own ", "in place of the slot's own")
    testing.expect_eq(t, ids_in(app, "s/two/body", &ids), "", "nothing's nothing")
    testing.expect_eq(t, ids_in(app, "s/three/foot", &ids), "deep note ", "through a template")
    testing.expect_eq(t, ids_in(app, "s/three/body", &ids), "z ", "which leaves its own slots out")
    testing.expect_eq(t, ui.find(&app.ui, "//text=Shop").count, 1, "null is as if it weren't given")
    testing.expect_eq(t, text_at(app, "s/two//note"), "note", "a parameter that is given")
    testing.expect_eq(t, text_at(app, "s/one//note"), "", "or isn't")
    expect_wrong(t, app, "template a\nsurface s { a { label x } }", "", 2, "it has no children")
    expect_wrong(t, app, "template a { children }\nsurface s { a { slot b } }", "", 2, "the template a has no slot b")
    expect_wrong(t, app, "template a { children b }\nsurface s { a { label x } }", "", 2, "it has no children")
    expect_wrong(t, app, "template a { children { label x } }\nsurface s { a }", "", 1, "it should be children, or")
    expect_wrong(t, app, "surface s { slot b }", "", 1, "slot goes right in")
    expect_wrong(t, app, "template a { children b }\nsurface s { a { slot } }", "", 2, "it has no children")
    expect_wrong(t, app, "template slot", "", 1, "can't be called slot")
    return .Ok
}

surfaces_are_in_elements #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    text ::
        \\template menu text {
        \\    button $text id=open { surface list visible=#false { children } }
        \\}
        \\template dialog name title {
        \\    surface $name modal=#true { label $title id=title; children }
        \\}
        \\surface s {
        \\    for tool in=tools key="tool.id" {
        \\        row id=row { menu "{tool.name}" { label "{tool.price}" id=price } }
        \\        surface each { label "{tool.name}" id=l }
        \\    }
        \\    button Ask id=ask { dialog sure "Are you sure?" }
        \\}
        \\dialog hello "{title}" { label "{gold}" id=gold }
        \\for tool in=tools key="tool.id" { surface card { label "{tool.name}" id=l } }
    if !load(t, app, text) {
        return .Error(.Failed)
    }
    u :: &app.ui
    testing.expect_eq(t, text_at(app, "hello/title"), "Shop", "a template of a surface")
    testing.expect_eq(t, text_at(app, "s.row.saw.open.list/price"), "4", "one in an element of a list")
    testing.expect_eq(t, text_at(app, "s.each.saw/l"), "Saw", "right in a list")
    testing.expect_eq(t, text_at(app, "card.saw/l"), "Saw", "and a list of them")
    attached :: node_of(app, "s.row.saw.open.list").placement.attached
    testing.expect_eq(t, attached.index, ui.find(u, "s/row.saw/open").node.index, "attached to what it's in")
    testing.expect_eq(t, node_of(app, "s.each.saw").placement.attached.index, ui.find(u, "s").node.index, "a node")
    sure :: node_of(app, "s.ask.sure")
    testing.expect(t, sure.placement.modal && sure.placement.attached.generation == 0, "but a modal one isn't")
    list :: ui.find(u, "s.row.saw.open.list").node
    _ = ui.set_hidden(u, list, false)
    app.shop.gold = 3
    for &tool in app.shop.tools {
        if strings.equal(tool.id, "saw") {
            tool.price = 5
        }
    }
    markup.refresh(its(app))
    testing.expect_eq(t, text_at(app, "hello/gold"), "3", "they're refreshed")
    testing.expect_eq(t, text_at(app, "s.row.saw.open.list/price"), "5", "wherever they are")
    // The same again
    if load(t, app, text) {
        kept :: ui.find(u, "s.row.saw.open.list").node
        testing.expect_eq(t, kept.generation, list.generation, "loaded again, it's the same")
        testing.expect_eq(t, kept.index, list.index, "node")
        testing.expect(t, !ui.node_at(u, kept.index).hidden, "as open as it was")
    }
    runtime.array_remove(&app.shop.tools, 1)
    markup.refresh(its(app))
    testing.expect(t, ui.get(u, list) is_none, "gone with its element")
    testing.expect_eq(t, ui.find(u, "card.saw").count, 0, "a list's too")
    testing.expect_eq(t, ui.find(u, "card.hammer").count, 1, "alone")
    if load(t, app, "surface s { button Ask id=ask }") {
        testing.expect_eq(t, u.surfaces.count, 1, "gone with the markup")
    }
    expect_wrong(t, app, "surface s { row { surface a attach=s } }", "", 1, "is attached to that")
    expect_wrong(t, app, "surface s { button x { row { label y } } }", "", 1, "a button can't have anything in it but")
    expect_wrong(t, app, "for tool in=tools { label x }", "", 1, "label isn't in a surface")
    expect_wrong(t, app, "template a { label x }\na", "", 1, "label isn't in a surface")
    expect_wrong(t, app, "surface s { row id=r { surface a; surface a } }", "", 1, "the id a is already")
    _ = load(t, app, "surface s { row { surface; surface } }\nsurface s.row-1.surface-2")
    testing.expect_eq(t, u.surfaces.count, 3, "two that would have one id aren't both made")
    testing.expect(t, was_said(its(app), "surface s.row-1.surface-2 can't be made"), "which is said")
    markup.free_markup(its(app))
    app.markup = null
    testing.expect_eq(t, u.surfaces.count, 0, "freed with it, wherever they are")
    return .Ok
}

COMPONENTS ::
    \\template menu name text {
    \\    button $text id=$name on-click="surface.toggle" {
    \\        surface menu visible=#false closes=#true closes-on-click=#true at-y=end class=menu {
    \\            children
    \\        }
    \\    }
    \\}
    \\surface s {
    \\    menu file File {
    \\        button Save id=save on-click="shop.buy(id: 'save')"
    \\        menu recent Recent {
    \\            for tool in=tools key="tool.id" {
    \\                button "{tool.name}" id=open on-click="shop.buy(id: tool.id)"
    \\            }
    \\        }
    \\        button Settings id=settings on-click="surface.open(surface: 'settings')"
    \\    }
    \\    button Run id=run on-click="action.run(name: title)"
    \\    button Delete id=delete on-click="surface.open(surface: 'sure')" {
    \\        surface sure modal=#true visible=#false on-close="shop.open" {
    \\            button Yes id=yes on-click="surface.close"
    \\        }
    \\    }
    \\    row height=60
    \\}
    \\surface settings visible=#false x=end { button Close id=close on-click="surface.close(surface: 'settings')" }

components_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx, "")
    t :: &ctx.t
    testing.expect(t, ui.register_surface_actions(&app.actions) is_ok, "the package's actions")
    testing.expect(t, ui.register_surface_actions(&app.actions) is_error, "once")
    if !load(t, app, COMPONENTS) {
        return .Error(.Failed)
    }
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    file :: "s.file.menu"
    recent :: "s.file.menu.recent.menu"
    auto.wait(&steps, "s/file", .Shown)?
    auto.wait(&steps, file, .Hidden)?
    auto.click(&steps, "s/file")?
    auto.wait(&steps, file, .Shown)?
    auto.click(&steps, "s/file")?
    auto.wait(&steps, file, .Hidden)?
    // An item closes the menu it's in, and does what it does
    auto.click(&steps, "s/file")?
    auto.click(&steps, "s.file.menu/save")?
    auto.wait(&steps, file, .Hidden)?
    testing.expect_eq(t, app.shop.bought.count, 1, "an item's action")
    // One that opens another doesn't
    auto.click(&steps, "s/file")?
    auto.click(&steps, "s.file.menu/recent")?
    auto.wait(&steps, recent, .Shown)?
    auto.wait(&steps, file, .Shown)?
    auto.click(&steps, "s.file.menu.recent.menu/open.saw")?
    auto.wait(&steps, recent, .Hidden)?
    auto.wait(&steps, file, .Hidden)?
    testing.expect_eq(t, app.shop.bought.count, 2, "one in the inner menu")
    // By name, from inside
    auto.click(&steps, "s/file")?
    auto.click(&steps, "s.file.menu/settings")?
    auto.wait(&steps, "settings", .Shown)?
    auto.click(&steps, "settings/close")?
    auto.wait(&steps, "settings", .Hidden)?
    // A dialog of the button's own
    was_open :: app.shop.open
    auto.click(&steps, "s/delete")?
    auto.wait(&steps, "s.delete.sure/yes", .Shown)?
    auto.click(&steps, "s.delete.sure/yes")?
    auto.wait(&steps, "s.delete.sure", .Hidden)?
    driver.yield(ctx, 2)
    testing.expect(t, app.shop.open != was_open, "closing it is an event of its")
    // An action by data
    app.shop.title = "shop.set"
    auto.click(&steps, "s/run")?
    testing.expect_eq(t, app.shop.runs, 1, "an action whose name's data")
    return .Ok
}

components_are_used #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, components_test)
}

/** What the package's actions refuse. */
surface_actions_can_fail #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    app :: begin()
    defer finish(app)
    _ = ui.register_surface_actions(&app.actions)
    if !load(t, app, "surface s { button a id=a tooltip=t; button b id=b { surface m closes-on-click=#true } }") {
        return .Error(.Failed)
    }
    u :: &app.ui
    run :: fn[P](app : ptr[mut App], name : string, params #escaping : P, from : string = "") -> ui.ActionError {
        given :: new(P)
        defer free(given)
        given^ = params
        why := ui.ActionError.{}
        call := ui.Call.{app = app.actions.app, ui = &app.ui, event = ui.Event.{node = ui.find(&app.ui, from).node}}
        _ = ui.run_action(&app.actions, ui.find_action(&app.actions, name), &call, given, &why)
        return why
    }
    expect_said :: fn(t : ptr[mut testing.T], why : ui.ActionError, said : string, location := #caller_location) {
        given := why
        message :: ui.error_message(&given)
        testing.expect(
            t,
            if said.count > 0 { strings.find(message, said) is_some } else { message.count == 0 },
            message,
            location
        )
    }
    S :: alias ui.SurfaceParams
    R :: alias ui.RunParams
    expect_said(t, run(app, "surface.open", S.{surface = "nope"}), "there's no surface nope")
    expect_said(t, run(app, "surface.open", S.{surface = "s/a"}), "there's no surface s/a")
    expect_said(t, run(app, "surface.open", S.{}), "it needs a surface's name")
    expect_said(t, run(app, "surface.open", S.{}, "s/a"), "nothing's attached to a")
    expect_said(t, run(app, "surface.toggle", S.{}, "s/b"), "")
    testing.expect(t, node_of(app, "s.b.m").hidden, "toggled")
    expect_said(t, run(app, "surface.close", S.{surface = "m"}, "s/b"), "")
    testing.expect_eq(t, u.events.count, 1, "closing what's closed is nothing")
    expect_said(t, run(app, "surface.open", S.{surface = "m"}, "s/b"), "")
    testing.expect(t, !node_of(app, "s.b.m").hidden, "opened by its own name")
    expect_said(t, run(app, "surface.open", S.{surface = "m"}, "s/a"), "there's no surface m")
    expect_said(t, run(app, "surface.close", S.{}, "s/a"), "")
    testing.expect(t, node_of(app, "s").hidden, "what a node's in is closed")
    expect_said(t, run(app, "action.run", R.{name = "nope"}), "there's no action called nope")
    expect_said(t, run(app, "action.run", R.{name = "action.run"}), "can't run itself")
    expect_said(t, run(app, "action.run", R.{name = "shop.reload"}), "")
    return .Ok
}

THREE_LEVELS :: u8.[4, 5, 6]

DRAGGED ::
    \\surface s {
    \\    for level i in=levels { row id=card width=50 height=50 drag=card drag-value="{i}" }
    \\    row id=named width=50 height=50 drag="{open ? 'card' : ''}"
    \\    row id=tray width=90 height=90 drop="{gold > 5 ? 'card' : ''}" on-drop="shop.set(text: event.value, level: to_int(event.value) ?? 9)"
    \\}

drags_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin_driven(ctx, "")
    t :: &ctx.t
    app.shop.levels = THREE_LEVELS
    if !load(t, app, DRAGGED) {
        return .Error(.Failed)
    }
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.drag(&steps, "s/card.2", "s/tray")?
    testing.expect_eq(t, app.shop.said, "2", "what's dropped says which it is")
    testing.expect_eq(t, app.shop.level, 2, "as a number too")
    named :: ui.find(&app.ui, "s/named").node
    testing.expect(t, !ui.pick_up(&app.ui, named), "what it is can depend on the data")
    app.shop.open = true
    driver.yield(ctx, 2)
    auto.drag(&steps, "s/named", "s/tray")?
    testing.expect_eq(t, app.shop.said, "named", "with nothing to say, its id")
    testing.expect_eq(t, app.shop.level, 9, "which is no number")
    app.shop.gold = 2
    driver.yield(ctx, 2)
    tray :: ui.find(&app.ui, "s/tray").node
    testing.expect(t, !ui.takes_drop(&app.ui, tray, named), "and so can what's taken")
    return .Ok
}

drags_and_drops #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return drive(t, drags_test)
}
