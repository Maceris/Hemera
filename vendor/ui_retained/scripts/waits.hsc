package ui_retained_scripts

import runtime from "base:runtime"
import lua from "vendor:lua"
import lua_host from "vendor:lua/host"
import ui_retained from "vendor:ui_retained"
import ui_retained_bindings from "vendor:ui_retained/bindings"

/*
 * What scripts wait for. Each function here gives a token at once, and await(token) waits for it: what happens in
 * between is kept in the token, so "local clicked = ui.on(..); shop.open{}; await(clicked)" can't miss it.
 */

/** What a wait's for. */
WaitKind :: enum {
    /** A time: ui.after. */
    Time,
    /** An event of a node's: ui.on. */
    Event,
    /** A node to be as a condition says: ui.becomes. */
    Condition,
    /** A button in a surface: ui.ask. */
    Answer,
    /** An input of the key bindings to be pressed: ui.pressed. */
    Press,
}

/** A token a script was given, until it's posted to. */
Wait :: struct {
    kind : WaitKind,
    token : lua_host.Token,
    /** The index of the run it's for. */
    run : u32,
    /** The node, by its selector; an Answer's surface's; a Press's input's id. */
    selector : string,
    /** An Event's. */
    event : ui_retained.EventKind,
    /** A Condition's. */
    condition : ui_retained.Condition,
    /** By Scripts.time, when a Time's reached, or a Condition's given up; negative for never. */
    due : f64,
    /** An Answer's surface. */
    surface : ui_retained.Handle,
}

/** Push a token for the running script, and keep a wait to post to it; its selector is copied. */
add_wait :: fn(L : ptr[mut lua.lua_State], scripts : ptr[mut Scripts], wait : Wait) -> Result[void, lua.Thrown] {
    token :: lua_host.new_token_here(L)?
    kept := Wait.{
        kind = wait.kind,
        token = token,
        selector = ui_retained.copy_text(wait.selector),
        event = wait.event,
        condition = wait.condition,
        due = wait.due,
        surface = wait.surface,
    }
    match lua_host.running_script(vm_in(scripts)) {
        case Some(id) => kept.run = run_of_id(scripts, id)
        case None => kept.run = NO_RUN
    }
    runtime.array_add(&scripts.waits, kept)
    return .Ok
}

/** Give a wait's token its value, and forget the wait. */
fulfil :: fn(scripts : ptr[mut Scripts], at : usize, value #escaping : lua_host.Value) {
    given #release := value
    if at >= scripts.waits.count {
        return void
    }
    wait := scripts.waits[at]
    runtime.array_remove(&scripts.waits, at)
    ui_retained.free_text(wait.selector)
    match lua_host.post(vm_in(scripts), wait.token, &given) {
        case Ok => {}
        // The script dropped the token without waiting for it, or there's no memory: it fails as it goes on
        case Error(error) => lua_host.release_host_error(error)
    }
}

/** Text as a Value; nil if there's no memory for it. */
text_value :: fn(text : string) -> lua_host.Value {
    match lua_host.string_value(text) {
        case Ok(value) => return value
        case Error(error) => {
            lua_host.release_host_error(error)
            return .Nil
        }
    }
}

/** What await gives for an event: a checkbox's new state, a text input's text, or true. */
event_value :: fn(ui : ptr[mut ui_retained.Ui], event : ui_retained.Event) -> lua_host.Value {
    made :: ui_retained.get(ui, event.node) or_return .Bool(true)
    if event.kind == .Dropped {
        return text_value(ui_retained.drag_value(ui, event.dragged))
    }
    if made.spec.kind == .TextInput {
        return text_value(ui_retained.text_of(ui, event.node))
    }
    return .Bool(made.spec.kind != .Checkbox || made.checked)
}

/** Post to what's waiting for an event: ui_retained.WatchFn. */
watch_event :: fn(user : rawptr, ui : ptr[mut ui_retained.Ui], event : ui_retained.Event) {
    scripts :: cast[ptr[mut Scripts]](user)
    index :: event.node.index
    i : usize = 0
    loop {
        if i >= scripts.waits.count {
            break
        }
        wait :: &scripts.waits[i]
        if wait.kind == .Event && wait.event == event.kind && ui_retained.fits(ui, index, string_bytes(wait.selector)) {
            fulfil(scripts, i, event_value(ui, event))
            continue
        }
        if wait.kind == .Answer {
            surface :: wait.surface
            made :: ui_retained.node_at(ui, index)
            if event.kind == .Clicked
                && made.spec.kind == .Button
                && ui_retained.surface_of(ui, index) == ui_retained.index_of(ui, surface) {
                // Hidden before the button's own action, which may show it again
                _ = ui_retained.set_hidden(ui, surface, true)
                fulfil(scripts, i, text_value(made.id))
                continue
            }
        }
        i += 1
    }
}

/** Post to what's waiting for a time that's come or a condition that holds, and to what can't be answered any more. */
check_waits :: fn(scripts : ptr[mut Scripts]) {
    ui :: scripts.ui
    i : usize = 0
    loop {
        if i >= scripts.waits.count {
            break
        }
        wait :: &scripts.waits[i]
        late :: wait.due >= 0 && scripts.time >= wait.due
        if wait.kind == .Time && late {
            fulfil(scripts, i, .Bool(true))
            continue
        }
        if wait.kind == .Press && was_pressed(ui, wait.selector) {
            fulfil(scripts, i, .Bool(true))
            continue
        }
        if wait.kind == .Condition {
            held :: ui_retained.holds(ui, wait.selector, wait.condition)
            if held || late {
                fulfil(scripts, i, .Bool(held))
                continue
            }
        }
        if wait.kind == .Answer {
            // Closed, hidden by the program, or gone
            answerable := false
            match ui_retained.get(ui, wait.surface) {
                case Some(surface) => answerable = !surface.hidden
                case None => {}
            }
            if !answerable {
                fulfil(scripts, i, .Nil)
                continue
            }
        }
        i += 1
    }
}

/** Whether an input of a UI's key bindings was pressed in their last update. */
was_pressed :: fn(ui : ptr[ui_retained.Ui], id : string) -> bool {
    bindings :: ui_retained_bindings.bindings_of(ui) or_return false
    return ui_retained_bindings.was_pressed(bindings, id)
}

/** Forget what a run waited for, and hide what it asked, unless another asks it too. */
drop_waits :: fn(scripts : ptr[mut Scripts], index : u32) {
    i := scripts.waits.count
    loop {
        if i == 0 {
            break
        }
        i -= 1
        if i >= scripts.waits.count || scripts.waits[i].run != index {
            continue
        }
        wait := scripts.waits[i]
        runtime.array_remove(&scripts.waits, i)
        ui_retained.free_text(wait.selector)
        if wait.kind != .Answer {
            continue
        }
        asked := false
        for &other in scripts.waits {
            asked |= other.kind == .Answer && other.run != index && other.surface.index == wait.surface.index
        }
        if !asked {
            _ = ui_retained.set_hidden(scripts.ui, wait.surface, true)
        }
    }
}

// ---- What scripts call

/** The events' names, as EventKind orders them. */
EVENT_NAMES :: string.["clicked", "changed", "submitted", "closed", "dropped"]

/** A number of seconds at an argument: 0 or more. */
seconds_at :: fn(L : ptr[mut lua.lua_State], index : i32) -> Result[f64, lua.Thrown] {
    seconds :: lua.luaL_checknumber(L, index)?
    // Not a NaN either
    if !(seconds >= 0) {
        _ = lua.luaL_argerror(L, index, "a number of seconds from 0")?
    }
    return .Ok(seconds)
}

/** ui.after(seconds): a token given true once that much of the UI's time has gone by; 0 is the next frame. */
ui_after :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    seconds :: seconds_at(L, 1)?
    add_wait(L, scripts, Wait.{kind = .Time, due = scripts.time + seconds})?
    return .Ok(1)
}

/**
 * ui.on(selector, event): a token given the next "clicked", "changed", "submitted", "closed" or "dropped" of a node the
 * selector names then, which needn't be there yet. await gives a text input's text, whether a checkbox is checked, what
 * the node dropped on it says of itself, or true.
 */
ui_on :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    selector :: lua.luaL_checkstring(L, 1)?
    chosen :: lua.luaL_checkoption(L, 2, "clicked", EVENT_NAMES)?
    kind :: match chosen {
        case 0 => ui_retained.EventKind.Clicked
        case 1 => ui_retained.EventKind.Changed
        case 2 => ui_retained.EventKind.Submitted
        case 3 => ui_retained.EventKind.Closed
        case _ => ui_retained.EventKind.Dropped
    }
    add_wait(L, scripts, Wait.{kind = .Event, selector = selector, event = kind, due = -1})?
    return .Ok(1)
}

/** ui.pressed(input): a token given true the next time the player presses an input of the key bindings, by its id. */
ui_pressed :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    id :: lua.luaL_checkstring(L, 1)?
    if ui_retained.keys_of(scripts.ui, id) is_none {
        return lua.luaL_error(L, "there's no input %s to press", id)
    }
    add_wait(L, scripts, Wait.{kind = .Press, selector = id, due = -1})?
    return .Ok(1)
}

/** ui.keys(input): the keys an input has now, for people, like "Ctrl+Z"; "" for none. */
ui_keys :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    id :: lua.luaL_checkstring(L, 1)?
    keys :: ui_retained.keys_of(scripts.ui, id) or_return lua.luaL_error(L, "there's no input %s", id)
    _ = lua.lua_pushlstring(L, keys, keys.count)?
    return .Ok(1)
}

/**
 * ui.becomes(selector, state, timeout): a token given true once the node's as state says (ui.is's), at once if it is,
 * or false once timeout seconds have gone by; with no timeout it waits for as long as it takes.
 */
ui_becomes :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    selector :: lua.luaL_checkstring(L, 1)?
    condition :: condition_at(L, 2)?
    due : f64 = -1
    if !lua.lua_isnoneornil(L, 3) {
        due = scripts.time + seconds_at(L, 3)?
    }
    add_wait(L, scripts, Wait.{kind = .Condition, selector = selector, condition = condition, due = due})?
    return .Ok(1)
}

/**
 * ui.ask(selector): shows a surface, and gives a token given the id of the button in it that's clicked, which hides it
 * again; or nil if it's closed or hidden without one. A surface whose visible the markup works out can't be asked: the
 * markup hides it.
 */
ui_ask :: fn(L : ptr[mut lua.lua_State]) -> Result[i32, lua.Thrown] {
    scripts :: scripts_of(L)?
    surface :: node_at(L, scripts, 1)?
    selector :: lua.luaL_checkstring(L, 1)?
    if ui_retained.node_at(scripts.ui, surface.index).parent != ui_retained.NO_NODE {
        return lua.luaL_error(L, "%s isn't a surface, which is what can be asked", selector)
    }
    add_wait(L, scripts, Wait.{kind = .Answer, selector = selector, due = -1, surface = surface})?
    _ = ui_retained.set_hidden(scripts.ui, surface, false)
    return .Ok(1)
}
