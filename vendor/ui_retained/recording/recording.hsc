package ui_retained_recording

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"
import ui_retained_bindings from "vendor:ui_retained/bindings"
import ui_retained_markup from "vendor:ui_retained/markup"

/** What a recording's to be. */
Kind :: enum #backed_by(u8) {
    /**
     * A test: what the user clicked, typed and pressed, as steps of vendor:ui_retained/scripts/automation's test. They
     * wait for what they act on, so it's replayed at any speed.
     */
    Test,
    /** A macro: the actions that ran for it, which any script can call, whatever the UI looks like then. */
    Macro,
}

/** A recording being made. Made by start; at one address for its life. */
Recorder :: struct {
    ui : ptr[mut ui_retained.Ui],
    g : ptr[mut imgui.ImGuiContext],
    kind : Kind,
    /** The script so far, Lua; text gives it whole. */
    lines : u8[..],
    /** How many steps it has. */
    count : usize,
    // ---- Its own
    /** The TextInput being typed in, whose step waits until it's done with. */
    typed : ui_retained.Handle,
    /** Its selector and its text as last seen; the selector's empty for none. */
    typed_path : string,
    typed_text : string,
}

/**
 * Start recording what the user does to a UI.
 *
 * @param ui The UI, with its actions set; it must outlive the recording.
 * @param g The ImGui context it's drawn in, likewise.
 * @param kind What to make of it.
 * @return The recording, for free_recorder.
 */
start :: fn(
    ui #escaping : ptr[mut ui_retained.Ui],
    g #escaping : ptr[mut imgui.ImGuiContext],
    kind : Kind
) -> ptr[mut Recorder] {
    made :: new(Recorder)
    made.ui = ui
    made.g = g
    made.kind = kind
    if kind == .Test {
        ui_retained.watch_events(ui, record_event, made)
        match ui_retained_bindings.bindings_of(ui) {
            case Some(bindings) => ui_retained_bindings.watch_presses(bindings, record_press, made)
            case None => {}
        }
    }
    match ui.actions {
        case Some(actions) => if kind == .Macro {
            ui_retained.listen_to_actions(actions, record_action, made)
        }
        case None => {}
    }
    return made
}

/** Stop recording: nothing after this is in it, and its text stays. More than once does nothing. */
stop :: fn(recorder : ptr[mut Recorder]) {
    finish_typing(recorder)
    ui_retained.stop_watching(recorder.ui, recorder)
    match ui_retained_bindings.bindings_of(recorder.ui) {
        case Some(bindings) => ui_retained_bindings.unwatch_presses(bindings, recorder)
        case None => {}
    }
    match recorder.ui.actions {
        case Some(actions) => ui_retained.stop_listening(actions, recorder)
        case None => {}
    }
}

/** Stop and free a recording. */
free_recorder :: fn(recorder : ptr[mut Recorder]) {
    stop(recorder)
    runtime.array_free(&recorder.lines)
    free(recorder)
}

/** The script so far, what's being typed too: Lua, good until the next event, or stop. */
text :: fn(recorder : ptr[mut Recorder]) -> string {
    finish_typing(recorder)
    return string_of_bytes(recorder.lines)
}

/**
 * Add an expectation to a test: that a node's text is what it is now, or for a checkbox, that it's checked or not, or
 * for a node without text, that it's shown, or only there. In a macro it's nothing.
 *
 * @return Whether there's such a node, and the recording's a test.
 */
expect :: fn(recorder : ptr[mut Recorder], node : ui_retained.Handle) -> bool {
    if recorder.kind != .Test || ui_retained.get(recorder.ui, node) is_none {
        return false
    }
    finish_typing(recorder)
    made :: ui_retained.node_at(recorder.ui, node.index)
    path :: path_of(recorder, node)
    defer ui_retained.free_text(path)
    said :: ui_retained.text_of(recorder.ui, node)
    if made.spec.kind == .Checkbox {
        add_step(recorder, "wait", path, if made.checked { "checked" } else { "unchecked" })
    }
    else if said.count > 0 {
        add_step(recorder, "wait_text", path, said)
    }
    else {
        // A node of no size is there, but not to be seen
        add_step(recorder, "wait", path, if ui_retained.holds(recorder.ui, path, .Shown) { "shown" } else { "present" })
    }
    return true
}

/** A node's selector, for free_text. */
path_of :: fn(recorder : ptr[mut Recorder], node : ui_retained.Handle) -> string {
    bytes : u8[..]
    defer runtime.array_free(&bytes)
    ui_retained.append_path(recorder.ui, node, &bytes)
    return ui_retained.copy_text(string_of_bytes(bytes))
}

/** Add a step of a test: its name, its first argument, and its second if it isn't null. */
add_step :: fn(recorder : ptr[mut Recorder], step : string, first : string, second : string? = null) {
    lines :: &recorder.lines
    ui_retained_markup.append_text(lines, "test.")
    ui_retained_markup.append_text(lines, step)
    runtime.array_add(lines, '(')
    ui_retained_markup.append_lua_text(lines, first)
    match second {
        case Some(given) => {
            ui_retained_markup.append_text(lines, ", ")
            ui_retained_markup.append_lua_text(lines, given)
        }
        case None => {}
    }
    ui_retained_markup.append_text(lines, ")\n")
    recorder.count += 1
}

/** Add the step for what's been typed, if anything's waiting. */
finish_typing :: fn(recorder : ptr[mut Recorder]) {
    if recorder.typed_path.count == 0 {
        return void
    }
    add_step(recorder, "type_into", recorder.typed_path, recorder.typed_text)
    ui_retained.free_text(recorder.typed_path)
    ui_retained.free_text(recorder.typed_text)
    recorder.typed_path = ""
    recorder.typed_text = ""
}

/** Record what the user did to a node: ui_retained.WatchFn, given the Recorder. */
record_event :: fn(user : rawptr, ui : ptr[mut ui_retained.Ui], event : ui_retained.Event) {
    recorder :: cast[ptr[mut Recorder]](user)
    kind :: ui_retained.node_at(ui, event.node.index).spec.kind
    path :: path_of(recorder, event.node)
    defer ui_retained.free_text(path)
    if event.kind == .Changed && kind == .TextInput {
        // A step for all that's typed in one, not one for each letter
        if !strings.equal(path, recorder.typed_path) {
            finish_typing(recorder)
            recorder.typed_path = ui_retained.copy_text(path)
        }
        ui_retained.free_text(recorder.typed_text)
        recorder.typed_text = ui_retained.copy_text(ui_retained.text_of(ui, event.node))
        return void
    }
    finish_typing(recorder)
    match event.kind {
        case .Clicked, .Changed => add_step(recorder, "click", path)
        case .Submitted => add_step(recorder, "press", "Enter")
        case .Dropped => {
            from :: path_of(recorder, event.dragged)
            defer ui_retained.free_text(from)
            add_step(recorder, "drag", from, path)
        }
        case .Closed => {
            /*
             * Escape is a step of its own. One closed by a press elsewhere, or by a click in it, is closed the same way
             * as the click's replayed
             */
            if g_pressed_escape(recorder.g) {
                add_step(recorder, "press", "Escape")
            }
        }
    }
}

/** Record a press of an input of the key bindings, by the chord it was pressed by: PressFn, given the Recorder. */
record_press :: fn(
    user : rawptr,
    bindings : ptr[mut ui_retained_bindings.Bindings],
    input : ptr[ui_retained_bindings.Input]
) {
    recorder :: cast[ptr[mut Recorder]](user)
    finish_typing(recorder)
    chord : u8[..]
    defer runtime.array_free(&chord)
    ui_retained_bindings.append_chord(&chord, input.by)
    add_step(recorder, "press", string_of_bytes(chord))
}

/** Whether an action's one that a press of a key runs, and not one a script does. */
is_bound_call :: fn(ui : ptr[ui_retained.Ui]) -> bool {
    bindings :: ui_retained_bindings.bindings_of(ui) or_return false
    return bindings.running
}

/** Whether Escape was pressed this frame, whoever took it. */
g_pressed_escape :: fn(g : ptr[mut imgui.ImGuiContext]) -> bool {
    return imgui.get_key_data(g, .Escape).down_duration == 0
}

/** Record an action a user's event ran: ui_retained.ActionListenFn, given the Recorder. */
record_action :: fn(
    user : rawptr,
    call : ptr[mut ui_retained.Call],
    action : ptr[ui_retained.Action],
    params : rawptr,
    error : ptr[ui_retained.ActionError]?
) {
    recorder :: cast[ptr[mut Recorder]](user)
    // Not one another action or a script ran, which run it again themselves, nor one that failed
    by_user :: call.event.node.generation != 0 || is_bound_call(recorder.ui)
    if call.depth > 0 || !by_user || error is_some {
        return void
    }
    if !ui_retained_markup.append_call(&recorder.lines, action, params, .Lua) {
        ui_retained_markup.append_text(&recorder.lines, " -- some of its parameters can't be written as text")
    }
    runtime.array_add(&recorder.lines, '\n')
    recorder.count += 1
}
