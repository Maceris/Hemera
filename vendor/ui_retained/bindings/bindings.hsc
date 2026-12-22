package ui_retained_bindings

import compiler from "base:compiler"
import runtime from "base:runtime"
import kdl from "std:encoding/kdl"
import strings from "std:strings"
import text_buffer from "std:text_buffer"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"

/*
 * The table: what a program's inputs are, from its file, and what the player has changed of them, from the player's.
 * Inputs are kept apart from changes, so either can be loaded again without the other.
 */

/** Something the player can press a key for. */
Input :: struct {
    /** Its name, unique: its group's id, a ".", and its own. */
    id : string,
    /** What it's called, for people; its id if it wasn't given one. */
    label : string,
    /** Which of Bindings.groups it's in; NO_GROUP for none. */
    group : u32,
    /** The id of the surface it works in; empty for everywhere. */
    place : string,
    /** The keyboard's or mouse's chord to begin with. */
    default_key : Chord,
    /** The pad's button to begin with. */
    default_pad : Chord,
    /** The keyboard's or mouse's chord now. */
    key : Chord,
    /** The pad's button now. */
    pad : Chord,
    /** key for people, as append_label writes it. */
    key_label : string,
    /** pad for people. */
    pad_label : string,
    /** What a press runs; null for an input the program asks about. */
    call : ptr[mut ui_retained_markup.PreparedCall]?,
    /** The call as append_prepared writes it: what tells which input a call is; empty for none. */
    call_text : string,
    /** Whether it's held, as is_down gives it. */
    down : bool,
    /** Whether it went down in the last update. */
    pressed : bool,
    /** Whether it was let go of in the last update. */
    released : bool,
    /** The chord it's held by. */
    by : Chord,
}

/** Inputs shown together. */
Group :: struct {
    id : string,
    /** For people; its id if it wasn't given one. */
    label : string,
}

/** An Input's group when it has none. */
NO_GROUP : u32 : 0xffff_ffff

/** What the player changed of an input. */
Change :: struct {
    /** The input's id, which needn't be one there is: another version of the program may have it. */
    id : string,
    /** The keyboard's or mouse's chord; null for the default. */
    key : Chord?,
    /** The pad's button; null for the default. */
    pad : Chord?,
}

/** A program's bindings. Made by make; at one address for its life. */
Bindings :: struct {
    /** The UI its calls are from, whose surfaces inputs work in. */
    ui : ptr[mut ui_retained.Ui],
    /** The inputs, in their file's order. */
    inputs : Input[..],
    /** The groups that have been in the file, likewise. */
    groups : Group[..],
    /** What the player changed, in the order it was, or its file's. */
    changes : Change[..],
    /** What was wrong with the last text loaded, either kind; empty if nothing was. */
    issues : ui_retained_markup.Issue[..],
    /** Gives labels that are keys, "@ROLL", as markup's; null if the program has none. */
    translate : ui_retained_markup.TranslateFn?,
    /** Given to translate. */
    translate_user : rawptr,
    /** What a screen to change them shows, kept up to date: a field of markup's data may point to it. */
    view : View,
    /** Whether nothing's pressed or held, whatever the player does: the program's to set, for a cutscene. */
    suspended : bool,
    /**
     * Whether the player last pressed a pad's button rather than a key or the mouse's, as the last update found: the UI
     * shows an input's pad button then, where it has one, and its key otherwise.
     */
    on_pad : bool,
    /** Whether changes has changed since it was loaded or the program last set this to false: for when to save it. */
    unsaved : bool,
    // ---- Its own
    /** Told of each press: watch_presses adds them. */
    watchers : PressWatcher[..],
    /** The input a key's being picked for, by its id, its own; empty for none. */
    picked_for : string,
    /** Whether it's a pad's button. */
    picking_pad : bool,
    /** Whether the press that began picking is over with, so the next is what's picked. */
    armed : bool,
    /** The modifiers held at the last update while picking, that a key hasn't followed. */
    picking_modifiers : Chord,
    /** Whether a call's running, so inputs are to stay as they are. */
    running : bool,
    /** Whether something else had the keyboard at the last update. */
    was_taken : bool,
    /** Which inputs won their key this update. */
    won : u32[..],
    /** What a bad index is read and written as. */
    spare : Input,
}

/** The longest an id can be in bytes, with its group's. */
MAX_ID :: 200

/**
 * Make bindings with no inputs: load gives them. The UI's markup, tooltips and tools show their keys from then on
 * (Ui.keys).
 *
 * @param ui The UI, with the actions they call registered; it must outlive the bindings, and have no others.
 * @return The bindings, for free_bindings.
 */
make :: fn(ui #escaping : ptr[mut ui_retained.Ui]) -> ptr[mut Bindings] {
    made :: new(Bindings)
    made.ui = ui
    ui.keys = keys_for_ui
    ui.keys_user = made
    return made
}

/** Free bindings, before their UI is. Not from an action they run. */
free_bindings :: fn(bindings : ptr[mut Bindings]) {
    if bindings.ui.keys_user == cast[rawptr](bindings) {
        bindings.ui.keys = null
        bindings.ui.keys_user = null
    }
    free_view(&bindings.view)
    ui_retained.free_text(bindings.picked_for)
    runtime.array_free(&bindings.watchers)
    free_inputs(&bindings.inputs)
    free_groups(&bindings.groups)
    free_changes(bindings)
    runtime.array_free(&bindings.changes)
    free_issues(bindings)
    runtime.array_free(&bindings.won)
    free(bindings)
}

/** Free inputs and their list. */
free_inputs :: fn(inputs : ptr[mut Input[..]]) {
    for &each in inputs^ {
        ui_retained.free_text(each.id)
        ui_retained.free_text(each.label)
        ui_retained.free_text(each.place)
        ui_retained.free_text(each.call_text)
        ui_retained.free_text(each.key_label)
        ui_retained.free_text(each.pad_label)
        match each.call {
            case Some(call) => ui_retained_markup.free_prepared(call)
            case None => {}
        }
    }
    runtime.array_free(inputs)
}

/** Free groups and their list. */
free_groups :: fn(groups : ptr[mut Group[..]]) {
    for &each in groups^ {
        ui_retained.free_text(each.id)
        ui_retained.free_text(each.label)
    }
    runtime.array_free(groups)
}

/** Forget every change. */
free_changes :: fn(bindings : ptr[mut Bindings]) {
    for &each in bindings.changes {
        ui_retained.free_text(each.id)
    }
    runtime.array_reset(&bindings.changes)
}

/** Forget what was wrong. */
free_issues :: fn(bindings : ptr[mut Bindings]) {
    for &each in bindings.issues {
        ui_retained.free_text(each.message)
    }
    runtime.array_free(&bindings.issues)
}

/** Note something wrong. */
report :: fn(bindings : ptr[mut Bindings], where : kdl.Position, format : string, values : any...) {
    storage : u8[300]
    text := text_buffer.make(storage)
    text_buffer.append_format(&text, format, values)
    message :: ui_retained.copy_text(text_buffer.as_string(&text))
    runtime.array_add(
        &bindings.issues,
        ui_retained_markup.Issue.{line = where.line, column = where.column, message = message}
    )
}

/** Log the last load's issues with runtime.log_error, each as "name:line:column: message". */
log_issues :: fn(bindings : ptr[Bindings], name : string) {
    for &issue in bindings.issues {
        runtime.log_error("%:%:%: %", name, issue.line, issue.column, issue.message)
    }
}

/** An input's index by its id, good until the next load; inputs.count for none. */
find_input :: fn(bindings : ptr[Bindings], id : string) -> usize {
    for &each, i in bindings.inputs {
        if strings.equal(each.id, id) {
            return i
        }
    }
    return bindings.inputs.count
}

/** An input by its index; for a bad one, a scratch input whose writes are lost. */
input_at :: fn(bindings : ptr[mut Bindings], index : usize) -> ptr[mut Input] {
    if index < bindings.inputs.count {
        return &bindings.inputs[index]
    }
    bindings.spare = Input.{}
    return &bindings.spare
}

// ---- The program's file

/** What's read of a program's file before it's put in use; on the heap. */
Reading :: struct {
    inputs : Input[..],
    groups : Group[..],
}

/**
 * Load a program's inputs in place of those there are. With anything wrong, nothing changes, and Bindings.issues says
 * what. What the player changed stays changed, by the inputs' ids, and those held stay held.
 *
 * It's KDL 2.0:
 *
 *     group game "The Game" in=table {
 *         bind roll "Roll the dice" key=space pad=face-down do="dice.roll"
 *         bind hold-1 "Hold die 1" key=1 do="dice.hold(slot: 1)"
 *     }
 *     bind menu "Menu" key=escape do="surface.toggle(surface: 'menu')"
 *
 * A group has an id and a label, its inputs likewise, and all but the ids may be left out; roll above is "game.roll".
 * A label may be a key, "@ROLL", for Bindings.translate. key and pad are chords (parse_chord), do is a call as
 * markup's, whose parameters are literals, and in is the id of a surface, a group's being its inputs' own unless they
 * have one.
 *
 * @param bindings The bindings; not from an action they run.
 * @param text The text; not needed after.
 * @return Whether it was loaded.
 */
load :: fn(bindings : ptr[mut Bindings], text : string) -> bool {
    free_issues(bindings)
    if bindings.running {
        report(bindings, kdl.Position.{}, "bindings can't be loaded by one of their calls")
        return false
    }
    // On the heap, as what's kept is got from it
    reading :: new(Reading)
    defer free(reading)
    match kdl.parse(text) {
        case Ok(document) => {
            read := document
            for &node in read.nodes {
                read_declared(bindings, reading, node, "", "", NO_GROUP)
            }
            kdl.free_document(&read)
        }
        case Error(error) => report(bindings, error.position, "%", kdl.describe(error.kind))
    }
    if bindings.issues.count > 0 {
        free_inputs(&reading.inputs)
        free_groups(&reading.groups)
        return false
    }
    for &each in reading.inputs {
        old :: input_at(bindings, find_input(bindings, each.id))
        each.down = old.down
        each.by = old.by
    }
    // It shows their texts
    free_view(&bindings.view)
    free_inputs(&bindings.inputs)
    free_groups(&bindings.groups)
    bindings.inputs = reading.inputs
    bindings.groups = reading.groups
    apply_changes(bindings)
    return true
}

/** Text given as a node's argument or property; reported, and empty, if it's something else. */
text_given :: fn(bindings : ptr[mut Bindings], value : ptr[kdl.Value]) -> string {
    match kdl.as_string(value) {
        case Some(text) => return text
        case None => {
            report(bindings, value.position, "this should be text")
            return ""
        }
    }
}

/** A label of a node's, its second argument, translated; its id if it has none. Copied. */
label_given :: fn(bindings : ptr[mut Bindings], node : ptr[kdl.Node], id : string) -> string {
    value :: kdl.argument(node, 1) or_return ui_retained.copy_text(id)
    text :: text_given(bindings, value)
    if !strings.starts_with(text, "@") {
        return ui_retained.copy_text(text)
    }
    key :: strings.slice(text, 1, text.count)
    match bindings.translate {
        case Some(translate) => match translate(bindings.translate_user, key) {
            case Some(found) => return ui_retained.copy_text(found)
            case None => {}
        }
        case None => {}
    }
    report(bindings, value.position, "there's no text %", key)
    return ""
}

/** The chord of a property of a node, for the keyboard and mouse, or a pad; null, reported, if it's wrong. */
chord_given :: fn(bindings : ptr[mut Bindings], value : ptr[kdl.Value], pad : bool) -> Chord? {
    // key=1 is a number to KDL
    text :: if value.kind == .Number { value.text } else { text_given(bindings, value) }
    if text.count == 0 {
        return null
    }
    match parse_chord(text) {
        case Some(chord) => {
            if chord != NO_CHORD && is_pad(key_of_chord(chord)) != pad {
                report(
                    bindings,
                    value.position,
                    if pad { "% isn't a pad's button" } else { "% is a pad's button, for pad=" },
                    text
                )
                return null
            }
            return chord
        }
        case None => {
            report(bindings, value.position, "there's no key %", text)
            return null
        }
    }
}

/** Read a group, or an input of one with this id, place and index; empty for one of no group. */
read_declared :: fn(
    bindings : ptr[mut Bindings],
    reading : ptr[mut Reading],
    node : ptr[kdl.Node],
    within : string,
    place : string,
    group : u32
) {
    is_group :: strings.equal(node.name, "group") && group == NO_GROUP
    if !is_group && !strings.equal(node.name, "bind") {
        report(bindings, node.position, "there should be a bind here, not %", node.name)
        return void
    }
    given :: kdl.argument(node, 0)
    if given is_none {
        report(bindings, node.position, "a % needs an id", node.name)
    }
    id_value :: given or_return void
    own :: text_given(bindings, id_value)
    storage : u8[MAX_ID]
    text := text_buffer.make(storage)
    text_buffer.append_format(&text, "%1%2%3", within, if within.count > 0 { "." } else { "" }, own)
    id :: text_buffer.as_string(&text)
    if !ui_retained.is_id(own) || within.count + own.count + 1 > MAX_ID {
        report(bindings, id_value.position, "% can't be an id, which is letters, digits, _, - and .", own)
        return void
    }
    if node.arguments.count > 2 {
        report(bindings, node.arguments[2].position, "a % has only an id and a label", node.name)
    }
    made := Input.{group = group}
    where := place
    call_at : ptr[kdl.Value]? = null
    for &each in node.properties {
        match each.name {
            case "in" => where = text_given(bindings, &each.value)
            case "key" => if !is_group {
                made.default_key = chord_given(bindings, &each.value, false) or_else NO_CHORD
                continue
            }
            case "pad" => if !is_group {
                made.default_pad = chord_given(bindings, &each.value, true) or_else NO_CHORD
                continue
            }
            case "do" => if !is_group {
                call_at = &each.value
                continue
            }
            case _ => {}
        }
        if !strings.equal(each.name, "in") {
            report(bindings, each.position, "a % has no %", node.name, each.name)
        }
    }
    if is_group {
        for &other in reading.groups {
            if strings.equal(other.id, id) {
                report(bindings, id_value.position, "there's already a group %", id)
            }
        }
        index :: cast[u32](reading.groups.count)
        label :: label_given(bindings, node, id)
        runtime.array_add(&reading.groups, Group.{id = ui_retained.copy_text(id), label = label})
        for &child in node.children {
            read_declared(bindings, reading, child, id, where, index)
        }
        return void
    }
    if node.children.count > 0 {
        report(bindings, node.children[0].position, "a bind has nothing in it")
    }
    for &other in reading.inputs {
        if strings.equal(other.id, id) {
            report(bindings, id_value.position, "there's already a bind %", id)
        }
    }
    made.id = ui_retained.copy_text(id)
    made.label = label_given(bindings, node, id)
    made.place = ui_retained.copy_text(where)
    match call_at {
        case Some(value) => {
            why := ui_retained.ActionError.{}
            made.call = ui_retained_markup.prepare_call(bindings.ui, text_given(bindings, value), &why)
            match made.call {
                case Some(call) => {
                    written : u8[..]
                    _ = ui_retained_markup.append_prepared(&written, call)
                    made.call_text = ui_retained.copy_text(string_of_bytes(written))
                    runtime.array_free(&written)
                }
                case None => report(bindings, value.position, "do: %", ui_retained.error_message(&why))
            }
        }
        case None => {}
    }
    runtime.array_add(&reading.inputs, made)
}

/**
 * Check a program's inputs while it's compiled, as ui_retained_markup.check does its markup: what's wrong is reported
 * as errors at its line in the file, which fail the build.
 *
 *     KEYS :: #file_data("keys.kdl")
 *     #run ui_retained_bindings.check(KEYS, "keys.kdl", set_up)
 *
 * @param data What's in the file. string_of_bytes(KEYS) is the text load takes.
 * @param name Its name, from the folder of the source file this is called in.
 * @param setup Registers the actions they call, as for markup.
 * @param location Where the file's folder is taken from: the caller's own.
 * @return Whether it's right.
 */
check :: fn(data : u8[], name : string, setup : ui_retained_markup.SetupFn, location := #caller_location) -> bool {
    // For its actions and UI: there's no markup to be right or wrong
    no_files : ui_retained_markup.EmbeddedFile[]
    markup :: ui_retained_markup.check_files[ui_retained_markup.NoData](no_files, "", "", setup)
    defer ui_retained_markup.free_check(markup)
    bindings :: make(markup.ui)
    defer free_bindings(bindings)
    bindings.translate = ui_retained_markup.any_text
    if load(bindings, string_of_bytes(data)) {
        return true
    }
    for &issue in bindings.issues {
        at := location
        at.file_path = ui_retained_markup.resolve_name(location.file_path, name)
        at.line = cast[u32](issue.line)
        // As the compiler counts, from 0
        at.column = cast[u16](min(max(issue.column, 1) - 1, 0xffff))
        compiler.report(.Error, #package_name, "E0001", at, "%", issue.message)
    }
    return false
}

// ---- What the player changed

/** The change of an input's by its id; null for none. */
change_of :: fn(bindings : ptr[mut Bindings], id : string) -> ptr[mut Change]? {
    for &each in bindings.changes {
        if strings.equal(each.id, id) {
            return each
        }
    }
    return null
}

/** Work out every input's chords, and what's shown of them. */
apply_changes :: fn(bindings : ptr[mut Bindings]) {
    for &each in bindings.inputs {
        each.key = each.default_key
        each.pad = each.default_pad
        match change_of(bindings, each.id) {
            case Some(change) => {
                each.key = change.key or_else each.key
                each.pad = change.pad or_else each.pad
            }
            case None => {}
        }
        set_label(&each.key_label, each.key)
        set_label(&each.pad_label, each.pad)
    }
    list_inputs(bindings)
}

/** Write a chord for people, in place of what was there. */
set_label :: fn(label : ptr[mut string], chord : Chord) {
    text : u8[..]
    defer runtime.array_free(&text)
    append_label(&text, chord)
    ui_retained.free_text(label^)
    label^ = ui_retained.copy_text(string_of_bytes(text))
}

/** Whether the player's changed an input's chord or button from the default. */
is_changed :: fn(input : ptr[Input]) -> bool {
    return input.key != input.default_key || input.pad != input.default_pad
}

/** The change of an input's, made if there's none. */
change_for :: fn(bindings : ptr[mut Bindings], id : string) -> ptr[mut Change]? {
    match change_of(bindings, id) {
        case Some(found) => return found
        case None => {}
    }
    runtime.array_add(&bindings.changes, Change.{id = ui_retained.copy_text(id)})
    return change_of(bindings, id)
}

/**
 * Have an input pressed by another chord: the player's choice, which changes_text saves. It may be another input's too.
 *
 * @param bindings The bindings.
 * @param id The input's id.
 * @param chord The chord, or NO_CHORD for none.
 * @param pad Whether it's the pad's button that changes, and not the keyboard's and mouse's chord.
 * @return Whether it was changed: false if there's no such input, or it's a chord of the other kind.
 */
set_chord :: fn(bindings : ptr[mut Bindings], id : string, chord : Chord, pad : bool = false) -> bool {
    if find_input(bindings, id) >= bindings.inputs.count {
        return false
    }
    if chord != NO_CHORD && is_pad(key_of_chord(chord)) != pad {
        return false
    }
    change :: change_for(bindings, id) or_return false
    if pad {
        change.pad = chord
    }
    else {
        change.key = chord
    }
    bindings.unsaved = true
    apply_changes(bindings)
    return true
}

/** Put an input's chord and button back to its defaults. Whether they'd been changed. */
reset :: fn(bindings : ptr[mut Bindings], id : string) -> bool {
    for &each, i in bindings.changes {
        if strings.equal(each.id, id) {
            ui_retained.free_text(each.id)
            runtime.array_remove(&bindings.changes, i)
            bindings.unsaved = true
            apply_changes(bindings)
            return true
        }
    }
    return false
}

/** Put every input back to its defaults, those there aren't any more too. */
reset_all :: fn(bindings : ptr[mut Bindings]) {
    if bindings.changes.count > 0 {
        free_changes(bindings)
        bindings.unsaved = true
        apply_changes(bindings)
    }
}

/**
 * Load what the player changed, as append_changes writes it, in place of what's changed now. Lines with anything wrong
 * are left out, and Bindings.issues says what; changes of inputs there aren't are kept, for a version of the program
 * that has them. With text that isn't KDL, nothing changes.
 *
 * It may be before or after the inputs are loaded.
 *
 * @param bindings The bindings.
 * @param text The text; not needed after.
 * @return Whether nothing was wrong.
 */
load_changes :: fn(bindings : ptr[mut Bindings], text : string) -> bool {
    free_issues(bindings)
    match kdl.parse(text) {
        case Ok(document) => {
            read := document
            free_changes(bindings)
            for &node in read.nodes {
                read_change(bindings, node)
            }
            kdl.free_document(&read)
            bindings.unsaved = false
            apply_changes(bindings)
        }
        case Error(error) => report(bindings, error.position, "%", kdl.describe(error.kind))
    }
    return bindings.issues.count == 0
}

/** Read a line of the player's file. */
read_change :: fn(bindings : ptr[mut Bindings], node : ptr[kdl.Node]) {
    if !strings.equal(node.name, "bind") {
        report(bindings, node.position, "there should be a bind here, not %", node.name)
        return void
    }
    given :: kdl.argument(node, 0)
    if given is_none {
        report(bindings, node.position, "a bind needs an id")
    }
    id :: text_given(bindings, given or_return void)
    before :: bindings.issues.count
    made := Change.{}
    for &each in node.properties {
        match each.name {
            case "key" => made.key = chord_given(bindings, &each.value, false)
            case "pad" => made.pad = chord_given(bindings, &each.value, true)
            case _ => report(bindings, each.position, "a bind has no %", each.name)
        }
    }
    if id.count == 0 || bindings.issues.count > before {
        return void
    }
    change :: change_for(bindings, id) or_return void
    change.key = made.key
    change.pad = made.pad
}

/**
 * Add what the player changed to text, for their own file: a line for each input that isn't as it was to begin with,
 * "bind game.roll key=r", and nothing for the rest, so that a program that changes its defaults changes them for
 * everyone who left them alone.
 *
 * @param into The text.
 * @param bindings The bindings; the program sets unsaved to false once it's saved.
 */
append_changes :: fn(into : ptr[mut u8[..]], bindings : ptr[mut Bindings]) {
    for &each in bindings.changes {
        key := each.key
        pad := each.pad
        at :: find_input(bindings, each.id)
        if at < bindings.inputs.count {
            input :: input_at(bindings, at)
            if key == input.default_key {
                key = null
            }
            if pad == input.default_pad {
                pad = null
            }
        }
        if key is_none && pad is_none {
            continue
        }
        append_bytes(into, "bind ")
        append_kdl(into, each.id)
        append_property(into, " key=", key)
        append_property(into, " pad=", pad)
        runtime.array_add(into, '\n')
    }
}

/** Add a string to KDL, in quotes if it needs them. */
append_kdl :: fn(into : ptr[mut u8[..]], text : string) {
    written := strings.make_builder()
    defer strings.free_builder(&written)
    _ = kdl.write_string(&written, text)
    append_bytes(into, strings.builder_string(&written))
}

/** Add a chord as a property, if there is one. */
append_property :: fn(into : ptr[mut u8[..]], name : string, chord : Chord?) {
    given :: chord or_return void
    text : u8[..]
    defer runtime.array_free(&text)
    append_chord(&text, given)
    append_bytes(into, name)
    append_kdl(into, string_of_bytes(text))
}
