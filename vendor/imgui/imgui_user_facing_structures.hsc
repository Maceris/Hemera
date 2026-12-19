package imgui

import fonts from "std:fonts"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section USER FACING STRUCTURES (ImGuiStyle, ImGuiIO, ImGuiPlatformIO)
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_USER_FACING_STRUCTURES_PORTED :: false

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
    not_ported("ImGuiStyle::ScaleAllSizes isn't ported")
}

/*
 * Pass in translated ASCII characters for text input.
 * - with glfw you can get those from the callback set in glfwSetCharCallback()
 * - on Windows you can get those using ToAscii+keyboard state, or via the WM_CHAR message
 * FIXME: Should in theory be called "AddCharacterEvent()" to be consistent with new API
 */
/** Queue a new character input */
io_add_input_character :: fn(io : ptr[mut ImGuiIO], c : u32) {
    not_ported("ImGuiIO::AddInputCharacter isn't ported")
}

/*
 * UTF16 strings use surrogate pairs to encode codepoints >= 0x10000, so
 * we should save the high surrogate.
 */
/** Queue a new character input from a UTF-16 character, it can be a surrogate */
io_add_input_character_utf16 :: fn(io : ptr[mut ImGuiIO], c : u16) {
    not_ported("ImGuiIO::AddInputCharacterUTF16 isn't ported")
}

/** Queue a new characters input from a UTF-8 string */
io_add_input_characters_utf8 :: fn(io : ptr[mut ImGuiIO], str : string) {
    not_ported("ImGuiIO::AddInputCharactersUTF8 isn't ported")
}

// Clear all incoming events.
/** Clear all incoming events. */
io_clear_events_queue :: fn(io : ptr[mut ImGuiIO]) {
    not_ported("ImGuiIO::ClearEventsQueue isn't ported")
}

// Clear current keyboard/gamepad state + current frame text input buffer. Equivalent to releasing all keys/buttons.
/** Clear current keyboard/gamepad state + current frame text input buffer. Equivalent to releasing all keys/buttons. */
io_clear_input_keys :: fn(io : ptr[mut ImGuiIO]) {
    not_ported("ImGuiIO::ClearInputKeys isn't ported")
}

/** Clear current mouse state. */
io_clear_input_mouse :: fn(io : ptr[mut ImGuiIO]) {
    not_ported("ImGuiIO::ClearInputMouse isn't ported")
}

find_latest_input_event :: fn(
    g : ptr[mut ImGuiContext],
    type_ : ImGuiInputEventType,
    arg : i32
) -> ptr[mut ImGuiInputEvent]? {
    not_ported("FindLatestInputEvent isn't ported")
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
io_add_key_analog_event :: fn(io : ptr[mut ImGuiIO], key : ImGuiKey, down : bool, v : f32) {
    not_ported("ImGuiIO::AddKeyAnalogEvent isn't ported")
}

/**
 * Queue a new key down/up event. Key should be "translated" (as in, generally ImGuiKey_A matches the key end-user would
 * use to emit an 'A' character)
 */
io_add_key_event :: fn(io : ptr[mut ImGuiIO], key : ImGuiKey, down : bool) {
    not_ported("ImGuiIO::AddKeyEvent isn't ported")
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
    not_ported("ImGuiIO::SetKeyEventNativeData isn't ported")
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
    not_ported("ImGuiIO::SetAppAcceptingEvents isn't ported")
}

// Queue a mouse move event
/** Queue a mouse position update. Use -FLT_MAX,-FLT_MAX to signify no mouse (e.g. app not focused and not hovered) */
io_add_mouse_pos_event :: fn(io : ptr[mut ImGuiIO], x : f32, y : f32) {
    not_ported("ImGuiIO::AddMousePosEvent isn't ported")
}

/** Queue a mouse button change */
io_add_mouse_button_event :: fn(g : ptr[mut ImGuiContext], io : ptr[mut ImGuiIO], button : i32, down : bool) {
    not_ported("ImGuiIO::AddMouseButtonEvent isn't ported")
}

// Queue a mouse wheel event (some mouse/API may only have a Y component)
/**
 * Queue a mouse wheel update. wheel_y<0: scroll down, wheel_y>0: scroll up, wheel_x<0: scroll right, wheel_x>0: scroll
 * left.
 */
io_add_mouse_wheel_event :: fn(io : ptr[mut ImGuiIO], wheel_x : f32, wheel_y : f32) {
    not_ported("ImGuiIO::AddMouseWheelEvent isn't ported")
}

/*
 * This is not a real event, the data is latched in order to be stored in actual Mouse events.
 * This is so that duplicate events (e.g. Windows sending extraneous WM_MOUSEMOVE) gets filtered and are not leading to
 * actual source changes.
 */
/** Queue a mouse source change (Mouse/TouchScreen/Pen) */
io_add_mouse_source_event :: fn(io : ptr[mut ImGuiIO], source : ImGuiMouseSource) {
    not_ported("ImGuiIO::AddMouseSourceEvent isn't ported")
}

/**
 * Queue a mouse hovered viewport. Requires backend to set ImGuiBackendFlags_HasMouseHoveredViewport to call this (for
 * multi-viewport support).
 */
io_add_mouse_viewport_event :: fn(io : ptr[mut ImGuiIO], id : ImGuiID) {
    not_ported("ImGuiIO::AddMouseViewportEvent isn't ported")
}

/** Queue a gain/loss of focus for the application (generally based on OS/platform focus of your window) */
io_add_focus_event :: fn(io : ptr[mut ImGuiIO], focused : bool) {
    not_ported("ImGuiIO::AddFocusEvent isn't ported")
}
