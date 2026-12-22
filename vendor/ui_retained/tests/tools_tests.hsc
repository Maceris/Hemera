package ui_retained_tests

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import ui_retained as ui from "vendor:ui_retained"

// What tools are given: each action and event, and holding one

/** What was heard, a letter a time. */
Heard :: struct {
    said : string[..],
    /** Whether hold_all holds. */
    holding : bool,
    asked : i32,
}

hear :: fn(heard : ptr[mut Heard], text : string) {
    runtime.array_add(&heard.said, ui.copy_text(text))
}

/** Expect these to have been heard, each with a space after it, and forget them. */
expect_heard :: fn(t : ptr[mut testing.T], heard : ptr[mut Heard], expected : string, location := #caller_location) {
    all : u8[..]
    defer runtime.array_free(&all)
    for text in heard.said {
        for byte in string_bytes(text) {
            runtime.array_add(&all, byte)
        }
        runtime.array_add(&all, ' ')
        ui.free_text(text)
    }
    runtime.array_reset(&heard.said)
    testing.expect_eq(t, string_of_bytes(all), expected, "what was heard", location)
}

hear_action :: fn(
    user : rawptr,
    call : ptr[mut ui.Call],
    action : ptr[ui.Action],
    params : rawptr,
    error : ptr[ui.ActionError]?
) {
    heard :: cast[ptr[mut Heard]](user)
    hear(heard, action.name)
    hear(heard, if call.depth == 0 { "first" } else { "inner" })
    if error is_some {
        hear(heard, "failed")
    }
}

hear_event :: fn(user : rawptr, u : ptr[mut ui.Ui], event : ui.Event) {
    hear(cast[ptr[mut Heard]](user), if event.kind == .Clicked { "clicked" } else { "other" })
}

/** Stops listening, the first of those that do. */
leave_action :: fn(
    user : rawptr,
    call : ptr[mut ui.Call],
    action : ptr[ui.Action],
    params : rawptr,
    error : ptr[ui.ActionError]?
) {
    u :: call.ui or_return void
    match u.actions {
        case Some(actions) => ui.stop_listening(actions, user)
        case None => {}
    }
}

hold_all :: fn(user : rawptr, u : ptr[mut ui.Ui], event : ui.Event, action : ptr[ui.Action]) -> bool {
    heard :: cast[ptr[mut Heard]](user)
    heard.asked += 1
    return heard.holding
}

Fails :: struct {
    fail : bool,
}

inner_run :: fn(call : ptr[mut ui.Call], params : ptr[Fails]) -> ui.ActionError? {
    return if params.fail { ui.action_error("told to") } else { null }
}

/** Runs inner, from inside itself. */
outer_run :: fn(call : ptr[mut ui.Call], params : ptr[Fails]) -> ui.ActionError? {
    u :: call.ui or_return null
    actions :: u.actions or_return null
    given := params^
    made := ui.Call.{app = call.app, ui = call.ui}
    _ = ui.run_action(actions, ui.find_action(actions, "inner"), &made, cast[rawptr](&given))
    return null
}

never :: fn(app : rawptr) -> bool {
    return false
}

tools_hear_and_hold #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    heard :: new(Heard)
    actions :: new(ui.Actions)
    u :: new(ui.Ui)
    u^ = ui.make(actions)
    defer {
        ui.free_ui(u)
        ui.free_actions(actions)
        runtime.array_free(&heard.said)
        free(u)
        free(actions)
        free(heard)
    }
    _ = ui.register(actions, "inner", inner_run)
    _ = ui.register(actions, "outer", outer_run)
    _ = ui.register(actions, "never", inner_run, never)
    testing.expect(t, ui.describe(actions, "outer", "Once"), "it's described")
    testing.expect(t, ui.describe(actions, "outer", "Runs inner."), "and again")
    testing.expect(t, !ui.describe(actions, "nothing", "Isn't there"), "one that isn't can't be")
    at :: cast[usize](ui.find_action(actions, "outer"))
    if at < actions.list.count {
        testing.expect_eq(t, actions.list[at].about, "Runs inner.", "the last's kept")
    }
    s :: ui.add_surface(u, "s", ui.Placement.{}, ui.Spec.{}) or_else ui.Handle.{}
    go :: ui.add(u, s, "go", ui.Spec.{kind = .Button}) or_else ui.Handle.{}
    _ = ui.bind(u, go, .Clicked, "outer", Fails.{fail = true})
    _ = ui.bind(u, go, .Changed, "never", Fails.{})

    // One that leaves while it's told doesn't break the telling
    leaves :: new(Heard)
    defer free(leaves)
    ui.listen_to_actions(actions, leave_action, leaves)
    ui.listen_to_actions(actions, hear_action, heard)
    ui.watch_events(u, hear_event, heard)
    ui.emit(u, go, .Clicked)
    ui.dispatch(u)
    runtime.array_reset(&u.events)
    expect_heard(t, heard, "clicked outer first ")
    testing.expect_eq(t, actions.listeners.count, 1, "the one that left is gone")
    ui.emit(u, go, .Clicked)
    ui.dispatch(u)
    runtime.array_reset(&u.events)
    expect_heard(t, heard, "clicked inner inner failed outer first ")

    // Held, it's as if it hadn't happened; asked only of what would run something
    u.hold = hold_all
    u.hold_user = heard
    heard.holding = true
    ui.emit(u, go, .Clicked)
    ui.emit(u, go, .Changed)
    ui.emit(u, go, .Submitted)
    ui.dispatch(u)
    runtime.array_reset(&u.events)
    testing.expect_eq(t, heard.asked, 1, "nor of an action that can't run")
    expect_heard(t, heard, "other other ")
    heard.holding = false
    ui.emit(u, go, .Clicked)
    ui.dispatch(u)
    runtime.array_reset(&u.events)
    expect_heard(t, heard, "clicked inner inner failed outer first ")

    ui.stop_listening(actions, heard)
    ui.stop_watching(u, heard)
    ui.stop_watching(u, heard)
    ui.emit(u, go, .Clicked)
    ui.dispatch(u)
    runtime.array_reset(&u.events)
    expect_heard(t, heard, "")
    return .Ok
}
