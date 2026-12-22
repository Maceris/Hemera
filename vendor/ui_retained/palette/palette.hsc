package ui_retained_palette

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"

/** An action that's listed. */
Row :: struct {
    name : string,
    about : string,
    /** The keys that run it as it is, with no parameters given; empty for none. */
    keys : string,
    enabled : bool,
    /** Whether Enter's for it. */
    chosen : bool,
}

/** What the palette shows: palette.kdl's data. Its texts are its own copies. */
View :: struct {
    open : bool,
    rows : Row[..],
    /** What the action that's typed takes; empty while a name's still being chosen. */
    hint : string,
    /** Why the last one didn't run. */
    error : string,
}

/** How a palette is. */
Options :: struct {
    /** The keys that open and close it; 0 for none, with open for the program to call. */
    chord : imgui.ImGuiKeyChord = imgui.ImGuiMod_Ctrl
        | imgui.ImGuiMod_Shift
        | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.P),
}

/** The most actions it lists at once, the best. */
MAX_ROWS :: 50
/** Whose the arrow keys are while it's open, so that ImGui's own navigation leaves its box the keyboard. */
ARROWS_OWNER : imgui.ImGuiID : 0x7061_6c65

/** A palette. Made by make; at one address for its life. */
Palette :: struct {
    /** The UI whose actions it runs. */
    target : ptr[mut ui_retained.Ui],
    options : Options,
    view : View,
    // ---- Its own
    ui : ui_retained.Ui,
    actions : ui_retained.Actions,
    markup : ptr[mut ui_retained_markup.Markup]?,
    /** What's typed. */
    typed : string,
    /** Which row's chosen. */
    chosen : usize,
    /** Whether the box is to have the keyboard: it's opened, or Enter let go of it. */
    refocus : bool,
}

/** Its files, checked as it's compiled. */
FILES :: ui_retained_markup.EmbeddedFile.[
    .{name = "palette.kdl", data = #file_data("palette.kdl")},
    .{name = "theme.kdl", data = #file_data("theme.kdl")}
]
#run ui_retained_markup.check[View](FILES, "palette.kdl", "theme.kdl", set_up)

/**
 * Make a palette for a UI, closed.
 *
 * @param target The UI, with its actions set; it must outlive the palette.
 * @param options How it is.
 * @return The palette, for free_palette.
 */
make :: fn(target #escaping : ptr[mut ui_retained.Ui], options : Options = Options.{}) -> ptr[mut Palette] {
    made :: new(Palette)
    made.target = target
    made.options = options
    made.actions.app = made
    made.ui = ui_retained.make(&made.actions)
    made.ui.on_top = true
    made.ui.backdrop = "ui_retained palette backdrop"
    markup :: ui_retained_markup.make(&made.ui, &made.view, "palette.kdl")
    made.markup = markup
    set_up(&made.actions, markup)
    if !ui_retained_markup.load_embedded(markup, FILES, "palette.kdl", "theme.kdl") {
        ui_retained_markup.log_issues(markup)
    }
    ui_retained.add_tool(target, &made.ui)
    return made
}

/** Free a palette, before its UI is. Not from an action it runs. */
free_palette :: fn(palette : ptr[mut Palette]) {
    ui_retained.remove_tool(palette.target, &palette.ui)
    match palette.markup {
        case Some(markup) => ui_retained_markup.free_markup(markup)
        case None => {}
    }
    ui_retained.free_ui(&palette.ui)
    ui_retained.free_actions(&palette.actions)
    free_rows(palette)
    runtime.array_free(&palette.view.rows)
    ui_retained.free_text(palette.view.hint)
    ui_retained.free_text(palette.view.error)
    ui_retained.free_text(palette.typed)
    free(palette)
}

/** Open it, with nothing typed; nothing if it's open. */
open :: fn(palette : ptr[mut Palette]) {
    if palette.view.open {
        return void
    }
    palette.view.open = true
    palette.refocus = true
    set_typed(palette, "", true)
}

/** Close it. */
close :: fn(palette : ptr[mut Palette]) {
    palette.view.open = false
}

/**
 * Show it, if it's open, and open it if its keys are pressed: once a frame, after the program's ui_retained.frame.
 *
 * @param palette The palette.
 * @param g The ImGui context, the program's.
 */
frame :: fn(palette : ptr[mut Palette], g #escaping : ptr[mut imgui.ImGuiContext]) {
    chord :: palette.options.chord
    if chord != 0 && imgui.is_key_chord_pressed(g, chord) {
        if palette.view.open {
            close(palette)
        }
        else {
            open(palette)
        }
    }
    // The box would only be left by it
    if palette.view.open && imgui.is_key_pressed(g, .Escape, false) {
        imgui.set_key_owner(g, .Escape, ARROWS_OWNER, imgui.ImGuiInputFlags_LockThisFrame)
        close(palette)
    }
    if palette.view.open {
        rows :: palette.view.rows.count
        if is_pressed(g, .DownArrow) && palette.chosen + 1 < rows {
            palette.chosen += 1
        }
        if is_pressed(g, .UpArrow) && palette.chosen > 0 {
            palette.chosen -= 1
        }
        list_actions(palette)
    }
    match palette.markup {
        case Some(markup) => ui_retained_markup.refresh(markup)
        case None => {}
    }
    ui_retained.frame(&palette.ui, g)
    if palette.refocus && palette.view.open {
        palette.refocus = false
        box :: ui_retained.get(&palette.ui, query_of(palette)) or_return void
        imgui.activate_item_by_id(g, box.imgui_id)
        // The cursor stays at the end, where all of it would be selected
        g.nav_next_activate_flags = imgui.ImGuiActivateFlags_PreferInput | imgui.ImGuiActivateFlags_TryToPreserveState
    }
}

/** Whether an arrow was pressed, or is held long enough to repeat, taking it from ImGui's navigation. */
is_pressed :: fn(g : ptr[mut imgui.ImGuiContext], key : imgui.ImGuiKey) -> bool {
    imgui.set_key_owner(g, key, ARROWS_OWNER)
    return imgui.is_key_pressed_input_flags(g, key, imgui.ImGuiInputFlags_Repeat, ARROWS_OWNER)
}

/** The box. */
query_of :: fn(palette : ptr[mut Palette]) -> ui_retained.Handle {
    return ui_retained.find(&palette.ui, "ui_retained-palette/query").node
}

/** Have something typed, and in the box too if it isn't from there; the best action's chosen again. */
set_typed :: fn(palette : ptr[mut Palette], text : string, in_box : bool) {
    copied :: ui_retained.copy_text(text)
    ui_retained.free_text(palette.typed)
    palette.typed = copied
    palette.chosen = 0
    set_error(palette, "")
    if in_box {
        _ = ui_retained.set_text(&palette.ui, query_of(palette), copied)
    }
    list_actions(palette)
}

/** Say why nothing ran; empty for nothing to say. */
set_error :: fn(palette : ptr[mut Palette], why : string) {
    copied :: ui_retained.copy_text(why)
    ui_retained.free_text(palette.view.error)
    palette.view.error = copied
}

// ---- Which actions

/** A character with no case, if it's a letter of A to Z. */
lower :: fn(byte : u8) -> u8 {
    return if byte >= 'A' && byte <= 'Z' { byte + 32 } else { byte }
}

/**
 * How well a name fits what's typed: null if it hasn't its letters in order. Letters at the start of a word, and ones
 * that follow each other, are worth more, and a shorter name's better.
 */
fit :: fn(name : string, typed : string) -> i32? {
    wanted :: string_bytes(typed)
    at : usize = 0
    score : i32 = 0
    run : i32 = 0
    starts := true
    for byte in string_bytes(name) {
        if at < wanted.count && lower(byte) == lower(wanted[at]) {
            at += 1
            run += 1
            score += 10 * run
            if starts {
                score += 15
            }
        }
        else {
            run = 0
        }
        starts = byte == '.' || byte == '_' || byte == '-' || byte == ' '
    }
    if at < wanted.count {
        return null
    }
    return score - cast[i32](name.count)
}

/** Where a call's name ends: its bracket; the text's end for one without. */
name_end :: fn(typed : string) -> usize {
    return strings.find(typed, "(") or_else typed.count
}

/** Free the rows' texts. */
free_rows :: fn(palette : ptr[mut Palette]) {
    for row in palette.view.rows {
        ui_retained.free_text(row.name)
        ui_retained.free_text(row.about)
        ui_retained.free_text(row.keys)
    }
    runtime.array_reset(&palette.view.rows)
}

/** The keys that run an action with its defaults, copied; empty for none. */
keys_for :: fn(palette : ptr[mut Palette], action : ptr[ui_retained.Action]) -> string {
    if palette.target.keys is_none {
        return ""
    }
    call : u8[..]
    defer runtime.array_free(&call)
    _ = ui_retained_markup.append_call(&call, action, action.defaults)
    return ui_retained.copy_text(ui_retained.keys_of(palette.target, "", string_of_bytes(call)) or_else "")
}

/** Fill in the rows for what's typed, and with a bracket typed, the hint in their place. */
list_actions :: fn(palette : ptr[mut Palette]) {
    free_rows(palette)
    ui_retained.free_text(palette.view.hint)
    palette.view.hint = ""
    actions :: palette.target.actions or_return void
    typed :: strings.trim(palette.typed)
    end :: name_end(typed)
    if end < typed.count {
        index :: cast[usize](ui_retained.find_action(actions, strings.trim(strings.slice(typed, 0, end))))
        if index < actions.list.count {
            action := actions.list[index]
            hint : u8[..]
            defer runtime.array_free(&hint)
            ui_retained_markup.append_parameters(&hint, &action)
            palette.view.hint = ui_retained.copy_text(
                if hint.count > 0 { string_of_bytes(hint) } else { "It takes nothing." }
            )
        }
        else {
            palette.view.hint = ui_retained.copy_text("There's no action called that.")
        }
        return void
    }
    scores : i32[..]
    defer runtime.array_free(&scores)
    rows :: &palette.view.rows
    for i in cast[usize](0)..<actions.list.count {
        // A program's is_enabled may change the list
        if i >= actions.list.count {
            break
        }
        action := actions.list[i]
        score :: fit(action.name, typed) or_continue
        // After those as good: they stay in the order they were registered in
        at := scores.count
        loop {
            if at == 0 || at > scores.count || scores[at - 1] >= score {
                break
            }
            at -= 1
        }
        if at >= MAX_ROWS {
            continue
        }
        row :: Row.{
            name = ui_retained.copy_text(action.name),
            about = ui_retained.copy_text(action.about),
            keys = keys_for(palette, &action),
            enabled = ui_retained.is_enabled(actions, cast[u32](i)),
        }
        runtime.array_insert(&scores, at, score)
        runtime.array_insert(rows, at, row)
        if rows.count > MAX_ROWS {
            last :: rows[rows.count - 1]
            ui_retained.free_text(last.name)
            ui_retained.free_text(last.about)
            ui_retained.free_text(last.keys)
            runtime.array_remove(rows, rows.count - 1)
            runtime.array_remove(&scores, scores.count - 1)
        }
    }
    if palette.chosen >= rows.count {
        palette.chosen = if rows.count > 0 { rows.count - 1 } else { 0 }
    }
    for &row, i in rows^ {
        row.chosen = i == palette.chosen
    }
}

/** Whether an action takes anything that can be typed. */
takes_any :: fn(palette : ptr[mut Palette], name : string) -> bool {
    actions :: palette.target.actions or_return false
    index :: cast[usize](ui_retained.find_action(actions, name))
    if index >= actions.list.count {
        return false
    }
    action := actions.list[index]
    takes : u8[..]
    defer runtime.array_free(&takes)
    ui_retained_markup.append_parameters(&takes, &action)
    return takes.count > 0
}

/** Run a call, closing if it does, and saying why if it doesn't. */
run :: fn(palette : ptr[mut Palette], call : string) {
    error := ui_retained.ActionError.{}
    // Closed first: the action may open it again
    palette.view.open = false
    if ui_retained_markup.run_call(palette.target, call, &error) {
        return void
    }
    palette.view.open = true
    palette.refocus = true
    set_error(palette, ui_retained.error_message(&error))
}

/** Run an action by its name, or have its parameters typed. */
choose :: fn(palette : ptr[mut Palette], name : string) {
    call := strings.make_builder()
    defer strings.free_builder(&call)
    strings.builder_append(&call, name)
    if !takes_any(palette, name) {
        run(palette, strings.builder_string(&call))
        return void
    }
    strings.builder_append(&call, "(")
    set_typed(palette, strings.builder_string(&call), true)
    palette.refocus = true
}

/** Enter: run what's typed, or the action that's chosen. */
enter :: fn(palette : ptr[mut Palette]) {
    typed :: strings.trim(palette.typed)
    if name_end(typed) < typed.count {
        call := strings.make_builder()
        defer strings.free_builder(&call)
        strings.builder_append(&call, typed)
        if !strings.ends_with(typed, ")") {
            strings.builder_append(&call, ")")
        }
        run(palette, strings.builder_string(&call))
        return void
    }
    rows :: &palette.view.rows
    if palette.chosen < rows.count {
        row :: rows[palette.chosen]
        choose(palette, row.name)
        return void
    }
    palette.refocus = true
}

// ---- Its own actions

Nothing :: struct {}

Typed :: struct {
    text : string,
}

Chosen :: struct {
    name : string,
}

/** The palette an action's of. */
palette_of :: fn(call : ptr[mut ui_retained.Call]) -> ptr[mut Palette] {
    return cast[ptr[mut Palette]](call.app)
}

/** Register its actions: ui_retained_markup.SetupFn. */
set_up :: fn(actions : ptr[mut ui_retained.Actions], markup : ptr[mut ui_retained_markup.Markup]) {
    _ = ui_retained.register(actions, "close", close_run)
    _ = ui_retained.register(actions, "type", type_run)
    _ = ui_retained.register(actions, "enter", enter_run)
    _ = ui_retained.register(actions, "choose", choose_run)
}

close_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    close(palette_of(call))
    return null
}

type_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Typed]) -> ui_retained.ActionError? {
    set_typed(palette_of(call), params.text, false)
    return null
}

enter_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    enter(palette_of(call))
    return null
}

choose_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Chosen]) -> ui_retained.ActionError? {
    choose(palette_of(call), params.name)
    return null
}
