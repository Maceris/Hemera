package ui_retained_inspector

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"
import ui_retained_recording from "vendor:ui_retained/recording"

/*
 * Working out what the panel shows, each frame it's open, and only what's on the tab that's up; and its actions.
 */

/** A handle as one number, for markup to tell nodes apart by. */
key_of :: fn(node : ui_retained.Handle) -> i64 {
    // Generations start at 1, so no node's is 0
    return cast[i64](node.generation & 0x7fff_ffff) << 32 | cast[i64](node.index)
}

/** The handle a key's of. */
node_of_key :: fn(target : ptr[mut ui_retained.Ui], key : i64) -> ui_retained.Handle {
    made :: ui_retained.handle_of(target, cast[u32](key & 0xffff_ffff))
    return if key_of(made) == key { made } else { ui_retained.Handle.{} }
}

/** Whether two handles are of one node. */
same_node :: fn(a : ui_retained.Handle, b : ui_retained.Handle) -> bool {
    return a.index == b.index && a.generation == b.generation
}

/** Work out the view again. */
look_again :: fn(inspector : ptr[mut Inspector]) {
    view :: &inspector.view
    runtime.array_reset(&view.held)
    runtime.array_reset(&view.nodes)
    runtime.array_reset(&view.facts)
    runtime.array_reset(&view.bindings)
    runtime.array_reset(&view.actions)
    runtime.array_reset(&view.scripts)
    runtime.array_reset(&view.locals)
    runtime.array_reset(&view.lines)
    view.source_name = ""
    view.recorded = ""
    for text in inspector.texts {
        ui_retained.free_text(text)
    }
    runtime.array_reset(&inspector.texts)
    view.has_selected = ui_retained.get(inspector.target, inspector.selected) is_some
    view.has_scripts = inspector.scripts is_some
    if !view.open {
        return void
    }
    for &each in inspector.held {
        text :: say(inspector, "Held: % of %", each.action, path_of(inspector, each.event.node))
        runtime.array_add(&view.held, HeldRow.{key = each.key, text = text})
    }
    match view.tab {
        case .Tree => {
            show_tree(inspector)
            show_node(inspector)
        }
        case .Log => {}
        case .Actions => show_actions(inspector)
        case .Scripts => show_scripts(inspector)
        case .Record => match inspector.recorder {
            case Some(recorder) => view.recorded = say_all(inspector, ui_retained_recording.text(recorder))
            case None => {}
        }
    }
}

// ---- The tree

/** Fill in the nodes: those unfolded, or with a filter, those whose paths have it. */
show_tree :: fn(inspector : ptr[mut Inspector]) {
    target :: inspector.target
    view :: &inspector.view
    view.more_nodes = false
    // Those that are gone needn't be kept unfolded
    i := inspector.unfolded.count
    loop {
        if i == 0 {
            break
        }
        i -= 1
        if i < inspector.unfolded.count && ui_retained.get(target, inspector.unfolded[i]) is_none {
            runtime.array_remove(&inspector.unfolded, i)
        }
    }
    for each in cast[usize](0)..<target.surfaces.count {
        show_branch(inspector, ui_retained.surface_at(target, each), 0)
    }
}

/** Add a node to the tree, and what's in it. */
show_branch :: fn(inspector : ptr[mut Inspector], index : u32, depth : i32) {
    target :: inspector.target
    view :: &inspector.view
    if view.nodes.count >= MAX_ROWS {
        view.more_nodes = true
        return void
    }
    node :: ui_retained.handle_of(target, index)
    filtered :: inspector.filter.count > 0
    made :: ui_retained.node_at(target, index)
    open := filtered
    for each in inspector.unfolded {
        open = open || same_node(each, node)
    }
    row := TreeRow.{
        key = key_of(node),
        parent = made.first != ui_retained.NO_NODE && !filtered,
        folded = !open,
        selected = same_node(node, inspector.selected),
        shown = made.shown,
    }
    if filtered {
        row.text = path_of(inspector, node)
        if strings.find(row.text, inspector.filter) is_some {
            runtime.array_add(&view.nodes, row)
        }
    }
    else {
        row.indent = depth * INDENT
        row.text = say(inspector, "%  %", made.id, ui_retained.kind_name(made.spec.kind))
        runtime.array_add(&view.nodes, row)
    }
    if !open {
        return void
    }
    child := made.first
    loop {
        if child == ui_retained.NO_NODE {
            break
        }
        show_branch(inspector, child, depth + 1)
        child = ui_retained.node_at(target, child).next
    }
}

/** Show a node's children, or no longer. */
set_unfolded :: fn(inspector : ptr[mut Inspector], node : ui_retained.Handle, on : bool) {
    for each, i in inspector.unfolded {
        if same_node(each, node) {
            if !on {
                runtime.array_remove(&inspector.unfolded, i)
            }
            return void
        }
    }
    if on {
        runtime.array_add(&inspector.unfolded, node)
    }
}

/** Show a node's details, and in the tree, what it's in unfolded. */
select :: fn(inspector : ptr[mut Inspector], node : ui_retained.Handle) {
    inspector.selected = node
    at :: ui_retained.index_of(inspector.target, node)
    if at == ui_retained.NO_NODE {
        return void
    }
    above := ui_retained.node_at(inspector.target, at).parent
    loop {
        if above == ui_retained.NO_NODE {
            break
        }
        set_unfolded(inspector, ui_retained.handle_of(inspector.target, above), true)
        above = ui_retained.node_at(inspector.target, above).parent
    }
}

// ---- A node

/** Add a fact to a list. */
add_fact :: fn(into : ptr[mut Fact[..]], name #escaping : string, value #escaping : string) {
    runtime.array_add(into, Fact.{key = cast[i64](into.count), name = name, value = value})
}

/** A colour as a theme's file has it; "none" for one that isn't seen at all. */
say_colour :: fn(inspector : ptr[mut Inspector], colour : u32) -> string {
    if colour >> 24 == 0 {
        return "none"
    }
    r :: colour & 0xff
    g :: (colour >> 8) & 0xff
    b :: (colour >> 16) & 0xff
    return say(inspector, "#%{02x}%{02x}%{02x}%{02x}", r, g, b, colour >> 24)
}

/** The names of states, each at its bit. */
STATE_NAMES :: string.[
    "checked",
    "focused",
    "hovered",
    "held",
    "disabled",
    "appearing",
    "leaving",
    "dragged",
    "accepting",
    "targeted"
]
/** What an event's called, by EventKind. */
EVENT_NAMES :: string.["on-click", "on-change", "on-submit", "on-close", "on-drop"]

/** Fill in what's known of the selected node. */
show_node :: fn(inspector : ptr[mut Inspector]) {
    target :: inspector.target
    at :: ui_retained.index_of(target, inspector.selected)
    if at == ui_retained.NO_NODE {
        return void
    }
    view :: &inspector.view
    facts :: &view.facts
    made :: ui_retained.node_at(target, at)
    add_fact(facts, "path", path_of(inspector, inspector.selected))
    for markup in inspector.markups {
        match ui_retained_markup.origin_of(markup, inspector.selected) {
            case Some(origin) => add_fact(facts, "written", say(inspector, "% line %", origin.file, origin.line))
            case None => {}
        }
    }
    kind :: ui_retained.kind_name(made.spec.kind)
    class :: if made.class.count > 0 { made.class } else { "none" }
    add_fact(facts, "kind", say(inspector, "%, class %", kind, class))
    text :: ui_retained.text_of(target, inspector.selected)
    if text.count > 0 {
        add_fact(facts, "text", say_all(inspector, text))
    }
    states : u8[..]
    defer runtime.array_free(&states)
    ui_retained_markup.append_text(
        &states,
        if made.shown { "shown" } else if made.hidden { "hidden" } else { "in what's hidden" }
    )
    for name, i in STATE_NAMES {
        if (made.states >> cast[u8](i)) & 1 != 0 {
            ui_retained_markup.append_text(&states, ", ")
            ui_retained_markup.append_text(&states, name)
        }
    }
    add_fact(facts, "state", say_all(inspector, string_of_bytes(states)))
    if made.shown {
        rect :: made.rect
        add_fact(facts, "place", say(inspector, "%{.0}, %{.0}", rect.min.x, rect.min.y))
        add_fact(facts, "size", say(inspector, "%{.0} by %{.0}", made.w, made.h))
        look :: made.look
        add_fact(facts, "padding", say(inspector, "%, %; gap %", look.padding_x, look.padding_y, look.gap))
        add_fact(facts, "background", say_colour(inspector, look.background))
        border :: say_colour(inspector, look.border)
        add_fact(facts, "border", say(inspector, "%, % wide; corner %", border, look.border_width, look.corner))
        add_fact(facts, "text colour", say_colour(inspector, look.text))
    }
    actions :: target.actions
    for binding, i in made.bindings {
        match actions {
            case Some(registry) => {
                action :: cast[usize](binding.action)
                if action < registry.list.count && i < EVENT_NAMES.count {
                    add_fact(facts, EVENT_NAMES[i], say_all(inspector, registry.list[action].name))
                }
            }
            case None => {}
        }
    }
    bindings : ui_retained_markup.Binding[..]
    for markup in inspector.markups {
        ui_retained_markup.add_bindings(markup, inspector.selected, &bindings)
    }
    for &binding in bindings {
        runtime.array_add(
            &view.bindings,
            BindingRow.{
                key = cast[i64](view.bindings.count),
                name = say_all(inspector, binding.attribute),
                source = say_all(inspector, binding.source),
                value = say_all(inspector, binding.value),
            }
        )
    }
    ui_retained_markup.free_bindings(&bindings)
}

// ---- Actions

/** Fill in the program's actions. */
show_actions :: fn(inspector : ptr[mut Inspector]) {
    actions :: inspector.target.actions or_return void
    for i in cast[usize](0)..<actions.list.count {
        if i >= actions.list.count {
            break
        }
        // A copy: enabled may register another, which moves the list
        action := actions.list[i]
        takes : u8[..]
        ui_retained_markup.append_parameters(&takes, &action)
        runtime.array_add(
            &inspector.view.actions,
            ActionRow.{
                name = say_all(inspector, action.name),
                takes = say_all(inspector, string_of_bytes(takes)),
                about = say_all(inspector, action.about),
                enabled = ui_retained.is_enabled(actions, cast[u32](i)),
                held = breakpoint_at(inspector, action.name) < inspector.breakpoints.count,
            }
        )
        runtime.array_free(&takes)
    }
}

// ---- Scripts

/** Fill in the scripts, and the source of the one chosen, or of one that's stopped. */
show_scripts :: fn(inspector : ptr[mut Inspector]) {
    tools :: inspector.scripts or_return void
    view :: &inspector.view
    tools.list(tools.user, inspector, &view.scripts)
    chosen := ScriptRow.{}
    for &row in view.scripts {
        if row.key == inspector.script {
            row.selected = true
            chosen = row^
        }
    }
    if chosen.key == 0 {
        for &row in view.scripts {
            // One that stops is what's to be looked at, with nothing chosen
            if row.stopped && chosen.key == 0 {
                row.selected = true
                chosen = row^
            }
        }
    }
    if chosen.key != 0 {
        file :: if chosen.stopped { chosen.source } else { tools.file_of(chosen.name) }
        if !strings.equal(file, inspector.source) {
            ui_retained.free_text(inspector.source)
            inspector.source = ui_retained.copy_text(file)
        }
        if chosen.stopped {
            tools.locals(tools.user, inspector, chosen.key, &view.locals)
            for &local, i in view.locals {
                local.key = cast[i64](i)
            }
        }
    }
    // Of the last one chosen, once it's ended, so breakpoints can be set for the next
    text :: tools.source(tools.user, inspector.source) or_return void
    view.source_name = inspector.source
    rest := text
    number : i64 = 0
    loop {
        number += 1
        end :: strings.find(rest, "\n") or_else rest.count
        runtime.array_add(
            &view.lines,
            SourceRow.{
                number = number,
                text = say_all(inspector, strings.slice(rest, 0, end)),
                held = tools.stops(tools.user, inspector.source, cast[u32](number)),
                current = chosen.stopped && chosen.line == number,
            }
        )
        if end >= rest.count || view.lines.count >= MAX_ROWS {
            break
        }
        rest = strings.slice(rest, end + 1, rest.count)
    }
}

// ---- Its own actions

Nothing :: struct {}

ShowTab :: struct {
    tab : Tab,
}

Keyed :: struct {
    key : i64,
}

Switched :: struct {
    on : bool,
}

Filter :: struct {
    text : string,
}

LetGo :: struct {
    key : i64,
    run : bool,
}

BreakOn :: struct {
    action : string,
    on : bool,
}

BreakLine :: struct {
    line : i64,
}

Resume :: struct {
    key : i64,
    step : bool,
}

Record :: struct {
    kind : ui_retained_recording.Kind,
}

/** The inspector an action's of: Actions.app. */
inspector_of :: fn(call : ptr[mut ui_retained.Call]) -> ptr[mut Inspector] {
    return cast[ptr[mut Inspector]](call.app)
}

/** Register its actions: ui_retained_markup.SetupFn. */
set_up :: fn(actions : ptr[mut ui_retained.Actions], markup : ptr[mut ui_retained_markup.Markup]) {
    _ = ui_retained.register(actions, "close", close_run)
    _ = ui_retained.register(actions, "show_tab", show_tab_run)
    _ = ui_retained.register(actions, "pick", pick_run)
    _ = ui_retained.register(actions, "pick_here", pick_here_run)
    _ = ui_retained.register(actions, "select", select_run)
    _ = ui_retained.register(actions, "fold", fold_run)
    _ = ui_retained.register(actions, "filter", filter_run)
    _ = ui_retained.register(actions, "let_go", let_go_run)
    _ = ui_retained.register(actions, "break_on", break_on_run)
    _ = ui_retained.register(actions, "clear_log", clear_log_run)
    _ = ui_retained.register(actions, "select_script", select_script_run)
    _ = ui_retained.register(actions, "break_line", break_line_run)
    _ = ui_retained.register(actions, "resume", resume_run)
    _ = ui_retained.register(actions, "end_script", end_script_run)
    _ = ui_retained.register(actions, "record", record_run)
    _ = ui_retained.register(actions, "stop_recording", stop_recording_run)
    _ = ui_retained.register(actions, "expect_selected", expect_selected_run)
    _ = ui_retained.register(actions, "copy_recorded", copy_recorded_run)
}

close_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    inspector_of(call).view.open = false
    return null
}

show_tab_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[ShowTab]) -> ui_retained.ActionError? {
    inspector_of(call).view.tab = params.tab
    return null
}

pick_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Switched]) -> ui_retained.ActionError? {
    inspector_of(call).view.picking = params.on
    return null
}

pick_here_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    g :: inspector.context_seen or_return null
    inspector.view.picking = false
    select(inspector, node_under(inspector.target, g.io.mouse_pos))
    return null
}

select_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Keyed]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    select(inspector, node_of_key(inspector.target, params.key))
    return null
}

fold_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Keyed]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    node :: node_of_key(inspector.target, params.key)
    unfolded := false
    for each in inspector.unfolded {
        unfolded = unfolded || same_node(each, node)
    }
    set_unfolded(inspector, node, !unfolded)
    return null
}

filter_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Filter]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    ui_retained.free_text(inspector.filter)
    inspector.filter = ui_retained.copy_text(params.text)
    return null
}

let_go_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[LetGo]) -> ui_retained.ActionError? {
    return if let_go(inspector_of(call), params.key, params.run) { null } else { ui_retained.action_error("not now") }
}

break_on_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[BreakOn]) -> ui_retained.ActionError? {
    set_breakpoint(inspector_of(call), params.action, params.on)
    return null
}

clear_log_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    clear_log(inspector_of(call))
    return null
}

select_script_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Keyed]) -> ui_retained.ActionError? {
    inspector_of(call).script = params.key
    return null
}

break_line_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[BreakLine]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    tools :: inspector.scripts or_return null
    line :: cast[u32](params.line)
    tools.set_stop(tools.user, inspector.source, line, !tools.stops(tools.user, inspector.source, line))
    return null
}

resume_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Resume]) -> ui_retained.ActionError? {
    tools :: inspector_of(call).scripts or_return null
    tools.resume(tools.user, params.key, params.step)
    return null
}

end_script_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Keyed]) -> ui_retained.ActionError? {
    tools :: inspector_of(call).scripts or_return null
    tools.end(tools.user, params.key)
    return null
}

record_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Record]) -> ui_retained.ActionError? {
    return if record(inspector_of(call), params.kind) { null } else { ui_retained.action_error("not yet") }
}

stop_recording_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    stop_recording(inspector_of(call))
    return null
}

expect_selected_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    recorder :: inspector.recorder or_return null
    if ui_retained_recording.expect(recorder, inspector.selected) {
        return null
    }
    return ui_retained.action_error("only a test expects")
}

copy_recorded_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[Nothing]) -> ui_retained.ActionError? {
    inspector :: inspector_of(call)
    g :: inspector.context_seen or_return null
    match inspector.recorder {
        case Some(recorder) => imgui.set_clipboard_text(g, ui_retained_recording.text(recorder))
        case None => {}
    }
    return null
}
