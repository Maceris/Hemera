package imgui_test_suite

import runtime from "base:runtime"
import imgui from ".."

/*
 * What the InputText tests (imgui_tests_widgets_inputtext.hsc) ask of the driver beyond context*.hsc: holding an item
 * for a number of frames, scrolling a window given by ID, and a growable string the tests edit with InputText, as
 * upstream's suite edits its Str. The string and its InputText wrapper are the port's own, written from what the tests
 * ask of them and from Dear ImGui's misc/cpp/imgui_stdlib.cpp (MIT), which wraps std::string the same way.
 */

// [SECTION] Items

/**
 * ItemHoldForFrames(): press an item with the left button, hold it for a number of frames, then let go.
 *
 * @param ref The item's reference, made reachable as item_click makes it.
 * @param frames How many frames the button is held past the one that sees the press; 0 or less holds it for that one.
 */
item_hold_for_frames :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, frames : i32) {
    if !mouse_move_item(ctx, item_ref_id(ctx, ref)) {
        return void
    }
    mouse_down(ctx)
    if frames > 0 {
        yield(ctx, frames)
    }
    mouse_up(ctx)
}

// [SECTION] Scrolling

/** ScrollToTop(ImGuiID): a window, given by its ID (or a child window's, as window_info_id takes it), scrolled up. */
scroll_to_top_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    scroll_to_id(ctx, id, .Y, 0)
}

/** ScrollToBottom(ImGuiID): a window, given by its ID, scrolled all the way down. */
scroll_to_bottom_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    window :: window_info_id(ctx, id).window or_return void
    scroll_to_id(ctx, window.id, .Y, window.scroll_max.y)
}

// [SECTION] Strings

/**
 * Str: a growable string, as the suite's tests use the test engine's (the port's own type, not the engine's). Its
 * capacity, the text it holds without growing, is exactly what was last reserved, as the tests check it.
 */
TestStr :: struct {
    /**
     * The text, its terminating 0, then spare room, every byte after the text 0: its count is the capacity + 1, or 0
     * while nothing is reserved (a capacity of 0). From the context's allocator; test_str_free frees it.
     */
    data : u8[..],
}

/** A string holding text, with a capacity of its length (Str's constructor from a C string). */
make_test_str :: fn(text : string) -> TestStr {
    str := TestStr.{}
    test_str_set(&str, text)
    return str
}

/** Free a string's memory: it's empty, with a capacity of 0, after. */
test_str_free :: fn(str : ptr[mut TestStr]) {
    runtime.array_free(&str.data)
}

/** Str::capacity(): how many bytes of text it holds without growing, its terminating 0 not counted. */
test_str_capacity :: fn(str : ptr[TestStr]) -> i32 {
    if str.data.count == 0 {
        return 0
    }
    return cast[i32](str.data.count - 1)
}

/** Str::c_str(): the text, the bytes before the first 0; good until the string next grows or is freed. */
test_str_c_str :: fn(str : ptr[TestStr]) -> string {
    return c_string(str.data[0..<str.data.count])
}

/** Str::length(): the text's length in bytes. */
test_str_length :: fn(str : ptr[TestStr]) -> i32 {
    return cast[i32](test_str_c_str(str).count)
}

/** Str::empty(): whether the text is "". */
test_str_empty :: fn(str : ptr[TestStr]) -> bool {
    return test_str_length(str) == 0
}

/**
 * Str::reserve(): grow the capacity to at least capacity bytes of text (exactly that, if it grows), the text kept.
 * A smaller capacity than it has changes nothing.
 */
test_str_reserve :: fn(str : ptr[mut TestStr], capacity : i32) {
    if capacity <= test_str_capacity(str) && str.data.count > 0 {
        return void
    }
    // array_resize zeroes the bytes it adds, so the text stays terminated
    runtime.array_resize(&str.data, cast[usize](max(capacity, 0)) + 1)
}

/** Str::set(): the text replaced by another, the capacity grown to its length if it's short of it. */
test_str_set :: fn(str : ptr[mut TestStr], text : string) {
    bytes :: string_bytes(text)
    test_str_reserve(str, cast[i32](bytes.count))
    buffer_set(str.data[0..<str.data.count], text)
}

/** Str::clear(): the text made "", the capacity kept. */
test_str_clear :: fn(str : ptr[mut TestStr]) {
    for i in 0..<str.data.count {
        str.data[i] = 0
    }
}

/** Str::append(): text added after the text, the capacity grown to the new length if it's short of it. */
test_str_append :: fn(str : ptr[mut TestStr], text : string) {
    length :: cast[usize](test_str_length(str))
    bytes :: string_bytes(text)
    test_str_reserve(str, cast[i32](length + bytes.count))
    for c, i in bytes {
        at :: length + i
        // Bounds: reserved above, past the text and its new length
        if at < str.data.count {
            str.data[at] = c
        }
    }
}

/**
 * The bytes InputText edits a string in: the text, its 0 and the spare room (capacity + 1 bytes), at least one byte.
 * Good until the string next grows or is freed.
 */
test_str_buf :: fn(str : ptr[mut TestStr]) -> mut u8[] {
    if str.data.count == 0 {
        test_str_reserve(str, 0)
    }
    return str.data[0..<str.data.count]
}

/** What input_text_str gives InputText's callback: the string, and the caller's own callback and user data. */
InputTextStrCallbackUserData :: struct #scoped {
    str : ptr[mut TestStr],
    chain_callback : imgui.ImGuiInputTextCallback?,
    chain_callback_user_data : rawptr,
}

/**
 * InputText's callback for input_text_str: on ImGuiInputTextFlags_CallbackResize, grow the string to the length
 * InputText asks for and hand it the string's bytes; any other event goes to the caller's own callback, with its own
 * user data.
 */
input_text_str_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    user_data :: cast[ptr[mut InputTextStrCallbackUserData]](data.user_data)
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackResize {
        // Resize string callback: InputText asks for room for buf_text_len bytes of text
        str :: user_data.str
        test_str_reserve(str, data.buf_text_len)
        data.buf = test_str_buf(str)
        return 0
    }
    match user_data.chain_callback {
        case Some(callback) => {
            // Forward to the caller's callback, as it was given
            data.user_data = user_data.chain_callback_user_data
            return callback(data)
        }
        case None => return 0
    }
}

/**
 * ImGui::InputText(label, Str*, flags, callback, user_data), the suite's InputText over its Str: the string grows as
 * the text does (ImGuiInputTextFlags_CallbackResize, which flags mustn't have already).
 *
 * @param g The context, in a window.
 * @param label The field's label and ID, as input_text's.
 * @param str The string edited, which stays the caller's; it may grow while the call runs.
 * @param flags As input_text's.
 * @param callback The caller's own callback, given every event but the resize; null for none.
 * @param user_data What the caller's callback gets as data.user_data.
 * @return As input_text's.
 */
input_text_str :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    str : ptr[mut TestStr],
    flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_None,
    callback : imgui.ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    assert((flags & imgui.ImGuiInputTextFlags_CallbackResize) == 0, "input_text_str's flags have no CallbackResize")
    cb_user_data := InputTextStrCallbackUserData.{
        str = str,
        chain_callback = callback,
        chain_callback_user_data = user_data,
    }
    return imgui.input_text(
        g,
        label,
        test_str_buf(str),
        flags | imgui.ImGuiInputTextFlags_CallbackResize,
        input_text_str_callback,
        &cb_user_data
    )
}

/** ImGui::InputTextMultiline(label, Str*, size, flags, callback, user_data), as input_text_str. */
input_text_multiline_str :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    str : ptr[mut TestStr],
    size : imgui.ImVec2 = f32.[0, 0],
    flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_None,
    callback : imgui.ImGuiInputTextCallback? = null,
    user_data : rawptr = null
) -> bool {
    assert(
        (flags & imgui.ImGuiInputTextFlags_CallbackResize) == 0,
        "input_text_multiline_str's flags have no CallbackResize"
    )
    cb_user_data := InputTextStrCallbackUserData.{
        str = str,
        chain_callback = callback,
        chain_callback_user_data = user_data,
    }
    return imgui.input_text_multiline(
        g,
        label,
        test_str_buf(str),
        size,
        flags | imgui.ImGuiInputTextFlags_CallbackResize,
        input_text_str_callback,
        &cb_user_data
    )
}

// [SECTION] InputText's state

/** state->TextA.Data as a C string: the text the active field edits, to its first 0. */
input_text_state_text_a :: fn(state : ptr[imgui.ImGuiInputTextState]) -> string {
    return c_string(state.text_a[0..<state.text_a.count])
}
