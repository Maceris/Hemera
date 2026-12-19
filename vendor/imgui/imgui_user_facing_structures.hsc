package imgui

import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section USER FACING STRUCTURES (ImGuiStyle, ImGuiIO, ImGuiPlatformIO)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_USER_FACING_STRUCTURES_PORTED :: true

// [SECTION] USER FACING STRUCTURES (ImGuiStyle, ImGuiIO, ImGuiPlatformIO)

/*
 * Scale all spacing/padding/thickness values. Do not scale fonts.
 * Consider not calling this if your initial scale factor if <1.0.
 * Important: This operation is lossy because we round all sizes to integer. If you need to change your scale multiples,
 * call this over a freshly initialized ImGuiStyle structure rather than scaling multiple times.
 */
/**
 * Scale all spacing/padding/thickness values. Do not scale fonts. See comments in definition. Consider not calling this
 * if your initial scale factor if <1.0.
 */
style_scale_all_sizes :: fn(style : ptr[mut ImGuiStyle], scale_factor : f32) {
    style.main_scale *= scale_factor
    style.window_padding = im_trunc_vec2(style.window_padding * scale_factor)
    style.window_rounding = im_trunc(style.window_rounding * scale_factor)
    style.window_border_size = im_trunc(style.window_border_size * scale_factor)
    style.window_min_size = im_trunc_vec2(style.window_min_size * scale_factor)
    style.window_border_hover_padding = im_trunc(style.window_border_hover_padding * scale_factor)
    style.child_rounding = im_trunc(style.child_rounding * scale_factor)
    style.child_border_size = im_trunc(style.child_border_size * scale_factor)
    style.popup_rounding = im_trunc(style.popup_rounding * scale_factor)
    style.popup_border_size = im_trunc(style.popup_border_size * scale_factor)
    style.frame_padding = im_trunc_vec2(style.frame_padding * scale_factor)
    style.frame_border_size = im_trunc(style.frame_border_size * scale_factor)
    style.frame_rounding = im_trunc(style.frame_rounding * scale_factor)
    style.item_spacing = im_trunc_vec2(style.item_spacing * scale_factor)
    style.item_inner_spacing = im_trunc_vec2(style.item_inner_spacing * scale_factor)
    style.cell_padding = im_trunc_vec2(style.cell_padding * scale_factor)
    style.touch_extra_padding = im_trunc_vec2(style.touch_extra_padding * scale_factor)
    style.indent_spacing = im_trunc(style.indent_spacing * scale_factor)
    style.columns_min_spacing = im_trunc(style.columns_min_spacing * scale_factor)
    style.scrollbar_size = im_trunc(style.scrollbar_size * scale_factor)
    style.scrollbar_rounding = im_trunc(style.scrollbar_rounding * scale_factor)
    style.scrollbar_padding = im_trunc(style.scrollbar_padding * scale_factor)
    style.grab_min_size = im_trunc(style.grab_min_size * scale_factor)
    style.grab_rounding = im_trunc(style.grab_rounding * scale_factor)
    style.log_slider_deadzone = im_trunc(style.log_slider_deadzone * scale_factor)
    style.image_rounding = im_trunc(style.image_rounding * scale_factor)
    style.image_border_size = im_trunc(style.image_border_size * scale_factor)
    style.tab_rounding = im_trunc(style.tab_rounding * scale_factor)
    style.tab_border_size = im_trunc(style.tab_border_size * scale_factor)
    style.tab_min_width_base = im_trunc(style.tab_min_width_base * scale_factor)
    style.tab_min_width_shrink = im_trunc(style.tab_min_width_shrink * scale_factor)
    style.tab_close_button_min_width_selected = if style.tab_close_button_min_width_selected > 0
        && style.tab_close_button_min_width_selected != FLT_MAX {
        im_trunc(style.tab_close_button_min_width_selected * scale_factor)
    }
    else {
        style.tab_close_button_min_width_selected
    }
    style.tab_close_button_min_width_unselected = if style.tab_close_button_min_width_unselected > 0
        && style.tab_close_button_min_width_unselected != FLT_MAX {
        im_trunc(style.tab_close_button_min_width_unselected * scale_factor)
    }
    else {
        style.tab_close_button_min_width_unselected
    }
    style.tab_bar_border_size = im_trunc(style.tab_bar_border_size * scale_factor)
    style.tab_bar_overline_size = im_trunc(style.tab_bar_overline_size * scale_factor)
    style.tree_lines_size = im_trunc(style.tree_lines_size * scale_factor)
    style.tree_lines_rounding = im_trunc(style.tree_lines_rounding * scale_factor)
    style.menu_item_rounding = im_trunc(style.menu_item_rounding * scale_factor)
    style.selectable_rounding = im_trunc(style.selectable_rounding * scale_factor)
    style.drag_drop_target_rounding = im_trunc(style.drag_drop_target_rounding * scale_factor)
    style.drag_drop_target_border_size = im_trunc(style.drag_drop_target_border_size * scale_factor)
    style.drag_drop_target_padding = im_trunc(style.drag_drop_target_padding * scale_factor)
    style.color_marker_size = im_trunc(style.color_marker_size * scale_factor)
    style.input_text_cursor_size = im_trunc(style.input_text_cursor_size * scale_factor)
    style.separator_size = im_trunc(style.separator_size * scale_factor)
    style.separator_text_border_size = im_trunc(style.separator_text_border_size * scale_factor)
    style.separator_text_padding = im_trunc_vec2(style.separator_text_padding * scale_factor)
    style.docking_separator_size = im_trunc(style.docking_separator_size * scale_factor)
    style.display_window_padding = im_trunc_vec2(style.display_window_padding * scale_factor)
    style.display_safe_area_padding = im_trunc_vec2(style.display_safe_area_padding * scale_factor)
    style.mouse_cursor_scale = im_trunc(style.mouse_cursor_scale * scale_factor)
}

/*
 * Pass in translated ASCII characters for text input.
 * - with glfw you can get those from the callback set in glfwSetCharCallback()
 * - on Windows you can get those using ToAscii+keyboard state, or via the WM_CHAR message
 * FIXME: Should in theory be called "AddCharacterEvent()" to be consistent with new API
 */
/** Queue a new character input */
io_add_input_character :: fn(io : ptr[mut ImGuiIO], c : u32) {
    g :: io.ctx
    if c == 0 || !io.app_accepting_events {
        return void
    }

    e := ImGuiInputEvent.{type_ = .Text, source = .Keyboard, event_id = g.input_events_next_event_id}
    g.input_events_next_event_id += 1
    e.text.char = c
    array_add(&g.input_events_queue, e)
}

/*
 * UTF16 strings use surrogate pairs to encode codepoints >= 0x10000, so
 * we should save the high surrogate.
 */
/** Queue a new character input from a UTF-16 character, it can be a surrogate */
io_add_input_character_utf16 :: fn(io : ptr[mut ImGuiIO], c : u16) {
    if (c == 0 && io.input_queue_surrogate == 0) || !io.app_accepting_events {
        return void
    }

    // High surrogate, must save
    if (c & 0xFC00) == 0xD800 {
        if io.input_queue_surrogate != 0 {
            io_add_input_character(io, IM_UNICODE_CODEPOINT_INVALID)
        }
        io.input_queue_surrogate = c
        return void
    }

    cp := cast[u32](c)
    if io.input_queue_surrogate != 0 {
        // Invalid low surrogate
        if (c & 0xFC00) != 0xDC00 {
            io_add_input_character(io, IM_UNICODE_CODEPOINT_INVALID)
        }
        else {
            cp = ((cast[u32](io.input_queue_surrogate) - 0xD800) << 10) + (cast[u32](c) - 0xDC00) + 0x10000
        }

        io.input_queue_surrogate = 0
    }
    io_add_input_character(io, cp)
}

/** Queue a new characters input from a UTF-8 string */
io_add_input_characters_utf8 :: fn(io : ptr[mut ImGuiIO], str : string) {
    if !io.app_accepting_events {
        return void
    }
    bytes :: string_bytes(str)
    at : usize = 0
    // Upstream's string ends at its terminator, so a zero byte ends it here too
    loop {
        if at >= str.count || at >= bytes.count || bytes[at] == 0 {
            break
        }
        c : u32 = 0
        at += cast[usize](im_text_char_from_utf8(&c, str[at..<str.count]))
        io_add_input_character(io, c)
    }
}

// Clear all incoming events.
/** Clear all incoming events. */
io_clear_events_queue :: fn(io : ptr[mut ImGuiIO]) {
    g :: io.ctx
    array_reset(&g.input_events_queue)
}

// Clear current keyboard/gamepad state + current frame text input buffer. Equivalent to releasing all keys/buttons.
/** Clear current keyboard/gamepad state + current frame text input buffer. Equivalent to releasing all keys/buttons. */
io_clear_input_keys :: fn(io : ptr[mut ImGuiIO]) {
    for n in 0..<ImGuiKey_NamedKey_COUNT {
        if is_mouse_key(cast[ImGuiKey](cast[u32](n) + ImGuiKey_NamedKey_BEGIN)) {
            continue
        }
        io.keys_data[n].down = false
        io.keys_data[n].down_duration = -1.0
        io.keys_data[n].down_duration_prev = -1.0
    }
    io.key_ctrl = false
    io.key_shift = false
    io.key_alt = false
    io.key_super = false
    io.key_mods = ImGuiMod_None
    // Behavior of old ClearInputCharacters().
    array_reset(input_queue_characters_of(io))
}

/*
 * Hemera: runtime's array generics, called with a u32[..] in a package that also calls them with an ImGuiID[..] (an
 * alias of u32, so the same type), don't compile (hemera_issues/alias_array_generic). io.input_queue_characters is
 * handed to them as the ImGuiID[..] it is the same as, until that's fixed.
 */
/** io.input_queue_characters, as an ImGuiID[..] for runtime's array functions; the same memory. */
input_queue_characters_of :: fn(io : ptr[mut ImGuiIO]) -> ptr[mut ImGuiID[..]] {
    return cast[ptr[mut ImGuiID[..]]](&io.input_queue_characters)
}

/** Clear current mouse state. */
io_clear_input_mouse :: fn(io : ptr[mut ImGuiIO]) {
    FIRST :: cast[u32](ImGuiKey_Mouse_BEGIN) - ImGuiKey_NamedKey_BEGIN
    LAST :: ImGuiKey_Mouse_END - ImGuiKey_NamedKey_BEGIN
    for n in FIRST..<LAST {
        // Bounds: LAST is ImGuiKey_NamedKey_COUNT, which isn't followed through the enum's casts
        if n >= ImGuiKey_NamedKey_COUNT {
            break
        }
        key_data :: &io.keys_data[n]
        key_data.down = false
        key_data.down_duration = -1.0
        key_data.down_duration_prev = -1.0
    }
    io.mouse_pos = f32.[-FLT_MAX, -FLT_MAX]
    for n in 0..<io.mouse_down.count {
        io.mouse_down[n] = false
        io.mouse_down_duration[n] = -1.0
        io.mouse_down_duration_prev[n] = -1.0
    }
    io.mouse_wheel = 0.0
    io.mouse_wheel_h = 0.0
}

/**
 * FindLatestInputEvent: the queue's last event of a type, for a key or button the one of that key or button.
 *
 * @param arg For Key, the ImGuiKey's value; for MouseButton, the button; for other types -1, upstream's default, and
 *     not read.
 * @return The event, in g.input_events_queue until it changes; none when there's no such event queued.
 */
find_latest_input_event :: fn(
    g : ptr[mut ImGuiContext],
    type_ : ImGuiInputEventType,
    arg : i32 = -1
) -> ptr[mut ImGuiInputEvent]? {
    for n in 0..<g.input_events_queue.count #reverse {
        e :: &g.input_events_queue[n]
        if e.type_ != type_ {
            continue
        }
        if type_ == .Key && cast[i32](e.key.key) != arg {
            continue
        }
        if type_ == .MouseButton && e.mouse_button.button != arg {
            continue
        }
        return e
    }
    return null
}

/*
 * Queue a new key down/up event.
 * - ImGuiKey key:       Translated key (as in, generally ImGuiKey_A matches the key end-user would use to emit an 'A'
 *   character)
 * - bool down:          Is the key down? use false to signify a key release.
 * - float analog_value: 0.0f..1.0f
 * IMPORTANT: THIS FUNCTION AND OTHER "ADD" GRABS THE CONTEXT FROM OUR INSTANCE.
 * WE NEED TO ENSURE THAT ALL FUNCTION CALLS ARE FULFILLING THIS, WHICH IS WHY GetKeyData() HAS AN EXPLICIT CONTEXT.
 */
/**
 * Queue a new key down/up event for analog values (e.g. ImGuiKey_Gamepad_ values). Dead-zones should be handled by the
 * backend.
 */
io_add_key_analog_event :: fn(io : ptr[mut ImGuiIO], key_in : ImGuiKey, down : bool, analog_value : f32) {
    /*
     * if (e->Down) { IMGUI_DEBUG_LOG_IO("AddKeyEvent() Key='%s' %d, NativeKeycode = %d, NativeScancode = %d\n",
     * ImGui::GetKeyName(e->Key), e->Down, e->NativeKeycode, e->NativeScancode); }
     */
    if key_in == .None || !io.app_accepting_events {
        return void
    }
    g :: io.ctx
    /*
     * Backend needs to pass a valid ImGuiKey_ constant. 0..511 values are legacy native key codes which are not
     * accepted by this API.
     */
    assert(is_named_key_or_mod(key_in), "ImGui: a key that isn't a named key or a single ImGuiMod_ flag")
    // Backend cannot submit ImGuiKey_MouseXXX values they are automatically inferred from AddMouseXXX() events.
    assert(!is_alias_key(key_in), "ImGui: mouse keys come from the mouse's events")

    // MacOS: swap Cmd(Super) and Ctrl
    key := key_in
    if g.io.config_mac_osx_behaviors {
        if cast[u32](key) == cast[u32](ImGuiMod_Super) {
            key = cast[ImGuiKey](ImGuiMod_Ctrl)
        }
        else if cast[u32](key) == cast[u32](ImGuiMod_Ctrl) {
            key = cast[ImGuiKey](ImGuiMod_Super)
        }
        else if key == .LeftSuper {
            key = .LeftCtrl
        }
        else if key == .RightSuper {
            key = .RightCtrl
        }
        else if key == .LeftCtrl {
            key = .LeftSuper
        }
        else if key == .RightCtrl {
            key = .RightSuper
        }
    }

    // Filter duplicate (in particular: key mods and gamepad analog values are commonly spammed)
    key_data :: get_key_data(g, key)
    latest_key_down := key_data.down
    latest_key_analog := key_data.analog_value
    match find_latest_input_event(g, .Key, cast[i32](key)) {
        case Some(latest_event) => {
            latest_key_down = latest_event.key.down
            latest_key_analog = latest_event.key.analog_value
        }
        case None => {}
    }
    if latest_key_down == down && latest_key_analog == analog_value {
        return void
    }

    // Add event
    e := ImGuiInputEvent.{
        type_ = .Key,
        source = if is_gamepad_key(key) { ImGuiInputSource.Gamepad } else { ImGuiInputSource.Keyboard },
        event_id = g.input_events_next_event_id,
    }
    g.input_events_next_event_id += 1
    e.key.key = key
    e.key.down = down
    e.key.analog_value = analog_value
    array_add(&g.input_events_queue, e)
}

/**
 * Queue a new key down/up event. Key should be "translated" (as in, generally ImGuiKey_A matches the key end-user would
 * use to emit an 'A' character)
 */
io_add_key_event :: fn(io : ptr[mut ImGuiIO], key : ImGuiKey, down : bool) {
    if !io.app_accepting_events {
        return void
    }
    io_add_key_analog_event(io, key, down, if down { cast[f32](1.0) } else { cast[f32](0.0) })
}

/*
 * [Optional] Call after AddKeyEvent().
 * Specify native keycode, scancode + Specify index for legacy <1.87 IsKeyXXX() functions with native indices.
 * If you are writing a backend in 2022 or don't use IsKeyXXX() with native values that are not ImGuiKey values, you can
 * avoid calling this.
 */
/**
 * [Optional] Specify index for legacy <1.87 IsKeyXXX() functions with native indices + specify native keycode,
 * scancode.
 */
io_set_key_event_native_data :: fn(
    io : ptr[mut ImGuiIO],
    key : ImGuiKey,
    native_keycode : i32,
    native_scancode : i32,
    native_legacy_index : i32 = -1
) {
    if key == .None {
        return void
    }
    // >= 512
    assert(is_named_key(key), "ImGui: a key that isn't a named key")
    // >= 0 && <= 511
    assert(
        native_legacy_index == -1 || (native_legacy_index >= 0 && is_legacy_key(cast[ImGuiKey](native_legacy_index))),
        "ImGui: a legacy index that isn't a legacy key"
    )
    // Yet unused: key, native_keycode, native_scancode, native_legacy_index
}

/*
 * Set master flag for accepting key/mouse/text events (default to true). Useful if you have native dialog boxes that
 * are interrupting your application loop/refresh, and you want to disable events being queued while your app is frozen.
 */
/**
 * Set master flag for accepting key/mouse/text events (default to true). Useful if you have native dialog boxes that
 * are interrupting your application loop/refresh, and you want to disable events being queued while your app is frozen.
 */
io_set_app_accepting_events :: fn(io : ptr[mut ImGuiIO], accepting_events : bool) {
    io.app_accepting_events = accepting_events
}

// Queue a mouse move event
/** Queue a mouse position update. Use -FLT_MAX,-FLT_MAX to signify no mouse (e.g. app not focused and not hovered) */
io_add_mouse_pos_event :: fn(io : ptr[mut ImGuiIO], x : f32, y : f32) {
    g :: io.ctx
    if !io.app_accepting_events {
        return void
    }

    // Apply same flooring as UpdateMouseInputs()
    pos :: f32.[if x > -FLT_MAX { im_floor(x) } else { x }, if y > -FLT_MAX { im_floor(y) } else { y }]

    // Filter duplicate
    latest_pos := g.io.mouse_pos
    match find_latest_input_event(g, .MousePos) {
        case Some(latest_event) => {
            latest_pos = f32.[latest_event.mouse_pos.pos_x, latest_event.mouse_pos.pos_y]
        }
        case None => {}
    }
    if latest_pos.x == pos.x && latest_pos.y == pos.y {
        return void
    }

    e := ImGuiInputEvent.{type_ = .MousePos, source = .Mouse, event_id = g.input_events_next_event_id}
    g.input_events_next_event_id += 1
    e.mouse_pos.pos_x = pos.x
    e.mouse_pos.pos_y = pos.y
    e.mouse_pos.mouse_source = g.input_events_next_mouse_source
    array_add(&g.input_events_queue, e)
}

/** Queue a mouse button change */
io_add_mouse_button_event :: fn(io : ptr[mut ImGuiIO], mouse_button_in : i32, down : bool) {
    g :: io.ctx
    assert(
        mouse_button_in >= 0 && mouse_button_in < ImGuiMouseButton_COUNT,
        "ImGui: a mouse button past ImGuiMouseButton_COUNT"
    )
    if !io.app_accepting_events {
        return void
    }

    // On MacOS X: Convert Ctrl(Super)+Left click into Right-click: handle held button.
    mouse_button := mouse_button_in
    if io.config_mac_osx_behaviors && mouse_button == 0 && io.mouse_ctrl_left_as_right_click {
        // Order of both statements matters: this event will still release mouse button 1
        mouse_button = 1
        if !down {
            io.mouse_ctrl_left_as_right_click = false
        }
    }

    // Filter duplicate
    latest_button_down := g.io.mouse_down[mouse_button]
    match find_latest_input_event(g, .MouseButton, mouse_button) {
        case Some(latest_event) => {
            latest_button_down = latest_event.mouse_button.down
        }
        case None => {}
    }
    if latest_button_down == down {
        return void
    }

    /*
     * On MacOS X: Convert Ctrl(Super)+Left click into Right-click.
     * - Note that this is actual physical Ctrl which is ImGuiMod_Super for us.
     * - At this point we want from !down to down, so this is handling the initial press.
     */
    if io.config_mac_osx_behaviors && mouse_button == 0 && down {
        super_down := g.io.key_super
        match find_latest_input_event(g, .Key, cast[i32](ImGuiMod_Super)) {
            case Some(latest_super_event) => {
                super_down = latest_super_event.key.down
            }
            case None => {}
        }
        if super_down {
            imgui_debug_log_io(g, "[io] Super+Left Click aliased into Right Click\n")
            io.mouse_ctrl_left_as_right_click = true
            // This is just quicker to write that passing through, as we need to filter duplicate again.
            io_add_mouse_button_event(io, 1, true)
            return void
        }
    }

    e := ImGuiInputEvent.{type_ = .MouseButton, source = .Mouse, event_id = g.input_events_next_event_id}
    g.input_events_next_event_id += 1
    e.mouse_button.button = mouse_button
    e.mouse_button.down = down
    e.mouse_button.mouse_source = g.input_events_next_mouse_source
    array_add(&g.input_events_queue, e)
}

// Queue a mouse wheel event (some mouse/API may only have a Y component)
/**
 * Queue a mouse wheel update. wheel_y<0: scroll down, wheel_y>0: scroll up, wheel_x<0: scroll right, wheel_x>0: scroll
 * left.
 */
io_add_mouse_wheel_event :: fn(io : ptr[mut ImGuiIO], wheel_x : f32, wheel_y : f32) {
    g :: io.ctx

    // Filter duplicate (unlike most events, wheel values are relative and easy to filter)
    if !io.app_accepting_events || (wheel_x == 0.0 && wheel_y == 0.0) {
        return void
    }

    e := ImGuiInputEvent.{type_ = .MouseWheel, source = .Mouse, event_id = g.input_events_next_event_id}
    g.input_events_next_event_id += 1
    e.mouse_wheel.wheel_x = wheel_x
    e.mouse_wheel.wheel_y = wheel_y
    e.mouse_wheel.mouse_source = g.input_events_next_mouse_source
    array_add(&g.input_events_queue, e)
}

/*
 * This is not a real event, the data is latched in order to be stored in actual Mouse events.
 * This is so that duplicate events (e.g. Windows sending extraneous WM_MOUSEMOVE) gets filtered and are not leading to
 * actual source changes.
 */
/** Queue a mouse source change (Mouse/TouchScreen/Pen) */
io_add_mouse_source_event :: fn(io : ptr[mut ImGuiIO], source : ImGuiMouseSource) {
    g :: io.ctx
    g.input_events_next_mouse_source = source
}

/**
 * Queue a mouse hovered viewport. Requires backend to set ImGuiBackendFlags_HasMouseHoveredViewport to call this (for
 * multi-viewport support).
 */
io_add_mouse_viewport_event :: fn(io : ptr[mut ImGuiIO], viewport_id : ImGuiID) {
    g :: io.ctx
    // IM_ASSERT(g.IO.BackendFlags & ImGuiBackendFlags_HasMouseHoveredViewport);
    if !io.app_accepting_events {
        return void
    }

    // Filter duplicate
    latest_viewport_id := g.io.mouse_hovered_viewport
    match find_latest_input_event(g, .MouseViewport) {
        case Some(latest_event) => {
            latest_viewport_id = latest_event.mouse_viewport.hovered_viewport_id
        }
        case None => {}
    }
    if latest_viewport_id == viewport_id {
        return void
    }

    e := ImGuiInputEvent.{type_ = .MouseViewport, source = .Mouse}
    e.mouse_viewport.hovered_viewport_id = viewport_id
    array_add(&g.input_events_queue, e)
}

/** Queue a gain/loss of focus for the application (generally based on OS/platform focus of your window) */
io_add_focus_event :: fn(io : ptr[mut ImGuiIO], focused : bool) {
    g :: io.ctx

    // Filter duplicate
    latest_focused := !g.io.app_focus_lost
    match find_latest_input_event(g, .Focus) {
        case Some(latest_event) => {
            latest_focused = latest_event.app_focused.focused
        }
        case None => {}
    }
    if latest_focused == focused || (io.config_debug_ignore_focus_loss && !focused) {
        return void
    }

    e := ImGuiInputEvent.{type_ = .Focus, event_id = g.input_events_next_event_id}
    g.input_events_next_event_id += 1
    e.app_focused.focused = focused
    array_add(&g.input_events_queue, e)
}
