package ui_retained_bindings

import runtime from "base:runtime"
import strings from "std:strings"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"

/*
 * For a screen to change them: what it shows, picking a key by pressing it, and the actions its buttons run. The screen
 * itself is markup over View: vendor:ui_retained/bindings/screen, or a program's own.
 */

/** An input, as a screen shows it. Its texts are good until the bindings change. */
Row :: struct {
    id : string,
    label : string,
    /** Its keyboard's or mouse's chord, like "Ctrl+Z"; empty for none. */
    key : string,
    /** Its pad's button; empty for none. */
    pad : string,
    /** Whether the player's changed either. */
    changed : bool,
    /**
     * The label of another input in the same place with one of the same chords, which only one of them gets; or empty.
     */
    conflict : string,
    /** Whether a key's being picked for it. */
    picking_key : bool,
    /** Whether a pad's button is. */
    picking_pad : bool,
}

/** The inputs of a group. */
RowGroup :: struct {
    /** The group's id; empty for the inputs in none. */
    id : string,
    /** Its label. */
    label : string,
    rows : Row[..],
}

/** Every input, as a screen shows them: Bindings.view. */
View :: struct {
    /** The groups, those in no group first, less any that's empty. */
    groups : RowGroup[..],
    /** Whether a key's being picked. */
    picking : bool,
    /** Whether any input's changed. */
    changed : bool,
}

/** Free a view's lists, whose texts are the inputs'. */
free_view :: fn(view : ptr[mut View]) {
    for &each in view.groups {
        runtime.array_free(&each.rows)
    }
    runtime.array_free(&view.groups)
}

/** Make the view again. */
list_inputs :: fn(bindings : ptr[mut Bindings]) {
    view :: &bindings.view
    free_view(view)
    view.picking = bindings.picked_for.count > 0
    view.changed = false
    add_group(bindings, NO_GROUP, "", "")
    for &group, i in bindings.groups {
        add_group(bindings, cast[u32](i), group.id, group.label)
    }
}

/** Add a group's inputs to the view, if it has any. */
add_group :: fn(bindings : ptr[mut Bindings], group : u32, id #escaping : string, label #escaping : string) {
    made := RowGroup.{id = id, label = label}
    for &each in bindings.inputs {
        if each.group != group {
            continue
        }
        picking :: strings.equal(each.id, bindings.picked_for)
        row :: Row.{
            id = each.id,
            label = each.label,
            key = each.key_label,
            pad = each.pad_label,
            changed = is_changed(each),
            conflict = conflict_of(bindings, each),
            picking_key = picking && !bindings.picking_pad,
            picking_pad = picking && bindings.picking_pad,
        }
        bindings.view.changed |= row.changed
        runtime.array_add(&made.rows, row)
    }
    if made.rows.count > 0 {
        runtime.array_add(&bindings.view.groups, made)
    }
}

/**
 * The label of the first other input that works in the same place and has a chord of an input's; empty for none. One
 * that works everywhere isn't in the way of a surface's, which has the chord while that's shown.
 */
conflict_of :: fn(bindings : ptr[Bindings], input : ptr[Input]) -> string {
    for &other in bindings.inputs {
        if strings.equal(other.id, input.id) || !strings.equal(other.place, input.place) {
            continue
        }
        if (input.key != NO_CHORD && input.key == other.key) || (input.pad != NO_CHORD && input.pad == other.pad) {
            return other.label
        }
    }
    return ""
}

/**
 * Says which keys inputs have: ui_retained.KeysFn, given the Bindings. The keyboard's if it has them, else the pad's;
 * the other way round while the player's on a pad (Bindings.on_pad).
 */
keys_for_ui :: fn(user : rawptr, id : string, call : string) -> string? {
    bindings :: cast[ptr[mut Bindings]](user)
    found := false
    for &each in bindings.inputs {
        fits :: if id.count > 0 {
            strings.equal(each.id, id)
        }
        else {
            each.call_text.count > 0 && strings.equal(each.call_text, call)
        }
        if !fits {
            continue
        }
        found = true
        pads_first :: bindings.on_pad && each.pad_label.count > 0
        label :: if each.key_label.count > 0 && !pads_first { each.key_label } else { each.pad_label }
        if label.count > 0 {
            return label
        }
    }
    return if found { "" } else { null }
}

/** The bindings made for a UI, or given to one with use_keys; null for none. */
bindings_of :: fn(ui : ptr[ui_retained.Ui]) -> ptr[mut Bindings]? {
    keys :: ui.keys or_return null
    return if keys == keys_for_ui { cast[ptr[mut Bindings]](ui.keys_user) } else { null }
}

/**
 * Have another UI, a tool over the bindings' own, show their keys and run their actions (register_actions). The
 * bindings must outlive it.
 */
use_keys :: fn(ui : ptr[mut ui_retained.Ui], bindings #escaping : ptr[mut Bindings]) {
    ui.keys = keys_for_ui
    ui.keys_user = bindings
}

// ---- Picking

/**
 * Have the next key the player presses be an input's: a key with the modifiers held, a mouse button or a turn of the
 * wheel, a modifier alone once it's let go of, or for a pad, a button of it. Escape leaves it as it was.
 *
 * Until then no input's pressed, nothing else has what's pressed, so no surface closes by it. What's picked is as
 * set_chord's, whatever else has it: Row.conflict says so.
 *
 * @param bindings The bindings.
 * @param id The input's id.
 * @param pad Whether it's a pad's button to pick.
 * @return Whether there's such an input. A screen that closes some other way while picking is to call cancel_pick. One
 *     that was being picked for is left as it was.
 */
pick :: fn(bindings : ptr[mut Bindings], id : string, pad : bool = false) -> bool {
    if find_input(bindings, id) >= bindings.inputs.count {
        return false
    }
    copied :: ui_retained.copy_text(id)
    ui_retained.free_text(bindings.picked_for)
    bindings.picked_for = copied
    bindings.picking_pad = pad
    bindings.armed = false
    bindings.picking_modifiers = NO_CHORD
    list_inputs(bindings)
    return true
}

/** Stop picking, with nothing changed; nothing if none's being picked. */
cancel_pick :: fn(bindings : ptr[mut Bindings]) {
    if bindings.picked_for.count == 0 {
        return void
    }
    ui_retained.free_text(bindings.picked_for)
    bindings.picked_for = ""
    list_inputs(bindings)
}

/** Look for what's picked, and keep what's pressed from everything else: update's, while picking. */
pick_key :: fn(bindings : ptr[mut Bindings], g : ptr[mut imgui.ImGuiContext]) {
    // The click or key that began it is nobody's now
    found :: if bindings.armed { find_picked(bindings, g) } else { null }
    bindings.armed = true
    for key in imgui.ImGuiKey_NamedKey_BEGIN..<imgui.ImGuiKey_NamedKey_END {
        // Until it's let go of, or a button under the mouse would be clicked by the end of the click that was picked
        imgui.set_key_owner(g, cast[imgui.ImGuiKey](key), KEYS_OWNER, imgui.ImGuiInputFlags_LockUntilRelease)
    }
    if went_down_at_all(g, .Escape) {
        cancel_pick(bindings)
        return void
    }
    chord :: found or_return void
    id :: ui_retained.copy_text(bindings.picked_for)
    defer ui_retained.free_text(id)
    pad :: bindings.picking_pad
    cancel_pick(bindings)
    _ = set_chord(bindings, id, chord, pad)
}

/** Whether a key went down this frame, whoever has it. */
went_down_at_all :: fn(g : ptr[mut imgui.ImGuiContext], key : imgui.ImGuiKey) -> bool {
    return imgui.get_key_data(g, key).down_duration == 0
}

/** What the player picked this frame, for the pad or not; null for nothing yet. */
find_picked :: fn(bindings : ptr[mut Bindings], g : ptr[mut imgui.ImGuiContext]) -> Chord? {
    held :: g.io.key_mods
    for row in KEYS {
        if row.key == cast[u32](imgui.ImGuiKey.Escape) || is_pad(row.key) != bindings.picking_pad {
            continue
        }
        pressed :: match row.key {
            case WHEEL_UP => g.io.mouse_wheel > 0
            case WHEEL_DOWN => g.io.mouse_wheel < 0
            case WHEEL_LEFT => g.io.mouse_wheel_h > 0
            case WHEEL_RIGHT => g.io.mouse_wheel_h < 0
            case _ => went_down_at_all(g, cast[imgui.ImGuiKey](row.key))
        }
        if pressed {
            return if bindings.picking_pad { cast[Chord](row.key) } else { cast[Chord](row.key) | held }
        }
    }
    if bindings.picking_pad {
        return null
    }
    before :: bindings.picking_modifiers
    bindings.picking_modifiers = held
    // The first of them let go of
    return if (before & ~held) != 0 { before } else { null }
}

// ---- Actions

/** bindings.pick's and bindings.clear's parameters. */
PickParams :: struct {
    /** The input's id. */
    id : string,
    /** Whether it's for its pad's button, not its keyboard's or mouse's chord. */
    pad : bool,
}

/** bindings.reset's parameters. */
ResetParams :: struct {
    /** The input's id. */
    id : string,
}

/** bindings.reset_all's and bindings.cancel's. */
NoParams :: struct {}

/**
 * Register the actions a screen to change bindings needs, which change those of the UI they're called from: they fail
 * if it has none, or no such input.
 *
 * - bindings.pick(id: "", pad: false): the next key pressed is the input's (pick); bindings.cancel() stops that.
 * - bindings.clear(id: "", pad: false): the input has none.
 * - bindings.reset(id: ""): it's as the program has it, and bindings.reset_all(), every one is.
 *
 * @param actions The registry.
 * @return Ok once all are registered.
 * @error TAKEN Another action has one of the names; those before it are registered.
 * @error NO_NAME Never.
 */
register_actions :: fn(actions : ptr[mut ui_retained.Actions]) -> Result[void, ui_retained.ActionFault] {
    _ = ui_retained.register(actions, "bindings.pick", pick_run)?
    _ = ui_retained.register(actions, "bindings.cancel", cancel_run)?
    _ = ui_retained.register(actions, "bindings.clear", clear_run)?
    _ = ui_retained.register(actions, "bindings.reset", reset_run)?
    _ = ui_retained.register(actions, "bindings.reset_all", reset_all_run)?
    return .Ok
}

/** The bindings an action's for; null for none. */
called_for :: fn(call : ptr[mut ui_retained.Call]) -> ptr[mut Bindings]? {
    ui :: call.ui or_return null
    return bindings_of(ui)
}

/** Why an action has nothing to change. */
no_bindings :: fn() -> ui_retained.ActionError {
    return ui_retained.action_error("the UI has no key bindings")
}

pick_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[PickParams]) -> ui_retained.ActionError? {
    bindings :: called_for(call) or_return no_bindings()
    if !pick(bindings, params.id, params.pad) {
        return ui_retained.action_error("there's no input %", params.id)
    }
    return null
}

cancel_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[NoParams]) -> ui_retained.ActionError? {
    cancel_pick(called_for(call) or_return no_bindings())
    return null
}

clear_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[PickParams]) -> ui_retained.ActionError? {
    bindings :: called_for(call) or_return no_bindings()
    if !set_chord(bindings, params.id, NO_CHORD, params.pad) {
        return ui_retained.action_error("there's no input %", params.id)
    }
    return null
}

reset_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[ResetParams]) -> ui_retained.ActionError? {
    bindings :: called_for(call) or_return no_bindings()
    if find_input(bindings, params.id) >= bindings.inputs.count {
        return ui_retained.action_error("there's no input %", params.id)
    }
    _ = reset(bindings, params.id)
    return null
}

reset_all_run :: fn(call : ptr[mut ui_retained.Call], params : ptr[NoParams]) -> ui_retained.ActionError? {
    reset_all(called_for(call) or_return no_bindings())
    return null
}
