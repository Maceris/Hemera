package ui_retained_inspector

import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_recording from "vendor:ui_retained/recording"

/** What part of it is shown. */
Tab :: enum #backed_by(u8) {
    Tree,
    Log,
    Actions,
    Scripts,
    Record,
}

/** A node, as a row of the tree. */
TreeRow :: struct {
    /** Its handle as one number (key_of). */
    key : i64,
    /** Its id and kind, or with a filter, its path. */
    text : string,
    indent : i32,
    /** Whether it has any children. */
    parent   : bool,
    folded   : bool,
    selected : bool,
    shown    : bool,
}

/** Something said of the selected node, or a script's local. */
Fact :: struct {
    /** Its place in the list, as names can be the same. */
    key : i64,
    name : string,
    value : string,
}

/** An attribute of the selected node's element. */
BindingRow :: struct {
    key    : i64,
    name   : string,
    source : string,
    value  : string,
}

/** Something that happened. */
LogRow :: struct {
    /** Counted from 1 since it was made. */
    number : i64,
    /** Its own copy. */
    text : string,
    failed : bool,
}

/** An action of the program's. */
ActionRow :: struct {
    name    : string,
    takes   : string,
    about   : string,
    enabled : bool,
    /** Whether it's held when an event would run it. */
    held : bool,
}

/** An event that's held. */
HeldRow :: struct {
    key : i64,
    text : string,
}

/** A script, as ScriptTools.list gives them. */
ScriptRow :: struct {
    /** Tells it from every other, for as long as it runs. */
    key : i64,
    name : string,
    /** What it's doing, for people: "waits for ..". */
    state : string,
    /** Whether it's stopped at a line. */
    stopped : bool,
    /** The source and line it's stopped at; the line's 0 when it isn't. */
    source : string,
    line : i64,
    selected : bool,
}

/** A line of a script's source. */
SourceRow :: struct {
    number  : i64,
    text    : string,
    held    : bool,
    current : bool,
}

/** What the panel shows: inspector.kdl's data. Its texts are Inspector.texts, but for the log's. */
View :: struct {
    open    : bool,
    tab     : Tab,
    picking : bool,
    held    : HeldRow[..],
    nodes   : TreeRow[..],
    /** Whether there are more than MAX_ROWS. */
    more_nodes   : bool,
    has_selected : bool,
    facts        : Fact[..],
    bindings     : BindingRow[..],
    /** The last first. */
    log         : LogRow[..],
    actions     : ActionRow[..],
    has_scripts : bool,
    scripts     : ScriptRow[..],
    locals      : Fact[..],
    source_name : string,
    lines       : SourceRow[..],
    recording   : bool,
    recorded    : string,
}

/**
 * How it gets at the program's scripts, so that it needs no Lua itself: vendor:ui_retained/scripts/inspecting's connect
 * gives them. Texts they give are to be made with say, so they last long enough.
 */
ScriptTools :: struct {
    /** Given to the rest. */
    user : rawptr,
    /** Adds the running scripts. */
    list : fn(user : rawptr, inspector : ptr[mut Inspector], into : ptr[mut ScriptRow[..]]),
    /** Adds a stopped one's locals; their keys are set after. */
    locals : fn(user : rawptr, inspector : ptr[mut Inspector], key : i64, into : ptr[mut Fact[..]]),
    /** A source's text by its name; null for none. Good until it's changed. */
    source : fn(user : rawptr, name : string) -> string?,
    /** The source a script's name is of: "shop.lua" for "shop.lua#greet". */
    file_of : fn(name : string) -> string,
    /** Lets a stopped one go on, to its next line if step. */
    resume : fn(user : rawptr, key : i64, step : bool),
    /** Ends one. */
    end : fn(user : rawptr, key : i64),
    /** Whether scripts stop at a line. */
    stops : fn(user : rawptr, source : string, line : u32) -> bool,
    /** Has them, or not. */
    set_stop : fn(user : rawptr, source : string, line : u32, on : bool),
}

/** An event that's held. */
Held :: struct {
    /** Tells it from the others. */
    key : i64,
    event : ui_retained.Event,
    /** The action it would run; its own copy. */
    action : string,
}

/** How an inspector is. */
Options :: struct {
    /** The key that opens and closes it, taken from the program; .None for none. */
    key : imgui.ImGuiKey = .F12,
}

/** The most nodes and lines it shows at once, and things it remembers. */
MAX_ROWS :: 400
MAX_LOG :: 200
/** How many pixels a node's further in than the one it's in. */
INDENT : i32 : 12

/** An inspector. Made by make; at one address for its life. */
Inspector :: struct {
    /** The UI it's of. */
    target : ptr[mut ui_retained.Ui],
    options : Options,
    /** What it shows. A program may change open, tab and picking. */
    view : View,
    /** The node it shows the details of; none's for none. A program may set it. */
    selected : ui_retained.Handle,
    // ---- Its own
    ui : ui_retained.Ui,
    actions : ui_retained.Actions,
    markup : ptr[mut ui_retained_markup.Markup]?,
    /** The program's markup, for where nodes are from. */
    markups : ptr[mut ui_retained_markup.Markup][..],
    scripts : ScriptTools?,
    /** The script whose source is shown; 0 for none. */
    script : i64,
    /** The source shown; its own copy. */
    source : string,
    /** The nodes whose children are shown. */
    unfolded : ui_retained.Handle[..],
    /** What's in the nodes' filter; its own copy. */
    filter : string,
    /** The actions that are held. */
    breakpoints : string[..],
    held : Held[..],
    /** How many have been held, ever: the next one's key. */
    holds : i64,
    /** The event let go, for the hold to let by in the program's next frame. */
    released : ui_retained.Event,
    is_released : bool,
    /** How much has been logged. */
    logged : i64,
    /** The recording, or the last one; view.recording says whether it's going on. */
    recorder : ptr[mut ui_retained_recording.Recorder]?,
    /** The ImGui context of the last frame, for recording. */
    context_seen : ptr[mut imgui.ImGuiContext]?,
    /** Texts the view has until it's worked out again. */
    texts : string[..],
}

/** Files of its own, checked as it's compiled. */
FILES :: ui_retained_markup.EmbeddedFile.[
    .{name = "inspector.kdl", data = #file_data("inspector.kdl")},
    .{name = "theme.kdl", data = #file_data("theme.kdl")}
]
#run ui_retained_markup.check[View](FILES, "inspector.kdl", "theme.kdl", set_up)

/**
 * Make an inspector of a UI, closed.
 *
 * It takes the UI's holds (Ui.hold and hold_call), so there's to be one at a time; the program's watchers and
 * Actions.ran are left.
 *
 * @param target The UI, with its actions set; it must outlive the inspector.
 * @param options How it is.
 * @return The inspector, for free_inspector.
 */
make :: fn(target #escaping : ptr[mut ui_retained.Ui], options : Options = Options.{}) -> ptr[mut Inspector] {
    made :: new(Inspector)
    made.target = target
    made.options = options
    made.actions.app = made
    made.ui = ui_retained.make(&made.actions)
    made.ui.on_top = true
    made.ui.backdrop = "ui_retained inspector backdrop"
    markup :: ui_retained_markup.make(&made.ui, &made.view, "inspector.kdl")
    made.markup = markup
    set_up(&made.actions, markup)
    if !ui_retained_markup.load_embedded(markup, FILES, "inspector.kdl", "theme.kdl") {
        ui_retained_markup.log_issues(markup)
    }
    ui_retained.add_tool(target, &made.ui)
    ui_retained.watch_events(target, note_event, made)
    target.hold = hold_event
    target.hold_call = hold_call
    target.hold_user = made
    match target.actions {
        case Some(actions) => ui_retained.listen_to_actions(actions, note_action, made)
        case None => {}
    }
    return made
}

/** Free an inspector, letting go of the UI, which must still be there. Events it holds are dropped. */
free_inspector :: fn(inspector : ptr[mut Inspector]) {
    target :: inspector.target
    ui_retained.remove_tool(target, &inspector.ui)
    ui_retained.stop_watching(target, inspector)
    if target.hold_user == cast[rawptr](inspector) {
        target.hold = null
        target.hold_call = null
        target.hold_user = null
    }
    match target.actions {
        case Some(actions) => ui_retained.stop_listening(actions, inspector)
        case None => {}
    }
    free_recording(inspector)
    match inspector.markup {
        case Some(markup) => ui_retained_markup.free_markup(markup)
        case None => {}
    }
    ui_retained.free_ui(&inspector.ui)
    ui_retained.free_actions(&inspector.actions)
    ui_retained_markup.free_texts(&inspector.texts)
    ui_retained_markup.free_texts(&inspector.breakpoints)
    ui_retained.free_text(inspector.filter)
    ui_retained.free_text(inspector.source)
    clear_log(inspector)
    view :: &inspector.view
    runtime.array_free(&view.log)
    runtime.array_free(&view.held)
    runtime.array_free(&view.nodes)
    runtime.array_free(&view.facts)
    runtime.array_free(&view.bindings)
    runtime.array_free(&view.actions)
    runtime.array_free(&view.scripts)
    runtime.array_free(&view.locals)
    runtime.array_free(&view.lines)
    runtime.array_free(&inspector.markups)
    runtime.array_free(&inspector.unfolded)
    for &each in inspector.held {
        ui_retained.free_text(each.action)
    }
    runtime.array_free(&inspector.held)
    free(inspector)
}

/** Have it show where nodes are written, and what they're bound to; the markup must outlive it, or remove_markup. */
add_markup :: fn(inspector : ptr[mut Inspector], markup #escaping : ptr[mut ui_retained_markup.Markup]) {
    runtime.array_add(&inspector.markups, markup)
}

/** Undo add_markup, before the markup's freed; nothing if it wasn't added. */
remove_markup :: fn(inspector : ptr[mut Inspector], markup : ptr[mut ui_retained_markup.Markup]) {
    for each, i in inspector.markups {
        if each == markup {
            runtime.array_remove(&inspector.markups, i)
            return void
        }
    }
}

/**
 * Show it, if it's open: once a frame, after the program's ui_retained.frame, open or not.
 *
 * @param inspector The inspector.
 * @param g The ImGui context, the program's.
 */
frame :: fn(inspector : ptr[mut Inspector], g #escaping : ptr[mut imgui.ImGuiContext]) {
    inspector.context_seen = g
    // The program's frame has had its chance to run it
    inspector.is_released = false
    view :: &inspector.view
    if inspector.options.key != .None && imgui.is_key_pressed(g, inspector.options.key, false) {
        view.open = !view.open
    }
    if !view.open {
        view.picking = false
    }
    look_again(inspector)
    match inspector.markup {
        case Some(markup) => ui_retained_markup.refresh(markup)
        case None => {}
    }
    ui_retained.frame(&inspector.ui, g)
    if view.open {
        if view.picking {
            outline(inspector, g, node_under(inspector.target, g.io.mouse_pos), 0xff40c0ff)
        }
        outline(inspector, g, inspector.selected, 0xff2c7ac0)
    }
}

/** Draw round a node, over everything; nothing for one that isn't on the display. */
outline :: fn(
    inspector : ptr[mut Inspector],
    g : ptr[mut imgui.ImGuiContext],
    node : ui_retained.Handle,
    colour : u32
) {
    made :: ui_retained.get(inspector.target, node) or_return void
    rect :: made.rect
    if !made.shown || rect.max.x <= rect.min.x || rect.max.y <= rect.min.y {
        return void
    }
    list :: imgui.get_foreground_draw_list(g, null)
    imgui.draw_list_add_rect_filled(list, rect.min, rect.max, (colour & 0x00ff_ffff) | 0x3000_0000)
    imgui.draw_list_add_rect(list, rect.min, rect.max, colour)
}

/** The deepest node with a point in it, in the UI's topmost surface that has it; none's for none. */
node_under :: fn(ui : ptr[mut ui_retained.Ui], point : imgui.ImVec2) -> ui_retained.Handle {
    best := ui_retained.NO_NODE
    best_rank : u32 = 0
    for surface in ui.shown_surfaces {
        // Of two of one rank, the last is over the other but for a click since, which isn't known
        if holds_point(ui, surface, point) && ui_retained.rank_of(ui, surface) >= best_rank {
            best = surface
            best_rank = ui_retained.rank_of(ui, surface)
        }
    }
    if best == ui_retained.NO_NODE {
        return ui_retained.Handle.{}
    }
    loop {
        deeper := ui_retained.NO_NODE
        child := ui_retained.node_at(ui, best).first
        loop {
            if child == ui_retained.NO_NODE {
                break
            }
            if holds_point(ui, child, point) {
                deeper = child
            }
            child = ui_retained.node_at(ui, child).next
        }
        if deeper == ui_retained.NO_NODE {
            return ui_retained.handle_of(ui, best)
        }
        best = deeper
    }
}

/** Whether a node's shown with a point in it. */
holds_point :: fn(ui : ptr[mut ui_retained.Ui], index : u32, point : imgui.ImVec2) -> bool {
    made :: ui_retained.node_at(ui, index)
    rect :: made.rect
    return made.shown && point.x >= rect.min.x && point.x < rect.max.x && point.y >= rect.min.y && point.y < rect.max.y
}

// ---- What happens

/** Text for the view, formatted: good until the next frame. */
say :: fn(inspector : ptr[mut Inspector], format : string, values : any...) -> string {
    storage : u8[1024]
    text := text_buffer.make(storage[..])
    text_buffer.append_format(&text, format, values)
    return say_all(inspector, text_buffer.as_string(&text))
}

/** say, of text as it is, however long. */
say_all :: fn(inspector : ptr[mut Inspector], text : string) -> string {
    kept :: ui_retained.copy_text(text)
    if kept.count > 0 {
        runtime.array_add(&inspector.texts, kept)
    }
    return kept
}

/** Add a line to the log, dropping the oldest past MAX_LOG. */
log_line :: fn(inspector : ptr[mut Inspector], text : string, failed : bool = false) {
    log :: &inspector.view.log
    inspector.logged += 1
    runtime.array_insert(
        log,
        0,
        LogRow.{number = inspector.logged, text = ui_retained.copy_text(text), failed = failed}
    )
    if log.count > MAX_LOG {
        ui_retained.free_text(log[log.count - 1].text)
        runtime.array_remove(log, log.count - 1)
    }
}

/** Forget the log. */
clear_log :: fn(inspector : ptr[mut Inspector]) {
    for &line in inspector.view.log {
        ui_retained.free_text(line.text)
    }
    runtime.array_reset(&inspector.view.log)
}

/** A node's path, as say. */
path_of :: fn(inspector : ptr[mut Inspector], node : ui_retained.Handle) -> string {
    bytes : u8[..]
    defer runtime.array_free(&bytes)
    ui_retained.append_path(inspector.target, node, &bytes)
    return say_all(inspector, string_of_bytes(bytes))
}

/** Log an event of the program's: ui_retained.WatchFn, given the Inspector. */
note_event :: fn(user : rawptr, ui : ptr[mut ui_retained.Ui], event : ui_retained.Event) {
    inspector :: cast[ptr[mut Inspector]](user)
    log_line(inspector, say(inspector, "% %", event.kind, path_of(inspector, event.node)))
}

/** Log an action of the program's: ui_retained.ActionListenFn, given the Inspector. */
note_action :: fn(
    user : rawptr,
    call : ptr[mut ui_retained.Call],
    action : ptr[ui_retained.Action],
    params : rawptr,
    error : ptr[ui_retained.ActionError]?
) {
    inspector :: cast[ptr[mut Inspector]](user)
    text : u8[..]
    defer runtime.array_free(&text)
    // In as far as it was called by another
    for each in 0..<call.depth {
        ui_retained_markup.append_text(&text, "  ")
    }
    if !ui_retained_markup.append_call(&text, action, params) {
        ui_retained_markup.append_text(&text, " and more")
    }
    match error {
        case Some(why) => {
            ui_retained_markup.append_text(&text, " failed: ")
            ui_retained_markup.append_text(&text, ui_retained.error_message(why))
        }
        case None => {}
    }
    log_line(inspector, string_of_bytes(text), error is_some)
}

// ---- Breakpoints on actions

/** Where a breakpoint on an action is; the count for none. */
breakpoint_at :: fn(inspector : ptr[Inspector], action : string) -> usize {
    for each, i in inspector.breakpoints {
        if strings.equal(each, action) {
            return i
        }
    }
    return inspector.breakpoints.count
}

/**
 * Hold an action when an event's about to run it, or stop a script that is (ScriptTools), or no longer; what's held
 * already stays so.
 */
set_breakpoint :: fn(inspector : ptr[mut Inspector], action : string, on : bool) {
    at :: breakpoint_at(inspector, action)
    if at < inspector.breakpoints.count {
        if !on {
            ui_retained.free_text(inspector.breakpoints[at])
            runtime.array_remove(&inspector.breakpoints, at)
        }
    }
    else if on {
        runtime.array_add(&inspector.breakpoints, ui_retained.copy_text(action))
    }
}

/** Hold an event whose action has a breakpoint: ui_retained.HoldFn, given the Inspector. */
hold_event :: fn(
    user : rawptr,
    ui : ptr[mut ui_retained.Ui],
    event : ui_retained.Event,
    action : ptr[ui_retained.Action]
) -> bool {
    inspector :: cast[ptr[mut Inspector]](user)
    released :: inspector.released
    if inspector.is_released
        && released.kind == event.kind
        && released.node.index == event.node.index
        && released.node.generation == event.node.generation {
        inspector.is_released = false
        return false
    }
    if breakpoint_at(inspector, action.name) >= inspector.breakpoints.count {
        return false
    }
    inspector.holds += 1
    runtime.array_add(
        &inspector.held,
        Held.{key = inspector.holds, event = event, action = ui_retained.copy_text(action.name)}
    )
    inspector.view.open = true
    log_line(inspector, say(inspector, "Held % of %", action.name, path_of(inspector, event.node)))
    return true
}

/** Have a script stop before an action that has a breakpoint: ui_retained.HoldCallFn, given the Inspector. */
hold_call :: fn(user : rawptr, ui : ptr[mut ui_retained.Ui], action : ptr[ui_retained.Action], by : string) -> bool {
    inspector :: cast[ptr[mut Inspector]](user)
    // Without the scripts shown there'd be nothing to let it go on with
    if inspector.scripts is_none || breakpoint_at(inspector, action.name) >= inspector.breakpoints.count {
        return false
    }
    inspector.view.open = true
    log_line(inspector, say(inspector, "Held % of %", action.name, by))
    return true
}

/**
 * Let a held event's action run, in the program's next frame, or drop the event.
 *
 * @param inspector The inspector.
 * @param key Which: its Held.key.
 * @param run Whether it's to run.
 * @return Whether it's done: not if there's none, or it's to run and another was let go since the last frame.
 */
let_go :: fn(inspector : ptr[mut Inspector], key : i64, run : bool) -> bool {
    for &each, i in inspector.held {
        if each.key != key {
            continue
        }
        if run {
            if inspector.is_released {
                return false
            }
            inspector.released = each.event
            inspector.is_released = true
            ui_retained.emit(inspector.target, each.event.node, each.event.kind)
        }
        ui_retained.free_text(each.action)
        runtime.array_remove(&inspector.held, i)
        return true
    }
    return false
}

// ---- Recording

/**
 * Start recording what's done to the program's UI, in place of the last recording.
 *
 * @return Whether it's started: not before the first frame.
 */
record :: fn(inspector : ptr[mut Inspector], kind : ui_retained_recording.Kind) -> bool {
    g :: inspector.context_seen or_return false
    free_recording(inspector)
    inspector.recorder = ui_retained_recording.start(inspector.target, g, kind)
    inspector.view.recording = true
    return true
}

/** Stop recording: what it has stays, for recorded, until the next is started. */
stop_recording :: fn(inspector : ptr[mut Inspector]) {
    match inspector.recorder {
        case Some(recorder) => ui_retained_recording.stop(recorder)
        case None => {}
    }
    inspector.view.recording = false
}

/** Free the recording, if there's one. */
free_recording :: fn(inspector : ptr[mut Inspector]) {
    match inspector.recorder {
        case Some(recorder) => ui_retained_recording.free_recorder(recorder)
        case None => {}
    }
    inspector.recorder = null
    inspector.view.recording = false
}
