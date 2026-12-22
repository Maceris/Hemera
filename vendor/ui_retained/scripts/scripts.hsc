package ui_retained_scripts

import compiler from "base:compiler"
import runtime from "base:runtime"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import lua from "vendor:lua"
import lua_host from "vendor:lua/host"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup as markup from "vendor:ui_retained/markup"

/*
 * Scripts: a program's Lua sources and what's running of them. Nothing here runs Lua but update and set_source, so
 * starting and stopping scripts is safe from anywhere: an action, one a script called, or markup being loaded.
 */

/** A script that was started. The zero value is none, and one that's ended finds nothing. */
Script :: struct {
    index : u32,
    /** From 1; another script in the same place has another. */
    generation : u32,
}

/** How a program's scripts run. */
Options :: struct {
    /** The most memory they may all have together, in bytes, Lua's own libraries (about 40 KB) with it. */
    memory_cap : usize = 64 * 1024 * 1024,
    /**
     * How much a script may do in a frame before it's put off to the next, in Lua instructions, library work costing as
     * many as it takes as long as: 100,000 are around a millisecond. What can't be put off in the middle, like one
     * call of string.rep or table.sort, may take as many again, or 100,000 if that's more; past that the script fails.
     */
    budget : i64 = 100_000,
    /** How many scripts may use up their budget in one frame; the rest that are ready wait for the next. */
    busy : usize = 4,
}

/** Why a script wasn't started. */
StartFault :: enum {
    /** No source has the name before its "#". */
    NO_SOURCE,
}

/** A source: what a script is a run of. */
Source :: struct {
    /** Its name, as given to start before any "#", and in errors. */
    name : string,
    text : string,
}

/** What a script's doing. */
State :: enum {
    /** It hasn't run yet: update will start it. */
    Starting,
    /** It has more to do, and goes on in the next update. */
    Ready,
    /** It's stopped at a line, for a debugger: resume lets it go on. */
    Stopped,
    /** It's waiting, for what Listed.wait says. */
    Waiting,
    /** It's been stopped, and update will end it. */
    Stopping,
}

/** A script that's running, or a free place for one. */
Run :: struct {
    /** The place's: Script's. */
    generation : u32 = 1,
    /** Whether it's a script at all. */
    alive : bool,
    /** What it was started as. */
    name : string,
    /** Whether it ends with a node. */
    has_node : bool,
    node : ui_retained.Handle,
    /** Whether it's been loaded, so id is good. */
    loaded : bool,
    /** Whether it's to end. */
    stopping : bool,
    id : lua_host.ScriptId,
    /** When it was started, by Scripts.time. */
    started : f64,
    /** Whether it's to stop at the next line it gets to (debugging.hsc). */
    step : bool,
    /** The source and line it's stopped at; the line's 0 when it isn't. */
    stopped_source : string,
    stopped_line : u32,
    /** The action it's stopped before running, when that's why (debugging.hsc); empty otherwise. */
    stopped_action : string,
}

/** A node's script, as markup gives it: remembered while the node's there, though the script may have ended. */
NodeScript :: struct {
    node : ui_retained.Handle,
    name : string,
    script : Script,
}

/**
 * Told that a script has ended, by itself, by failing, or by being stopped.
 *
 * @param user Scripts.ended_user.
 * @param script The script, which is still found in this call.
 * @param name What it was started as.
 * @param error Why it failed; empty if it didn't.
 */
EndedFn :: alias fn(user : rawptr, script : Script, name : string, error : string)

/** The most problems kept. */
MAX_PROBLEMS :: 100

/** A UI's scripts. Made by make; at one address for its life. */
Scripts :: struct {
    /** The UI they act on. */
    ui : ptr[mut ui_retained.Ui],
    options : Options,
    /** Told of each script that ends; null for nothing. It may start scripts. */
    ended : EndedFn?,
    /** Given to ended. */
    ended_user : rawptr,
    /** What went wrong, the first MAX_PROBLEMS, as it was logged: clear_problems empties it. */
    problems : string[..],
    /** Where scripts stop: set_breakpoint's. */
    breakpoints : Breakpoint[..],
    /** The seconds update has been given: what ui.after goes by. */
    time : f64,
    // ---- Its own
    /** Lua, by its state: vm_in gives the Vm. */
    host : ptr[mut lua_host.HostState],
    /** The program's data. */
    model : rawptr,
    /** The type of a pointer to it. */
    model_type : ptr[compiler.TypeInfo]?,
    sources : Source[..],
    runs : Run[..],
    /** The run each of Lua's scripts is, by its ScriptId's index. */
    by_id : u32[..],
    node_scripts : NodeScript[..],
    waits : Wait[..],
    /** The globals every script has a view of (globals.hsc), by name. */
    areas : string[..],
    /** How many of the registry's actions are in them. */
    bound : usize,
    /** What a bad index is read and written as. */
    spare : Run,
}

/** No run: an index past every one's. */
NO_RUN : u32 : 0xffff_ffff

/**
 * Make a UI's scripts, with no sources: set_source gives them.
 *
 * @tparam M The program's data's type, a struct, which scripts see as data: usually the markup's model.
 * @param ui The UI, whose actions scripts can call; at one address, for as long as the scripts are kept.
 * @param model The program's data, read whenever a script does; at one address likewise.
 * @param options How they run.
 * @return The scripts, for free_scripts; null if the memory cap has no room for Lua itself.
 */
make :: fn[M](
    ui #escaping : ptr[mut ui_retained.Ui],
    model #escaping : ptr[M],
    options : Options = Options.{}
) -> ptr[mut Scripts]? {
    return make_for(ui, cast[rawptr](model), type_info_of(ptr[M]), options)
}

/** make, given the type of a pointer to the program's data. */
make_for :: fn(
    ui #escaping : ptr[mut ui_retained.Ui],
    model #escaping : rawptr,
    model_type #escaping : ptr[compiler.TypeInfo],
    options : Options
) -> ptr[mut Scripts]? {
    made :: new(Scripts)
    match lua_host.open_vm(lua_host.VmOptions.{memory_cap = options.memory_cap, app = made}) {
        case Ok(vm) => {
            opened := vm
            made.host = opened.host
            // free_scripts closes it
            compiler.forget(opened)
        }
        case Error(error) => {
            lua_host.release_host_error(error)
            free(made)
            return null
        }
    }
    made.ui = ui
    made.options = options
    made.model = model
    made.model_type = model_type
    match lua_host.protected(vm_in(made).L, open_globals_step, null) {
        case Ok => {}
        case Error(error) => {
            lua_host.release_host_error(error)
            close_lua(made)
            free(made)
            return null
        }
    }
    ui_retained.watch_events(ui, watch_event, made)
    return made
}

/**
 * The scripts' Vm, for vendor:lua/host's functions, like prepare_type for an action whose parameters have arrays of
 * structs with defaults. Scripts are started with start, not new_script: update ends any others.
 */
vm_in :: fn(scripts : ptr[mut Scripts]) -> ptr[mut lua_host.Vm] {
    return &scripts.host.vm
}

/** Close Lua, and with it every script. */
close_lua :: fn(scripts : ptr[mut Scripts]) {
    lua_host.close_vm(lua_host.Vm.{L = scripts.host.vm.L, host = scripts.host})
}

/**
 * Free a UI's scripts, ending those running, whose to-be-closed variables are closed; Scripts.ended isn't told. The UI
 * must still be there, and no script may be running this moment: not from an action a script called.
 */
free_scripts :: fn(scripts : ptr[mut Scripts]) {
    close_lua(scripts)
    ui_retained.stop_watching(scripts.ui, scripts)
    for &source in scripts.sources {
        ui_retained.free_text(source.name)
        ui_retained.free_text(source.text)
    }
    runtime.array_free(&scripts.sources)
    free_breakpoints(scripts)
    for &run in scripts.runs {
        ui_retained.free_text(run.name)
    }
    runtime.array_free(&scripts.runs)
    for &each in scripts.node_scripts {
        ui_retained.free_text(each.name)
    }
    runtime.array_free(&scripts.node_scripts)
    for &wait in scripts.waits {
        ui_retained.free_text(wait.selector)
    }
    runtime.array_free(&scripts.waits)
    for area in scripts.areas {
        ui_retained.free_text(area)
    }
    runtime.array_free(&scripts.areas)
    clear_problems(scripts)
    runtime.array_free(&scripts.by_id)
    free(scripts)
}

/**
 * Let markup's elements have scripts, with script="file.lua#name". Before the markup's loaded; it must be freed first.
 */
connect :: fn(scripts #escaping : ptr[mut Scripts], made : ptr[mut markup.Markup]) {
    made.start_script = start_for_node
    made.start_script_user = scripts
}

/** Forget the problems. */
clear_problems :: fn(scripts : ptr[mut Scripts]) {
    for text in scripts.problems {
        ui_retained.free_text(text)
    }
    runtime.array_free(&scripts.problems)
}

/** Log what went wrong with runtime.log_error, and keep it in Scripts.problems. */
problem :: fn(scripts : ptr[mut Scripts], message : string, traceback : string = "") {
    if traceback.count > 0 {
        runtime.log_error("%\n%", message, traceback)
    }
    else {
        runtime.log_error("%", message)
    }
    if scripts.problems.count < MAX_PROBLEMS {
        runtime.array_add(&scripts.problems, ui_retained.copy_text(message))
    }
}

/** Log what went wrong, formatted; cut past 512 bytes. */
problem_with :: fn(scripts : ptr[mut Scripts], format : string, values : any...) {
    storage : u8[512]
    text := text_buffer.make(storage[..])
    text_buffer.append_format(&text, format, values)
    problem(scripts, text_buffer.as_string(&text))
}

// ---- Sources

/** A source's place; the count for none. */
source_at :: fn(scripts : ptr[Scripts], name : string) -> usize {
    for &source, i in scripts.sources {
        if strings.equal(source.name, name) {
            return i
        }
    }
    return scripts.sources.count
}

/**
 * Give a source its text, in place of any it had. Scripts of nodes that are runs of it start again, or start if they
 * couldn't for want of it; others finish on the text they started with.
 *
 * @param scripts The scripts.
 * @param name Its name, usually a file's, without a "#"; copied.
 * @param text Lua source text; copied.
 * @return Whether it was taken: not if it doesn't compile, which is a problem and leaves what was there, nor from an
 *     action a script called.
 */
set_source :: fn(scripts : ptr[mut Scripts], name : string, text : string) -> bool {
    vm :: vm_in(scripts)
    if lua_host.running_script(vm) is_some {
        problem_with(scripts, "%: a source can't be changed by a script", name)
        return false
    }
    match lua_host.load_text(vm, text, name) {
        case Ok(function) => lua_host.release_ref(function)
        case Error(error) => {
            problem(scripts, error.message)
            lua_host.release_host_error(error)
            return false
        }
    }
    at :: source_at(scripts, name)
    if at < scripts.sources.count {
        source :: &scripts.sources[at]
        ui_retained.free_text(source.text)
        source.text = ui_retained.copy_text(text)
    }
    else {
        runtime.array_add(
            &scripts.sources,
            Source.{name = ui_retained.copy_text(name), text = ui_retained.copy_text(text)}
        )
    }
    for &each in scripts.node_scripts {
        file, _ :: split_name(each.name)
        if strings.equal(file, name) {
            stop(scripts, each.script)
            each.script = add_run(scripts, each.name, each.node)
        }
    }
    return true
}

/** Split "file#entry" into its parts; the entry is empty if there's no "#". */
split_name :: fn(name : string) -> (file : string, entry : string) {
    bytes :: string_bytes(name)
    for byte, i in bytes {
        if byte == '#' && i < bytes.count {
            return string_of_bytes(bytes[0..<i]), string_of_bytes(bytes[i + 1..<bytes.count])
        }
    }
    return name, ""
}

// ---- Starting and stopping

/** A run by its index; a scratch one for a bad index. */
run_at :: fn(scripts : ptr[mut Scripts], index : u32) -> ptr[mut Run] {
    at :: cast[usize](index)
    return if at < scripts.runs.count { &scripts.runs[at] } else { &scripts.spare }
}

/** A script's run; NO_RUN if it's ended. */
run_of :: fn(scripts : ptr[Scripts], script : Script) -> u32 {
    at :: cast[usize](script.index)
    if at >= scripts.runs.count || !scripts.runs[at].alive || scripts.runs[at].generation != script.generation {
        return NO_RUN
    }
    return script.index
}

/** Whether a script hasn't ended. */
is_running :: fn(scripts : ptr[Scripts], script : Script) -> bool {
    return run_of(scripts, script) != NO_RUN
}

/** Add a run for update to start; with a node, if it's one's. */
add_run :: fn(scripts : ptr[mut Scripts], name : string, node : ui_retained.Handle) -> Script {
    index := scripts.runs.count
    for &run, i in scripts.runs {
        if !run.alive {
            index = i
            break
        }
    }
    if index == scripts.runs.count {
        runtime.array_add(&scripts.runs, Run.{})
    }
    run :: run_at(scripts, cast[u32](index))
    generation :: run.generation
    run^ = Run.{
        generation = generation,
        alive = true,
        name = ui_retained.copy_text(name),
        has_node = node.generation != 0,
        node = node,
        started = scripts.time,
    }
    return Script.{index = cast[u32](index), generation = generation}
}

/**
 * Start a script: it first runs in the next update.
 *
 * @param scripts The scripts.
 * @param name A source's name, to run the whole of it; or that, "#" and a name. That's a label the source has
 *     ("::greet::") outside any block, which it's run from, with no local before it still in use after it; or, without
 *     one, a global function it makes ("function greet()"), called once the source has run.
 * @param node A node it's to end with, given to it as self; Handle.{} for none.
 * @return The script. It's a run of the source as it is when it first runs. That there's no such label or function is
 *     found as it starts, and reported as its failure.
 * @error NO_SOURCE No source has the name.
 */
start :: fn(
    scripts : ptr[mut Scripts],
    name : string,
    node : ui_retained.Handle = ui_retained.Handle.{}
) -> Result[Script, StartFault] {
    file, _ :: split_name(name)
    if source_at(scripts, file) == scripts.sources.count {
        return .Error(.NO_SOURCE)
    }
    return .Ok(add_run(scripts, name, node))
}

/** Stop a script, if it hasn't ended: it doesn't run again, and the next update ends it. */
stop :: fn(scripts : ptr[mut Scripts], script : Script) {
    index :: run_of(scripts, script)
    if index != NO_RUN {
        run_at(scripts, index).stopping = true
    }
}

/** Stop every script started with a name; how many there were. */
stop_named :: fn(scripts : ptr[mut Scripts], name : string) -> usize {
    count : usize = 0
    for &run in scripts.runs {
        if run.alive && !run.stopping && strings.equal(run.name, name) {
            run.stopping = true
            count += 1
        }
    }
    return count
}

/** Give a node its script, as markup says it: markup.ScriptFn. One it has already is left as it is, ended or not. */
start_for_node :: fn(user : rawptr, node : ui_retained.Handle, name : string) {
    scripts :: cast[ptr[mut Scripts]](user)
    for &each, i in scripts.node_scripts {
        if each.node.index != node.index || each.node.generation != node.generation {
            continue
        }
        if strings.equal(each.name, name) {
            return void
        }
        stop(scripts, each.script)
        ui_retained.free_text(each.name)
        runtime.array_remove(&scripts.node_scripts, i)
        break
    }
    if name.count == 0 {
        return void
    }
    script := Script.{}
    match start(scripts, name, node) {
        case Ok(started) => script = started
        case Error => problem_with(scripts, "there's no source for the script %", name)
    }
    runtime.array_add(
        &scripts.node_scripts,
        NodeScript.{node = node, name = ui_retained.copy_text(name), script = script}
    )
}

/** End a run: its script's closed, what it waited for is forgotten, and Scripts.ended is told. */
end_run :: fn(scripts : ptr[mut Scripts], index : u32, error : string = "") {
    run :: run_at(scripts, index)
    if !run.alive {
        return void
    }
    if run.loaded {
        lua_host.drop_script(vm_in(scripts), run.id)
    }
    drop_waits(scripts, index)
    match scripts.ended {
        case Some(ended) => {
            name :: run_at(scripts, index).name
            ended(
                scripts.ended_user,
                Script.{index = index, generation = run_at(scripts, index).generation},
                name,
                error
            )
        }
        case None => {}
    }
    // Found again: ended may have started one
    over :: run_at(scripts, index)
    ui_retained.free_text(over.name)
    generation := over.generation + 1
    if generation == 0 {
        generation = 1
    }
    ui_retained.free_text(over.stopped_source)
    ui_retained.free_text(over.stopped_action)
    over^ = Run.{generation = generation}
}

/** Load a run's script, ready to go; why not, if it can't be. */
load_run :: fn(scripts : ptr[mut Scripts], index : u32) -> lua_host.HostError? {
    vm :: vm_in(scripts)
    run :: run_at(scripts, index)
    file, entry :: split_name(run.name)
    at :: source_at(scripts, file)
    if at >= scripts.sources.count {
        return lua_host.make_host_error(.Runtime, "its source is gone", "", context.allocator)
    }
    text :: scripts.sources[at].text
    match load_function(scripts, vm, file, text, entry, index) {
        case Ok(id) => {
            run.id = id
            run.loaded = true
            loop {
                if scripts.by_id.count > cast[usize](id.index) {
                    break
                }
                runtime.array_add(&scripts.by_id, NO_RUN)
            }
            slot :: cast[usize](id.index)
            if slot < scripts.by_id.count {
                scripts.by_id[slot] = index
            }
            return null
        }
        case Error(error) => return error
    }
}

/** Runs a source and then a function it made: given the source's function, its globals, both names. */
CALL_NAMED ::
    \\local body, globals, name, file = ...
    \\body()
    \\local entry = globals[name]
    \\if type(entry) ~= "function" then
    \\    error(file .. " has no label or function " .. name, 0)
    \\end
    \\return entry()

/** Make Lua's script of a source, from a label, with a function to call after, or the whole of it. */
load_function :: fn(
    scripts : ptr[mut Scripts],
    vm : ptr[mut lua_host.Vm],
    file : string,
    text : string,
    entry : string,
    index : u32
) -> Result[lua_host.ScriptId, lua_host.HostError] {
    env #release := make_globals(scripts, vm, index)?
    if entry.count == 0 {
        whole #release := lua_host.load_text(vm, text, file, &env)?
        return lua_host.new_script(vm, &whole)
    }
    match lua_host.load_text_at(vm, text, file, entry, &env) {
        case Ok(function) => {
            from #release := function
            return lua_host.new_script(vm, &from)
        }
        case Error(error) => {
            if error.kind != .Syntax || strings.find(error.message, "no visible label") is_none {
                return .Error(error)
            }
            lua_host.release_host_error(error)
        }
    }
    body #release := lua_host.load_text(vm, text, file, &env)?
    caller #release := lua_host.load_text(vm, CALL_NAMED, "start")?
    arguments : lua_host.Value[..]
    runtime.array_add(&arguments, lua_host.Value.Ref(lua_host.copy_ref(&body)?))
    runtime.array_add(&arguments, lua_host.Value.Ref(lua_host.copy_ref(&env)?))
    runtime.array_add(&arguments, lua_host.string_value(entry)?)
    runtime.array_add(&arguments, lua_host.string_value(file)?)
    made := lua_host.new_script(vm, &caller, arguments[..])
    lua_host.release_values(arguments)
    return made
}

// ---- Running

/**
 * Run the scripts: once a frame, after ui_retained.frame, so they see what it did. Scripts whose node is gone end;
 * those stopped end; those started start; and each that can go on does, once, until it waits, yields
 * (coroutine.yield(), which waits for the next frame), ends or has used up its budget.
 *
 * Not from an action or a view. A script that fails is reported with its line and traceback (problem), and ends.
 *
 * @param scripts The scripts.
 * @param seconds How long it's been since the last call, 0 or more: usually ImGui's delta_time.
 */
update :: fn(scripts : ptr[mut Scripts], seconds : f32) {
    vm :: vm_in(scripts)
    if lua_host.running_script(vm) is_some || scripts.ui.submitting {
        return void
    }
    scripts.time += cast[f64](max(seconds, 0))
    forget_gone_nodes(scripts)
    // What's started in this goes on in the next: a script that starts itself would never let it end
    count :: scripts.runs.count
    for i in cast[usize](0)..<count {
        index :: cast[u32](i)
        run :: run_at(scripts, index)
        if !run.alive {
            continue
        }
        if run.stopping || (run.has_node && ui_retained.index_of(scripts.ui, run.node) == ui_retained.NO_NODE) {
            end_run(scripts, index)
            continue
        }
        if !run.loaded {
            match load_run(scripts, index) {
                case Some(error) => {
                    fail_run(scripts, index, error.message, "")
                    lua_host.release_host_error(error)
                }
                case None => {}
            }
        }
    }
    check_waits(scripts)
    busy : usize = 0
    for each in cast[usize](0)..<lua_host.runnable_count(vm) {
        if busy >= max(scripts.options.busy, 1) {
            break
        }
        id :: lua_host.first_ready(vm) or_break
        if step_run(scripts, id) {
            busy += 1
        }
    }
}

/** Forget the scripts of nodes that are gone; update ends those running. */
forget_gone_nodes :: fn(scripts : ptr[mut Scripts]) {
    i := scripts.node_scripts.count
    loop {
        if i == 0 {
            break
        }
        i -= 1
        if i < scripts.node_scripts.count
            && ui_retained.index_of(scripts.ui, scripts.node_scripts[i].node) == ui_retained.NO_NODE {
            ui_retained.free_text(scripts.node_scripts[i].name)
            runtime.array_remove(&scripts.node_scripts, i)
        }
    }
}

/** Report a run's failure, and end it. */
fail_run :: fn(scripts : ptr[mut Scripts], index : u32, message : string, traceback : string) {
    problem(scripts, message, traceback)
    end_run(scripts, index, if message.count > 0 { message } else { "it failed" })
}

/** The run one of Lua's scripts is; NO_RUN for none. */
run_of_id :: fn(scripts : ptr[Scripts], id : lua_host.ScriptId) -> u32 {
    at :: cast[usize](id.index)
    return if at < scripts.by_id.count { scripts.by_id[at] } else { NO_RUN }
}

/** Run a script that's ready, for a frame; whether it used up its budget. */
step_run :: fn(scripts : ptr[mut Scripts], id : lua_host.ScriptId) -> bool {
    vm :: vm_in(scripts)
    index :: run_of_id(scripts, id)
    // Either has to leave the queue, or the rest would never have a turn
    if index == NO_RUN {
        // None of these: made with the Vm's own functions, which update doesn't run
        lua_host.drop_script(vm, id)
        return false
    }
    if run_at(scripts, index).stopping {
        // Stopped by one that ran before it
        end_run(scripts, index)
        return false
    }
    watch_lines(scripts)
    match lua_host.run(vm, id, max(scripts.options.budget, 1)) {
        case Ok(step) => {
            came_to #release := step
            match came_to {
                case OutOfBudget => return true
                case Finished => end_run(scripts, index)
                case Failed(failure) => fail_run(scripts, index, failure.message, failure.traceback)
                case _ => {}
            }
            return false
        }
        case Error(error) => {
            fail_run(scripts, index, error.message, "")
            lua_host.release_host_error(error)
            return false
        }
    }
}

/**
 * Give every script waiting for a tag, with await("name"), a value.
 *
 * @param scripts The scripts; not from an action a script called.
 * @param tag The tag's name. One nothing waits for now does nothing: it isn't kept.
 * @param value What await gives: any type Lua can be given (vendor:lua/host's convert.hsc).
 * @return How many scripts got it; 0, with a problem, if the value can't be given.
 */
post :: fn(scripts : ptr[mut Scripts], tag : string, value : any) -> usize {
    vm :: vm_in(scripts)
    match lua_host.typed_value(vm, value) {
        case Ok(made) => {
            given #release := made
            match lua_host.post_tag(vm, tag, &given) {
                case Ok(count) => return count
                case Error(error) => {
                    problem(scripts, error.message)
                    lua_host.release_host_error(error)
                }
            }
        }
        case Error(error) => {
            problem(scripts, error.message)
            lua_host.release_host_error(error)
        }
    }
    return 0
}

// ---- For tools

/** A script, as a tool shows it. Its texts are the scripts' own, good until they change. */
Listed :: struct {
    script : Script,
    /** What it was started as. */
    name : string,
    state : State,
    /** The node it ends with; none's if it has none. */
    node : ui_retained.Handle,
    /** For how long it's run, in seconds. */
    age : f64,
    /** What it's waiting for; null when it isn't, or it's for a tag or a token of the program's. */
    wait : Wait?,
    /** The tag it's waiting for; empty for none. */
    tag : string,
    /** The source it's stopped in, and the line it's about to run; the line's 0 when it isn't. */
    source : string,
    line : u32,
    /** The action it's held before running, in that line; empty when it's stopped at the line itself. */
    action : string,
}

/** Add every script to into, for a tool to show; the caller frees the array. */
list :: fn(scripts : ptr[mut Scripts], into : ptr[mut Listed[..]]) {
    vm :: vm_in(scripts)
    for i in cast[usize](0)..<scripts.runs.count {
        run :: run_at(scripts, cast[u32](i))
        if !run.alive {
            continue
        }
        each := Listed.{
            script = Script.{index = cast[u32](i), generation = run.generation},
            name = run.name,
            state = .Ready,
            node = if run.has_node { run.node } else { ui_retained.Handle.{} },
            age = scripts.time - run.started,
        }
        if run.stopping {
            each.state = .Stopping
        }
        else if !run.loaded {
            each.state = .Starting
        }
        else if run.stopped_line != 0 {
            each.state = .Stopped
            each.source = run.stopped_source
            each.line = run.stopped_line
            each.action = run.stopped_action
        }
        else {
            match lua_host.script_awaited_token(vm, run.id) {
                case Some(token) => {
                    each.state = .Waiting
                    for &wait in scripts.waits {
                        if wait.token.id == token.id {
                            each.wait = wait^
                        }
                    }
                }
                case None => {}
            }
            match lua_host.script_awaited_tag(vm, run.id) {
                case Some(tag) => {
                    each.state = .Waiting
                    each.tag = tag
                }
                case None => {}
            }
        }
        runtime.array_add(into, each)
    }
}

// ---- As actions

/** The parameters of script.start and script.stop. */
NamedScript :: struct {
    /** As start's: "shop.lua#greet". */
    name : string,
}

/** script.start: start a script by its name. */
start_action :: fn(call : ptr[mut ui_retained.Call], params : ptr[NamedScript]) -> ui_retained.ActionError? {
    match start(cast[ptr[mut Scripts]](call.data), params.name) {
        case Ok => return null
        case Error => return ui_retained.action_error("there's no source for the script %", params.name)
    }
}

/** script.stop: stop every script of a name; none is no error. */
stop_action :: fn(call : ptr[mut ui_retained.Call], params : ptr[NamedScript]) -> ui_retained.ActionError? {
    _ = stop_named(cast[ptr[mut Scripts]](call.data), params.name)
    return null
}

/**
 * Register script.start and script.stop, each with a name, so markup, keys and scripts can start scripts:
 * on-click="script.start(name: 'shop.lua#greet')".
 *
 * @param scripts The scripts; they must outlive the registry's use.
 * @param actions The registry.
 * @error TAKEN One of the names is an action's already.
 */
register_actions :: fn(
    scripts #escaping : ptr[mut Scripts],
    actions : ptr[mut ui_retained.Actions]
) -> Result[void, ui_retained.ActionFault] {
    _ = ui_retained.register(actions, "script.start", start_action, data = scripts)?
    _ = ui_retained.register(actions, "script.stop", stop_action, data = scripts)?
    return .Ok
}
