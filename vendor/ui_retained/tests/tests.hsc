/**
 * vendor:ui_retained's tests, run with hemera --test here: apart from it, so a program using it doesn't also read the
 * test driver.
 */
package ui_retained_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import tiers from "std:tiers"
import layout from "std:ui/layout"
import imgui from "vendor:imgui"
import imgui_impl_cpu from "vendor:imgui/backends/cpu"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import ui_retained as ui from "vendor:ui_retained"
import ui_retained_automation as auto from "vendor:ui_retained/automation"

/** The package's tier: Allocating, as what it tests is. */
PACKAGE_TIER :: tiers.Tier.Allocating

/** A program: a UI, its actions, and what they did. */
App :: struct {
    ui : ui.Ui,
    actions : ui.Actions,
    /** The sum of what "count.add" was given. */
    count : i32,
    /** How many failures Actions.ran was told of. */
    failures : i32,
    /** Whether "count.add" can run. */
    locked : bool,
    /** The node "tree.remove" removes. */
    doomed : ui.Handle,
    /** What the Immediate node's function saw. */
    immediate_calls : i32,
    immediate_error : ui.TreeError?,
    immediate_at : imgui.ImVec2,
    /** Whether the program has an ImGui window of its own, "Own". */
    own_window : bool,
    /** How many nodes are added to the surface "crowd" each frame. */
    crowding : u32,
}

Add :: struct {
    amount : i32 = 1,
}

Nothing :: struct {}

app_of :: fn(data : rawptr) -> ptr[mut App] {
    return cast[ptr[mut App]](data)
}

add_run :: fn(call : ptr[mut ui.Call], params : ptr[Add]) -> ui.ActionError? {
    app :: app_of(call.app)
    if params.amount < 0 {
        return ui.action_error("can't add %", params.amount)
    }
    app.count += params.amount
    return null
}

add_enabled :: fn(app : rawptr) -> bool {
    return !app_of(app).locked
}

remove_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    app :: app_of(call.app)
    match ui.remove(&app.ui, app.doomed) {
        case Ok => return null
        case Error => return ui.action_error("it's gone")
    }
}

/** Shows what a node says once it's edited or checked. */
echo_run :: fn(call : ptr[mut ui.Call], params : ptr[Nothing]) -> ui.ActionError? {
    app :: app_of(call.app)
    echo :: ui.find(&app.ui, "main//echo").node
    _ = ui.set_text(&app.ui, echo, ui.text_of(&app.ui, call.event.node))
    return null
}

ran :: fn(call : ptr[mut ui.Call], action : ptr[ui.Action], params : rawptr, error : ptr[ui.ActionError]?) {
    if error is_some {
        app_of(call.app).failures += 1
    }
}

/** Add App.crowding nodes to the surface "crowd", which moves the UI's list of nodes as it grows. */
crowd :: fn(app : ptr[mut App]) {
    into :: ui.find(&app.ui, "crowd").node
    for added in cast[u32](0)..<app.crowding {
        name : u8[..]
        defer runtime.array_free(&name)
        runtime.array_add(&name, 'n')
        left := cast[u32](app.ui.nodes.count)
        loop {
            runtime.array_add(&name, '0' + cast[u8](left % 10))
            left /= 10
        }
        while left > 0
        _ = ui.add(&app.ui, into, string_of_bytes(name), ui.Spec.{})
    }
}

gui :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: driver.get_vars[App](ctx)
    crowd(app)
    ui.frame(&app.ui, ctx.ui_context)
    if app.own_window {
        _ = imgui.begin(ctx.ui_context, "Own")
        imgui.end(ctx.ui_context)
    }
    return .Ok
}

free_app :: fn(app : ptr[mut App]) {
    ui.free_ui(&app.ui)
    ui.free_actions(&app.actions)
}

/** Run a test over an empty UI with the actions registered, in a driver context of its own. */
run :: fn(t : ptr[mut testing.T], test : driver.ImGuiTestFunc) -> testing.Outcome {
    return driver.run_test_with_vars(
        t,
        driver.ImGuiTest.{category = "ui_retained", name = "ui_retained", gui_func = gui, test_func = test},
        App.{},
        free_app
    )
}

/** The app of a test, its UI made on its first use, and the steps to drive it. */
begin :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: driver.get_vars[App](ctx)
    app.actions.app = ctx.vars
    app.actions.ran = ran
    app.ui = ui.make(&app.actions)
    _ = ui.register(&app.actions, "count.add", add_run, add_enabled)
    _ = ui.register(&app.actions, "tree.remove", remove_run)
    _ = ui.register(&app.actions, "echo", echo_run)
    return app
}

/** A node that must be made. */
must :: fn(
    ctx : ptr[mut driver.ImGuiTestContext],
    made : Result[ui.Handle, ui.TreeError],
    location := #caller_location
) -> ui.Handle {
    match made {
        case Ok(handle) => return handle
        case Error(why) => {
            testing.note(&ctx.t, "%", why)
            testing.fail(&ctx.t, "a node to be added", location)
            return ui.Handle.{}
        }
    }
}

// ---- The tree

handles_go_stale_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main"))
    row :: must(ctx, ui.add(u, main, "row"))
    inner :: must(ctx, ui.add(u, row, "inner", ui.Spec.{kind = .Label, text = "hi"}))
    testing.expect_error(t, ui.add(u, main, "row"), ui.TreeError.DUPLICATE_ID, "ids are unique among siblings")
    testing.expect_error(t, ui.add(u, main, "a/b"), ui.TreeError.BAD_ID, "a slash would break paths")
    testing.expect_error(t, ui.add(u, main, ""), ui.TreeError.BAD_ID, "an id is something")
    testing.expect_error(t, ui.add(u, inner, "x"), ui.TreeError.NOT_A_BOX, "a label holds nothing")
    _ = must(ctx, ui.add(u, row, "row"))
    testing.expect_ok(t, ui.remove(u, row), "a node's removed")
    testing.expect(t, ui.get(u, row) is_none, "its handle finds nothing")
    testing.expect(t, ui.get(u, inner) is_none, "nor do its children's")
    testing.expect_error(t, ui.remove(u, row), ui.TreeError.NO_NODE, "it's removed once")
    again :: must(ctx, ui.add(u, main, "row"))
    testing.expect(t, ui.get(u, row) is_none, "a new node in its place isn't it")
    testing.expect(t, ui.get(u, again) is_some, "and has a handle of its own")
    testing.expect(t, !ui.set_text(u, inner, "x"), "a dead handle's changes say so")
    testing.expect(t, ui.get(u, ui.Handle.{}) is_none, "the zero handle is none's")
    return .Ok
}

handles_go_stale #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, handles_go_stale_test)
}

removing_keeps_siblings_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    for id in string.["a", "b", "c", "d"] {
        _ = must(ctx, ui.add(u, main, id))
    }
    for id in string.["main/b", "main/d", "main/a"] {
        testing.expect_ok(&ctx.t, ui.remove(u, ui.find(u, id).node), "a middle, a last and a first child are removed")
    }
    _ = must(ctx, ui.add(u, main, "e"))
    testing.expect_eq(&ctx.t, ui.find(u, "main/*").count, 2, "the others are left")
    c :: ui.find(u, "main/*").node
    testing.expect(&ctx.t, c.index == ui.find(u, "main/c").node.index, "in their order, the new one last")
    testing.expect_ok(&ctx.t, ui.remove_children(u, main), "all are removed")
    testing.expect_eq(&ctx.t, ui.find(u, "main/*").count, 0, "none are left")
    return .Ok
}

removing_keeps_siblings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, removing_keeps_siblings_test)
}

selects_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    row :: must(ctx, ui.add(u, main, "row", ui.Spec.{class = "tools"}))
    ok :: must(ctx, ui.add(u, row, "ok", ui.Spec.{kind = .Button, text = "Fine"}))
    other :: must(ctx, ui.add_surface(u, "other"))
    _ = must(ctx, ui.add(u, other, "ok", ui.Spec.{kind = .Button, text = "Also"}))
    for selector in string.[
        "main/row/ok",
        "main//ok",
        "main/*/ok",
        "//row/ok",
        "main//text=Fine",
        "//class=tools/kind=button"
    ] {
        found :: ui.find(u, selector)
        testing.expect(&ctx.t, found.count == 1 && found.node.index == ok.index, selector)
    }
    testing.expect_eq(&ctx.t, ui.find(u, "//ok").count, 2, "one that fits two finds both")
    for selector in string.["", "ok", "row", "main/ok", "main/row/", "/main", "main/row/ok/x"] {
        testing.expect_eq(&ctx.t, ui.find(u, selector).count, 0, "one that names nothing finds nothing")
    }
    return .Ok
}

selects #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, selects_test)
}

// ---- Layout and frames

places_nodes_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(
        ctx,
        ui.add_surface(
            u,
            "main",
            ui.Placement.{x = .Center, y = .End},
            ui.Spec.{
                width = layout.fixed(400),
                height = layout.fixed(100),
                direction = .Row,
                padding_x = 10,
                padding_y = 10,
                gap = 5,
            }
        )
    )
    left :: must(ctx, ui.add(u, main, "left", ui.Spec.{width = layout.fixed(50), height = layout.grow()}))
    right :: must(
        ctx,
        ui.add(u, main, "right", ui.Spec.{kind = .Button, text = "Go", width = layout.grow(), height = layout.grow()})
    )
    driver.yield(ctx)
    a :: ui.get(u, left) or_return .Error(.Failed)
    b :: ui.get(u, right) or_return .Error(.Failed)
    testing.expect_eq(&ctx.t, a.rect.min.x, 450, "a surface is centred on the display, its children inside its padding")
    testing.expect_eq(&ctx.t, a.rect.min.y, 710, "and at its bottom")
    testing.expect_eq(&ctx.t, b.rect.min.x, 505, "the next child's after a gap")
    testing.expect_eq(&ctx.t, b.rect.max.x, 830, "and grows to the padding")
    testing.expect_eq(&ctx.t, b.rect.max.y, 790, "both ways")
    info :: driver.item_info(ctx, "//main/right")
    testing.expect_eq(&ctx.t, info.id, b.imgui_id, "a node's path is its ImGui item's")
    testing.expect_eq(&ctx.t, info.rect_full.min.x, 505, "which is where the node is")
    return .Ok
}

places_nodes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, places_nodes_test)
}

wraps_labels_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{width = layout.fixed(120)}))
    long :: must(
        ctx,
        ui.add(u, main, "long", ui.Spec.{kind = .Label, text = "the quick brown fox jumps over the lazy dog"})
    )
    short :: must(ctx, ui.add(u, main, "short", ui.Spec.{kind = .Label, text = "one"}))
    driver.yield(ctx)
    line :: (ui.get(u, short) or_return .Error(.Failed)).h
    tall :: (ui.get(u, long) or_return .Error(.Failed)).h
    testing.expect(&ctx.t, line > 0 && tall >= 3 * line, "a label wraps to its box's width")
    _ = ui.set_text(u, long, "one")
    driver.yield(ctx)
    testing.expect_eq(
        &ctx.t,
        (ui.get(u, long) or_return .Error(.Failed)).h,
        line,
        "and is laid out again when its text changes"
    )
    _ = ui.set_hidden(u, long, true)
    driver.yield(ctx)
    testing.expect_eq(
        &ctx.t,
        (ui.get(u, short) or_return .Error(.Failed)).rect.min.y,
        12,
        "a hidden node takes no room"
    )
    return .Ok
}

wraps_labels #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, wraps_labels_test)
}

/** An allocator passing on to another, counting what's asked for but frees. */
Counting :: struct {
    under : runtime.Allocator,
    calls : i32,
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
    }
    return counting.under.function(counting.under.data, size, alignment, old_memory, old_size, location)
}

steady_frames_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    for i in 0..<40 {
        id :: strings.format("row%", i) or_else ""
        _ = must(
            ctx,
            ui.add(
                u,
                main,
                id,
                ui.Spec.{kind = if i % 2 == 0 { ui.NodeKind.Label } else { ui.NodeKind.Button }, text = "text"}
            )
        )
        runtime.free_array(string_bytes(id))
    }
    driver.yield(ctx, 3)
    before := u.layouts
    order :: u.order.capacity
    driver.yield(ctx, 20)
    testing.expect_eq(&ctx.t, u.layouts, before, "a tree that doesn't change isn't laid out again")
    testing.expect_eq(&ctx.t, u.order.capacity, order, "and its arrays don't grow")
    counting :: new(Counting)
    counting.under = context.allocator
    push_context watched (allocator = runtime.Allocator.{function = counted, data = counting}) {
        driver.yield(ctx, 20)
    }
    testing.expect_eq(&ctx.t, counting.calls, 0, "a frame that changes nothing allocates nothing")
    push_context watched (allocator = runtime.Allocator.{function = counted, data = counting}) {
        _ = ui.set_text(u, ui.find(u, "main/row3").node, "other")
    }
    testing.expect_eq(&ctx.t, counting.calls, 1, "which the count would show")
    free(counting)
    driver.yield(ctx)
    before = u.layouts
    ctx.ui_context.io.display_size = f32.[900, 700]
    driver.yield(ctx, 2)
    testing.expect_eq(&ctx.t, u.layouts, before + 1, "a new display size lays it out once")
    return .Ok
}

steady_frames #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, steady_frames_test)
}

// ---- Events and actions

clicks_run_actions_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main"))
    five :: must(ctx, ui.add(u, main, "five", ui.Spec.{kind = .Button, text = "Add five"}))
    bad :: must(ctx, ui.add(u, main, "bad", ui.Spec.{kind = .Button, text = "Add less"}))
    testing.expect_ok(t, ui.bind(u, five, .Clicked, "count.add", Add.{amount = 5}), "an action's bound")
    testing.expect_ok(t, ui.bind(u, bad, .Clicked, "count.add", Add.{amount = -1}), "and another")
    testing.expect_error(
        t,
        ui.bind(u, five, .Clicked, "count.sub", Add.{}),
        ui.ActionFault.UNKNOWN,
        "but not one there isn't"
    )
    testing.expect_error(
        t,
        ui.bind(u, five, .Clicked, "count.add", Nothing.{}),
        ui.ActionFault.WRONG_PARAMS,
        "or with another's parameters"
    )
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main/five")?
    testing.expect_eq(t, app.count, 5, "a click runs its action with its parameters")
    auto.click(&steps, "main/five")?
    testing.expect_eq(t, app.count, 10, "each time")
    auto.click(&steps, "main/bad")?
    testing.expect_eq(t, app.failures, 1, "a failure's told to Actions.ran")
    testing.expect_eq(t, app.count, 10, "and nothing's added")
    app.locked = true
    auto.wait(&steps, "main/five", .Disabled)?
    driver.mouse_click(ctx)
    testing.expect_eq(t, app.count, 10, "a disabled action's button does nothing")
    testing.expect_error(
        t,
        ui.call_action(&app.actions, "count.add", Add.{}),
        ui.ActionFault.DISABLED,
        "nor does a call"
    )
    app.locked = false
    testing.expect_ok(t, ui.call_action(&app.actions, "count.add", Add.{}), "an action's called by name")
    testing.expect_eq(t, app.count, 11, "with its defaults")
    return .Ok
}

clicks_run_actions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, clicks_run_actions_test)
}

removes_itself_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    app.doomed = must(ctx, ui.add(u, main, "gone", ui.Spec.{kind = .Button, text = "Remove me"}))
    testing.expect_ok(&ctx.t, ui.bind(u, app.doomed, .Clicked, "tree.remove", Nothing.{}), "bound")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main/gone")?
    auto.wait(&steps, "main/gone", .Absent)?
    testing.expect_eq(&ctx.t, app.failures, 0, "an action can remove the node it came from")
    return .Ok
}

removes_itself #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, removes_itself_test)
}

checks_and_types_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main"))
    check :: must(ctx, ui.add(u, main, "check", ui.Spec.{kind = .Checkbox, text = "Loud"}))
    name :: must(ctx, ui.add(u, main, "name", ui.Spec.{kind = .TextInput, text = "Ada", capacity = 8}))
    _ = must(ctx, ui.add(u, main, "echo", ui.Spec.{kind = .Label}))
    testing.expect_ok(t, ui.bind(u, name, .Changed, "echo", Nothing.{}), "bound")
    testing.expect_ok(t, ui.bind(u, name, .Submitted, "count.add", Add.{}), "bound")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main/check")?
    auto.wait(&steps, "main/check", .Checked)?
    testing.expect(t, (ui.get(u, check) or_return .Error(.Failed)).checked, "a click checks it")
    auto.click(&steps, "main/check")?
    auto.wait(&steps, "main/check", .Unchecked)?
    auto.wait_text(&steps, "main/name", "Ada")?
    auto.type_into(&steps, "main/name", "Grace")?
    auto.wait_text(&steps, "main/echo", "Grace")?
    testing.expect_eq(t, app.count, 0, "typing isn't submitting")
    auto.press(&steps, .Enter)
    testing.expect_eq(t, app.count, 1, "Enter is")
    auto.click(&steps, "main/name")?
    auto.wait(&steps, "main/name", .Focused)?
    _ = ui.set_text(u, name, "new")
    driver.yield(ctx, 3)
    driver.key_chars(ctx, "er")
    auto.wait_text(&steps, "main/name", "newer")?
    auto.press(&steps, .Enter)
    _ = ui.set_text(u, name, "caf\u{e9}s are open")
    testing.expect(t, strings.equal(ui.text_of(u, name), "caf\u{e9}s a"), "text is cut at its capacity")
    _ = ui.set_text(u, name, "1234567\u{e9}")
    testing.expect(t, strings.equal(ui.text_of(u, name), "1234567"), "but never inside a character")
    return .Ok
}

checks_and_types #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, checks_and_types_test)
}

scrolls_into_view_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    list :: must(
        ctx,
        ui.add(u, main, "list", ui.Spec.{kind = .Scroll, width = layout.fixed(200), height = layout.fixed(100)})
    )
    for i in 0..<30 {
        id :: strings.format("item%", i) or_else ""
        item :: must(ctx, ui.add(u, list, id, ui.Spec.{kind = .Button, text = id, width = layout.grow()}))
        testing.expect_ok(&ctx.t, ui.bind(u, item, .Clicked, "count.add", Add.{amount = cast[i32](i)}), "bound")
        runtime.free_array(string_bytes(id))
    }
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main//item27")?
    testing.expect_eq(&ctx.t, app.count, 27, "a button far down a list is scrolled to and clicked")
    auto.click(&steps, "main//item1")?
    testing.expect_eq(&ctx.t, app.count, 28, "and one far up")
    item :: ui.get(u, ui.find(u, "main//item1").node) or_return .Error(.Failed)
    testing.expect_eq(
        &ctx.t,
        item.w,
        200 - ctx.ui_context.style.scrollbar_size,
        "its items leave room for the scroll bar"
    )
    return .Ok
}

scrolls_into_view #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, scrolls_into_view_test)
}

immediate_gui :: fn(g : ptr[mut imgui.ImGuiContext], u : ptr[mut ui.Ui], node : ui.Handle, user : rawptr) {
    app :: app_of(user)
    app.immediate_calls += 1
    app.immediate_at = imgui.get_cursor_screen_pos(g)
    match ui.add(u, node, "x") {
        case Ok => {}
        case Error(why) => app.immediate_error = why
    }
    if imgui.button(g, "Raw") {
        ui.emit(u, node, .Clicked)
    }
}

hosts_immediate_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    view :: must(
        ctx,
        ui.add(
            u,
            main,
            "view",
            ui.Spec.{
                kind = .Immediate,
                width = layout.fixed(300),
                height = layout.fixed(200),
                immediate = immediate_gui,
                user = ctx.vars,
            }
        )
    )
    testing.expect_ok(&ctx.t, ui.bind(u, view, .Clicked, "count.add", Add.{amount = 3}), "bound")
    driver.yield(ctx)
    testing.expect(&ctx.t, app.immediate_calls > 0, "its function's called")
    testing.expect_eq(&ctx.t, app.immediate_at.x, 12, "with the cursor at its corner")
    driver.item_click(ctx, "//main/view/Raw")
    driver.yield(ctx)
    testing.expect_eq(&ctx.t, app.count, 3, "an event it emits runs the node's action")
    ui.emit(u, view, .Clicked)
    testing.expect_eq(&ctx.t, app.count, 3, "one emitted outside a frame waits")
    driver.yield(ctx)
    testing.expect_eq(&ctx.t, app.count, 6, "for the next")
    driver.yield(ctx)
    testing.expect_eq(&ctx.t, app.count, 6, "and runs its action once")
    app.locked = true
    ui.emit(u, view, .Clicked)
    driver.yield(ctx)
    testing.expect_eq(&ctx.t, app.count, 6, "and not while the action's disabled")
    return .Ok
}

hosts_immediate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, hosts_immediate_test)
}

// ---- Theme

themes_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    t :: &ctx.t
    theme := ui.Theme.{}
    defer ui.free_theme(&theme)
    ui.set_token(&theme, "accent", ui.rgba(1, 2, 3))
    ui.add_rule(&theme, ui.Rule.{kind = .Button, style = ui.Style.{background = ui.token("accent"), padding_x = 7}})
    ui.add_rule(&theme, ui.Rule.{class = "big", style = ui.Style.{padding_x = 20}})
    ui.add_rule(
        &theme,
        ui.Rule.{kind = .Button, states = ui.States_Hovered, style = ui.Style.{corner = 9, padding_x = 99}}
    )
    ui.add_rule(&theme, ui.Rule.{kind = .Label, style = ui.Style.{text = ui.token("typo")}})
    plain :: ui.look_of(&theme, .Button, "", ui.States_None)
    testing.expect_eq(t, plain.background, ui.rgba(1, 2, 3).colour, "a token's its colour")
    testing.expect_eq(t, plain.padding_x, 7, "a kind's rule fits it")
    testing.expect_eq(
        t,
        ui.look_of(&theme, .Button, "big", ui.States_None).padding_x,
        20,
        "a later rule is over an earlier one"
    )
    hovered :: ui.look_of(&theme, .Button, "", ui.States_Hovered | ui.States_Held)
    testing.expect_eq(t, hovered.corner, 9, "a state's rule fits a node in others too")
    testing.expect_eq(t, hovered.padding_x, 7, "but moves nothing")
    testing.expect_eq(
        t,
        ui.look_of(&theme, .Label, "", ui.States_None).text,
        ui.MISSING_COLOUR,
        "a missing token shows"
    )
    ui.set_token(&theme, "accent", ui.rgba(4, 5, 6))
    testing.expect_eq(
        t,
        ui.look_of(&theme, .Button, "", ui.States_None).background,
        ui.rgba(4, 5, 6).colour,
        "a token changes everywhere"
    )
    return .Ok
}

themes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, themes_test)
}

scrolls_a_surface_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{kind = .Scroll, height = layout.fixed(100)}))
    for id in string.["a", "b", "c"] {
        _ = must(ctx, ui.add(u, main, id, ui.Spec.{height = layout.fixed(90)}))
    }
    last :: must(ctx, ui.add(u, main, "last", ui.Spec.{kind = .Button, text = "Last"}))
    testing.expect_ok(&ctx.t, ui.bind(u, last, .Clicked, "count.add", Add.{}), "bound")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main/last")?
    testing.expect_eq(&ctx.t, app.count, 1, "a surface can be a scroll area")
    return .Ok
}

scrolls_a_surface #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, scrolls_a_surface_test)
}

/** Whether a rectangle's corner is here, near enough for floats. */
starts_at :: fn(node : ptr[ui.Node], x : f32, y : f32) -> bool {
    dx :: node.rect.min.x - x
    dy :: node.rect.min.y - y
    return dx * dx + dy * dy < 0.01
}

attaches_a_menu_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(
        ctx,
        ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{width = layout.fixed(600), height = layout.fixed(300)})
    )
    list :: must(
        ctx,
        ui.add(u, main, "list", ui.Spec.{kind = .Scroll, width = layout.fixed(200), height = layout.fixed(100)})
    )
    _ = must(ctx, ui.add(u, list, "space", ui.Spec.{height = layout.fixed(50)}))
    open :: must(ctx, ui.add(u, list, "open", ui.Spec.{kind = .Button, text = "Open"}))
    _ = must(ctx, ui.add(u, list, "tall", ui.Spec.{height = layout.fixed(400)}))
    under :: must(
        ctx,
        ui.add(
            u,
            main,
            "under",
            ui.Spec.{kind = .Button, text = "Under", width = layout.fixed(450), height = layout.fixed(120)}
        )
    )
    testing.expect_ok(t, ui.bind(u, under, .Clicked, "count.add", Add.{amount = 100}), "bound")
    menu :: must(
        ctx,
        ui.add_surface(
            u,
            "menu",
            ui.Placement.{layer = .Front, attached = open, float = layout.Float.{shift_y = 3}},
            ui.Spec.{hidden = true}
        )
    )
    tall :: must(ctx, ui.add(u, menu, "tall", ui.Spec.{height = layout.fixed(60)}))
    pick :: must(ctx, ui.add(u, menu, "pick", ui.Spec.{kind = .Button, text = "Pick something long"}))
    testing.expect_ok(t, ui.bind(u, pick, .Clicked, "count.add", Add.{}), "bound")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.wait(&steps, "menu/pick", .Hidden)?
    _ = ui.set_hidden(u, menu, false)
    auto.wait(&steps, "menu/pick", .Enabled)?
    button :: (ui.get(u, open) or_return .Error(.Failed)).rect
    placed :: ui.get(u, menu) or_return .Error(.Failed)
    testing.expect(t, starts_at(placed, button.min.x, button.max.y + 3), "a menu hangs under its button")
    testing.expect(t, placed.w > button.max.x - button.min.x, "as wide as its own content")
    // It's over the button in main; a click on main mustn't change that
    auto.click(&steps, "main/under")?
    testing.expect_eq(t, app.count, 100, "main can still be clicked beside it")
    auto.click(&steps, "menu/pick")?
    testing.expect_eq(t, app.count, 101, "but it's never over the menu")

    driver.mouse_move_to_pos(ctx, f32.[30, 20])
    driver.mouse_wheel_y(ctx, -1)
    driver.yield(ctx, 2)
    moved :: (ui.get(u, open) or_return .Error(.Failed)).rect
    testing.expect(t, moved.min.y < button.min.y, "the list scrolls")
    testing.expect(
        t,
        starts_at(ui.get(u, menu) or_return .Error(.Failed), moved.min.x, moved.max.y + 3),
        "and the menu goes with its button"
    )
    layouts :: u.layouts
    driver.mouse_wheel_y(ctx, -5)
    driver.yield(ctx, 2)
    testing.expect(t, !auto.holds(&steps, "menu/pick", .Shown), "until that's scrolled out of its list")
    testing.expect_eq(t, u.layouts, layouts, "with nothing laid out again")
    driver.mouse_wheel_y(ctx, 9)
    auto.wait(&steps, "menu/pick", .Shown)?

    testing.expect(
        t,
        ui.set_placement(u, menu, ui.Placement.{attached = under, float = layout.Float.{at_x = .End, at_y = .Start}}),
        "it can be attached to another"
    )
    testing.expect(t, !ui.set_placement(u, pick, ui.Placement.{}), "but only a surface is placed")
    driver.yield(ctx)
    beside :: (ui.get(u, under) or_return .Error(.Failed)).rect
    testing.expect(
        t,
        starts_at(ui.get(u, menu) or_return .Error(.Failed), beside.max.x, beside.min.y),
        "at its other side"
    )
    testing.expect_ok(t, ui.remove(u, under), "the node's removed")
    auto.wait(&steps, "menu/pick", .Hidden)?
    testing.expect(t, ui.get(u, tall) is_some, "what's attached to a node that's gone isn't shown, but is kept")
    return .Ok
}

attaches_a_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, attaches_a_menu_test)
}

scales_typed_text_once_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    label :: must(ctx, ui.add(u, main, "label", ui.Spec.{text = "Ada", kind = .Label}))
    name :: must(ctx, ui.add(u, main, "name", ui.Spec.{kind = .TextInput, text = "Ada", padding_y = 0}))
    ctx.ui_context.style.font_scale_main = 2
    driver.yield(ctx, 3)
    // ImGui's own item is as high as its text, as the node was measured to be
    shown :: ui.get(u, name) or_return .Error(.Failed)
    beside :: ui.get(u, label) or_return .Error(.Failed)
    testing.expect_eq(&ctx.t, shown.h, beside.h, "both are a line high")
    imgui.push_font(ctx.ui_context, null, ui.size_to_push(ctx.ui_context, ctx.ui_context.font_size))
    pushed :: ctx.ui_context.font_size
    imgui.pop_font(ctx.ui_context)
    testing.expect_eq(&ctx.t, pushed, ctx.ui_context.font_size, "pushed, it's the size it was")
    ctx.ui_context.style.font_scale_main = 1
    return .Ok
}

scales_typed_text_once #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, scales_typed_text_once_test)
}

/** What an Immediate node's function found ImGui's font size to be. */
note_font :: fn(g : ptr[mut imgui.ImGuiContext], u : ptr[mut ui.Ui], node : ui.Handle, user : rawptr) {
    app_of(user).immediate_at.x = g.font_size
}

scales_everything_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main"))
    label :: must(ctx, ui.add(u, main, "label", ui.Spec.{kind = .Label, text = "Some text"}))
    button :: must(ctx, ui.add(u, main, "button", ui.Spec.{kind = .Button, text = "Go", padding_x = 7}))
    wide := ui.Spec.{kind = .Immediate, width = layout.fixed(50), height = layout.fixed(20)}
    wide.immediate = note_font
    wide.user = ctx.vars
    view :: must(ctx, ui.add(u, main, "view", wide))
    menu :: must(
        ctx,
        ui.add_surface(u, "menu", ui.Placement.{attached = button, float = layout.Float.{shift_x = 5, shift_y = 3}})
    )
    _ = must(ctx, ui.add(u, menu, "item", ui.Spec.{kind = .Label, text = "Item"}))
    testing.expect_ok(t, ui.bind(u, button, .Clicked, "count.add", Add.{}), "bound")
    driver.yield(ctx, 2)
    before :: ui.get(u, button) or_return .Error(.Failed)
    was :: before^
    text :: ui.get(u, label) or_return .Error(.Failed)
    text_was :: text^
    font :: app.immediate_at.x
    layouts :: u.layouts
    ui.set_scale(u, 2)
    driver.yield(ctx, 2)
    testing.expect_eq(t, u.layouts, layouts + 1, "laid out once for it")
    now :: ui.get(u, button) or_return .Error(.Failed)
    testing.expect_eq(t, now.h, was.h * 2, "a button's twice as high")
    testing.expect_eq(t, now.rect.min.y, was.rect.min.y * 2, "and twice as far down")
    testing.expect_eq(t, now.look.padding_x, 14, "its own padding's scaled")
    text_now :: ui.get(u, label) or_return .Error(.Failed)
    testing.expect(t, near(text_now.w, text_was.w * 2, 3), "text's twice as wide")
    seen :: ui.get(u, view) or_return .Error(.Failed)
    testing.expect_eq(t, seen.w, 100, "a fixed width")
    testing.expect_eq(t, app.immediate_at.x, font * 2, "what's submitted by hand has text as large")
    hung :: ui.get(u, menu) or_return .Error(.Failed)
    testing.expect_eq(t, hung.rect.min.x, now.rect.min.x + 10, "a shift across")
    testing.expect_eq(t, hung.rect.min.y, now.rect.max.y + 6, "and down")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main/button")?
    testing.expect_eq(t, app.count, 1, "it's clicked where it is")
    testing.expect_eq(t, ctx.ui_context.font_size, font, "ImGui's own font's as it was")
    ui.set_scale(u, 0)
    testing.expect_eq(t, u.scale, ui.MIN_SCALE, "never nothing")
    testing.expect_eq(t, ui.scale_to_fit(f32.[1920, 800], f32.[1280, 400]), 1.5, "the narrower way decides")
    return .Ok
}

scales_everything #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, scales_everything_test)
}

/** Whether an ImGui window was on show in the last whole frame; in this one, the fallback one's open until it ends. */
window_shown :: fn(g : ptr[mut imgui.ImGuiContext], name : string) -> bool {
    window :: imgui.find_window_by_name(g, name) or_return false
    return window.was_active
}

/** Scaling text reads the current window's scale, which mustn't count as putting something in ImGui's fallback one. */
scales_without_the_fallback_window_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    _ = must(ctx, ui.add(u, main, "label", ui.Spec.{kind = .Label, text = "Some text"}))
    driver.yield(ctx, 2)
    testing.expect(&ctx.t, !window_shown(ctx.ui_context, "Debug##Default"), "it isn't shown unscaled")
    ui.set_scale(u, 1.5)
    driver.yield(ctx, 2)
    testing.expect(&ctx.t, !window_shown(ctx.ui_context, "Debug##Default"), "nor scaled")
    return .Ok
}

scales_without_the_fallback_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, scales_without_the_fallback_window_test)
}

/** ImGui's windows are whole pixels, so one that's a fraction over has to hold the last of it. */
holds_a_fraction_of_a_pixel_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    size := ui.Spec.{width = layout.fixed(51.25), height = layout.fixed(26.25)}
    main :: must(ctx, ui.add_surface(u, "main", ui.Placement.{}, size))
    driver.yield(ctx, 2)
    made :: ui.get(u, main) or_return .Error(.Failed)
    window :: imgui.find_window_by_name(ctx.ui_context, made.id) or_return .Error(.Failed)
    testing.expect_eq(&ctx.t, window.size.x, 52, "its window has all its width")
    testing.expect_eq(&ctx.t, window.size.y, 27, "and all its height")
    return .Ok
}

holds_a_fraction_of_a_pixel #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, holds_a_fraction_of_a_pixel_test)
}

completes_while_typing_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    name :: must(ctx, ui.add(u, main, "name", ui.Spec.{kind = .TextInput}))
    list :: must(
        ctx,
        ui.add_surface(u, "list", ui.Placement.{layer = .Front, attached = name}, ui.Spec.{hidden = true})
    )
    _ = must(ctx, ui.add(u, list, "ada", ui.Spec.{kind = .Button, text = "Ada"}))
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.type_into(&steps, "main/name", "A")?
    _ = ui.set_hidden(u, list, false)
    auto.wait(&steps, "list/ada", .Shown)?
    driver.yield(ctx, 2)
    driver.key_chars(ctx, "da")
    auto.wait_text(&steps, "main/name", "Ada")?
    testing.expect(&ctx.t, auto.holds(&steps, "main/name", .Focused), "a list appearing doesn't take the keyboard")
    return .Ok
}

completes_while_typing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, completes_while_typing_test)
}

attaches_in_any_order_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    last :: must(
        ctx,
        ui.add_surface(u, "last", ui.Placement.{}, ui.Spec.{width = layout.grow(), height = layout.fixed(10)})
    )
    middle :: must(
        ctx,
        ui.add_surface(u, "middle", ui.Placement.{}, ui.Spec.{width = layout.percent(50, 7), height = layout.fixed(10)})
    )
    first :: must(
        ctx,
        ui.add_surface(
            u,
            "first",
            ui.Placement.{x = .End, y = .End},
            ui.Spec.{width = layout.fixed(100), height = layout.fixed(10)}
        )
    )
    _ = ui.set_placement(u, last, ui.Placement.{attached = middle})
    _ = ui.set_placement(u, middle, ui.Placement.{attached = first})
    driver.yield(ctx, 2)
    a :: ui.get(u, middle) or_return .Error(.Failed)
    b :: ui.get(u, last) or_return .Error(.Failed)
    testing.expect_eq(t, a.w, 57, "a percent is of the node's it's attached to")
    testing.expect(t, starts_at(a, 1180, 780), "with no room under it, it goes over")
    testing.expect_eq(t, b.w, 57, "one that grows is as wide as its node")
    testing.expect(t, starts_at(b, 1180, 790), "and a chain's followed, however it was made")
    _ = ui.set_placement(u, first, ui.Placement.{attached = last})
    driver.yield(ctx, 2)
    testing.expect_eq(t, u.shown_surfaces.count, 0, "those attached to each other aren't shown")
    return .Ok
}

attaches_in_any_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, attaches_in_any_order_test)
}

overlays_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(
        ctx,
        ui.add_surface(
            u,
            "main",
            ui.Placement.{},
            ui.Spec.{
                width = layout.fixed(200),
                height = layout.fixed(200),
                direction = .Overlay,
                padding_x = 0,
                padding_y = 0,
            }
        )
    )
    card :: must(
        ctx,
        ui.add(u, main, "card", ui.Spec.{kind = .Button, text = "Card", width = layout.grow(), height = layout.grow()})
    )
    close :: must(
        ctx,
        ui.add(
            u,
            main,
            "close",
            ui.Spec.{
                kind = .Button,
                text = "x",
                width = layout.fixed(20),
                height = layout.fixed(20),
                anchor_x = .End,
                shift_x = -5,
                shift_y = 5,
            }
        )
    )
    testing.expect_ok(t, ui.bind(u, card, .Clicked, "count.add", Add.{amount = 100}), "bound")
    testing.expect_ok(t, ui.bind(u, close, .Clicked, "count.add", Add.{}), "bound")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.click(&steps, "main/close")?
    testing.expect(t, starts_at(ui.get(u, close) or_return .Error(.Failed), 175, 5), "a node's anchored to a corner")
    testing.expect_eq(t, app.count, 1, "and is what's clicked where it's over another")
    auto.click(&steps, "main/card")?
    testing.expect_eq(t, app.count, 101, "which is clicked beside it")
    return .Ok
}

overlays #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, overlays_test)
}

/** Press and let go of the mouse somewhere, and let what it closes be laid out. */
click_at :: fn(ctx : ptr[mut driver.ImGuiTestContext], x : f32, y : f32) {
    driver.mouse_move_to_pos(ctx, f32.[x, y])
    driver.mouse_click(ctx)
    driver.yield(ctx, 2)
}

/** Toggles the surface it's bound with. */
Toggled :: struct {
    surface : ui.Handle,
}

toggle_run :: fn(call : ptr[mut ui.Call], params : ptr[Toggled]) -> ui.ActionError? {
    u :: &app_of(call.app).ui
    surface :: ui.get(u, params.surface) or_return ui.action_error("it's gone")
    _ = ui.set_hidden(u, params.surface, !surface.hidden)
    return null
}

/**
 * A surface "main" 600 by 300 with a button "open" and a text input "name"; a menu "menu" under the button, which
 * toggles it; and "sub", which "menu/more" toggles, beside it. Both close by themselves, adding 1 to the count.
 */
make_menus :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> ptr[mut App] {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    _ = ui.register(&app.actions, "surface.toggle", toggle_run)
    main :: must(
        ctx,
        ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{width = layout.fixed(600), height = layout.fixed(300)})
    )
    open :: must(ctx, ui.add(u, main, "open", ui.Spec.{kind = .Button, text = "Open"}))
    _ = must(ctx, ui.add(u, main, "name", ui.Spec.{kind = .TextInput, width = layout.fixed(400), text = "Ada"}))
    menu :: must(
        ctx,
        ui.add_surface(
            u,
            "menu",
            ui.Placement.{layer = .Front, attached = open, closes = true, focus = true},
            ui.Spec.{hidden = true}
        )
    )
    more :: must(ctx, ui.add(u, menu, "more", ui.Spec.{kind = .Button, text = "More"}))
    sub :: must(
        ctx,
        ui.add_surface(
            u,
            "sub",
            ui.Placement.{
                layer = .Front,
                attached = more,
                float = layout.Float.{at_x = .End, at_y = .Start, shift_x = 20},
                closes = true,
            },
            ui.Spec.{hidden = true}
        )
    )
    _ = must(ctx, ui.add(u, sub, "pick", ui.Spec.{kind = .Button, text = "Pick"}))
    testing.expect_ok(t, ui.bind(u, open, .Clicked, "surface.toggle", Toggled.{surface = menu}), "bound")
    testing.expect_ok(t, ui.bind(u, more, .Clicked, "surface.toggle", Toggled.{surface = sub}), "bound")
    testing.expect_ok(t, ui.bind(u, menu, .Closed, "count.add", Add.{}), "bound")
    testing.expect_ok(t, ui.bind(u, sub, .Closed, "count.add", Add.{}), "bound")
    return app
}

closes_menus_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: make_menus(ctx)
    t :: &ctx.t
    steps := auto.Steps.{ctx = ctx, ui = &app.ui}
    auto.click(&steps, "main/open")?
    auto.click(&steps, "menu/more")?
    auto.wait(&steps, "sub/pick", .Enabled)?
    auto.click(&steps, "sub/pick")?
    testing.expect(t, auto.holds(&steps, "sub/pick", .Shown), "a press in a menu's menu closes neither")
    testing.expect_eq(t, app.count, 0, "and nothing's said")
    auto.press(&steps, .Escape)
    auto.wait(&steps, "sub/pick", .Hidden)?
    testing.expect(t, auto.holds(&steps, "menu/more", .Shown), "Escape closes the last opened alone")
    testing.expect_eq(t, app.count, 1, "with a Closed event")
    auto.click(&steps, "menu/more")?
    auto.wait(&steps, "sub/pick", .Shown)?
    click_at(ctx, 500, 250)
    testing.expect(
        t,
        auto.holds(&steps, "menu/more", .Hidden) && auto.holds(&steps, "sub/pick", .Hidden),
        "a press outside closes both"
    )
    testing.expect_eq(t, app.count, 3, "each once")

    auto.click(&steps, "main/open")?
    auto.wait(&steps, "menu/more", .Enabled)?
    driver.yield(ctx, 3)
    testing.expect(t, auto.holds(&steps, "sub/pick", .Hidden), "opened again, a menu's menu isn't")
    window :: ctx.ui_context.nav_window or_return .Error(.Failed)
    testing.expect_eq(
        t,
        window.id,
        ui.node_at(&app.ui, ui.find(&app.ui, "menu").node.index).imgui_id,
        "a menu has the keyboard"
    )
    auto.click(&steps, "menu/more")?
    auto.click(&steps, "main/open")?
    auto.wait(&steps, "menu/more", .Hidden)?
    driver.yield(ctx, 3)
    testing.expect(t, auto.holds(&steps, "menu/more", .Hidden), "a menu's button closes it, and it stays closed")
    testing.expect(
        t,
        (ui.get(&app.ui, ui.find(&app.ui, "sub").node) or_return .Error(.Failed)).hidden,
        "with what was attached to it"
    )
    testing.expect_eq(t, app.count, 4, "which closed by itself, as the menu, hidden by the program, didn't")
    auto.click(&steps, "main/open")?
    auto.click(&steps, "menu/more")?
    auto.wait(&steps, "sub/pick", .Shown)?
    _ = ui.set_hidden(&app.ui, ui.find(&app.ui, "menu").node, true)
    driver.yield(ctx, 2)
    testing.expect_eq(t, app.count, 5, "a menu's menu closes with it, however it's hidden")
    _ = ui.set_hidden(&app.ui, ui.find(&app.ui, "menu").node, false)
    auto.wait(&steps, "menu/more", .Shown)?
    testing.expect(t, auto.holds(&steps, "sub/pick", .Hidden), "and doesn't come back with it")
    return .Ok
}

closes_menus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, closes_menus_test)
}

gives_escape_to_one_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: make_menus(ctx)
    u :: &app.ui
    t :: &ctx.t
    name :: ui.find(u, "main/name").node
    menu :: ui.find(u, "menu").node
    _ = must(ctx, ui.add(u, menu, "filter", ui.Spec.{kind = .TextInput, text = "all"}))
    _ = ui.set_placement(u, menu, ui.Placement.{layer = .Front, attached = name, closes = true})
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.type_into(&steps, "main/name", "Grace")?
    _ = ui.set_hidden(u, menu, false)
    auto.wait(&steps, "menu/more", .Shown)?
    auto.press(&steps, .Escape)
    auto.wait(&steps, "menu/more", .Hidden)?
    auto.wait_text(&steps, "main/name", "Grace")?
    testing.expect(
        t,
        auto.holds(&steps, "main/name", .Focused),
        "Escape closes a list without undoing what's typed beside it"
    )
    _ = ui.set_hidden(u, menu, false)
    auto.type_into(&steps, "menu/filter", "some")?
    auto.press(&steps, .Escape)
    auto.wait_text(&steps, "menu/filter", "all")?
    testing.expect(t, auto.holds(&steps, "menu/filter", .Shown), "but undoes what's typed in it first")
    auto.press(&steps, .Escape)
    auto.wait(&steps, "menu/filter", .Hidden)?
    return .Ok
}

gives_escape_to_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, gives_escape_to_one_test)
}

shows_tooltips_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(
        ctx,
        ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{width = layout.fixed(600), height = layout.fixed(300)})
    )
    save :: must(ctx, ui.add(u, main, "save", ui.Spec.{kind = .Button, text = "Save", disabled = true}))
    testing.expect_ok(t, ui.set_tooltip(u, save, "Nothing to save"), "a tooltip's given")
    steps := auto.Steps.{ctx = ctx, ui = u}
    tip :: "//class=tooltip/text"
    driver.mouse_move_to_pos(ctx, f32.[400, 200])
    auto.wait(&steps, "main/save", .Shown)?
    testing.expect(t, !auto.holds(&steps, tip, .Shown), "it isn't shown at first")
    auto.hover(&steps, "main/save")?
    driver.yield(ctx, 10)
    testing.expect(t, !auto.holds(&steps, tip, .Shown), "nor at once")
    layouts :: u.layouts
    auto.wait(&steps, tip, .Shown)?
    rect :: (ui.get(u, save) or_return .Error(.Failed)).rect
    shown :: ui.get(u, ui.find(u, "//class=tooltip").node) or_return .Error(.Failed)
    testing.expect(
        t,
        starts_at(shown, rect.min.x, rect.max.y + 4),
        "but under its node, though that's disabled, after a while"
    )
    driver.yield(ctx, 60)
    testing.expect(t, auto.holds(&steps, tip, .Shown), "for as long as the mouse is there")
    driver.mouse_move_to_pos(ctx, f32.[400, 200])
    driver.yield(ctx, 2)
    testing.expect(t, !auto.holds(&steps, tip, .Shown), "and no longer")
    testing.expect_eq(t, u.layouts, layouts, "with nothing laid out again")
    testing.expect_ok(t, ui.set_tooltip(u, save, "Saved"), "it's changed")
    testing.expect_eq(t, ui.find(u, "//text=Saved").count, 1, "in place")
    testing.expect_eq(t, u.surfaces.count, 2, "with no second one")
    testing.expect_ok(t, ui.remove(u, save), "its node's removed")
    driver.yield(ctx)
    testing.expect_eq(t, u.surfaces.count, 1, "and it goes too")
    big :: must(
        ctx,
        ui.add(
            u,
            main,
            "big",
            ui.Spec.{kind = .Button, text = "Big", width = layout.fixed(200), height = layout.fixed(100)}
        )
    )
    over :: layout.Float.{at_x = .Center, at_y = .Center, from_x = .Center, from_y = .Center}
    about :: must(
        ctx,
        ui.add_surface(u, "about", ui.Placement.{attached = big, float = over, show = .Hovered, delay = 0.1})
    )
    _ = must(ctx, ui.add(u, about, "text", ui.Spec.{kind = .Label, text = "Over the mouse"}))
    auto.hover(&steps, "main/big")?
    auto.wait(&steps, "about/text", .Shown)?
    steady := true
    for each in 0..<20 {
        driver.yield(ctx)
        steady = steady && auto.holds(&steps, "about/text", .Shown)
    }
    testing.expect(t, steady, "a tooltip under the mouse doesn't take it from its node")
    driver.mouse_down(ctx)
    driver.yield(ctx, 2)
    testing.expect(t, !auto.holds(&steps, "about/text", .Shown), "a press hides it")
    driver.mouse_up(ctx)
    testing.expect_ok(t, ui.remove(u, big), "removed")
    driver.yield(ctx)
    testing.expect_ok(t, ui.set_tooltip(u, main, "Main"), "one's given")
    testing.expect_ok(t, ui.set_tooltip(u, main, ""), "and taken back")
    testing.expect_eq(t, u.surfaces.count, 1, "by no text")
    return .Ok
}

shows_tooltips #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, shows_tooltips_test)
}

asks_in_a_modal_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: make_menus(ctx)
    u :: &app.ui
    t :: &ctx.t
    centre :: ui.Placement.{x = .Center, y = .Center, modal = true}
    ask :: must(ctx, ui.add_surface(u, "ask", centre, ui.Spec.{hidden = true}))
    yes :: must(ctx, ui.add(u, ask, "yes", ui.Spec.{kind = .Button, text = "Yes"}))
    _ = must(ctx, ui.add(u, ask, "no", ui.Spec.{kind = .Button, text = "No"}))
    sure :: must(
        ctx,
        ui.add_surface(
            u,
            "sure",
            ui.Placement.{x = .Center, y = .Center, modal = true, closes = true},
            ui.Spec.{hidden = true}
        )
    )
    _ = must(ctx, ui.add(u, sure, "ok", ui.Spec.{kind = .Button, text = "I'm really quite sure about it"}))
    testing.expect_ok(t, ui.bind(u, yes, .Clicked, "surface.toggle", Toggled.{surface = sure}), "bound")
    testing.expect_ok(t, ui.set_tooltip(u, ui.find(u, "main/open").node, "Opens"), "a tooltip under it")
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.type_into(&steps, "main/name", "Grace")?
    auto.click(&steps, "main/open")?
    auto.wait(&steps, "menu/more", .Shown)?
    open :: (ui.get(u, ui.find(u, "main/open").node) or_return .Error(.Failed)).rect
    _ = ui.set_hidden(u, ask, false)
    auto.wait(&steps, "ask/no", .Enabled)?
    driver.yield(ctx, 2)

    click_at(ctx, (open.min.x + open.max.x) / 2, (open.min.y + open.max.y) / 2)
    driver.yield(ctx, 60)
    testing.expect(t, auto.holds(&steps, "menu/more", .Shown), "nothing under a modal's clicked, or closed")
    testing.expect(t, !auto.holds(&steps, "//class=tooltip", .Shown), "or hovered")
    driver.key_chars(ctx, "!")
    driver.yield(ctx, 2)
    testing.expect(t, auto.holds(&steps, "ask/no", .Shown), "a modal that doesn't close stays")
    auto.wait_text(&steps, "main/name", "Grace")?
    window :: ctx.ui_context.nav_window or_return .Error(.Failed)
    testing.expect_eq(
        t,
        window.id,
        (ui.get(u, ask) or_return .Error(.Failed)).imgui_id,
        "and has the keyboard, though its backdrop was clicked"
    )
    auto.press(&steps, .Escape)
    driver.yield(ctx, 2)
    testing.expect(
        t,
        auto.holds(&steps, "menu/more", .Shown) && auto.holds(&steps, "ask/no", .Shown),
        "Escape closes nothing under it"
    )

    auto.click(&steps, "ask/yes")?
    auto.click(&steps, "sure/ok")?
    testing.expect(t, auto.holds(&steps, "ask/no", .Shown), "a modal's opened over a modal")
    click_at(ctx, 5, 5)
    testing.expect(t, auto.holds(&steps, "sure/ok", .Hidden), "one that closes does, by a press on its backdrop")
    testing.expect(t, auto.holds(&steps, "ask/no", .Shown), "back to the one under it")
    auto.click(&steps, "ask/no")?
    _ = ui.set_hidden(u, ask, true)
    auto.wait(&steps, "ask/no", .Hidden)?
    auto.click(&steps, "menu/more")?
    auto.wait(&steps, "sub/pick", .Enabled)?
    testing.expect_eq(t, u.modals, 0, "and with none, all's as it was")
    return .Ok
}

asks_in_a_modal #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, asks_in_a_modal_test)
}

/** The colour of a target's pixel, as im_col32 gives it. */
pixel :: fn(target : ptr[imgui_impl_cpu.Target], x : usize, y : usize) -> u32 {
    at :: (y * target.width + x) * 4
    if at >= target.pixels.count {
        return 0
    }
    // Blue, green, red, alpha
    bytes :: target.pixels[at..]
    if bytes.count < 4 {
        return 0
    }
    return imgui.im_col32(bytes[2], bytes[1], bytes[0], bytes[3])
}

/** Draw a UI into a 200 by 100 target; null if there was nothing to draw. */
draw :: fn(
    g : ptr[mut imgui.ImGuiContext],
    u : ptr[mut ui.Ui],
    renderer : ptr[mut imgui_impl_cpu.Renderer],
    target : ptr[mut imgui_impl_cpu.Target]
) -> bool? {
    // Twice: a window's first frame may be hidden
    for each in 0..<2 {
        g.io.delta_time = 1.0 / 60.0
        imgui.new_frame(g)
        ui.frame(u, g)
        imgui.render(g)
        imgui_impl_cpu.target_clear(target, 200, 100, imgui.im_col32(255, 255, 255, 255))
        draw_data :: imgui.get_draw_data(g) or_return null
        imgui_impl_cpu.update_textures(renderer, draw_data)
        imgui_impl_cpu.render_draw_data(target, renderer, draw_data)
    }
    return true
}

/** A 16 by 16 texture, red inside and green for 4 pixels all round, that ImGui has the renderer upload. */
make_texture :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut imgui.ImTextureData] {
    made :: new(imgui.ImTextureData)
    imgui.texture_data_create(made, .RGBA32, 16, 16)
    for &byte, i in made.pixels {
        x :: i / 4 % 16
        y :: i / 64
        inside :: x >= 4 && x < 12 && y >= 4 && y < 12
        part :: i % 4
        on :: part == 3 || (part == 0 && inside) || (part == 1 && !inside)
        byte^ = if on { 255 } else { 0 }
    }
    imgui.register_user_texture(g, made)
    return made
}

RED : u32 : 0xff0000ff
GREEN : u32 : 0xff00ff00

draws_images #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: imgui.create_context()
    renderer : imgui_impl_cpu.Renderer
    imgui_impl_cpu.init(&renderer, &g.io)
    g.io.ini_filename = ""
    g.io.display_size = f32.[200, 100]
    texture :: make_texture(g)
    defer {
        imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
        imgui.unregister_user_texture(g, texture)
        imgui.destroy_context(g)
        imgui.free_texture_data(texture)
        free(texture)
    }
    u := ui.make()
    defer ui.free_ui(&u)
    ui.free_theme(&u.theme)
    u.theme = ui.Theme.{}
    ref :: imgui.ImTextureRef.{tex_data = texture}
    ui.set_image(&u, "tile", ui.Image.{texture = ref, size = f32.[16, 16]})
    ui.set_image(&u, "frame", ui.Image.{texture = ref, size = f32.[16, 16], edges = f32.[4, 4, 4, 4]})
    ui.add_rule(&u.theme, ui.Rule.{class = "framed", style = ui.Style.{image = "frame"}})
    ui.add_rule(&u.theme, ui.Rule.{class = "dark", style = ui.Style.{tint = ui.rgba(0, 0, 0)}})
    main :: ui.add_surface(
        &u,
        "main",
        ui.Placement.{},
        ui.Spec.{width = layout.grow(), height = layout.grow(), direction = .Row, gap = 10}
    )
        or_return .Error(.Failed)
    tile := ui.Spec.{kind = .Image, text = "tile"}
    own :: ui.add(&u, main, "own", tile) or_return .Error(.Failed)
    tile.height = layout.fixed(32)
    tall :: ui.add(&u, main, "tall", tile) or_return .Error(.Failed)
    tile.width = layout.fixed(20)
    tile.height = layout.fixed(40)
    _ = ui.add(&u, main, "contained", tile) or_return .Error(.Failed)
    tile.fit = .Cover
    _ = ui.add(&u, main, "covering", tile) or_return .Error(.Failed)
    _ = ui.add(&u, main, "framed", ui.Spec.{class = "framed", width = layout.fixed(40), height = layout.fixed(60)})
        or_return .Error(.Failed)
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    _ = draw(g, &u, &renderer, &target) or_return .Error(.Failed)
    node :: ui.get(&u, own) or_return .Error(.Failed)
    testing.expect(t, node.w == 16 && node.h == 16, "an image's its own size")
    testing.expect_eq(t, pixel(&target, 8, 8), RED, "drawn there")
    testing.expect_eq(t, pixel(&target, 1, 8), GREEN, "to its edge")
    higher :: ui.get(&u, tall) or_return .Error(.Failed)
    testing.expect(t, higher.w == 32 && higher.h == 32, "or of its shape at a height")
    // At 68: 20 by 40, the image in the middle of it
    white :: imgui.im_col32(255, 255, 255, 255)
    testing.expect_eq(t, pixel(&target, 78, 20), RED, "contained, it's in the middle")
    testing.expect_eq(t, pixel(&target, 78, 5), white, "with nothing over it")
    // At 98: as large as covers it, 40 by 40, its sides cut off
    testing.expect_eq(t, pixel(&target, 99, 20), RED, "covering, its sides are cut off")
    testing.expect_eq(t, pixel(&target, 108, 2), GREEN, "and its top's there")
    // At 128: 40 by 60, 4 of each side an edge
    testing.expect_eq(t, pixel(&target, 130, 30), GREEN, "an edge keeps its width")
    testing.expect_eq(t, pixel(&target, 134, 30), RED, "with the middle stretched up to it")
    testing.expect_eq(t, pixel(&target, 148, 50), RED, "down too")
    testing.expect_eq(t, pixel(&target, 148, 58), GREEN, "to its edge")
    _ = ui.set_class(&u, own, "dark")
    _ = ui.set_text(&u, tall, "none such")
    _ = draw(g, &u, &renderer, &target) or_return .Error(.Failed)
    testing.expect_eq(t, pixel(&target, 8, 8), imgui.im_col32(0, 0, 0, 255), "times its tint")
    testing.expect_eq(t, pixel(&target, 30, 8), ui.MISSING_COLOUR, "one that's missing is to be seen")
    ui.set_scale(&u, 2)
    _ = draw(g, &u, &renderer, &target) or_return .Error(.Failed)
    again :: ui.get(&u, own) or_return .Error(.Failed)
    testing.expect_eq(t, again.w, 32, "scaled with the UI")
    testing.expect(t, ui.remove_image(&u, "frame") && !ui.remove_image(&u, "frame"), "removed once")
    return .Ok
}

shows_icons_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    ui.set_image(u, "coin", ui.Image.{size = f32.[40, 30]})
    main :: must(ctx, ui.add_surface(u, "main"))
    plain := ui.Spec.{kind = .Button, text = "Buy"}
    text :: must(ctx, ui.add(u, main, "text", plain))
    plain.icon = "coin"
    both :: must(ctx, ui.add(u, main, "both", plain))
    plain.text = ""
    alone :: must(ctx, ui.add(u, main, "alone", plain))
    driver.yield(ctx, 2)
    a :: ui.get(u, text) or_return .Error(.Failed)
    b :: ui.get(u, both) or_return .Error(.Failed)
    c :: ui.get(u, alone) or_return .Error(.Failed)
    testing.expect_eq(t, b.w, a.w + 40 + b.look.gap, "beside its text, a gap between")
    testing.expect_eq(t, b.h, 30 + 2 * b.look.padding_y, "as high as it is")
    testing.expect_eq(t, c.w, 40 + 2 * c.look.padding_x, "by itself, no gap")
    layouts :: u.layouts
    testing.expect(t, ui.set_icon(u, both, "coin"), "the same one again")
    driver.yield(ctx, 2)
    testing.expect_eq(t, u.layouts, layouts, "lays nothing out")
    testing.expect(t, ui.set_icon(u, both, ""), "taken off")
    driver.yield(ctx, 2)
    now :: ui.get(u, both) or_return .Error(.Failed)
    testing.expect_eq(t, now.w, a.w, "it's as it'd be without")
    return .Ok
}

shows_icons #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, shows_icons_test)
}

draws_the_theme #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: imgui.create_context()
    defer imgui.destroy_context(g)
    renderer : imgui_impl_cpu.Renderer
    imgui_impl_cpu.init(&renderer, &g.io)
    defer imgui_impl_cpu.shutdown(&renderer, &g.io, &g.platform_io)
    g.io.ini_filename = ""
    g.io.display_size = f32.[200, 100]
    u := ui.make()
    defer ui.free_ui(&u)
    ui.free_theme(&u.theme)
    u.theme = ui.Theme.{}
    ui.add_rule(&u.theme, ui.Rule.{class = "surface", style = ui.Style.{background = ui.rgba(10, 20, 30)}})
    ui.add_rule(
        &u.theme,
        ui.Rule.{
            class = "chip",
            style = ui.Style.{background = ui.rgba(200, 0, 0), border = ui.rgba(0, 0, 200), border_width = 2},
        }
    )
    ui.add_rule(
        &u.theme,
        ui.Rule.{class = "chip", states = ui.States_Disabled, style = ui.Style.{background = ui.rgba(0, 99, 0)}}
    )
    size :: ui.Spec.{class = "chip", width = layout.fixed(40), height = layout.fixed(40)}
    main :: ui.add_surface(
        &u,
        "main",
        ui.Placement.{},
        ui.Spec.{width = layout.fixed(100), height = layout.fixed(50), direction = .Row, gap = 10}
    )
        or_return .Error(.Failed)
    _ = ui.add(&u, main, "on", size) or_return .Error(.Failed)
    off :: ui.add(&u, main, "off", size) or_return .Error(.Failed)
    _ = ui.set_disabled(&u, off, true)
    target : imgui_impl_cpu.Target
    defer imgui_impl_cpu.free_target(&target)
    _ = draw(g, &u, &renderer, &target) or_return .Error(.Failed)
    testing.expect_eq(t, pixel(&target, 20, 20), imgui.im_col32(200, 0, 0, 255), "a box is its look's background")
    testing.expect_eq(t, pixel(&target, 0, 20), imgui.im_col32(0, 0, 200, 255), "bordered inside its edge")
    testing.expect_eq(t, pixel(&target, 45, 20), imgui.im_col32(10, 20, 30, 255), "the surface shows in the gap")
    testing.expect_eq(t, pixel(&target, 70, 20), imgui.im_col32(0, 99, 0, 255), "a disabled one is its state's")
    testing.expect_eq(t, pixel(&target, 150, 70), imgui.im_col32(255, 255, 255, 255), "and past the surface is nothing")
    ui.add_rule(&u.theme, ui.Rule.{class = "backdrop", style = ui.Style.{background = ui.rgba(1, 2, 3)}})
    _ = ui.add_surface(&u, "ask", ui.Placement.{x = .Center, y = .Center, modal = true}, size) or_return .Error(.Failed)
    _ = draw(g, &u, &renderer, &target) or_return .Error(.Failed)
    testing.expect_eq(
        t,
        pixel(&target, 20, 20),
        imgui.im_col32(1, 2, 3, 255),
        "a modal's backdrop is over what's there"
    )
    testing.expect_eq(t, pixel(&target, 150, 70), imgui.im_col32(1, 2, 3, 255), "all across the display")
    testing.expect_eq(t, pixel(&target, 100, 50), imgui.im_col32(200, 0, 0, 255), "and under the modal")
    return .Ok
}

/** A step that should fail does, saying so, and passes nothing on: the failure's taken back. */
gives_up_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    main :: must(ctx, ui.add_surface(&app.ui, "main"))
    _ = must(ctx, ui.add(&app.ui, main, "off", ui.Spec.{kind = .Button, text = "Off", disabled = true}))
    steps := auto.Steps.{ctx = ctx, ui = &app.ui, patience = 0.1}
    before :: ctx.t.failure_count
    clicked :: auto.click(&steps, "main/off")
    missing :: auto.wait(&steps, "main/nothing", .Present)
    gave_up :: ctx.t.failure_count == before + 2
    ctx.t.failure_count = before
    testing.expect(&ctx.t, gave_up && clicked is_error && missing is_error, "a step out of patience fails")
    return .Ok
}

gives_up #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, gives_up_test)
}

// ---- Moving, and parameters worked out as they're needed

move_after_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main"))
    a :: must(ctx, ui.add(u, main, "a"))
    b :: must(ctx, ui.add(u, main, "b"))
    c :: must(ctx, ui.add(u, main, "c"))
    inner :: must(ctx, ui.add(u, a, "inner"))
    order :: fn(u : ptr[mut ui.Ui], parent : ui.Handle) -> u32 {
        // Each child's id as a digit, a 1, b 2, c 3; and last must be the last
        said : u32 = 0
        child := ui.node_at(u, parent.index).first
        last := ui.NO_NODE
        loop {
            if child == ui.NO_NODE {
                break
            }
            for byte in string_bytes(ui.node_at(u, child).id) {
                said = said * 10 + cast[u32](byte - 'a') + 1
            }
            last = child
            child = ui.node_at(u, child).next
        }
        return if last == ui.node_at(u, parent.index).last { said } else { cast[u32](0) }
    }
    testing.expect_eq(t, order(u, main), 123, "in the order they're wanted")
    testing.expect_ok(t, ui.move_after(u, c, ui.Handle.{}), "moving to first")
    testing.expect_eq(t, order(u, main), 312, "the last is first")
    testing.expect_ok(t, ui.move_after(u, c, b), "moving to last")
    testing.expect_eq(t, order(u, main), 123, "in the order they're wanted")
    testing.expect_ok(t, ui.move_after(u, a, b), "moving on by one")
    testing.expect_eq(t, order(u, main), 213, "the first is second")
    testing.expect_ok(t, ui.move_after(u, b, ui.Handle.{}), "it's first already")
    testing.expect_eq(t, order(u, main), 213, "the first is second")
    testing.expect_error(t, ui.move_after(u, a, a), .NO_NODE, "after itself")
    testing.expect_error(t, ui.move_after(u, a, inner), .NO_NODE, "after another's child")
    testing.expect_error(t, ui.move_after(u, main, ui.Handle.{}), .NO_NODE, "a surface")
    _ = ui.remove(u, b)
    testing.expect_error(t, ui.move_after(u, a, b), .NO_NODE, "after one that's gone")
    testing.expect_eq(t, order(u, main), 13, "without the one removed")
    return .Ok
}

nodes_move_among_their_siblings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, move_after_test)
}

/** Gives "count.add" what App.count is, plus 1; at 7, doesn't let it run. */
fill_add :: fn(user : rawptr, u : ptr[mut ui.Ui], event : ui.Event, action : ptr[ui.Action], params : rawptr) -> bool {
    given :: cast[ptr[mut Add]](params)
    app :: app_of(user)
    if app.count == 7 || given.amount != 1 || !strings.equal(action.name, "count.add") {
        return false
    }
    given.amount = app.count + 1
    return true
}

filled_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main"))
    button :: must(ctx, ui.add(u, main, "add", ui.Spec.{kind = .Button, text = "Add"}))
    testing.expect_error(
        t,
        ui.bind_filled(u, button, .Clicked, "nothing", fill_add, ctx.vars),
        .UNKNOWN,
        "no such action"
    )
    testing.expect_ok(t, ui.bind_filled(u, button, .Clicked, "count.add", fill_add, ctx.vars), "binding")
    // 1, 3, 7, and then it isn't run
    for each in 0..<5 {
        ui.emit(u, button, .Clicked)
        driver.yield(ctx)
    }
    testing.expect_eq(t, app.count, 7, "each worked out from the last, until one isn't run")
    // Bound with parameters again, those are used
    testing.expect_ok(t, ui.bind(u, button, .Clicked, "count.add", Add.{amount = 10}), "binding again")
    ui.emit(u, button, .Clicked)
    driver.yield(ctx)
    testing.expect_eq(t, app.count, 17, "the bound parameters, once")
    ui.unbind(u, button, .Clicked)
    ui.emit(u, button, .Clicked)
    driver.yield(ctx)
    testing.expect_eq(t, app.count, 17, "the bound parameters, once")
    return .Ok
}

parameters_can_be_worked_out_as_an_action_runs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, filled_test)
}

set_spec_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    t :: &ctx.t
    main :: must(ctx, ui.add_surface(u, "main", ui.Placement.{}, ui.Spec.{padding_x = 0, padding_y = 0, gap = 0}))
    a :: must(ctx, ui.add(u, main, "a", ui.Spec.{width = layout.fixed(20), height = layout.fixed(20)}))
    b :: must(ctx, ui.add(u, main, "b", ui.Spec.{width = layout.fixed(20), height = layout.fixed(20)}))
    driver.yield(ctx)
    testing.expect_eq(t, ui.node_at(u, b.index).y, 20, "under the first")
    // As a row; its kind isn't changed by a spec's
    made :: ui.Spec.{kind = .Button, direction = .Row, padding_x = 5, padding_y = 0, gap = 2}
    testing.expect(t, ui.set_spec(u, main, made), "set")
    driver.yield(ctx)
    testing.expect_eq(t, ui.node_at(u, b.index).y, 0, "beside it")
    testing.expect_eq(t, ui.node_at(u, b.index).x, 27, "past the padding, the first and the gap")
    testing.expect(t, ui.node_at(u, main.index).spec.kind == .Box, "still a box")
    _ = ui.remove(u, a)
    testing.expect(t, !ui.set_spec(u, a, made), "it's gone")
    return .Ok
}

a_nodes_layout_can_be_changed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, set_spec_test)
}

// ---- For scripts: results, data, and seeing events first

/** What the hooks tests do is told in these, in order. */
Told :: struct {
    said : u8[..],
}

Doubled :: struct {
    value : i32 = 5,
}

DoubleIt :: struct {
    value : i32 = 1,
    fail : bool,
}

double_it :: fn(call : ptr[mut ui.Call], params : ptr[DoubleIt], result : ptr[mut Doubled]) -> ui.ActionError? {
    told :: cast[ptr[mut Told]](call.data)
    runtime.array_add(&told.said, 'a')
    if params.fail {
        return ui.action_error("no more than %", 3)
    }
    result.value += params.value * 2
    return null
}

told_event :: fn(user : rawptr, u : ptr[mut ui.Ui], event : ui.Event) {
    told :: cast[ptr[mut Told]](user)
    runtime.array_add(&told.said, if ui.index_of(u, event.node) != ui.NO_NODE { 'w' } else { '?' })
}

actions_give_results #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    actions :: new(ui.Actions)
    told :: new(Told)
    u :: new(ui.Ui)
    u^ = ui.make(actions)
    defer {
        ui.free_ui(u)
        ui.free_actions(actions)
        runtime.array_free(&told.said)
        free(u)
        free(told)
        free(actions)
    }
    index :: ui.register_with_result(actions, "double", double_it, data = told) or_else ui.NO_ACTION
    testing.expect(t, ui.register_with_result(actions, "double", double_it) is_error, "its name is taken")
    testing.expect(t, ui.register_with_result(actions, "", double_it) is_error, "one has to have a name")
    result := Doubled.{}
    call := ui.Call.{ui = u, result = cast[rawptr](&result)}
    params := DoubleIt.{value = 4}
    testing.expect(t, ui.run_action(actions, index, &call, cast[rawptr](&params)), "it runs")
    testing.expect_eq(t, result.value, 13, "into the caller's place, over what it held")
    ignoring := ui.Call.{ui = u}
    testing.expect(t, ui.run_action(actions, index, &ignoring, cast[rawptr](&params)), "or with none")
    testing.expect(t, ignoring.result == null, "which stays none")
    why := ui.ActionError.{}
    params.fail = true
    testing.expect(t, !ui.run_action(actions, index, &ignoring, cast[rawptr](&params), &why), "it fails")
    testing.expect_eq(t, ui.error_message(&why), "no more than 3", "saying why")

    // Bound to a node, and watched
    s :: ui.add_surface(u, "s", ui.Placement.{}, ui.Spec.{}) or_else ui.Handle.{}
    ok :: ui.add(u, s, "ok", ui.Spec.{kind = .Button}) or_else ui.Handle.{}
    _ = ui.bind(u, ok, .Clicked, "double", DoubleIt.{})
    ui.watch_events(u, told_event, told)
    runtime.array_reset(&told.said)
    ui.emit(u, ok, .Clicked)
    ui.dispatch(u)
    testing.expect_eq(t, string_of_bytes(told.said), "wa", "whoever watches is told before the action runs")
    runtime.array_reset(&u.events)
    ui.emit(u, ok, .Submitted)
    ui.emit(u, ok, .Changed)
    _ = ui.remove(u, ok)
    u.actions = null
    ui.emit(u, s, .Closed)
    ui.dispatch(u)
    testing.expect_eq(t, string_of_bytes(told.said), "waw", "with no actions too, but not of a node that's gone")
    return .Ok
}

paths_name_nodes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    u :: new(ui.Ui)
    u^ = ui.make()
    defer {
        ui.free_ui(u)
        free(u)
    }
    s :: ui.add_surface(u, "s", ui.Placement.{}, ui.Spec.{}) or_else ui.Handle.{}
    row :: ui.add(u, s, "row", ui.Spec.{}) or_else ui.Handle.{}
    go :: ui.add(u, row, "go", ui.Spec.{kind = .Button}) or_else ui.Handle.{}
    path : u8[..]
    defer runtime.array_free(&path)
    ui.append_path(u, go, &path)
    testing.expect_eq(t, string_of_bytes(path), "s/row/go", "from its surface")
    testing.expect_eq(t, ui.find(u, string_of_bytes(path)).node.index, go.index, "and names it")
    runtime.array_reset(&path)
    _ = ui.remove(u, row)
    ui.append_path(u, go, &path)
    testing.expect_eq(t, path.count, 0, "nothing for one that's gone")
    return .Ok
}

hovers_as_nodes_are_added_test :: fn(ctx : ptr[mut driver.ImGuiTestContext]) -> testing.Outcome {
    app :: begin(ctx)
    u :: &app.ui
    main :: must(ctx, ui.add_surface(u, "main"))
    _ = must(ctx, ui.add(u, main, "save", ui.Spec.{kind = .Button, text = "Save"}))
    _ = must(ctx, ui.add_surface(u, "crowd", ui.Placement.{}, ui.Spec.{hidden = true}))
    steps := auto.Steps.{ctx = ctx, ui = u}
    auto.wait(&steps, "main/save", .Shown)?
    before :: u.nodes.count
    // The list of nodes moves while the mouse does, so a step can't keep a pointer to one
    app.crowding = 500
    for time in cast[u32](0)..<4 {
        driver.mouse_move_to_pos(ctx, f32.[400, 200])
        auto.hover(&steps, "main/save")?
    }
    app.crowding = 0
    testing.expect(&ctx.t, u.nodes.count > before + 2_000, "nodes were added as it went")
    return .Ok
}

hovers_as_nodes_are_added #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run(t, hovers_as_nodes_are_added_test)
}
