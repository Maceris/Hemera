package imgui

import intrinsics from "base:intrinsics"
import text_buffer from "std:text_buffer"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section INPUTS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_INPUTS_PORTED :: true

// [SECTION] INPUTS

/*
 * - GetModForLRModKey() [Internal]
 * - FixupKeyChord() [Internal]
 * - GetKeyData() [Internal]
 * - GetKeyIndex() [Internal]
 * - GetKeyName()
 * - GetKeyChordName() [Internal]
 * - CalcTypematicRepeatAmount() [Internal]
 * - GetTypematicRepeatRate() [Internal]
 * - GetKeyPressedAmount() [Internal]
 * - GetKeyMagnitude2d() [Internal]
 * - UpdateKeyRoutingTable() [Internal]
 * - GetRoutingIdFromOwnerId() [Internal]
 * - GetShortcutRoutingData() [Internal]
 * - CalcRoutingScore() [Internal]
 * - SetShortcutRouting() [Internal]
 * - TestShortcutRouting() [Internal]
 * - IsKeyDown()
 * - IsKeyPressed()
 * - IsKeyReleased()
 * - IsMouseDown()
 * - IsMouseClicked()
 * - IsMouseReleased()
 * - IsMouseDoubleClicked()
 * - GetMouseClickedCount()
 * - GetItemClickedCountWithSingleClickDelay()
 * - IsMouseHoveringRect() [Internal]
 * - IsMouseDragPastThreshold() [Internal]
 * - IsMouseDragging()
 * - GetMousePos()
 * - SetMousePos() [Internal]
 * - GetMousePosOnOpeningCurrentPopup()
 * - IsMousePosValid()
 * - IsAnyMouseDown()
 * - GetMouseDragDelta()
 * - ResetMouseDragDelta()
 * - GetMouseCursor()
 * - SetMouseCursor()
 * - UpdateAliasKey()
 * - GetMergedModsFromKeys()
 * - UpdateKeyboardInputs()
 * - UpdateMouseInputs()
 * - LockWheelingWindow [Internal]
 * - FindBestWheelingWindow [Internal]
 * - UpdateMouseWheel() [Internal]
 * - SetNextFrameWantCaptureKeyboard()
 * - SetNextFrameWantCaptureMouse()
 * - GetInputSourceName() [Internal]
 * - DebugPrintInputEvent() [Internal]
 * - UpdateInputEvents() [Internal]
 * - GetKeyOwner() [Internal]
 * - TestKeyOwner() [Internal]
 * - SetKeyOwner() [Internal]
 * - SetItemKeyOwner() [Internal]
 * - Shortcut() [Internal]
 */

get_mod_for_lr_mod_key :: fn(key : ImGuiKey) -> ImGuiKeyChord {
    if key == .LeftCtrl || key == .RightCtrl {
        return ImGuiMod_Ctrl
    }
    if key == .LeftShift || key == .RightShift {
        return ImGuiMod_Shift
    }
    if key == .LeftAlt || key == .RightAlt {
        return ImGuiMod_Alt
    }
    if key == .LeftSuper || key == .RightSuper {
        return ImGuiMod_Super
    }
    return ImGuiMod_None
}

fixup_key_chord :: fn(key_chord : ImGuiKeyChord) -> ImGuiKeyChord {
    // Add ImGuiMod_XXXX when a corresponding ImGuiKey_LeftXXX/ImGuiKey_RightXXX is specified.
    key :: cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_)
    if is_lr_mod_key(key) {
        return key_chord | get_mod_for_lr_mod_key(key)
    }
    return key_chord
}

/**
 * GetKeyData: a named key's state, or a single ImGuiMod_ flag's, passed as a key.
 *
 * @param key A named key, ImGuiKey_NamedKey_BEGIN to ImGuiKey_NamedKey_END, or one ImGuiMod_ flag; anything else
 *     asserts, as upstream does.
 * @return The key's entry in g.io.keys_data.
 */
get_key_data :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> ptr[mut ImGuiKeyData] {
    // Special storage location for mods
    named :: if (cast[u32](key) & cast[u32](ImGuiMod_Mask_)) != 0 { convert_single_mod_flag_to_key(key) } else { key }

    index :: cast[u32](named) - ImGuiKey_NamedKey_BEGIN
    assert(
        index < ImGuiKey_NamedKey_COUNT,
        "Support for user key indices was dropped in favor of ImGuiKey. Please update backend & user code."
    )
    return &g.io.keys_data[index]
}

// Those names are provided for debugging purpose and are not meant to be saved persistently nor compared.
GKeyNames :: string.[
    "Tab", "LeftArrow", "RightArrow", "UpArrow", "DownArrow", "PageUp", "PageDown",
    "Home", "End", "Insert", "Delete", "Backspace", "Space", "Enter", "Escape",
    "LeftCtrl", "LeftShift", "LeftAlt", "LeftSuper", "RightCtrl", "RightShift", "RightAlt", "RightSuper", "Menu",
    "0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F", "G", "H",
    "I", "J", "K", "L", "M", "N", "O", "P", "Q", "R", "S", "T", "U", "V", "W", "X", "Y", "Z",
    "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
    "F13", "F14", "F15", "F16", "F17", "F18", "F19", "F20", "F21", "F22", "F23", "F24",
    "Apostrophe", "Comma", "Minus", "Period", "Slash", "Semicolon", "Equal", "LeftBracket",
    "Backslash", "RightBracket", "GraveAccent", "CapsLock", "ScrollLock", "NumLock", "PrintScreen",
    "Pause", "Keypad0", "Keypad1", "Keypad2", "Keypad3", "Keypad4", "Keypad5", "Keypad6",
    "Keypad7", "Keypad8", "Keypad9", "KeypadDecimal", "KeypadDivide", "KeypadMultiply",
    "KeypadSubtract", "KeypadAdd", "KeypadEnter", "KeypadEqual",
    "AppBack", "AppForward", "Oem102",
    "GamepadStart", "GamepadBack",
    "GamepadFaceLeft", "GamepadFaceRight", "GamepadFaceUp", "GamepadFaceDown",
    "GamepadDpadLeft", "GamepadDpadRight", "GamepadDpadUp", "GamepadDpadDown",
    "GamepadL1", "GamepadR1", "GamepadL2", "GamepadR2", "GamepadL3", "GamepadR3",
    "GamepadLStickLeft", "GamepadLStickRight", "GamepadLStickUp", "GamepadLStickDown",
    "GamepadRStickLeft", "GamepadRStickRight", "GamepadRStickUp", "GamepadRStickDown",
    "MouseLeft", "MouseRight", "MouseMiddle", "MouseX1", "MouseX2", "MouseWheelX", "MouseWheelY",
    // ReservedForModXXX are showing the ModXXX names.
    "ModCtrl", "ModShift", "ModAlt", "ModSuper"
]
/*
 * Hemera: upstream's IM_STATIC_ASSERT(IM_COUNTOF(GKeyNames) == ImGuiKey_NamedKey_COUNT) can't be an #assert, as a
 * constant array's count isn't a compile-time constant to it; inputs_tests.hsc checks it instead.
 */

/**
 * GetKeyName: a key's name, for debugging: not meant to be saved or compared.
 *
 * @param key ImGuiKey.None, a named key, or a single ImGuiMod_ flag (named as its ReservedForMod key is); anything else
 *     asserts.
 * @return The name, a constant: "None" for none.
 */
get_key_name :: fn(key : ImGuiKey) -> string {
    if key == .None {
        return "None"
    }
    assert(
        is_named_key_or_mod(key),
        "Support for user key indices was dropped in favor of ImGuiKey. Please update backend and user code."
    )
    named :: if (cast[u32](key) & cast[u32](ImGuiMod_Mask_)) != 0 { convert_single_mod_flag_to_key(key) } else { key }
    index :: cast[u32](named) - ImGuiKey_NamedKey_BEGIN
    // !is_named_key(key)
    if cast[usize](index) >= GKeyNames.count {
        return "Unknown"
    }

    return GKeyNames[index]
}

/*
 * Return untranslated names: on macOS, Cmd key will show as Ctrl, Ctrl key will show as super.
 * Lifetime of return value: valid until next call to same function.
 */
/**
 * GetKeyChordName: a key and its mods as text, like "Ctrl+Shift+A".
 *
 * @return The text, in g.temp_keychord_name: good until the next call; cut at its 63 bytes, as upstream's is.
 */
get_key_chord_name :: fn(g : ptr[mut ImGuiContext], key_chord_in : ImGuiKeyChord) -> string {
    key_chord := key_chord_in
    key :: cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_)
    if is_lr_mod_key(key) {
        // Return "Ctrl+LeftShift" instead of "Ctrl+Shift+LeftShift"
        key_chord &= ~get_mod_for_lr_mod_key(key)
    }
    // Upstream's buffer ends with a terminator, so it holds one byte less
    text := text_buffer.make(g.temp_keychord_name[0..<g.temp_keychord_name.count - 1])
    text_buffer.append_format(
        &text,
        "%1%2%3%4%5",
        if (key_chord & ImGuiMod_Ctrl) != 0 { "Ctrl+" } else { "" },
        if (key_chord & ImGuiMod_Shift) != 0 { "Shift+" } else { "" },
        if (key_chord & ImGuiMod_Alt) != 0 { "Alt+" } else { "" },
        if (key_chord & ImGuiMod_Super) != 0 { "Super+" } else { "" },
        if key != .None || key_chord == ImGuiMod_None { get_key_name(key) } else { "" }
    )
    // Remove trailing '+'
    if key == .None && key_chord != ImGuiMod_None && text.count != 0 {
        text.count -= 1
    }
    // Hemera: as_string of a local buffer reads as a pointer into the stack, though its bytes are g's
    return string_of(&g.temp_keychord_name[0], text.count)
}

/*
 * t0 = previous time (e.g.: g.time - g.io.delta_time)
 * t1 = current time (e.g.: g.time)
 * An event is triggered at:
 * t = 0.0f     t = repeat_delay,    t = repeat_delay + repeat_rate*N
 */
calc_typematic_repeat_amount :: fn(t0 : f32, t1 : f32, repeat_delay : f32, repeat_rate : f32) -> i32 {
    if t1 == 0.0 {
        return 1
    }
    if t0 >= t1 {
        return 0
    }
    if repeat_rate <= 0.0 {
        return if t0 < repeat_delay && t1 >= repeat_delay { 1 } else { 0 }
    }
    count_t0 :: if t0 < repeat_delay { -1 } else { cast[i32]((t0 - repeat_delay) / repeat_rate) }
    count_t1 :: if t1 < repeat_delay { -1 } else { cast[i32]((t1 - repeat_delay) / repeat_rate) }
    count :: count_t1 - count_t0
    return count
}

get_typematic_repeat_rate :: fn(
    g : ptr[mut ImGuiContext],
    flags : ImGuiInputFlags,
    repeat_delay : ptr[mut f32],
    repeat_rate : ptr[mut f32]
) {
    rate :: flags & ImGuiInputFlags_RepeatRateMask_
    if rate == ImGuiInputFlags_RepeatRateNavMove {
        repeat_delay^ = g.io.key_repeat_delay * 0.72
        repeat_rate^ = g.io.key_repeat_rate * 0.80
        return void
    }
    if rate == ImGuiInputFlags_RepeatRateNavTweak {
        repeat_delay^ = g.io.key_repeat_delay * 0.72
        repeat_rate^ = g.io.key_repeat_rate * 0.30
        return void
    }
    // ImGuiInputFlags_RepeatRateDefault, and the default
    repeat_delay^ = g.io.key_repeat_delay * 1.00
    repeat_rate^ = g.io.key_repeat_rate * 1.00
}

/*
 * Return value representing the number of presses in the last time period, for the given repeat rate
 * (most often returns 0 or 1. The result is generally only >1 when RepeatRate is smaller than DeltaTime, aka large
 * DeltaTime or fast RepeatRate)
 */
get_key_pressed_amount :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, repeat_delay : f32, repeat_rate : f32) -> i32 {
    key_data :: get_key_data(g, key)
    /*
     * In theory this should already be encoded as (DownDuration < 0.0f), but testing this facilitates eating mechanism
     * (until we finish work on key ownership)
     */
    if !key_data.down {
        return 0
    }
    t :: key_data.down_duration
    return calc_typematic_repeat_amount(t - g.io.delta_time, t, repeat_delay, repeat_rate)
}

/*
 * Return 2D vector representing the combination of four cardinal direction, with analog value support (for e.g.
 * ImGuiKey_GamepadLStick* values).
 */
get_key_magnitude2d :: fn(
    g : ptr[mut ImGuiContext],
    key_left : ImGuiKey,
    key_right : ImGuiKey,
    key_up : ImGuiKey,
    key_down : ImGuiKey
) -> ImVec2 {
    return f32.[
        get_key_data(g, key_right).analog_value - get_key_data(g, key_left).analog_value,
        get_key_data(g, key_down).analog_value - get_key_data(g, key_up).analog_value
    ]
}

/*
 * Rewrite routing data buffers to strip old entries + sort by key to make queries not touch scattered data.
 * Entries   D,A,B,B,A,C,B     --> A,A,B,B,B,C,D
 * Index     A:1 B:2 C:5 D:0   --> A:0 B:2 C:5 D:6
 * See 'Metrics->Key Owners & Shortcut Routing' to visualize the result of that operation.
 */
update_key_routing_table :: fn(g : ptr[mut ImGuiContext], rt : ptr[mut ImGuiKeyRoutingTable]) {
    array_reset(&rt.entries_next)
    for index in 0..<ImGuiKey_NamedKey_COUNT {
        key :: cast[ImGuiKey](cast[u32](index) + ImGuiKey_NamedKey_BEGIN)
        new_routing_start_idx :: rt.entries_next.count
        old_routing_idx := cast[i32](rt.index[index])
        loop {
            if old_routing_idx == -1 {
                break
            }
            // Bounds: the table's links are to its entries, its invariant, which the checks can't see
            if old_routing_idx < 0 || cast[usize](old_routing_idx) >= rt.entries.count {
                break
            }
            routing_entry :: &rt.entries[old_routing_idx]
            old_routing_idx = cast[i32](routing_entry.next_entry_index)
            routing_entry.routing_curr_score = routing_entry.routing_next_score
            // Update entry
            routing_entry.routing_curr = routing_entry.routing_next
            routing_entry.routing_next = ImGuiKeyOwner_NoOwner
            routing_entry.routing_next_score = 0
            if routing_entry.routing_curr == ImGuiKeyOwner_NoOwner {
                continue
            }
            // Write alive ones into new buffer
            array_add(&rt.entries_next, routing_entry^)

            /*
             * Apply routing to owner if there's no owner already (RoutingCurr == None at this point)
             * This is the result of previous frame's set_shortcut_routing() call.
             */
            if cast[ImGuiKeyChord](routing_entry.mods) == g.io.key_mods {
                owner_data :: get_key_owner_data(g, key)
                if owner_data.owner_curr == ImGuiKeyOwner_NoOwner {
                    owner_data.owner_curr = routing_entry.routing_curr
                    /*
                     * IMGUI_DEBUG_LOG("SetKeyOwner(%s, owner_id=0x%08X) via Routing\n", GetKeyName(key),
                     * routing_entry->RoutingCurr);
                     */
                }
            }
        }

        // Rewrite linked-list
        rt.index[index] = if new_routing_start_idx < rt.entries_next.count {
            cast[ImGuiKeyRoutingIndex](new_routing_start_idx)
        }
        else {
            -1
        }
        for n in new_routing_start_idx..<rt.entries_next.count {
            rt.entries_next[n].next_entry_index = if n + 1 < rt.entries_next.count {
                cast[ImGuiKeyRoutingIndex](n + 1)
            }
            else {
                -1
            }
        }
    }
    // Swap new and old indexes
    old_entries :: rt.entries
    rt.entries = rt.entries_next
    rt.entries_next = old_entries
}

// owner_id may be None/Any, but routing_id needs to be always be set, so we default to get_current_focus_scope().
get_routing_id_from_owner_id :: fn(g : ptr[mut ImGuiContext], owner_id : ImGuiID) -> ImGuiID {
    return if owner_id != ImGuiKeyOwner_NoOwner && owner_id != ImGuiKeyOwner_Any {
        owner_id
    }
    else {
        g.current_focus_scope_id
    }
}

/**
 * GetShortcutRoutingData: the routing table's entry for a key and its mods, added when there's none.
 *
 * @param key_chord A named key with any mods, or a single mod alone; more than one mod alone asserts.
 * @return The entry, in g.keys_routing_table.entries until an entry's added.
 */
get_shortcut_routing_data :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> ptr[mut ImGuiKeyRoutingData] {
    /*
     * Majority of shortcuts will be Key + any number of Mods
     * We accept _Single_ mod with ImGuiKey_None.
     * - shortcut(ImGuiKey_S | ImGuiMod_Ctrl);                    // Legal
     * - shortcut(ImGuiKey_S | ImGuiMod_Ctrl | ImGuiMod_Shift);   // Legal
     * - shortcut(ImGuiMod_Ctrl);                                 // Legal
     * - shortcut(ImGuiMod_Ctrl | ImGuiMod_Shift);                // Not legal
     */
    rt :: &g.keys_routing_table
    key := cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_)
    mods :: key_chord & ImGuiMod_Mask_
    if key == .None {
        key = convert_single_mod_flag_to_key(cast[ImGuiKey](mods))
    }
    index :: cast[u32](key) - ImGuiKey_NamedKey_BEGIN
    assert(index < ImGuiKey_NamedKey_COUNT, "ImGui: a shortcut's key isn't a named key, nor a single mod")

    /*
     * Get (in the majority of case, the linked list will have one element so this should be 2 reads.
     * Subsequent elements will be contiguous in memory as list is sorted/rebuilt in NewFrame).
     */
    idx := cast[i32](rt.index[index])
    loop {
        if idx == -1 {
            break
        }
        // Bounds: the table's links are to its entries, its invariant, which the checks can't see
        if idx < 0 || cast[usize](idx) >= rt.entries.count {
            break
        }
        routing_data :: &rt.entries[idx]
        if cast[ImGuiKeyChord](routing_data.mods) == mods {
            return routing_data
        }
        idx = cast[i32](routing_data.next_entry_index)
    }

    // Add to linked-list
    routing_data_idx :: cast[ImGuiKeyRoutingIndex](rt.entries.count)
    array_add(&rt.entries, ImGuiKeyRoutingData.{})
    routing_data :: &rt.entries[rt.entries.count - 1]
    routing_data.mods = cast[u16](mods)
    // Setup linked list
    routing_data.next_entry_index = rt.index[index]
    rt.index[index] = routing_data_idx
    return routing_data
}

/*
 * Current score encoding
 * -        0: Never route
 * -        1: ImGuiInputFlags_RouteGlobal    (lower priority)
 * - 100..199: ImGuiInputFlags_RouteFocused   (if window in focus-stack)
 * 200: ImGuiInputFlags_RouteGlobal  | ImGuiInputFlags_RouteOverFocused
 * 300: ImGuiInputFlags_RouteActive or ImGuiInputFlags_RouteFocused (if item active)
 * 400: ImGuiInputFlags_RouteGlobal  | ImGuiInputFlags_RouteOverActive
 * - 500..599: ImGuiInputFlags_RouteFocused | ImGuiInputFlags_RouteOverActive (if window in focus-stack) (higher
 *   priority)
 * 'flags' should include an explicit routing policy
 */
calc_routing_score :: fn(
    g : ptr[mut ImGuiContext],
    focus_scope_id : ImGuiID,
    owner_id : ImGuiID,
    flags : ImGuiInputFlags
) -> i32 {
    if (flags & ImGuiInputFlags_RouteFocused) != 0 {
        /*
         * ActiveID gets high priority
         * (we don't check g.active_id_using_all_keys here. Routing is applied but if input ownership is tested later
         * it may discard it)
         */
        if owner_id != 0 && g.active_id == owner_id {
            return 300
        }

        /*
         * Score based on distance to focused window (lower is better)
         * Assuming both windows are submitting a routing request,
         * - When Window....... is focused -> Window scores 3 (best), Window/ChildB scores 255 (no match)
         * - When Window/ChildB is focused -> Window scores 4,        Window/ChildB scores 3 (best)
         * Assuming only WindowA is submitting a routing request,
         * - When Window/ChildB is focused -> Window scores 4 (best), Window/ChildB doesn't have a score.
         * This essentially follow the window.parent_window_for_focus_route chain.
         */
        if focus_scope_id == 0 {
            return 0
        }
        for index_in_focus_path in 0..<g.nav_focus_route.count {
            if g.nav_focus_route[index_in_focus_path].id == focus_scope_id {
                // && g.ActiveId != 0 && g.ActiveId != owner_id)
                if (flags & ImGuiInputFlags_RouteOverActive) != 0 {
                    return 599 - cast[i32](index_in_focus_path)
                }
                else {
                    return 199 - cast[i32](index_in_focus_path)
                }
            }
        }
        return 0
    }
    else if (flags & ImGuiInputFlags_RouteActive) != 0 {
        if owner_id != 0 && g.active_id == owner_id {
            return 300
        }
        return 0
    }
    else if (flags & ImGuiInputFlags_RouteGlobal) != 0 {
        if (flags & ImGuiInputFlags_RouteOverActive) != 0 {
            return 400
        }
        if owner_id != 0 && g.active_id == owner_id {
            return 300
        }
        if (flags & ImGuiInputFlags_RouteOverFocused) != 0 {
            return 200
        }
        return 1
    }
    assert(false, "ImGui: a route with no routing policy")
    return 0
}

/*
 * - We need this to filter some shortcut() routes when an item e.g. an input_text() is active
 * e.g. ImGuiKey_G won't be considered a shortcut when item is active, but ImGuiMod|ImGuiKey_G can be.
 * - This is also used by update_input_events() to avoid trickling in the most common case of e.g. pressing ImGuiKey_G
 *   also emitting a G character.
 */
is_key_chord_potentially_char_input :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> bool {
    // Mimic 'ignore_char_inputs' logic in input_text()

    // When the right mods are pressed it cannot be a char input so we won't filter the shortcut out.
    mods :: key_chord & ImGuiMod_Mask_
    ignore_char_inputs :: ((mods & ImGuiMod_Ctrl) != 0 && (mods & ImGuiMod_Alt) == 0)
        || (g.io.config_mac_osx_behaviors && (mods & ImGuiMod_Ctrl) != 0)
    if ignore_char_inputs {
        return false
    }

    // Return true for A-Z, 0-9 and other keys associated to char inputs. Other keys such as F1-F12 won't be filtered.
    key :: cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_)
    if key == .None {
        return false
    }
    return bit_array_test_bit(&g.keys_may_be_char_input, cast[i32](key))
}

/*
 * Request a desired route for an input chord (key + mods).
 * Return true if the route is available this frame.
 * - Routes and key ownership are attributed at the beginning of next frame based on best score and mod state.
 * (Conceptually this does a "Submit for next frame" + "Test for current frame".
 * As such, it could be called TrySetXXX or SubmitXXX, or the Submit and Test operations should be separate.)
 */
set_shortcut_routing :: fn(
    g : ptr[mut ImGuiContext],
    key_chord_in : ImGuiKeyChord,
    flags_in : ImGuiInputFlags,
    owner_id : ImGuiID
) -> bool {
    flags := flags_in
    if (flags & ImGuiInputFlags_RouteTypeMask_) == 0 {
        // IMPORTANT: This is the default for set_shortcut_routing() but NOT shortcut()
        flags |= ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverFocused | ImGuiInputFlags_RouteOverActive
    }
    else {
        // Check that only 1 routing flag is used
        assert(
            im_is_power_of_two(cast[i32](flags & ImGuiInputFlags_RouteTypeMask_)),
            "ImGui: more than one routing policy"
        )
    }
    assert(
        owner_id != ImGuiKeyOwner_Any && owner_id != ImGuiKeyOwner_NoOwner,
        "ImGui: set_shortcut_routing needs an owner"
    )
    if (flags & (ImGuiInputFlags_RouteOverFocused | ImGuiInputFlags_RouteUnlessBgFocused)) != 0 {
        assert(
            (flags & ImGuiInputFlags_RouteGlobal) != 0,
            "ImGui: RouteOverFocused and RouteUnlessBgFocused are global"
        )
    }
    if (flags & ImGuiInputFlags_RouteOverActive) != 0 {
        assert(
            (flags & (ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteFocused)) != 0,
            "ImGui: RouteOverActive is for global and focused routes"
        )
    }

    // Add ImGuiMod_XXXX when a corresponding ImGuiKey_LeftXXX/ImGuiKey_RightXXX is specified.
    key_chord :: fixup_key_chord(key_chord_in)

    // [DEBUG] Debug break requested by user
    if g.debug_break_in_shortcut_routing == key_chord {
        // Upstream: IM_DEBUG_BREAK(), a breakpoint the debugger can continue from
        intrinsics.trap()
    }

    if (flags & ImGuiInputFlags_RouteUnlessBgFocused) != 0 {
        if g.nav_window == null {
            return false
        }
    }

    // Note how ImGuiInputFlags_RouteAlways won't set routing and thus won't set owner. May want to rework this?
    if (flags & ImGuiInputFlags_RouteAlways) != 0 {
        imgui_debug_log_inputrouting(
            g,
            "SetShortcutRouting(%, flags=%{04X}, owner_id=0x%{08X}) -> always, no register\n",
            get_key_chord_name(g, key_chord),
            flags,
            owner_id
        )
        return true
    }

    // Specific culling when there's an active item.
    if g.active_id != 0 && g.active_id != owner_id {
        if (flags & ImGuiInputFlags_RouteActive) != 0 {
            return false
        }

        /*
         * Cull shortcuts with no modifiers when it could generate a character.
         * e.g. shortcut(ImGuiKey_G) also generates 'g' character, should not trigger when input_text() is active.
         * but  shortcut(Ctrl+G) should generally trigger when input_text() is active.
         * TL;DR: lettered shortcut with no mods or with only Alt mod will not trigger while an item reading text input
         * is active.
         * (We cannot filter based on io.input_queue_characters[] contents because of trickling and key<>chars
         * submission order are undefined)
         */
        if g.io.want_text_input && is_key_chord_potentially_char_input(g, key_chord) {
            imgui_debug_log_inputrouting(
                g,
                "SetShortcutRouting(%, flags=%{04X}, owner_id=0x%{08X}) -> filtered as potential char input\n",
                get_key_chord_name(g, key_chord),
                flags,
                owner_id
            )
            return false
        }

        // ActiveIdUsingAllKeyboardKeys trumps all for ActiveId
        if (flags & ImGuiInputFlags_RouteOverActive) == 0 && g.active_id_using_all_keyboard_keys {
            key := cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_)
            if key == .None {
                key = convert_single_mod_flag_to_key(cast[ImGuiKey](key_chord & ImGuiMod_Mask_))
            }
            if cast[u32](key) >= ImGuiKey_Keyboard_BEGIN && cast[u32](key) < cast[u32](ImGuiKey_Keyboard_END) {
                return false
            }
        }
    }

    // Where do we evaluate route for?
    focus_scope_id := g.current_focus_scope_id
    if (flags & ImGuiInputFlags_RouteFromRootWindow) != 0 {
        // See push_focus_scope() call in begin()
        match current_window_must(g).root_window {
            case Some(root_window) => {
                focus_scope_id = root_window.id
            }
            case None => {
                assert(false, "ImGui: a window without its root window")
            }
        }
    }

    score :: calc_routing_score(g, focus_scope_id, owner_id, flags)
    imgui_debug_log_inputrouting(
        g,
        "SetShortcutRouting(%, flags=%{04X}, owner_id=0x%{08X}) -> score %\n",
        get_key_chord_name(g, key_chord),
        flags,
        owner_id,
        score
    )
    if score == 0 {
        return false
    }

    /*
     * Submit routing for NEXT frame (assuming score is sufficient)
     * FIXME: Could expose a way to use a "serve last" policy for same score resolution (using >= instead of >).
     */
    routing_data :: get_shortcut_routing_data(g, key_chord)
    /*
     * const bool set_route = (flags & ImGuiInputFlags_ServeLast) ? (score >= routing_data->RoutingNextScore) : (score >
     * routing_data->RoutingNextScore);
     */
    if score > cast[i32](routing_data.routing_next_score) {
        routing_data.routing_next = owner_id
        routing_data.routing_next_score = cast[u16](score)
    }

    // Return routing state for CURRENT frame
    if routing_data.routing_curr == owner_id {
        imgui_debug_log_inputrouting(g, "--> granting current route\n")
    }
    return routing_data.routing_curr == owner_id
}

/*
 * Currently unused by core (but used by tests)
 * Note: this cannot be turned into GetShortcutRouting() because we do the owner_id->routing_id translation, name would
 * be more misleading.
 */
test_shortcut_routing :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord, owner_id : ImGuiID) -> bool {
    routing_id :: get_routing_id_from_owner_id(g, owner_id)
    // FIXME: Could avoid creating entry.
    routing_data :: get_shortcut_routing_data(g, fixup_key_chord(key_chord))
    return routing_data.routing_curr == routing_id
}

/*
 * Note that Dear ImGui doesn't know the meaning/semantic of ImGuiKey from 0..511: they are legacy native keycodes.
 * Consider transitioning from 'IsKeyDown(MY_ENGINE_KEY_A)' (<1.87) to IsKeyDown(ImGuiKey_A) (>= 1.87)
 */
/** IsKeyDown: whether a key is held, owned by anyone. */
is_key_down :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> bool {
    return is_key_down_id(g, key, ImGuiKeyOwner_Any)
}

is_key_down_id :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID) -> bool {
    key_data :: get_key_data(g, key)
    if !key_data.down {
        return false
    }
    if !test_key_owner(g, key, owner_id) {
        return false
    }
    return true
}

/** IsKeyPressed: whether a key went down this frame, or repeated when asked to, owned by anyone. */
is_key_pressed :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, repeat : bool = true) -> bool {
    return is_key_pressed_input_flags(
        g,
        key,
        if repeat { ImGuiInputFlags_Repeat } else { ImGuiInputFlags_None },
        ImGuiKeyOwner_Any
    )
}

/*
 * Important: unlike legacy IsKeyPressed(ImGuiKey, bool repeat=true) which DEFAULT to repeat, this requires EXPLICIT
 * repeat.
 */
is_key_pressed_input_flags :: fn(
    g : ptr[mut ImGuiContext],
    key : ImGuiKey,
    flags_in : ImGuiInputFlags,
    owner_id : ImGuiID = ImGuiKeyOwner_Any
) -> bool {
    key_data :: get_key_data(g, key)
    /*
     * In theory this should already be encoded as (DownDuration < 0.0f), but testing this facilitates eating mechanism
     * (until we finish work on key ownership)
     */
    if !key_data.down {
        return false
    }
    t :: key_data.down_duration
    if t < 0.0 {
        return false
    }
    // Passing flags not supported by this function!
    assert((flags_in & ~ImGuiInputFlags_SupportedByIsKeyPressed) == 0, "ImGui: flags is_key_pressed doesn't take")
    flags := flags_in
    // Setting any _RepeatXXX option enables _Repeat
    if (flags & (ImGuiInputFlags_RepeatRateMask_ | ImGuiInputFlags_RepeatUntilMask_)) != 0 {
        flags |= ImGuiInputFlags_Repeat
    }

    pressed := t == 0.0
    if !pressed && (flags & ImGuiInputFlags_Repeat) != 0 {
        repeat_delay : f32 = 0
        repeat_rate : f32 = 0
        get_typematic_repeat_rate(g, flags, &repeat_delay, &repeat_rate)
        pressed = t > repeat_delay && get_key_pressed_amount(g, key, repeat_delay, repeat_rate) > 0
        if pressed && (flags & ImGuiInputFlags_RepeatUntilMask_) != 0 {
            /*
             * Slightly bias 'key_pressed_time' as DownDuration is an accumulation of DeltaTime which we compare to an
             * absolute time value. Ideally we'd replace DownDuration with KeyPressedTime but it would break user's
             * code.
             */
            key_pressed_time :: g.time - cast[f64](t) + cast[f64](cast[f32](0.00001))
            if (flags & ImGuiInputFlags_RepeatUntilKeyModsChange) != 0
                && g.last_key_mods_change_time > key_pressed_time {
                pressed = false
            }
            if (flags & ImGuiInputFlags_RepeatUntilKeyModsChangeFromNone) != 0
                && g.last_key_mods_change_from_none_time > key_pressed_time {
                pressed = false
            }
            if (flags & ImGuiInputFlags_RepeatUntilOtherKeyPress) != 0
                && g.last_keyboard_key_press_time > key_pressed_time {
                pressed = false
            }
        }
    }
    if !pressed {
        return false
    }
    if !test_key_owner(g, key, owner_id) {
        return false
    }
    return true
}

/** IsKeyReleased: whether a key came up this frame, owned by anyone. */
is_key_released :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> bool {
    return is_key_released_id(g, key, ImGuiKeyOwner_Any)
}

is_key_released_id :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID) -> bool {
    key_data :: get_key_data(g, key)
    if key_data.down_duration_prev < 0.0 || key_data.down {
        return false
    }
    if !test_key_owner(g, key, owner_id) {
        return false
    }
    return true
}

/** The index of a mouse button in io's arrays; asserts it's one, as upstream's functions do. The port's own. */
mouse_button_index :: fn(button : ImGuiMouseButton) -> usize {
    index :: cast[usize](button)
    assert(index < ImGuiMouseButton_COUNT, "ImGui: a mouse button past ImGuiMouseButton_COUNT")
    return index
}

/** IsMouseDown: whether a mouse button is held. */
is_mouse_down :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_down.count {
        return false
    }
    /*
     * should be same as IsKeyDown(MouseButtonToKey(button), ImGuiKeyOwner_Any), but this allows legacy code hijacking
     * the io.Mousedown[] array.
     */
    return g.io.mouse_down[index] && test_key_owner(g, mouse_button_to_key(button), ImGuiKeyOwner_Any)
}

is_mouse_down_id :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, owner_id : ImGuiID) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_down.count {
        return false
    }
    /*
     * Should be same as IsKeyDown(MouseButtonToKey(button), owner_id), but this allows legacy code hijacking the
     * io.Mousedown[] array.
     */
    return g.io.mouse_down[index] && test_key_owner(g, mouse_button_to_key(button), owner_id)
}

/** IsMouseClicked: whether a mouse button went down this frame, or repeated when asked to. */
is_mouse_clicked :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, repeat : bool = false) -> bool {
    return is_mouse_clicked_input_flags(
        g,
        button,
        if repeat { ImGuiInputFlags_Repeat } else { ImGuiInputFlags_None },
        ImGuiKeyOwner_Any
    )
}

is_mouse_clicked_input_flags :: fn(
    g : ptr[mut ImGuiContext],
    button : ImGuiMouseButton,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID = ImGuiKeyOwner_Any
) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_down.count {
        return false
    }
    /*
     * In theory this should already be encoded as (DownDuration < 0.0f), but testing this facilitates eating mechanism
     * (until we finish work on key ownership)
     */
    if !g.io.mouse_down[index] {
        return false
    }
    t :: g.io.mouse_down_duration[index]
    if t < 0.0 {
        return false
    }
    // Passing flags not supported by this function! // FIXME: Could support RepeatRate and RepeatUntil flags here.
    assert((flags & ~ImGuiInputFlags_SupportedByIsMouseClicked) == 0, "ImGui: flags is_mouse_clicked doesn't take")

    repeat :: (flags & ImGuiInputFlags_Repeat) != 0
    pressed :: t == 0.0
        || (repeat
            && t > g.io.key_repeat_delay
            && calc_typematic_repeat_amount(t - g.io.delta_time, t, g.io.key_repeat_delay, g.io.key_repeat_rate) > 0)
    if !pressed {
        return false
    }

    if !test_key_owner(g, mouse_button_to_key(button), owner_id) {
        return false
    }

    return true
}

/** IsMouseReleased: whether a mouse button came up this frame. */
is_mouse_released :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_released.count {
        return false
    }
    // Should be same as IsKeyReleased(MouseButtonToKey(button), ImGuiKeyOwner_Any)
    return g.io.mouse_released[index] && test_key_owner(g, mouse_button_to_key(button), ImGuiKeyOwner_Any)
}

is_mouse_released_id :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, owner_id : ImGuiID) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_released.count {
        return false
    }
    // Should be same as IsKeyReleased(MouseButtonToKey(button), owner_id)
    return g.io.mouse_released[index] && test_key_owner(g, mouse_button_to_key(button), owner_id)
}

/*
 * Prefer higher-level helper get_item_clicked_count_with_single_click_delay()
 * Use if you absolutely need to distinguish single-click from double-click by introducing a delay.
 * Generally use with 'delay >= io.mouse_double_click_time' + combined with a 'io.mouse_clicked_last_count == 1' test.
 * This is a very rarely used UI idiom, but some apps use this: e.g. MS Explorer single click on an icon to rename.
 */
is_mouse_released_with_delay :: fn(
    g : ptr[mut ImGuiContext],
    button : ImGuiMouseButton,
    delay_in : f32 = -1.0
) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_released_time.count {
        return false
    }
    if is_mouse_down(g, button) {
        return false
    }
    delay :: if delay_in < 0.0 { g.io.mouse_single_click_delay } else { delay_in }
    time_since_release :: cast[f32](g.time - g.io.mouse_released_time[index])
    return time_since_release - g.io.delta_time < delay && time_since_release >= delay
}

/** IsMouseDoubleClicked: whether a mouse button's second click in a row was this frame. */
is_mouse_double_clicked :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_clicked_count.count {
        return false
    }
    return g.io.mouse_clicked_count[index] == 2 && test_key_owner(g, mouse_button_to_key(button), ImGuiKeyOwner_Any)
}

is_mouse_double_clicked_id :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, owner_id : ImGuiID) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_clicked_count.count {
        return false
    }
    return g.io.mouse_clicked_count[index] == 2 && test_key_owner(g, mouse_button_to_key(button), owner_id)
}

/** GetMouseClickedCount: how many clicks in a row a button's click this frame was; 0 when it wasn't clicked. */
get_mouse_clicked_count :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton) -> i32 {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_clicked_count.count {
        return 0
    }
    return cast[i32](g.io.mouse_clicked_count[index])
}

// FIXME: This is close to what begin_drag_drop_source() is doing, maybe rework.
last_item_overlay_button_for_null_id :: fn(g : ptr[mut ImGuiContext], mouse_button : ImGuiMouseButton) -> ImGuiID {
    assert(g.last_item_data.id == 0, "ImGui: the last item has an ID")
    window :: current_window_must(g)
    id :: window_get_id_from_rectangle(window, g.last_item_data.rect)
    index :: mouse_button_index(mouse_button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_clicked.count {
        return id
    }
    if g.io.mouse_clicked[index] && item_hoverable(g, g.last_item_data.rect, id, g.last_item_data.item_flags) {
        set_active_id(g, id, g.current_window)
        focus_window(g, g.current_window)
    }
    else if g.active_id == id {
        keep_alive_id(g, id)
        if !g.io.mouse_down[index] {
            clear_active_id(g)
        }
    }
    return id
}

/*
 * [BETA] Building block for disambiguation between single-click and double-click.
 * - Returns 1 on single-click but delayed by io.mouse_single_click_delay (which is always > io.mouse_double_click_time)
 *   after mouse release.
 * - Returns 2+ on double-click and subsequent repeated clicks.
 * In order to use that to replicate Windows Explorer's "click on label to rename after a delay",
 * When the function returns 1 for a delayed single click, you can add further tests:
 * - If you want to test that the mouse position AT THE TIME of the click (before the delay): you can use the
 *   'io.mouse_clicked_pos[mouse_button]' position.
 * - If you want to test that the mouse position is still over the item at the end of delay: you can use '&&
 *   is_item_hovered()'.
 * - If you want to test that the item was selected or the sole selection AT THE TIME of the click (before the delay):
 *   you can test for 'g.last_active_id_was_selected' or 'g.last_active_id_was_sole_selected'.
 * e.g.
 * int click_count = ImGui::GetItemClickedCountWithSingleClickDelay(mouse_button);
 * if (click_count == 1 && ImGui::GetCurrentContext()->LastActiveIdWasSoleSelected)
 * StartRename();
 * if (click_count == 2)
 * Launch();
 */
get_item_clicked_count_with_single_click_delay :: fn(
    g : ptr[mut ImGuiContext],
    mouse_button : ImGuiMouseButton = .Left,
    delay_in : f32 = -1.0
) -> i32 {
    // Action: double-click and subsequent clicks
    index :: mouse_button_index(mouse_button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_clicked_count.count {
        return 0
    }
    if g.io.mouse_clicked_count[index] >= 2 && is_item_clicked(g, mouse_button) {
        return cast[i32](g.io.mouse_clicked_count[index])
    }

    // Action: second click, delayed
    id := g.last_item_data.id
    if id == 0 {
        id = last_item_overlay_button_for_null_id(g, mouse_button)
    }
    if g.last_active_id == id {
        delay := delay_in
        if delay >= 0.0 {
            delay = max(delay, g.io.mouse_double_click_time + 0.01)
        }
        if is_mouse_released_with_delay(g, mouse_button, delay) && g.io.mouse_clicked_last_count[index] == 1 {
            return 1
        }
    }
    return 0
}

/*
 * Test if mouse cursor is hovering given rectangle
 * NB- Rectangle is clipped by our current clip setting
 * NB- Expand the rectangle to be generous on imprecise inputs systems (g.style.touch_extra_padding)
 */
is_mouse_hovering_rect :: fn(g : ptr[mut ImGuiContext], r_min : ImVec2, r_max : ImVec2, clip : bool = true) -> bool {
    // Clip
    rect_clipped := ImRect.{r_min, r_max}
    if clip {
        rect_clipped = rect_clip_with(rect_clipped, current_window_must(g).clip_rect)
    }

    // Hit testing, expanded for touch input
    if !rect_contains_with_pad(&rect_clipped, g.io.mouse_pos, g.style.touch_extra_padding) {
        return false
    }
    // Upstream's g.mouse_viewport is set by new_frame; until it's set, there's no viewport to test against
    match g.mouse_viewport {
        case Some(mouse_viewport) => {
            if !rect_overlaps(viewport_p_get_main_rect(mouse_viewport), rect_clipped) {
                return false
            }
        }
        case None => {}
    }
    return true
}

/*
 * Return if a mouse click/drag went past the given threshold. Valid to call during the MouseReleased frame.
 * [Internal] This doesn't test if the button is pressed
 */
is_mouse_drag_past_threshold :: fn(
    g : ptr[mut ImGuiContext],
    button : ImGuiMouseButton,
    lock_threshold_in : f32 = -1.0
) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_drag_max_distance_sqr.count {
        return false
    }
    lock_threshold :: if lock_threshold_in < 0.0 { g.io.mouse_drag_threshold } else { lock_threshold_in }
    return g.io.mouse_drag_max_distance_sqr[index] >= lock_threshold * lock_threshold
}

/** IsMouseDragging: whether a held button's moved past the drag threshold since it went down. */
is_mouse_dragging :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton, lock_threshold : f32 = -1.0) -> bool {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_down.count {
        return false
    }
    if !g.io.mouse_down[index] {
        return false
    }
    return is_mouse_drag_past_threshold(g, button, lock_threshold)
}

/** GetMousePos: the mouse's position, as new_frame took it from the input queue. */
get_mouse_pos :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    return g.io.mouse_pos
}

/*
 * This is called TeleportMousePos() and not SetMousePos() to emphasis that setting MousePosPrev will effectively clear
 * mouse delta as well. It is expected you only call this if (io.backend_flags & ImGuiBackendFlags_HasSetMousePos) is
 * set and supported by backend.
 */
teleport_mouse_pos :: fn(g : ptr[mut ImGuiContext], pos : ImVec2) {
    g.io.mouse_pos = pos
    g.io.mouse_pos_prev = pos
    g.io.mouse_delta = f32.[0.0, 0.0]
    g.io.want_set_mouse_pos = true
    // IMGUI_DEBUG_LOG_IO("TeleportMousePos: (%.1f,%.1f)\n", io.MousePos.x, io.MousePos.y);
}

/** GetMousePosOnOpeningCurrentPopup: where the mouse was when the current popup opened, else where it is. */
get_mouse_pos_on_opening_current_popup :: fn(g : ptr[mut ImGuiContext]) -> ImVec2 {
    count :: g.begin_popup_stack.count
    if count > 0 {
        return g.begin_popup_stack[count - 1].open_mouse_pos
    }
    return g.io.mouse_pos
}

// We typically use ImVec2(-FLT_MAX,-FLT_MAX) to denote an invalid mouse position.
/**
 * IsMousePosValid: whether a position is a mouse position, not the -FLT_MAX one that says there's no mouse.
 *
 * @param mouse_pos The position; none for g.io.mouse_pos.
 */
is_mouse_pos_valid :: fn(g : ptr[mut ImGuiContext], mouse_pos : ptr[ImVec2]? = null) -> bool {
    MOUSE_INVALID :: cast[f32](-256000.0)
    p := g.io.mouse_pos
    match mouse_pos {
        case Some(given) => {
            p = given^
        }
        case None => {}
    }
    return p.x >= MOUSE_INVALID && p.y >= MOUSE_INVALID
}

/*
 * [WILL OBSOLETE] This was designed for backends, but prefer having backend maintain a mask of held mouse buttons,
 * because upcoming input queue system will make this invalid.
 */
is_any_mouse_down :: fn(g : ptr[mut ImGuiContext]) -> bool {
    for n in 0..<g.io.mouse_down.count {
        if g.io.mouse_down[n] {
            return true
        }
    }
    return false
}

/*
 * Return the delta from the initial clicking position while the mouse button is clicked or was just released.
 * This is locked and return 0.0f until the mouse moves past a distance threshold at least once.
 * NB: This is only valid if is_mouse_pos_valid(). backends in theory should always keep mouse position valid when
 * dragging even outside the client window.
 */
get_mouse_drag_delta :: fn(
    g : ptr[mut ImGuiContext],
    button : ImGuiMouseButton = .Left,
    lock_threshold_in : f32 = -1.0
) -> ImVec2 {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_down.count {
        return f32.[0.0, 0.0]
    }
    lock_threshold :: if lock_threshold_in < 0.0 { g.io.mouse_drag_threshold } else { lock_threshold_in }
    if g.io.mouse_down[index] || g.io.mouse_released[index] {
        if g.io.mouse_drag_max_distance_sqr[index] >= lock_threshold * lock_threshold {
            if is_mouse_pos_valid(g, &g.io.mouse_pos) && is_mouse_pos_valid(g, &g.io.mouse_clicked_pos[index]) {
                return g.io.mouse_pos - g.io.mouse_clicked_pos[index]
            }
        }
    }
    return f32.[0.0, 0.0]
}

reset_mouse_drag_delta :: fn(g : ptr[mut ImGuiContext], button : ImGuiMouseButton = .Left) {
    index :: mouse_button_index(button)
    // Bounds: mouse_button_index asserted it
    if index >= g.io.mouse_clicked_pos.count {
        return void
    }
    // NB: We don't need to reset g.io.mouse_drag_max_distance_sqr
    g.io.mouse_clicked_pos[index] = g.io.mouse_pos
}

/*
 * Get desired mouse cursor shape.
 * Important: this is meant to be used by a platform backend, it is reset in ImGui::NewFrame(),
 * updated during the frame, and locked in EndFrame()/Render().
 * If you use software rendering by setting io.mouse_draw_cursor then Dear ImGui will render those for you
 */
get_mouse_cursor :: fn(g : ptr[mut ImGuiContext]) -> ImGuiMouseCursor {
    return g.mouse_cursor
}

/*
 * We intentionally accept values of ImGuiMouseCursor that are outside our bounds, in case users needs to hack-in a
 * custom cursor value. Custom cursors may be handled by custom backends. If you are using a standard backend and want
 * to hack in a custom cursor, you may handle it before the backend _NewFrame() call and temporarily set
 * ImGuiConfigFlags_NoMouseCursorChange during the backend _NewFrame() call.
 */
set_mouse_cursor :: fn(g : ptr[mut ImGuiContext], cursor_type : ImGuiMouseCursor) {
    g.mouse_cursor = cursor_type
}

update_alias_key :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, v : bool, analog_value : f32) {
    assert(is_alias_key(key), "ImGui: an alias key, a mouse one, is expected")
    key_data :: get_key_data(g, key)
    key_data.down = v
    key_data.analog_value = analog_value
}

// [Internal] Do not use directly
get_merged_mods_from_keys :: fn(g : ptr[mut ImGuiContext]) -> ImGuiKeyChord {
    // Bypass is_key_down() for the unlikely case where user used a ImGuiInputFlags_LockXXXX on those.
    mods := ImGuiMod_None
    if get_key_data(g, cast[ImGuiKey](ImGuiMod_Ctrl)).down {
        mods |= ImGuiMod_Ctrl
    }
    if get_key_data(g, cast[ImGuiKey](ImGuiMod_Shift)).down {
        mods |= ImGuiMod_Shift
    }
    if get_key_data(g, cast[ImGuiKey](ImGuiMod_Alt)).down {
        mods |= ImGuiMod_Alt
    }
    if get_key_data(g, cast[ImGuiKey](ImGuiMod_Super)).down {
        mods |= ImGuiMod_Super
    }
    return mods
}

/** UpdateKeyboardInputs, called by new_frame: keys' durations, mods, owners and routes for the frame. */
update_keyboard_inputs :: fn(g : ptr[mut ImGuiContext]) {
    io :: &g.io

    if (io.config_flags & ImGuiConfigFlags_NoKeyboard) != 0 {
        io_clear_input_keys(io)
    }

    // Update aliases
    for n in 0..<ImGuiMouseButton_COUNT {
        update_alias_key(
            g,
            mouse_button_to_key(cast[ImGuiMouseButton](n)),
            io.mouse_down[n],
            if io.mouse_down[n] { cast[f32](1.0) } else { cast[f32](0.0) }
        )
    }
    update_alias_key(g, .MouseWheelX, io.mouse_wheel_h != 0.0, io.mouse_wheel_h)
    update_alias_key(g, .MouseWheelY, io.mouse_wheel != 0.0, io.mouse_wheel)

    /*
     * Synchronize io.key_mods and io.key_ctrl/io.key_shift/etc. values.
     * - New backends (1.87+): send io.AddKeyEvent(ImGuiMod_XXX) ->                                      -> (here)
     *   deriving io.key_mods + io.KeyXXX from key array.
     * - Legacy backends:      set io.KeyXXX bools               -> (above) set key array from io.KeyXXX -> (here)
     *   deriving io.key_mods + io.KeyXXX from key array.
     * So with legacy backends the 4 values will do a unnecessary back-and-forth but it makes the code simpler and
     * future facing.
     */
    prev_key_mods :: io.key_mods
    io.key_mods = get_merged_mods_from_keys(g)
    io.key_ctrl = (io.key_mods & ImGuiMod_Ctrl) != 0
    io.key_shift = (io.key_mods & ImGuiMod_Shift) != 0
    io.key_alt = (io.key_mods & ImGuiMod_Alt) != 0
    io.key_super = (io.key_mods & ImGuiMod_Super) != 0
    if prev_key_mods != io.key_mods {
        g.last_key_mods_change_time = g.time
    }
    if prev_key_mods != io.key_mods && prev_key_mods == ImGuiMod_None {
        g.last_key_mods_change_from_none_time = g.time
    }

    // Clear gamepad data if disabled
    if (io.backend_flags & ImGuiBackendFlags_HasGamepad) == 0 {
        for n in 0..<ImGuiKey_NamedKey_COUNT {
            if is_gamepad_key(cast[ImGuiKey](cast[u32](n) + ImGuiKey_NamedKey_BEGIN)) {
                io.keys_data[n].down = false
                io.keys_data[n].analog_value = 0.0
            }
        }
    }

    // Update keys
    for n in 0..<ImGuiKey_NamedKey_COUNT {
        key :: cast[ImGuiKey](cast[u32](n) + ImGuiKey_NamedKey_BEGIN)
        key_data :: &io.keys_data[n]
        key_data.down_duration_prev = key_data.down_duration
        key_data.down_duration = if key_data.down {
            (if key_data.down_duration < 0.0 { cast[f32](0.0) } else { key_data.down_duration + io.delta_time })
        }
        else {
            -1.0
        }
        if key_data.down_duration == 0.0 {
            if is_keyboard_key(key) {
                g.last_keyboard_key_press_time = g.time
            }
            else if key == .ReservedForModCtrl
                || key == .ReservedForModShift
                || key == .ReservedForModAlt
                || key == .ReservedForModSuper {
                g.last_keyboard_key_press_time = g.time
            }
        }
    }

    // Update keys/input owner (named keys only): one entry per key
    for n in 0..<ImGuiKey_NamedKey_COUNT {
        key_data :: &io.keys_data[n]
        owner_data :: &g.keys_owner_data[n]
        owner_data.owner_curr = owner_data.owner_next
        /*
         * Important: ownership is released on the frame after a release. Ensure a 'MouseDown -> CloseWindow ->
         * MouseUp' chain doesn't lead to someone else seeing the MouseUp.
         */
        if !key_data.down {
            owner_data.owner_next = ImGuiKeyOwner_NoOwner
        }
        // Clear LockUntilRelease when key is not Down anymore
        owner_data.lock_until_release = owner_data.lock_until_release && key_data.down
        owner_data.lock_this_frame = owner_data.lock_until_release
    }

    // Update key routing (for e.g. shortcuts)
    update_key_routing_table(g, &g.keys_routing_table)
}

/** UpdateMouseInputs, called by new_frame: the mouse's delta, clicks, releases, double clicks and drags. */
update_mouse_inputs :: fn(g : ptr[mut ImGuiContext]) {
    io :: &g.io

    /*
     * Mouse Wheel swapping flag
     * As a standard behavior holding Shift while using Vertical Mouse Wheel triggers Horizontal scroll instead
     * - We avoid doing it on OSX as it the OS input layer handles this already.
     * - FIXME: However this means when running on OSX over Emscripten, Shift+WheelY will incur two swapping (1 in OS,
     *   1 here), canceling the feature.
     * - FIXME: When we can distinguish e.g. touchpad scroll events from mouse ones, we'll set this accordingly based
     *   on input source.
     */
    io.mouse_wheel_request_axis_swap = io.key_shift && !io.config_mac_osx_behaviors

    /*
     * Round mouse position to avoid spreading non-rounded position (e.g. UpdateWindowManualResize doesn't support them
     * well)
     */
    if is_mouse_pos_valid(g, &io.mouse_pos) {
        io.mouse_pos = im_floor_vec2(io.mouse_pos)
        g.mouse_last_valid_pos = io.mouse_pos
    }

    /*
     * If mouse just appeared or disappeared (usually denoted by -FLT_MAX components) we cancel out movement in
     * MouseDelta
     */
    if is_mouse_pos_valid(g, &io.mouse_pos) && is_mouse_pos_valid(g, &io.mouse_pos_prev) {
        io.mouse_delta = io.mouse_pos - io.mouse_pos_prev
    }
    else {
        io.mouse_delta = f32.[0.0, 0.0]
    }

    /*
     * Update stationary timer.
     * FIXME: May need to rework again to have some tolerance for occasional small movement, while being functional on
     * high-framerates.
     */
    // Slightly higher threshold for ImGuiMouseSource_TouchScreen/ImGuiMouseSource_Pen, may need rework.
    mouse_stationary_threshold :: if io.mouse_source == .Mouse { cast[f32](2.0) } else { cast[f32](3.0) }
    mouse_stationary :: im_length_sqr(io.mouse_delta) <= mouse_stationary_threshold * mouse_stationary_threshold
    g.mouse_stationary_timer = if mouse_stationary { g.mouse_stationary_timer + io.delta_time } else { 0.0 }
    // IMGUI_DEBUG_LOG("%.4f\n", g.MouseStationaryTimer);

    /*
     * If mouse moved we re-enable mouse hovering in case it was disabled by keyboard/gamepad. In theory should use a
     * >0.0f threshold but would need to reset in everywhere we set this to true.
     */
    if io.mouse_delta.x != 0.0 || io.mouse_delta.y != 0.0 {
        g.nav_highlight_item_under_nav = false
    }

    for i in 0..<io.mouse_down.count {
        io.mouse_clicked[i] = io.mouse_down[i] && io.mouse_down_duration[i] < 0.0
        // Will be filled below
        io.mouse_clicked_count[i] = 0
        io.mouse_released[i] = !io.mouse_down[i] && io.mouse_down_duration[i] >= 0.0
        if io.mouse_released[i] {
            io.mouse_released_time[i] = g.time
        }
        io.mouse_down_duration_prev[i] = io.mouse_down_duration[i]
        io.mouse_down_duration[i] = if io.mouse_down[i] {
            (if io.mouse_down_duration[i] < 0.0 { cast[f32](0.0) } else { io.mouse_down_duration[i] + io.delta_time })
        }
        else {
            -1.0
        }
        if io.mouse_clicked[i] {
            is_repeated_click := false
            if cast[f32](g.time - io.mouse_clicked_time[i]) < io.mouse_double_click_time {
                delta_from_click_pos :: if is_mouse_pos_valid(g, &io.mouse_pos) {
                    io.mouse_pos - io.mouse_clicked_pos[i]
                }
                else {
                    f32.[0.0, 0.0]
                }
                if im_length_sqr(delta_from_click_pos)
                    < io.mouse_double_click_max_dist * io.mouse_double_click_max_dist {
                    is_repeated_click = true
                }
            }
            if is_repeated_click {
                io.mouse_clicked_last_count[i] += 1
            }
            else {
                io.mouse_clicked_last_count[i] = 1
            }
            io.mouse_clicked_time[i] = g.time
            io.mouse_clicked_pos[i] = io.mouse_pos
            io.mouse_clicked_count[i] = io.mouse_clicked_last_count[i]
            io.mouse_drag_max_distance_abs[i] = f32.[0.0, 0.0]
            io.mouse_drag_max_distance_sqr[i] = 0.0
        }
        else if io.mouse_down[i] {
            /*
             * Maintain the maximum distance we reaching from the initial click position, which is used with dragging
             * threshold
             */
            delta_from_click_pos :: if is_mouse_pos_valid(g, &io.mouse_pos) {
                io.mouse_pos - io.mouse_clicked_pos[i]
            }
            else {
                f32.[0.0, 0.0]
            }
            io.mouse_drag_max_distance_sqr[i] = max(
                io.mouse_drag_max_distance_sqr[i],
                im_length_sqr(delta_from_click_pos)
            )
            io.mouse_drag_max_distance_abs[i].x = max(
                io.mouse_drag_max_distance_abs[i].x,
                if delta_from_click_pos.x < 0.0 { -delta_from_click_pos.x } else { delta_from_click_pos.x }
            )
            io.mouse_drag_max_distance_abs[i].y = max(
                io.mouse_drag_max_distance_abs[i].y,
                if delta_from_click_pos.y < 0.0 { -delta_from_click_pos.y } else { delta_from_click_pos.y }
            )
        }

        // We provide io.mouse_double_clicked[] as a legacy service
        io.mouse_double_clicked[i] = io.mouse_clicked_count[i] == 2

        /*
         * Clicking any mouse button reactivate mouse hovering which may have been deactivated by keyboard/gamepad
         * navigation
         */
        if io.mouse_clicked[i] {
            g.nav_highlight_item_under_nav = false
        }
    }
}

lock_wheeling_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]?, wheel_amount : f32) {
    if window != null {
        g.wheeling_window_release_timer = min(
            g.wheeling_window_release_timer + abs(wheel_amount) * WINDOWS_MOUSE_WHEEL_SCROLL_LOCK_TIMER,
            WINDOWS_MOUSE_WHEEL_SCROLL_LOCK_TIMER
        )
    }
    else {
        g.wheeling_window_release_timer = 0.0
    }
    if g.wheeling_window == window {
        return void
    }
    match window {
        case Some(it) => imgui_debug_log_io(g, "[io] LockWheelingWindow() \"%\"\n", string_of_bytes(it.name))
        case None => imgui_debug_log_io(g, "[io] LockWheelingWindow() \"%\"\n", "NULL")
    }
    g.wheeling_window = window
    g.wheeling_window_ref_mouse_pos = g.io.mouse_pos
    if window == null {
        g.wheeling_window_start_frame = -1
        g.wheeling_axis_avg = f32.[0.0, 0.0]
    }
}

find_best_wheeling_window :: fn(g : ptr[mut ImGuiContext], wheel : ImVec2) -> ptr[mut ImGuiWindow]? {
    // For each axis, find window in the hierarchy that may want to use scrolling
    windows : Optional[ptr[mut ImGuiWindow]][2]
    for axis in 0..<2 {
        if wheel[axis] != 0.0 {
            // Upstream's g.hovered_window is never NULL here: update_mouse_wheel's mouse_window is it
            current := g.hovered_window
            windows[axis] = current
            loop {
                window :: match current {
                    case Some(it) => it
                    case None => break
                }
                if (window.flags & ImGuiWindowFlags_ChildWindow) == 0 {
                    break
                }
                /*
                 * Bubble up into parent window if:
                 * - a child window doesn't allow any scrolling.
                 * - a child window has the ImGuiWindowFlags_NoScrollWithMouse flag.
                 * - a child window doesn't need scrolling because it is already at the edge for the direction we are
                 *   going in (FIXME-WIP)
                 */
                has_scrolling :: window.scroll_max[axis] != 0.0
                inputs_disabled :: (window.flags & ImGuiWindowFlags_NoScrollWithMouse) != 0
                    && (window.flags & ImGuiWindowFlags_NoMouseInputs) == 0
                /*
                 * const bool scrolling_past_limits = (wheel_v < 0.0f) ? (window->Scroll[axis] <= 0.0f) :
                 * (window->Scroll[axis] >= window->ScrollMax[axis]); && !scrolling_past_limits)
                 */
                if has_scrolling && !inputs_disabled {
                    // select this window
                    break
                }
                current = window.parent_window
                windows[axis] = current
            }
        }
    }
    if windows[0] == null && windows[1] == null {
        return null
    }

    // If there's only one window or only one axis then there's no ambiguity
    if windows[0] == windows[1] || windows[0] == null || windows[1] == null {
        return if windows[1] != null { windows[1] } else { windows[0] }
    }

    /*
     * If candidate are different windows we need to decide which one to prioritize
     * - First frame: only find a winner if one axis is zero.
     * - Subsequent frames: only find a winner when one is more than the other.
     */
    if g.wheeling_window_start_frame == -1 {
        g.wheeling_window_start_frame = g.frame_count
    }
    if (g.wheeling_window_start_frame == g.frame_count && wheel.x != 0.0 && wheel.y != 0.0)
        || g.wheeling_axis_avg.x == g.wheeling_axis_avg.y {
        g.wheeling_window_wheel_remainder = wheel
        return null
    }
    return if g.wheeling_axis_avg.x > g.wheeling_axis_avg.y { windows[0] } else { windows[1] }
}

// Called by new_frame()
update_mouse_wheel :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * Reset the locked window if we move the mouse or after the timer elapses.
     * FIXME: Ideally we could refactor to have one timer for "changing window w/ same axis" and a shorter timer for
     * "changing window or axis w/ other axis" (#3795)
     */
    if g.wheeling_window != null {
        g.wheeling_window_release_timer -= g.io.delta_time
        if is_mouse_pos_valid(g)
            && im_length_sqr(g.io.mouse_pos - g.wheeling_window_ref_mouse_pos)
                > g.io.mouse_drag_threshold * g.io.mouse_drag_threshold {
            g.wheeling_window_release_timer = 0.0
        }
        if g.wheeling_window_release_timer <= 0.0 {
            lock_wheeling_window(g, null, 0.0)
        }
    }

    mouse_window_or_none :: if g.wheeling_window != null { g.wheeling_window } else { g.hovered_window }
    mouse_window :: match mouse_window_or_none {
        case Some(it) => it
        case None => return void
    }
    if mouse_window.collapsed {
        return void
    }

    owner_id :: mouse_window.id
    wheel := f32.[
        if test_key_owner(g, .MouseWheelX, owner_id) { g.io.mouse_wheel_h } else { 0.0 },
        if test_key_owner(g, .MouseWheelY, owner_id) { g.io.mouse_wheel } else { 0.0 }
    ]
    // IMGUI_DEBUG_LOG("MouseWheel X:%.3f Y:%.3f\n", wheel_x, wheel_y);
    if g.wheeling_window != null {
        set_key_owner(g, .MouseWheelX, owner_id)
        set_key_owner(g, .MouseWheelY, owner_id)
    }

    /*
     * Zoom / Scale window
     * FIXME-OBSOLETE: This is an old feature, it still works but pretty much nobody is using it and may be best
     * redesigned.
     */
    if wheel.y != 0.0 && g.io.key_ctrl && g.io.font_allow_user_scaling {
        lock_wheeling_window(g, mouse_window, wheel.y)
        window :: mouse_window
        new_font_scale :: clamp(window.font_window_scale + g.io.mouse_wheel * 0.10, 0.50, 2.50)
        scale :: new_font_scale / window.font_window_scale
        window.font_window_scale = new_font_scale
        if is_window(window.root_window, window) {
            offset :: window.size * (1.0 - scale) * (g.io.mouse_pos - window.pos) / window.size
            set_window_pos_window(g, window, window.pos + offset, ImGuiCond.None)
            // FIXME: Legacy-ish code, call set_window_size()?
            window.size = im_trunc_vec2(window.size * scale)
            window.size_full = im_trunc_vec2(window.size_full * scale)
            mark_ini_settings_dirty(g, window)
        }
        return void
    }
    if g.io.key_ctrl {
        return void
    }

    /*
     * Mouse wheel scrolling
     * Read about io.mouse_wheel_request_axis_swap and its issue on Mac+Emscripten in update_mouse_inputs()
     */
    if g.io.mouse_wheel_request_axis_swap {
        wheel = f32.[wheel.y, 0.0]
    }

    /*
     * Maintain a rough average of moving magnitude on both axes
     * FIXME: should by based on wall clock time rather than frame-counter
     */
    g.wheeling_axis_avg.x = im_exponential_moving_average(g.wheeling_axis_avg.x, abs(wheel.x), 30)
    g.wheeling_axis_avg.y = im_exponential_moving_average(g.wheeling_axis_avg.y, abs(wheel.y), 30)

    /*
     * In the rare situation where find_best_wheeling_window() had to defer first frame of wheeling due to ambiguous
     * main axis, reinject it now.
     */
    wheel += g.wheeling_window_wheel_remainder
    g.wheeling_window_wheel_remainder = f32.[0.0, 0.0]
    if wheel.x == 0.0 && wheel.y == 0.0 {
        return void
    }

    /*
     * Mouse wheel scrolling: find target and apply
     * - don't renew lock if axis doesn't apply on the window.
     * - select a main axis when both axes are being moved.
     */
    target :: if g.wheeling_window != null { g.wheeling_window } else { find_best_wheeling_window(g, wheel) }
    match target {
        case Some(window) => {
            if (window.flags & ImGuiWindowFlags_NoScrollWithMouse) == 0
                && (window.flags & ImGuiWindowFlags_NoMouseInputs) == 0 {
                do_scroll := bool.[
                    wheel.x != 0.0 && window.scroll_max.x != 0.0,
                    wheel.y != 0.0 && window.scroll_max.y != 0.0
                ]
                if do_scroll[0] && do_scroll[1] {
                    do_scroll[if g.wheeling_axis_avg.x > g.wheeling_axis_avg.y { 1 } else { 0 }] = false
                }
                if do_scroll[0] {
                    lock_wheeling_window(g, window, wheel.x)
                    max_step :: rect_get_width(&window.inner_rect) * 0.67
                    scroll_step :: im_trunc(min(2 * window.font_ref_size, max_step))
                    set_scroll_x_window(window, window.scroll.x - wheel.x * scroll_step)
                    g.wheeling_window_scrolled_frame = g.frame_count
                }
                if do_scroll[1] {
                    lock_wheeling_window(g, window, wheel.y)
                    max_step :: rect_get_height(&window.inner_rect) * 0.67
                    scroll_step :: im_trunc(min(5 * window.font_ref_size, max_step))
                    set_scroll_y_window(window, window.scroll.y - wheel.y * scroll_step)
                    g.wheeling_window_scrolled_frame = g.frame_count
                }
            }
        }
        case None => {}
    }
}

set_next_frame_want_capture_keyboard :: fn(g : ptr[mut ImGuiContext], want_capture_keyboard : bool) {
    g.want_capture_keyboard_next_frame = if want_capture_keyboard { 1 } else { 0 }
}

set_next_frame_want_capture_mouse :: fn(g : ptr[mut ImGuiContext], want_capture_mouse : bool) {
    g.want_capture_mouse_next_frame = if want_capture_mouse { 1 } else { 0 }
}

get_input_source_name :: fn(source : ImGuiInputSource) -> string {
    input_source_names :: string.["None", "Mouse", "Keyboard", "Gamepad"]
    // Hemera: a constant array's count isn't constant to #assert
    assert(input_source_names.count == ImGuiInputSource_COUNT, "ImGui: a name for each ImGuiInputSource")
    index :: cast[usize](source)
    if index >= input_source_names.count {
        return "Unknown"
    }
    return input_source_names[index]
}

get_mouse_source_name :: fn(source : ImGuiMouseSource) -> string {
    mouse_source_names :: string.["Mouse", "TouchScreen", "Pen"]
    // Hemera: a constant array's count isn't constant to #assert
    assert(mouse_source_names.count == ImGuiMouseSource_COUNT, "ImGui: a name for each ImGuiMouseSource")
    index :: cast[usize](source)
    if index >= mouse_source_names.count {
        return "Unknown"
    }
    return mouse_source_names[index]
}

debug_print_input_event :: fn(g : ptr[mut ImGuiContext], prefix : string, e : ptr[ImGuiInputEvent]) {
    if e.type_ == .MousePos {
        if e.mouse_pos.pos_x == -FLT_MAX && e.mouse_pos.pos_y == -FLT_MAX {
            imgui_debug_log_io(g, "[io] %: MousePos (-FLT_MAX, -FLT_MAX)\n", prefix)
        }
        else {
            imgui_debug_log_io(
                g,
                "[io] %: MousePos (%{.1}, %{.1}) (%)\n",
                prefix,
                e.mouse_pos.pos_x,
                e.mouse_pos.pos_y,
                get_mouse_source_name(e.mouse_pos.mouse_source)
            )
        }
        return void
    }
    if e.type_ == .MouseButton {
        imgui_debug_log_io(
            g,
            "[io] %: MouseButton % % (%)\n",
            prefix,
            e.mouse_button.button,
            if e.mouse_button.down { "Down" } else { "Up" },
            get_mouse_source_name(e.mouse_button.mouse_source)
        )
        return void
    }
    if e.type_ == .MouseWheel {
        imgui_debug_log_io(
            g,
            "[io] %: MouseWheel (%{.3}, %{.3}) (%)\n",
            prefix,
            e.mouse_wheel.wheel_x,
            e.mouse_wheel.wheel_y,
            get_mouse_source_name(e.mouse_wheel.mouse_source)
        )
        return void
    }
    if e.type_ == .MouseViewport {
        imgui_debug_log_io(g, "[io] %: MouseViewport (0x%{08X})\n", prefix, e.mouse_viewport.hovered_viewport_id)
        return void
    }
    if e.type_ == .Key {
        imgui_debug_log_io(
            g,
            "[io] %: Key \"%\" %\n",
            prefix,
            get_key_name(e.key.key),
            if e.key.down { "Down" } else { "Up" }
        )
        return void
    }
    if e.type_ == .Text {
        buf : u8[5]
        length :: im_text_char_to_utf8(&buf, e.text.char)
        // Bounds: a character's UTF-8 is at most 4 bytes
        count :: if length >= 0 && length < 5 { cast[usize](length) } else { 0 }
        imgui_debug_log_io(g, "[io] %: Text: '%' (U+%{08X})\n", prefix, string_of(&buf[0], count), e.text.char)
        return void
    }
    if e.type_ == .Focus {
        imgui_debug_log_io(g, "[io] %: AppFocused %\n", prefix, if e.app_focused.focused { 1 } else { 0 })
        return void
    }
}

/*
 * Process input queue
 * We always call this with the value of 'bool g.io.config_input_trickle_event_queue'.
 * - trickle_fast_inputs = false : process all events, turn into flattened input state (e.g. successive down/up/down/up
 *   will be lost)
 * - trickle_fast_inputs = true  : process as many events as possible (successive down/up/down/up will be trickled over
 *   several frames so nothing is lost) (new feature in 1.87)
 */
update_input_events :: fn(g : ptr[mut ImGuiContext], trickle_fast_inputs : bool) {
    io :: &g.io

    /*
     * Only trickle chars<>key when working with input_text()
     * FIXME: input_text() could parse event trail?
     * FIXME: Could specialize chars<>keys trickling rules for control keys (those not typically associated to
     * characters)
     */
    trickle_interleaved_nonchar_keys_and_text :: trickle_fast_inputs && g.want_text_input_next_frame == 1

    mouse_moved := false
    mouse_wheeled := false
    key_changed := false
    key_changed_nonchar := false
    text_inputted := false
    mouse_button_changed : i32 = 0x00
    key_changed_mask : ImBitArray[ImGuiKey_NamedKey_COUNT, 0]

    event_n : usize = 0
    loop {
        if event_n >= g.input_events_queue.count {
            break
        }
        e :: &g.input_events_queue[event_n]
        if e.type_ == .MousePos {
            if g.io.want_set_mouse_pos {
                event_n += 1
                continue
            }
            // Trickling Rule: Stop processing queued events if we already handled a mouse button change
            event_pos :: f32.[e.mouse_pos.pos_x, e.mouse_pos.pos_y]
            if trickle_fast_inputs && (mouse_button_changed != 0 || mouse_wheeled || key_changed || text_inputted) {
                break
            }
            io.mouse_pos = event_pos
            io.mouse_source = e.mouse_pos.mouse_source
            mouse_moved = true
        }
        else if e.type_ == .MouseButton {
            // Trickling Rule: Stop processing queued events if we got multiple action on the same button
            button :: e.mouse_button.button
            assert(button >= 0 && button < ImGuiMouseButton_COUNT, "ImGui: a mouse button past ImGuiMouseButton_COUNT")
            if trickle_fast_inputs && ((mouse_button_changed & (1 << cast[u32](button))) != 0 || mouse_wheeled) {
                break
            }
            // #2702: TouchScreen have no initial hover.
            if trickle_fast_inputs && e.mouse_button.mouse_source == .TouchScreen && mouse_moved {
                break
            }
            io.mouse_down[button] = e.mouse_button.down
            io.mouse_source = e.mouse_button.mouse_source
            mouse_button_changed |= 1 << cast[u32](button)
        }
        else if e.type_ == .MouseWheel {
            // Trickling Rule: Stop processing queued events if we got multiple action on the event
            if trickle_fast_inputs && (mouse_moved || mouse_button_changed != 0) {
                break
            }
            io.mouse_wheel_h += e.mouse_wheel.wheel_x
            io.mouse_wheel += e.mouse_wheel.wheel_y
            io.mouse_source = e.mouse_wheel.mouse_source
            mouse_wheeled = true
        }
        else if e.type_ == .MouseViewport {
            io.mouse_hovered_viewport = e.mouse_viewport.hovered_viewport_id
        }
        else if e.type_ == .Key {
            // Trickling Rule: Stop processing queued events if we got multiple action on the same button
            if (io.config_flags & ImGuiConfigFlags_NoKeyboard) != 0 {
                event_n += 1
                continue
            }
            key :: e.key.key
            assert(key != .None, "ImGui: a key event without a key")
            key_data :: get_key_data(g, key)
            // Upstream subtracts the pointers: key_data's index in io.keys_data, as get_key_data works it out
            named :: if (cast[u32](key) & cast[u32](ImGuiMod_Mask_)) != 0 {
                convert_single_mod_flag_to_key(key)
            }
            else {
                key
            }
            key_data_index :: cast[i32](cast[u32](named) - ImGuiKey_NamedKey_BEGIN)
            if trickle_fast_inputs
                && key_data.down != e.key.down
                && (bit_array_test_bit(&key_changed_mask, key_data_index) || mouse_button_changed != 0) {
                break
            }

            key_is_potentially_for_char_input :: is_key_chord_potentially_char_input(
                g,
                get_merged_mods_from_keys(g) | cast[ImGuiKeyChord](key)
            )
            if trickle_interleaved_nonchar_keys_and_text && (text_inputted && !key_is_potentially_for_char_input) {
                break
            }

            /*
             * Analog change only do not trigger this, so it won't block e.g. further mouse pos events testing
             * key_changed.
             */
            if key_data.down != e.key.down {
                key_changed = true
                bit_array_set_bit(&key_changed_mask, key_data_index)
                if trickle_interleaved_nonchar_keys_and_text && !key_is_potentially_for_char_input {
                    key_changed_nonchar = true
                }
            }

            key_data.down = e.key.down
            key_data.analog_value = e.key.analog_value
        }
        else if e.type_ == .Text {
            if (io.config_flags & ImGuiConfigFlags_NoKeyboard) != 0 {
                event_n += 1
                continue
            }
            // Trickling Rule: Stop processing queued events if keys/mouse have been interacted with
            if trickle_fast_inputs && (mouse_button_changed != 0 || mouse_moved || mouse_wheeled) {
                break
            }
            if trickle_interleaved_nonchar_keys_and_text && key_changed_nonchar {
                break
            }
            c :: e.text.char
            array_add(
                input_queue_characters_of(io),
                if c <= IM_UNICODE_CODEPOINT_MAX { c } else { IM_UNICODE_CODEPOINT_INVALID }
            )
            if trickle_interleaved_nonchar_keys_and_text {
                text_inputted = true
            }
        }
        else if e.type_ == .Focus {
            /*
             * We intentionally overwrite this and process in new_frame(), in order to give a chance
             * to multi-viewports backends to queue AddFocusEvent(false) + AddFocusEvent(true) in same frame.
             */
            focus_lost :: !e.app_focused.focused
            io.app_focus_lost = focus_lost
        }
        else {
            assert(false, "Unknown event!")
        }
        event_n += 1
    }

    /*
     * Record trail (for domain-specific applications wanting to access a precise trail)
     * if (event_n != 0) IMGUI_DEBUG_LOG_IO("Processed: %d / Remaining: %d\n", event_n, g.InputEventsQueue.Size -
     * event_n);
     */
    for n in 0..<event_n {
        // Bounds: event_n is at most the queue's count, where the loop above stopped
        if n < g.input_events_queue.count {
            array_add(&g.input_events_trail, g.input_events_queue[n])
        }
    }

    // [DEBUG]
    if event_n != 0 && (g.debug_log_flags & ImGuiDebugLogFlags_EventIO) != 0 {
        for n in 0..<g.input_events_queue.count {
            debug_print_input_event(g, if n < event_n { "Processed" } else { "Remaining" }, &g.input_events_queue[n])
        }
    }

    /*
     * Remaining events will be processed on the next frame
     * FIXME-MULTITHREADING: io.AddKeyEvent() etc. calls are mostly thread-safe apart from the fact they push to this
     * queue which may be resized here. Could potentially rework this to narrow down the section needing a mutex?
     * (#5772)
     */
    if event_n == g.input_events_queue.count {
        array_reset(&g.input_events_queue)
    }
    else {
        array_remove_range(&g.input_events_queue, 0, event_n)
    }

    /*
     * Clear buttons state when focus is lost
     * - this is useful so e.g. releasing Alt after focus loss on Alt-Tab doesn't trigger the Alt menu toggle.
     * - we clear in end_frame() and not now in order allow application/user code polling this flag
     *   (e.g. custom backend may want to clear additional data, custom widgets may want to react with a "canceling"
     *   event).
     */
    if g.io.app_focus_lost {
        io_clear_input_keys(&g.io)
        io_clear_input_mouse(&g.io)
    }
}

get_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> ImGuiID {
    if !is_named_key_or_mod(key) {
        return ImGuiKeyOwner_NoOwner
    }

    owner_data :: get_key_owner_data(g, key)
    owner_id :: owner_data.owner_curr

    if g.active_id_using_all_keyboard_keys && owner_id != g.active_id && owner_id != ImGuiKeyOwner_Any {
        if cast[u32](key) >= ImGuiKey_Keyboard_BEGIN && cast[u32](key) < cast[u32](ImGuiKey_Keyboard_END) {
            return ImGuiKeyOwner_NoOwner
        }
    }

    return owner_id
}

/*
 * TestKeyOwner(..., ID)   : (owner == None || owner == ID)
 * TestKeyOwner(..., None) : (owner == None)
 * TestKeyOwner(..., Any)  : no owner test
 * All paths are also testing for key not being locked, for the rare cases that key have been locked with using
 * ImGuiInputFlags_LockXXX flags.
 */
test_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, owner_id : ImGuiID) -> bool {
    if !is_named_key_or_mod(key) {
        return true
    }

    if g.active_id_using_all_keyboard_keys && owner_id != g.active_id && owner_id != ImGuiKeyOwner_Any {
        if cast[u32](key) >= ImGuiKey_Keyboard_BEGIN && cast[u32](key) < cast[u32](ImGuiKey_Keyboard_END) {
            return false
        }
    }

    owner_data :: get_key_owner_data(g, key)
    if owner_id == ImGuiKeyOwner_Any {
        return owner_data.lock_this_frame == false
    }

    /*
     * Note: set_key_owner() sets OwnerCurr. It is not strictly required for most mouse routing overlap (because of
     * ActiveId/HoveredId are acting as filter before this has a chance to filter), but sane as soon as user tries to
     * look into things. Setting OwnerCurr in set_key_owner() is more consistent than testing OwnerNext here: would be
     * inconsistent with getter and other functions.
     */
    if owner_data.owner_curr != owner_id {
        if owner_data.lock_this_frame {
            return false
        }
        if owner_data.owner_curr != ImGuiKeyOwner_NoOwner {
            return false
        }
    }

    return true
}

/*
 * _LockXXX flags are useful to lock keys away from code which is not input-owner aware.
 * When using _LockXXX flags, you can use ImGuiKeyOwner_Any to lock keys from everyone.
 * - SetKeyOwner(..., None)              : clears owner
 * - SetKeyOwner(..., Any, !Lock)        : illegal (assert)
 * - SetKeyOwner(..., Any or None, Lock) : set lock
 * Ownership is automatically released on the frame after a release, see code in update_keyboard_inputs().
 */
set_key_owner :: fn(
    g : ptr[mut ImGuiContext],
    key : ImGuiKey,
    owner_id : ImGuiID,
    flags : ImGuiInputFlags = ImGuiInputFlags_None
) {
    // Can only use _Any with _LockXXX flags (to eat a key away without an ID to retrieve it)
    assert(
        is_named_key_or_mod(key)
            && (owner_id != ImGuiKeyOwner_Any
                || (flags & (ImGuiInputFlags_LockThisFrame | ImGuiInputFlags_LockUntilRelease)) != 0),
        "ImGui: set_key_owner of a key that isn't named, or to Any without a lock"
    )
    // Passing flags not supported by this function!
    assert((flags & ~ImGuiInputFlags_SupportedBySetKeyOwner) == 0, "ImGui: flags set_key_owner doesn't take")
    // IMGUI_DEBUG_LOG("SetKeyOwner(%s, owner_id=0x%08X, flags=%08X)\n", GetKeyName(key), owner_id, flags);

    owner_data :: get_key_owner_data(g, key)
    owner_data.owner_curr = owner_id
    owner_data.owner_next = owner_id

    /*
     * We cannot lock by default as it would likely break lots of legacy code.
     * In the case of using LockUntilRelease while key is not down we still lock during the frame (no key_data->Down
     * test)
     */
    owner_data.lock_until_release = (flags & ImGuiInputFlags_LockUntilRelease) != 0
    owner_data.lock_this_frame = (flags & ImGuiInputFlags_LockThisFrame) != 0 || owner_data.lock_until_release
}

// Rarely used helper
set_key_owners_for_key_chord :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    owner_id : ImGuiID,
    flags : ImGuiInputFlags = ImGuiInputFlags_None
) {
    if (key_chord & ImGuiMod_Ctrl) != 0 {
        set_key_owner(g, cast[ImGuiKey](ImGuiMod_Ctrl), owner_id, flags)
    }
    if (key_chord & ImGuiMod_Shift) != 0 {
        set_key_owner(g, cast[ImGuiKey](ImGuiMod_Shift), owner_id, flags)
    }
    if (key_chord & ImGuiMod_Alt) != 0 {
        set_key_owner(g, cast[ImGuiKey](ImGuiMod_Alt), owner_id, flags)
    }
    if (key_chord & ImGuiMod_Super) != 0 {
        set_key_owner(g, cast[ImGuiKey](ImGuiMod_Super), owner_id, flags)
    }
    if (key_chord & ~ImGuiMod_Mask_) != 0 {
        set_key_owner(g, cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_), owner_id, flags)
    }
}

/*
 * This is more or less equivalent to a fancier version of:
 * if (IsItemHovered() || IsItemActive())
 * SetKeyOwner(key, GetItemID());
 * Extensive uses of that (e.g. many calls for a single item) may want to manually perform the tests once and then call
 * set_key_owner() multiple times. More advanced usage scenarios may want to call set_key_owner() manually based on
 * different condition. Worth noting is that only one item can be hovered and only one item can be active, therefore
 * this usage pattern doesn't need to bother with routing and priority.
 */
set_item_key_owner_input_flags :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey, flags_in : ImGuiInputFlags) -> bool {
    id :: g.last_item_data.id
    if id == 0 || (g.hovered_id != id && g.active_id != id) {
        return false
    }
    flags := flags_in
    if (flags & ImGuiInputFlags_CondMask_) == 0 {
        flags |= ImGuiInputFlags_CondDefault_
    }
    if (g.hovered_id == id && (flags & ImGuiInputFlags_CondHovered) != 0)
        || (g.active_id == id && (flags & ImGuiInputFlags_CondActive) != 0) {
        // Passing flags not supported by this function!
        assert(
            (flags & ~ImGuiInputFlags_SupportedBySetItemKeyOwner) == 0,
            "ImGui: flags set_item_key_owner doesn't take"
        )
        if !test_key_owner(g, key, id) {
            return false
        }
        set_key_owner(g, key, id, flags & ~ImGuiInputFlags_CondMask_)
        return true
    }
    return false
}

/** SetItemKeyOwner: the last item owns a key while it's hovered or active; whether it does. */
set_item_key_owner :: fn(g : ptr[mut ImGuiContext], key : ImGuiKey) -> bool {
    return set_item_key_owner_input_flags(g, key, ImGuiInputFlags_None)
}

// This is the only public API until we expose owner_id versions of the API as replacements.
is_key_chord_pressed :: fn(g : ptr[mut ImGuiContext], key_chord : ImGuiKeyChord) -> bool {
    return is_key_chord_pressed_input_flags(g, key_chord, ImGuiInputFlags_None, ImGuiKeyOwner_Any)
}

// This is equivalent to comparing KeyMods + doing a is_key_pressed()
is_key_chord_pressed_input_flags :: fn(
    g : ptr[mut ImGuiContext],
    key_chord_in : ImGuiKeyChord,
    flags : ImGuiInputFlags,
    owner_id : ImGuiID = ImGuiKeyOwner_Any
) -> bool {
    key_chord :: fixup_key_chord(key_chord_in)
    mods :: key_chord & ImGuiMod_Mask_
    if g.io.key_mods != mods {
        return false
    }

    // Special storage location for mods
    key := cast[ImGuiKey](key_chord & ~ImGuiMod_Mask_)
    if key == .None {
        key = convert_single_mod_flag_to_key(cast[ImGuiKey](mods))
    }
    if !is_key_pressed_input_flags(g, key, flags & ImGuiInputFlags_RepeatMask_, owner_id) {
        return false
    }
    return true
}

set_next_item_shortcut :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    flags : ImGuiInputFlags = ImGuiInputFlags_None
) {
    g.next_item_data.has_flags |= ImGuiNextItemDataFlags_HasShortcut
    g.next_item_data.shortcut = key_chord
    g.next_item_data.shortcut_flags = flags
}

// Called from within item_add: at this point we can read from NextItemData and write to LastItemData
item_handle_shortcut :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    flags :: g.next_item_data.shortcut_flags
    // Passing flags not supported by set_next_item_shortcut()!
    assert(
        (flags & ~ImGuiInputFlags_SupportedBySetNextItemShortcut) == 0,
        "ImGui: flags set_next_item_shortcut doesn't take"
    )

    if (g.last_item_data.item_flags & ImGuiItemFlags_Disabled) != 0 {
        return void
    }
    if (flags & ImGuiInputFlags_Tooltip) != 0 {
        g.last_item_data.status_flags |= ImGuiItemStatusFlags_HasShortcut
        g.last_item_data.shortcut = g.next_item_data.shortcut
    }
    if !shortcut_id(g, g.next_item_data.shortcut, flags & ImGuiInputFlags_SupportedByShortcut, id)
        || g.nav_activate_id != 0 {
        return void
    }

    /*
     * FIXME: Generalize Activation queue?
     * Will effectively disable clipping.
     */
    g.nav_activate_id = id
    g.nav_activate_flags = ImGuiActivateFlags_PreferInput | ImGuiActivateFlags_FromShortcut
    // if (g.ActiveId == 0 || g.ActiveId == id)
    g.nav_activate_down_id = id
    g.nav_activate_pressed_id = id
    // Until KEYBOARD/GAMEPAD NAVIGATION is ported
    if IMGUI_NAVIGATION_PORTED {
        nav_highlight_activated(g, id)
    }
}

/** Shortcut: whether a key chord was pressed this frame, routed to the current focus scope (by default). */
shortcut :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    flags : ImGuiInputFlags = ImGuiInputFlags_None
) -> bool {
    return shortcut_id(g, key_chord, flags, ImGuiKeyOwner_Any)
}

shortcut_id :: fn(
    g : ptr[mut ImGuiContext],
    key_chord : ImGuiKeyChord,
    flags_in : ImGuiInputFlags,
    owner_id_in : ImGuiID
) -> bool {
    /*
     * IMGUI_DEBUG_LOG("Shortcut(%s, flags=%X, owner_id=0x%08X)\n", GetKeyChordName(key_chord, g.TempBuffer.Data,
     * g.TempBuffer.Size), flags, owner_id);
     */

    /*
     * When using (owner_id == 0/Any): set_shortcut_routing() will use CurrentFocusScopeId and filter with this, so
     * is_key_pressed() is fine with he 0/Any.
     */
    flags := flags_in
    if (flags & ImGuiInputFlags_RouteTypeMask_) == 0 {
        flags |= ImGuiInputFlags_RouteFocused
    }

    /*
     * Using 'owner_id == ImGuiKeyOwner_Any/0': auto-assign an owner based on current focus scope (each window has its
     * focus scope by default) Effectively makes shortcut() always input-owner aware.
     */
    owner_id := owner_id_in
    if owner_id == ImGuiKeyOwner_Any || owner_id == ImGuiKeyOwner_NoOwner {
        owner_id = get_routing_id_from_owner_id(g, owner_id)
    }

    if (g.current_item_flags & ImGuiItemFlags_Disabled) != 0 {
        return false
    }

    // Submit route
    if !set_shortcut_routing(g, key_chord, flags, owner_id) {
        return false
    }

    /*
     * Default repeat behavior for shortcut()
     * So e.g. pressing Ctrl+W and releasing Ctrl while holding W will not trigger the W shortcut.
     */
    if (flags & ImGuiInputFlags_Repeat) != 0 && (flags & ImGuiInputFlags_RepeatUntilMask_) == 0 {
        flags |= ImGuiInputFlags_RepeatUntilKeyModsChange
    }

    if !is_key_chord_pressed_input_flags(g, key_chord, flags, owner_id) {
        return false
    }

    // Claim mods during the press
    set_key_owners_for_key_chord(g, key_chord & ImGuiMod_Mask_, owner_id)

    // Passing flags not supported by this function!
    assert((flags & ~ImGuiInputFlags_SupportedByShortcut) == 0, "ImGui: flags shortcut doesn't take")
    return true
}
