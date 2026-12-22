package ui_retained_bindings

import runtime from "base:runtime"
import imgui from "vendor:imgui"
import ui_retained from "vendor:ui_retained"
import ui_retained_markup from "vendor:ui_retained/markup"

/*
 * Each frame: which inputs are pressed, held and let go of, and running the calls of those pressed. A key belongs to
 * one input from when it goes down until it's let go of.
 */

/**
 * Told of an input that's pressed, before its call runs.
 *
 * @param user PressWatcher.user.
 * @param bindings The bindings, which can't be loaded now.
 * @param input The input; by is the chord it was pressed by.
 */
PressFn :: alias fn(user : rawptr, bindings : ptr[mut Bindings], input : ptr[Input])

/** What's told of presses: watch_presses adds one. */
PressWatcher :: struct {
    run : PressFn,
    /** Given to run, and what tells it from others. */
    user : rawptr,
}

/** Have a function told of each press, for a recording or a tutorial, until unwatch_presses. */
watch_presses :: fn(bindings : ptr[mut Bindings], run : PressFn, user #escaping : rawptr) {
    runtime.array_add(&bindings.watchers, PressWatcher.{run = run, user = user})
}

/** Stop telling what watch_presses was given user for; nothing if there's none. */
unwatch_presses :: fn(bindings : ptr[mut Bindings], user : rawptr) {
    for each, i in bindings.watchers {
        if each.user == user {
            runtime.array_remove(&bindings.watchers, i)
            return void
        }
    }
}

/** Whose the keys ImGui's own navigation uses are while an input has them, so that it leaves them alone. */
KEYS_OWNER : imgui.ImGuiID : 0x6269_6e64

/** What has the player's attention, as an update finds it. */
Attention :: struct #scoped {
    g : ptr[mut imgui.ImGuiContext],
    ui : ptr[mut ui_retained.Ui],
    /** Whether a text field is being typed in, or a popup of ImGui's is open, or was at the last update. */
    taken : bool,
    /** Whether ImGui's keyboard cursor is shown, so its keys move it and press what it's on. */
    navigating : bool,
    /** Whether a tool over the UI has a modal up. */
    behind_tool : bool,
}

/**
 * See what the player's pressed, and run the calls of the inputs that are for it: once a frame, after
 * ui_retained.frame and before the frames of tools over it.
 *
 * What a call changes shows in the next frame. Its Call.event has the surface its input works in, so surface.close
 * closes that, or no node for one that works everywhere. A failure is logged as any action's; one that can't run now
 * does nothing.
 *
 * @param bindings The bindings.
 * @param g The ImGui context their UI is drawn in.
 */
update :: fn(bindings : ptr[mut Bindings], g : ptr[mut imgui.ImGuiContext]) {
    if bindings.running {
        return void
    }
    ui :: bindings.ui
    note_device(bindings, g)
    if bindings.picked_for.count > 0 {
        let_go(bindings)
        pick_key(bindings, g)
        return void
    }
    typing :: g.active_id != 0 && g.input_text_state.id == g.active_id
    taken :: typing || g.open_popup_stack.count > 0
    attention := Attention.{
        g = g,
        ui = ui,
        // The Enter that ends typing is the field's too
        taken = taken || bindings.was_taken,
        navigating = g.nav_id != 0 && g.nav_cursor_visible,
    }
    bindings.was_taken = taken
    for tool in ui.tools {
        attention.behind_tool |= tool.modals != 0
    }
    for &each in bindings.inputs {
        each.pressed = false
        each.released = false
        if each.down
            && (bindings.suspended
                || is_wheel(key_of_chord(each.by))
                || !works(&attention, each)
                || !can_use(&attention, each.by)
                || !holds_key(g, each.by)) {
            each.down = false
            each.released = true
        }
    }
    if bindings.suspended {
        return void
    }
    runtime.array_reset(&bindings.won)
    for &each, i in bindings.inputs {
        if works(&attention, each) {
            keep_from_navigation(&attention, each.key)
            keep_from_navigation(&attention, each.pad)
            chord :: pressed_by(&attention, each)
            if chord != NO_CHORD && !is_beaten(bindings, &attention, i, chord) {
                each.by = chord
                runtime.array_add(&bindings.won, cast[u32](i))
            }
        }
    }
    // All of them before any call, which may ask about another
    for index in bindings.won {
        each :: input_at(bindings, cast[usize](index))
        each.pressed = true
        each.down = true
    }
    bindings.running = true
    defer bindings.running = false
    for index in bindings.won {
        each :: input_at(bindings, cast[usize](index))
        for i in cast[usize](0)..<bindings.watchers.count {
            // One may have stopped watching
            if i < bindings.watchers.count {
                watcher :: bindings.watchers[i]
                watcher.run(watcher.user, bindings, each)
            }
        }
        call :: each.call or_continue
        surface :: ui_retained.handle_of(ui, place_of(ui, each))
        _ = ui_retained_markup.run_prepared(call, ui_retained.Event.{node = surface})
    }
}

/** See whether the player's on a pad or not, by what went down this frame; as it was if nothing did. */
note_device :: fn(bindings : ptr[mut Bindings], g : ptr[mut imgui.ImGuiContext]) {
    if g.io.mouse_wheel != 0 || g.io.mouse_wheel_h != 0 {
        bindings.on_pad = false
    }
    for row in KEYS {
        if !is_wheel(row.key) && went_down_at_all(g, cast[imgui.ImGuiKey](row.key)) {
            bindings.on_pad = is_pad(row.key)
            return void
        }
    }
}

/** Have every input let go of. */
let_go :: fn(bindings : ptr[mut Bindings]) {
    for &each in bindings.inputs {
        each.pressed = false
        each.released = each.down
        each.down = false
    }
}

/** Whether an input's held: from its press until its key is let go of, whatever's done to the modifiers. */
is_down :: fn(bindings : ptr[Bindings], id : string) -> bool {
    at :: find_input(bindings, id)
    return at < bindings.inputs.count && bindings.inputs[at].down
}

/** Whether an input was pressed in the last update; false for no such input, as is_down's. */
was_pressed :: fn(bindings : ptr[Bindings], id : string) -> bool {
    at :: find_input(bindings, id)
    return at < bindings.inputs.count && bindings.inputs[at].pressed
}

/**
 * Whether an input was let go of in the last update, or could no longer be used: its surface closed, or typing began.
 */
was_released :: fn(bindings : ptr[Bindings], id : string) -> bool {
    at :: find_input(bindings, id)
    return at < bindings.inputs.count && bindings.inputs[at].released
}

// ---- Where they work

/** The surface an input works in; NO_NODE for everywhere, or if there's none of its id now. */
place_of :: fn(ui : ptr[mut ui_retained.Ui], input : ptr[Input]) -> u32 {
    if input.place.count == 0 {
        return ui_retained.NO_NODE
    }
    return ui_retained.child_named(ui, ui_retained.NO_NODE, input.place)
}

/** Whether an input works now: everywhere, or its surface is shown and not behind a modal. */
works :: fn(attention : ptr[Attention], input : ptr[Input]) -> bool {
    if input.place.count == 0 {
        return true
    }
    ui :: attention.ui
    surface :: place_of(ui, input)
    if surface == ui_retained.NO_NODE || attention.behind_tool {
        return false
    }
    made :: ui_retained.node_at(ui, surface)
    return made.shown && !made.hidden && ui_retained.group_of(ui, surface) == ui.modals
}

/** How narrow the place an input works in is: 0 for everywhere, and more for a surface the later it was shown. */
narrowness :: fn(ui : ptr[mut ui_retained.Ui], input : ptr[Input]) -> u64 {
    surface :: place_of(ui, input)
    return if surface == ui_retained.NO_NODE { 0 } else { ui_retained.node_at(ui, surface).opened + 1 }
}

// ---- Keys

/** Whether every modifier of a chord is held. */
holds_modifiers :: fn(g : ptr[imgui.ImGuiContext], chord : Chord) -> bool {
    return (modifiers_of(chord) & ~g.io.key_mods) == 0
}

/** Whether a chord's key is held; its modifiers, for one of modifiers alone. */
holds_key :: fn(g : ptr[mut imgui.ImGuiContext], chord : Chord) -> bool {
    key :: key_of_chord(chord)
    if key == 0 {
        return chord != NO_CHORD && holds_modifiers(g, chord)
    }
    return !is_wheel(key) && imgui.get_key_data(g, cast[imgui.ImGuiKey](key)).down
}

/** Whether a chord's key went down this frame, with its modifiers held, and nobody else has it. */
went_down :: fn(g : ptr[mut imgui.ImGuiContext], chord : Chord) -> bool {
    if chord == NO_CHORD || !holds_modifiers(g, chord) {
        return false
    }
    key :: key_of_chord(chord)
    match key {
        case WHEEL_UP => return g.io.mouse_wheel > 0
        case WHEEL_DOWN => return g.io.mouse_wheel < 0
        case WHEEL_LEFT => return g.io.mouse_wheel_h > 0
        case WHEEL_RIGHT => return g.io.mouse_wheel_h < 0
        case _ => {}
    }
    if key != 0 {
        return went_down_for(g, cast[imgui.ImGuiKey](key))
    }
    // The last of them to be held
    for modifier in MODIFIERS {
        if (chord & modifier.flag) != 0 && went_down_for(g, cast[imgui.ImGuiKey](cast[u32](modifier.flag))) {
            return true
        }
    }
    return false
}

/** Whether ImGui's key went down this frame, and is nobody else's. */
went_down_for :: fn(g : ptr[mut imgui.ImGuiContext], key : imgui.ImGuiKey) -> bool {
    return imgui.is_key_pressed_input_flags(g, key, imgui.ImGuiInputFlags_None, KEYS_OWNER)
}

/** Whether a key's one ImGui's navigation uses: the arrows, Tab, Space and Enter, and the pad's cross and A. */
navigates :: fn(key : u32) -> bool {
    return match cast[imgui.ImGuiKey](key) {
        case .LeftArrow, .RightArrow, .UpArrow, .DownArrow => true
        case .Tab, .Space, .Enter, .KeypadEnter => true
        case .GamepadDpadLeft, .GamepadDpadRight, .GamepadDpadUp, .GamepadDpadDown, .GamepadFaceDown => true
        case _ => false
    }
}

/**
 * Whether a text field keeps a chord to itself: what types, and what edits. Those with Ctrl that it doesn't use, and
 * the F keys, are still inputs' while one's typed in.
 */
is_typing :: fn(chord : Chord) -> bool {
    key :: key_of_chord(chord)
    if is_mouse(key) || is_pad(key) || (key >= cast[u32](imgui.ImGuiKey.F1) && key <= cast[u32](imgui.ImGuiKey.F24)) {
        return false
    }
    ctrl :: (chord & imgui.ImGuiMod_Ctrl) != 0
    // Alt types too, on a Mac, and with Ctrl it's AltGr
    if (chord & imgui.ImGuiMod_Alt) != 0 || (!ctrl && (chord & imgui.ImGuiMod_Super) == 0) {
        return true
    }
    if !ctrl {
        return false
    }
    return match cast[imgui.ImGuiKey](key) {
        case .A, .C, .V, .X, .Y, .Z => true
        case .LeftArrow, .RightArrow, .UpArrow, .DownArrow, .Home, .End => true
        case .Backspace, .Delete, .Insert, .Enter, .KeypadEnter => true
        // Modifiers alone, on the way to one of these
        case .None => true
        case _ => false
    }
}

/** Whether what has the player's attention leaves a chord to inputs. */
can_use :: fn(attention : ptr[Attention], chord : Chord) -> bool {
    key :: key_of_chord(chord)
    if attention.taken && is_typing(chord) {
        return false
    }
    return !(attention.navigating && modifiers_of(chord) == NO_CHORD && navigates(key))
}

/**
 * Whether the mouse is free for one of its keys to be an input's: over none of ImGui's windows, or one of the UI's own
 * where nothing uses it. The left button is an item's, and the wheel is a window's that scrolls.
 */
has_mouse :: fn(attention : ptr[Attention], key : u32) -> bool {
    g :: attention.g
    over :: g.hovered_window or_return true
    if ui_retained.surface_under_mouse(attention.ui, g) == ui_retained.NO_NODE {
        return false
    }
    if key == cast[u32](imgui.ImGuiKey.MouseLeft) {
        return g.hovered_id == 0
    }
    if !is_wheel(key) {
        return true
    }
    window := over
    loop {
        scrolls :: if key == WHEEL_UP || key == WHEEL_DOWN { window.scroll_max.y } else { window.scroll_max.x }
        if scrolls > 0 {
            return false
        }
        window = window.parent_window or_return true
    }
}

/** Whether a chord that's an input's was pressed this frame, for it to have. */
was_struck :: fn(attention : ptr[Attention], chord : Chord) -> bool {
    key :: key_of_chord(chord)
    return went_down(attention.g, chord) && can_use(attention, chord) && (!is_mouse(key) || has_mouse(attention, key))
}

/** Which of its chords an input was pressed by; NO_CHORD for neither, or while it's held already. */
pressed_by :: fn(attention : ptr[Attention], input : ptr[Input]) -> Chord {
    if input.down {
        return NO_CHORD
    }
    if was_struck(attention, input.key) {
        return input.key
    }
    return if was_struck(attention, input.pad) { input.pad } else { NO_CHORD }
}

/**
 * Whether another input pressed by the same key has it instead of this one: the one with more modifiers, so that
 * Ctrl+Z isn't Z too; then the one in the narrower place; then the first.
 */
is_beaten :: fn(bindings : ptr[mut Bindings], attention : ptr[Attention], index : usize, chord : Chord) -> bool {
    input :: input_at(bindings, index)
    mine :: count_modifiers(chord)
    for &other, i in bindings.inputs {
        if i == index || !works(attention, other) {
            continue
        }
        theirs :: pressed_by(attention, other)
        if theirs == NO_CHORD || key_of_chord(theirs) != key_of_chord(chord) {
            continue
        }
        more :: count_modifiers(theirs)
        if more != mine {
            if more > mine {
                return true
            }
            continue
        }
        narrow :: narrowness(attention.ui, input)
        narrower :: narrowness(attention.ui, other)
        if narrower > narrow || (narrower == narrow && i < index) {
            return true
        }
    }
    return false
}

/** How many modifiers a chord has. */
count_modifiers :: fn(chord : Chord) -> u32 {
    count : u32 = 0
    for modifier in MODIFIERS {
        if (chord & modifier.flag) != 0 {
            count += 1
        }
    }
    return count
}

/**
 * Keep a chord's key from ImGui's navigation in the next frame, if the input's to have it: or Space would also press
 * the button that was last clicked, and Tab show the cursor.
 */
keep_from_navigation :: fn(attention : ptr[Attention], chord : Chord) {
    g :: attention.g
    key :: key_of_chord(chord)
    if !navigates(key) || !can_use(attention, chord) || !holds_modifiers(g, chord) {
        return void
    }
    named :: cast[imgui.ImGuiKey](key)
    if imgui.test_key_owner(g, named, KEYS_OWNER) {
        imgui.set_key_owner(g, named, KEYS_OWNER)
    }
}
