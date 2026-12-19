package imgui

import intrinsics from "base:intrinsics"
import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: InputText, InputTextMultiline, InputTextWithHint, upstream's behavior as the
 * expectation: typing, keys, selection, undo and redo, multi-line, callbacks, password, read-only, the character
 * filters and a resize callback. Each runs frames of test_fixtures.hsc's UiFixture through widgets_drag_tests.hsc's
 * frame helpers, with input queued through ImGuiIO as a backend queues it.
 */

/** How a frame of the field under test is drawn: which function, its flags, callback and hint. */
InputTextTestField :: struct {
    flags     : ImGuiInputTextFlags,
    multiline : bool,
    hint      : string?                 = null,
    callback  : ImGuiInputTextCallback? = null,
    user_data : rawptr                  = null,
}

/** A frame of the field "##text" over buf, in begin_widget_test_frame's window, the mouse where asked. */
input_text_test_frame :: fn(
    g : ptr[mut ImGuiContext],
    buf : mut u8[],
    field : InputTextTestField,
    mouse : ImVec2 = f32.[0, 0],
    down : bool = false
) -> WidgetTestFrame {
    begin_widget_test_frame(g, mouse, down)
    changed := false
    if field.multiline {
        changed = input_text_multiline(g, "##text", buf, f32.[200, 100], field.flags, field.callback, field.user_data)
    }
    else {
        changed = input_text_ex(g, "##text", field.hint, buf, f32.[0, 0], field.flags, field.callback, field.user_data)
    }
    result :: WidgetTestFrame.{changed, g.last_item_data.nav_rect, g.last_item_data.id}
    end_widget_test_frame(g)
    return result
}

/**
 * The field's frame, from a frame drawn with the mouse away that lasts a second, so a click after it is never taken
 * with one before it as a double click.
 */
input_text_test_rect :: fn(g : ptr[mut ImGuiContext], buf : mut u8[], field : InputTextTestField) -> ImRect {
    g.io.delta_time = 1
    defer g.io.delta_time = 1.0 / 60.0
    return input_text_test_frame(g, buf, field).frame
}

/**
 * A click in the field, at its left edge, after input_text_test_rect's second: a frame with the button down, then up.
 */
input_text_test_click :: fn(g : ptr[mut ImGuiContext], buf : mut u8[], field : InputTextTestField) -> ImGuiID {
    rect :: input_text_test_rect(g, buf, field)
    at :: f32.[rect.min.x + 4, rect.min.y + 6]
    pressed :: input_text_test_frame(g, buf, field, at, true)
    _ = input_text_test_frame(g, buf, field, at, false)
    return pressed.id
}

/** Characters typed, queued as a backend queues them, and a frame to take them in; what input_text returned. */
input_text_test_type :: fn(
    g : ptr[mut ImGuiContext],
    buf : mut u8[],
    field : InputTextTestField,
    text : string
) -> bool {
    io_add_input_characters_utf8(&g.io, text)
    return input_text_test_frame(g, buf, field).changed
}

/**
 * A key pressed with modifiers held: a frame with the modifiers and the key down, then one with them up.
 *
 * @return Whether input_text returned true on either frame.
 */
input_text_test_key :: fn(
    g : ptr[mut ImGuiContext],
    buf : mut u8[],
    field : InputTextTestField,
    key : ImGuiKey,
    mods : ImGuiKeyChord = 0
) -> bool {
    if (mods & ImGuiMod_Ctrl) != 0 {
        io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), true)
    }
    if (mods & ImGuiMod_Shift) != 0 {
        io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Shift), true)
    }
    io_add_key_event(&g.io, key, true)
    changed_down :: input_text_test_frame(g, buf, field).changed
    io_add_key_event(&g.io, key, false)
    if (mods & ImGuiMod_Ctrl) != 0 {
        io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Ctrl), false)
    }
    if (mods & ImGuiMod_Shift) != 0 {
        io_add_key_event(&g.io, cast[ImGuiKey](ImGuiMod_Shift), false)
    }
    changed_up :: input_text_test_frame(g, buf, field).changed
    return changed_down || changed_up
}

/** The text in a buffer, up to its zero. */
input_text_test_text :: fn(buf : u8[]) -> string {
    return text_before_zero(buf)
}

/** A UiFixture whose Ctrl is Ctrl (upstream defaults to Cmd on macOS), with an in-memory clipboard. */
new_input_text_ui :: fn() -> ptr[mut UiFixture] {
    ui :: new_ui()
    ui.g.io.config_mac_osx_behaviors = false
    ui.g.platform_io.platform_get_clipboard_text_fn = input_text_test_get_clipboard
    ui.g.platform_io.platform_set_clipboard_text_fn = input_text_test_set_clipboard
    return ui
}

/** The test clipboard's text, kept in g.clipboard_handler_data. */
input_text_test_get_clipboard :: fn(g : ptr[mut ImGuiContext]) -> string {
    return string_of_bytes(g.clipboard_handler_data[..])
}

/** Sets the test clipboard's text. */
input_text_test_set_clipboard :: fn(g : ptr[mut ImGuiContext], text : string) {
    array_resize(&g.clipboard_handler_data, 0)
    for c in string_bytes(text) {
        array_add(&g.clipboard_handler_data, c)
    }
}

typing_edits_the_buffer_and_returns_true #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[16]
    field :: InputTextTestField.{}

    id :: input_text_test_click(g, buf, field)
    testing.expect_eq(t, g.active_id, id, "a click activates the field")
    testing.expect(t, input_text_test_type(g, buf, field, "abc"), "typing changes the text")
    testing.expect_eq(t, input_text_test_text(buf), "abc", "typed")
    testing.expect(t, !input_text_test_frame(g, buf, field).changed, "no change on an idle frame")
    state :: testing.require_some(t, get_input_text_state(g, id), "the active field has the state")?
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 3, "the cursor after the text")

    _ = input_text_test_type(g, buf, field, "é€")
    testing.expect_eq(t, input_text_test_text(buf), "abcé€", "UTF-8 typed")
    testing.expect_eq(t, state.text_len, 8, "in bytes")
    return .Ok
}

the_buffer_size_limits_the_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[4]
    field :: InputTextTestField.{}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "abcdef")
    testing.expect_eq(t, input_text_test_text(buf), "abc", "a buf_size of 4 holds 3 bytes and the terminator")
    _ = input_text_test_key(g, buf, field, .Backspace)
    _ = input_text_test_key(g, buf, field, .Backspace)
    _ = input_text_test_type(g, buf, field, "é")
    testing.expect_eq(t, input_text_test_text(buf), "aé", "a character of 2 bytes fits")
    _ = input_text_test_type(g, buf, field, "é")
    testing.expect_eq(t, input_text_test_text(buf), "aé", "and isn't cut in half when it doesn't")
    return .Ok
}

keys_move_and_delete #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    field :: InputTextTestField.{}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "abc")
    _ = input_text_test_key(g, buf, field, .LeftArrow)
    _ = input_text_test_key(g, buf, field, .Backspace)
    testing.expect_eq(t, input_text_test_text(buf), "ac", "Backspace deletes before the cursor")
    _ = input_text_test_key(g, buf, field, .Home)
    _ = input_text_test_key(g, buf, field, .Delete)
    testing.expect_eq(t, input_text_test_text(buf), "c", "Home, then Delete after the cursor")
    _ = input_text_test_key(g, buf, field, .End)
    _ = input_text_test_type(g, buf, field, " de fg")
    _ = input_text_test_key(g, buf, field, .Backspace, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "c de ", "Ctrl+Backspace deletes a word")
    _ = input_text_test_key(g, buf, field, .LeftArrow, ImGuiMod_Ctrl)
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 2, "Ctrl+Left goes to the word's start")
    _ = input_text_test_key(g, buf, field, .RightArrow, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 5, "Ctrl+Right past the next word, on Windows")
    return .Ok
}

selection_is_replaced_by_typing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    field :: InputTextTestField.{}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "hello")
    _ = input_text_test_key(g, buf, field, .LeftArrow, ImGuiMod_Shift)
    _ = input_text_test_key(g, buf, field, .LeftArrow, ImGuiMod_Shift)
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect(t, input_text_state_has_selection(state), "Shift+Left selects")
    testing.expect_eq(t, input_text_state_get_selection_start(state), 5, "from the end")
    testing.expect_eq(t, input_text_state_get_selection_end(state), 3, "two characters back")
    _ = input_text_test_type(g, buf, field, "p!")
    testing.expect_eq(t, input_text_test_text(buf), "help!", "typing replaces the selection")

    _ = input_text_test_key(g, buf, field, .A, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_state_get_selection_start(state), 0, "Ctrl+A selects from the start")
    testing.expect_eq(t, input_text_state_get_selection_end(state), 5, "to the end")
    _ = input_text_test_key(g, buf, field, .Delete)
    testing.expect_eq(t, input_text_test_text(buf), "", "and Delete takes it all")
    return .Ok
}

undo_and_redo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    field :: InputTextTestField.{}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "a")
    _ = input_text_test_type(g, buf, field, "b")
    _ = input_text_test_key(g, buf, field, .Z, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "a", "Ctrl+Z takes back the last character")
    _ = input_text_test_key(g, buf, field, .Z, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "", "and the one before it")
    _ = input_text_test_key(g, buf, field, .Y, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "a", "Ctrl+Y puts it back")
    _ = input_text_test_key(g, buf, field, .Z, ImGuiMod_Ctrl | ImGuiMod_Shift)
    testing.expect_eq(t, input_text_test_text(buf), "ab", "and so does Ctrl+Shift+Z")

    // ImGuiInputTextFlags_NoUndoRedo: Ctrl+Z does nothing
    buf2 : u8[32]
    no_undo :: InputTextTestField.{flags = ImGuiInputTextFlags_NoUndoRedo}
    _ = input_text_test_key(g, buf, field, .Escape)
    _ = input_text_test_click(g, buf2, no_undo)
    _ = input_text_test_type(g, buf2, no_undo, "xy")
    _ = input_text_test_key(g, buf2, no_undo, .Z, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf2), "xy", "no undo with ImGuiInputTextFlags_NoUndoRedo")
    return .Ok
}

escape_reverts_and_enter_validates #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    buf[0] = 'o'
    buf[1] = 'k'
    field :: InputTextTestField.{}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "zz")
    testing.expect_eq(t, input_text_test_text(buf), "zzok", "typed where the click put the cursor")
    testing.expect(t, input_text_test_key(g, buf, field, .Escape), "Escape reverts, a change")
    testing.expect_eq(t, input_text_test_text(buf), "ok", "back to the text it had")
    testing.expect_eq(t, g.active_id, 0, "and lets go")

    enter_field :: InputTextTestField.{flags = ImGuiInputTextFlags_EnterReturnsTrue}
    _ = input_text_test_click(g, buf, enter_field)
    testing.expect(t, !input_text_test_type(g, buf, enter_field, "!"), "no true while typing")
    testing.expect_eq(t, input_text_test_text(buf), "!ok", "though the text is live")
    testing.expect(t, input_text_test_key(g, buf, enter_field, .Enter), "Enter returns true")
    testing.expect_eq(t, g.active_id, 0, "and lets go")

    clears :: InputTextTestField.{flags = ImGuiInputTextFlags_EscapeClearsAll}
    _ = input_text_test_click(g, buf, clears)
    _ = input_text_test_key(g, buf, clears, .Escape)
    testing.expect_eq(t, input_text_test_text(buf), "", "ImGuiInputTextFlags_EscapeClearsAll clears it")
    testing.expect(t, g.active_id != 0, "and stays active")
    _ = input_text_test_key(g, buf, clears, .Escape)
    testing.expect_eq(t, g.active_id, 0, "until Escape on an empty text")
    return .Ok
}

multiline_takes_new_lines #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[64]
    field :: InputTextTestField.{multiline = true}

    _ = input_text_test_click(g, buf, field)
    testing.expect(t, g.active_id != 0, "a click activates it")
    _ = input_text_test_type(g, buf, field, "one")
    _ = input_text_test_key(g, buf, field, .Enter)
    _ = input_text_test_type(g, buf, field, "two")
    _ = input_text_test_key(g, buf, field, .Enter)
    _ = input_text_test_type(g, buf, field, "three")
    testing.expect_eq(t, input_text_test_text(buf), "one\ntwo\nthree", "Enter is a new line")
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect_eq(t, state.line_count, 3, "three lines")
    _ = input_text_test_key(g, buf, field, .UpArrow)
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 7, "Up goes to the line above, at most its end")
    _ = input_text_test_key(g, buf, field, .Home)
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 4, "Home to its start")
    _ = input_text_test_key(g, buf, field, .End, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 13, "Ctrl+End to the text's end")

    // Ctrl+Enter validates, as ImGuiInputTextFlags_CtrlEnterForNewLine isn't set
    _ = input_text_test_key(g, buf, field, .Enter, ImGuiMod_Ctrl)
    testing.expect_eq(t, g.active_id, 0, "Ctrl+Enter lets go")
    testing.expect_eq(t, input_text_test_text(buf), "one\ntwo\nthree", "with the text kept")
    return .Ok
}

password_hides_and_keeps_off_the_clipboard #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    field :: InputTextTestField.{flags = ImGuiInputTextFlags_Password}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "secret")
    testing.expect_eq(t, input_text_test_text(buf), "secret", "the buffer holds the text")
    _ = input_text_test_key(g, buf, field, .A, ImGuiMod_Ctrl)
    _ = input_text_test_key(g, buf, field, .C, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_get_clipboard(g), "", "a password isn't copied")
    _ = input_text_test_key(g, buf, field, .X, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "secret", "nor cut")

    // The password font was pushed and popped each frame
    backup :: &g.input_text_password_font_backup_baked
    testing.expect_eq(t, backup.index_lookup.count, 0, "the password font isn't left pushed")
    _ = input_text_test_key(g, buf, field, .LeftArrow, ImGuiMod_Ctrl)
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 0, "Ctrl+Left doesn't stop at words in a password")
    return .Ok
}

copy_cut_and_paste #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    field :: InputTextTestField.{}

    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "copy me")
    _ = input_text_test_key(g, buf, field, .C, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_get_clipboard(g), "copy me", "Ctrl+C with no selection copies it all")
    _ = input_text_test_key(g, buf, field, .LeftArrow, ImGuiMod_Shift | ImGuiMod_Ctrl)
    _ = input_text_test_key(g, buf, field, .X, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_get_clipboard(g), "me", "Ctrl+X cuts the selection")
    testing.expect_eq(t, input_text_test_text(buf), "copy ", "which goes")
    _ = input_text_test_key(g, buf, field, .Home)
    _ = input_text_test_key(g, buf, field, .V, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "mecopy ", "Ctrl+V pastes at the cursor")

    /*
     * A single-line field turns pasted new lines into spaces, which the named filters let through as they do any
     * control character, and a filter applies to the rest of what's pasted
     */
    input_text_test_set_clipboard(g, "1\n2x3")
    decimal :: InputTextTestField.{flags = ImGuiInputTextFlags_CharsDecimal}
    _ = input_text_test_key(g, buf, field, .Escape)
    buf2 : u8[32]
    _ = input_text_test_click(g, buf2, decimal)
    _ = input_text_test_key(g, buf2, decimal, .V, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf2), "1 23", "what the filter turns down isn't pasted")
    return .Ok
}

read_only_takes_no_edits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    buf[0] = 'f'
    buf[1] = 'i'
    buf[2] = 'x'
    field :: InputTextTestField.{flags = ImGuiInputTextFlags_ReadOnly}

    _ = input_text_test_click(g, buf, field)
    testing.expect(t, g.active_id != 0, "a read-only field still activates")
    testing.expect(t, !input_text_test_type(g, buf, field, "abc"), "typing doesn't change it")
    _ = input_text_test_key(g, buf, field, .Backspace)
    testing.expect_eq(t, input_text_test_text(buf), "fix", "nor Backspace")
    _ = input_text_test_key(g, buf, field, .Home)
    _ = input_text_test_key(g, buf, field, .RightArrow, ImGuiMod_Shift)
    _ = input_text_test_key(g, buf, field, .C, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_get_clipboard(g), "f", "but the cursor moves, and copy works")

    // The user's buffer is read while active
    buf[0] = 'm'
    _ = input_text_test_key(g, buf, field, .End, ImGuiMod_Shift)
    _ = input_text_test_key(g, buf, field, .C, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_get_clipboard(g), "mix", "from the user's buffer")
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect_eq(t, state.text_src, "", "outside the call, a read-only field's text_src is empty")
    // Upstream's #9354: a read-only field leaves TextA as it was, never allocated here
    testing.expect_eq(t, state.text_a.count, 0, "a read-only field's text isn't copied into text_a")
    return .Ok
}

character_filters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g

    buf : u8[32]
    decimal :: InputTextTestField.{flags = ImGuiInputTextFlags_CharsDecimal}
    _ = input_text_test_click(g, buf, decimal)
    _ = input_text_test_type(g, buf, decimal, "1a.5e-x+")
    testing.expect_eq(t, input_text_test_text(buf), "1.5-+", "decimal: digits, the point and + - * /")
    _ = input_text_test_key(g, buf, decimal, .Escape)

    buf2 : u8[32]
    scientific :: InputTextTestField.{flags = ImGuiInputTextFlags_CharsScientific}
    _ = input_text_test_click(g, buf2, scientific)
    _ = input_text_test_type(g, buf2, scientific, "1,5E3z")
    testing.expect_eq(t, input_text_test_text(buf2), "1.5E3", "scientific: e and E too, ',' made the point")
    _ = input_text_test_key(g, buf2, scientific, .Escape)

    buf3 : u8[32]
    hex_upper :: InputTextTestField.{flags = ImGuiInputTextFlags_CharsHexadecimal | ImGuiInputTextFlags_CharsUppercase}
    _ = input_text_test_click(g, buf3, hex_upper)
    _ = input_text_test_type(g, buf3, hex_upper, "0aFgz9")
    testing.expect_eq(t, input_text_test_text(buf3), "0AF9", "hexadecimal digits, uppercased")
    _ = input_text_test_key(g, buf3, hex_upper, .Escape)

    buf4 : u8[32]
    no_blank :: InputTextTestField.{flags = ImGuiInputTextFlags_CharsNoBlank}
    _ = input_text_test_click(g, buf4, no_blank)
    _ = input_text_test_type(g, buf4, no_blank, "a b\tc\u{3000}d")
    testing.expect_eq(t, input_text_test_text(buf4), "abcd", "no blanks, the ideographic space included")
    _ = input_text_test_key(g, buf4, no_blank, .Escape)

    // Full-width digits become half-width in numeric fields
    buf5 : u8[32]
    _ = input_text_test_click(g, buf5, decimal)
    _ = input_text_test_type(g, buf5, decimal, "\u{FF11}\u{FF12}")
    testing.expect_eq(t, input_text_test_text(buf5), "12", "full-width digits made half-width")
    return .Ok
}

character_filter_unit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    state :: &g.input_text_state
    state.flags = 0
    c : u32 = 0x7F
    testing.expect(t, !input_text_filter_character(g, state, &c, null, null), "DEL is turned down")
    c = 0xE000
    testing.expect(t, !input_text_filter_character(g, state, &c, null, null), "the private use area too")
    c = 0xE000
    testing.expect(t, input_text_filter_character(g, state, &c, null, null, true), "unless it's pasted")
    c = cast[u32]('\t')
    testing.expect(t, !input_text_filter_character(g, state, &c, null, null), "a tab without AllowTabInput")
    state.flags = ImGuiInputTextFlags_AllowTabInput
    testing.expect(t, input_text_filter_character(g, state, &c, null, null), "a tab with it")
    c = cast[u32]('\n')
    testing.expect(t, !input_text_filter_character(g, state, &c, null, null), "a new line single-line")
    testing.expect(t, input_text_filter_character(g, state, &c, null, null, true), "pasted, it's taken")
    testing.expect_eq(t, c, cast[u32](' '), "as a space")
    state.flags = ImGuiInputTextFlags_Multiline
    c = cast[u32]('\n')
    testing.expect(t, input_text_filter_character(g, state, &c, null, null), "multi-line takes it")
    state.flags = ImGuiInputTextFlags_CharsDecimal
    g.platform_io.platform_locale_decimal_point = cast[u32](',')
    c = cast[u32]('.')
    testing.expect(t, input_text_filter_character(g, state, &c, null, null), "the point is taken")
    testing.expect_eq(t, c, cast[u32](','), "as the locale's")
    state.flags = 0
    return .Ok
}

/** What the callback tests' callbacks record and act on, on the heap: user_data points at it. */
InputTextCallbackLog :: struct {
    calls          : i32,
    last_event     : ImGuiInputTextFlags,
    last_key       : ImGuiKey,
    last_activated : bool,
    storage        : u8[..],
}

/** A CharFilter callback: turns 'a' into 'b', and turns down 'x' by returning 1. */
input_text_test_char_filter :: fn(data : ptr[mut ImGuiInputTextCallbackData]) -> i32 {
    log :: cast[ptr[mut InputTextCallbackLog]](data.user_data)
    log.calls += 1
    log.last_event = data.event_flag
    if data.event_char == cast[u32]('a') {
        data.event_char = cast[u32]('b')
    }
    return if data.event_char == cast[u32]('x') { 1 } else { 0 }
}

/** An Always/Completion/History/Edit callback: logs the event; on Tab, completes "he" to "hello". */
input_text_test_event_callback :: fn(data : ptr[mut ImGuiInputTextCallbackData]) -> i32 {
    log :: cast[ptr[mut InputTextCallbackLog]](data.user_data)
    log.calls += 1
    log.last_event = data.event_flag
    log.last_key = data.event_key
    log.last_activated = data.event_activated
    if data.event_flag == ImGuiInputTextFlags_CallbackCompletion {
        input_text_callback_data_insert_chars(data, data.cursor_pos, "llo")
    }
    if data.event_flag == ImGuiInputTextFlags_CallbackHistory {
        input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
        input_text_callback_data_insert_chars(
            data,
            0,
            if data.event_key == ImGuiKey.UpArrow { "previous" } else { "next" }
        )
        input_text_callback_data_select_all(data)
    }
    return 0
}

callbacks_filter_and_edit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    log :: new(InputTextCallbackLog)
    defer free(log)

    buf : u8[32]
    filter :: InputTextTestField.{
        flags = ImGuiInputTextFlags_CallbackCharFilter,
        callback = input_text_test_char_filter,
        user_data = cast[rawptr](log),
    }
    _ = input_text_test_click(g, buf, filter)
    _ = input_text_test_type(g, buf, filter, "axc")
    testing.expect_eq(t, input_text_test_text(buf), "bc", "the callback replaces and turns down characters")
    testing.expect_eq(t, log.calls, 3, "once a character")
    testing.expect_eq(t, log.last_event, ImGuiInputTextFlags_CallbackCharFilter, "as CharFilter")
    _ = input_text_test_key(g, buf, filter, .Escape)

    buf2 : u8[32]
    complete :: InputTextTestField.{
        flags = ImGuiInputTextFlags_CallbackCompletion | ImGuiInputTextFlags_CallbackHistory,
        callback = input_text_test_event_callback,
        user_data = cast[rawptr](log),
    }
    log.calls = 0
    _ = input_text_test_click(g, buf2, complete)
    _ = input_text_test_type(g, buf2, complete, "he")
    testing.expect_eq(t, log.calls, 0, "no completion or history event while typing")
    _ = input_text_test_key(g, buf2, complete, .Tab)
    testing.expect_eq(t, log.last_event, ImGuiInputTextFlags_CallbackCompletion, "Tab completes")
    testing.expect_eq(t, log.last_key, ImGuiKey.Tab, "with its key")
    testing.expect_eq(t, input_text_test_text(buf2), "hello", "the callback's insert_chars")
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect_eq(t, input_text_state_get_cursor_pos(state), 5, "the cursor after what it inserted")
    _ = input_text_test_key(g, buf2, complete, .UpArrow)
    testing.expect_eq(t, log.last_event, ImGuiInputTextFlags_CallbackHistory, "Up is history")
    testing.expect_eq(t, input_text_test_text(buf2), "previous", "the callback's text")
    testing.expect(t, input_text_state_has_selection(state), "selected by the callback")
    _ = input_text_test_key(g, buf2, complete, .Z, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf2), "hello", "the callback's edit is undone as one")
    _ = input_text_test_key(g, buf2, complete, .Escape)

    buf3 : u8[32]
    always :: InputTextTestField.{
        flags = ImGuiInputTextFlags_CallbackAlways | ImGuiInputTextFlags_CallbackEdit,
        callback = input_text_test_event_callback,
        user_data = cast[rawptr](log),
    }
    log.calls = 0
    _ = input_text_test_click(g, buf3, always)
    testing.expect(t, log.calls >= 1, "Always calls back each active frame")
    _ = input_text_test_type(g, buf3, always, "q")
    testing.expect_eq(t, log.last_event, ImGuiInputTextFlags_CallbackEdit, "an edit's frame calls back with Edit")
    _ = input_text_test_frame(g, buf3, always)
    testing.expect_eq(t, log.last_event, ImGuiInputTextFlags_CallbackAlways, "and Always otherwise")
    return .Ok
}

/** A Resize callback: grows the log's storage to the size asked, and hands it back as the buffer. */
input_text_test_resize_callback :: fn(data : ptr[mut ImGuiInputTextCallbackData]) -> i32 {
    log :: cast[ptr[mut InputTextCallbackLog]](data.user_data)
    if data.event_flag == ImGuiInputTextFlags_CallbackResize {
        log.calls += 1
        array_resize(&log.storage, cast[usize](data.buf_size))
        data.buf = log.storage[..]
    }
    return 0
}

a_resize_callback_grows_the_buffer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    log :: new(InputTextCallbackLog)
    defer free(log)
    defer array_free(&log.storage)
    array_resize(&log.storage, 4)

    field :: InputTextTestField.{
        flags = ImGuiInputTextFlags_CallbackResize,
        callback = input_text_test_resize_callback,
        user_data = cast[rawptr](log),
    }
    _ = input_text_test_click(g, log.storage[..], field)
    long :: "a text longer than four bytes"
    _ = input_text_test_type(g, log.storage[..], field, long)
    testing.expect(t, log.calls >= 1, "the callback was asked to resize")
    testing.expect(t, log.storage.count >= long.count + 1, "the storage grew")
    testing.expect_eq(t, input_text_test_text(log.storage[..]), long, "and holds the whole text")
    return .Ok
}

a_hint_shows_while_empty #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[16]
    field :: InputTextTestField.{hint = "type here"}
    _ = input_text_test_frame(g, buf, field)
    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "x")
    testing.expect_eq(t, input_text_test_text(buf), "x", "a field with a hint edits as any")
    return .Ok
}

clicking_elsewhere_lets_go_and_keeps_the_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[16]
    field :: InputTextTestField.{}
    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "kept")
    _ = input_text_test_frame(g, buf, field, f32.[200, 190], true)
    _ = input_text_test_frame(g, buf, field, f32.[200, 190], false)
    testing.expect_eq(t, g.active_id, 0, "a click outside lets go")
    testing.expect_eq(t, input_text_test_text(buf), "kept", "the text stays")

    // Coming back recycles the state: the cursor is where it was, undo too
    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_key(g, buf, field, .Z, ImGuiMod_Ctrl)
    testing.expect_eq(t, input_text_test_text(buf), "kep", "the undo stack is kept for the same field")
    return .Ok
}

double_click_selects_a_word #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    buf : u8[32]
    field :: InputTextTestField.{}
    _ = input_text_test_click(g, buf, field)
    _ = input_text_test_type(g, buf, field, "first second")
    rect :: input_text_test_rect(g, buf, field)
    at :: f32.[rect.min.x + 6, rect.min.y + 6]
    _ = input_text_test_frame(g, buf, field, at, true)
    _ = input_text_test_frame(g, buf, field, at, false)
    _ = input_text_test_frame(g, buf, field, at, true)
    _ = input_text_test_frame(g, buf, field, at, false)
    state :: testing.require_some(t, get_input_text_state(g, g.active_id), "the active field has the state")?
    testing.expect_eq(t, input_text_state_get_selection_start(state), 0, "from the word's start")
    testing.expect_eq(t, input_text_state_get_selection_end(state), 5, "to its end, the Mac's move on any OS")
    return .Ok
}

line_index_and_lower_bound #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    values :: i32.[0, 4, 9, 9, 12]
    testing.expect_eq(t, im_lower_bound_int(values[..], -1), 0, "before them all")
    testing.expect_eq(t, im_lower_bound_int(values[..], 4), 1, "an equal one")
    testing.expect_eq(t, im_lower_bound_int(values[..], 9), 2, "the first of equal ones")
    testing.expect_eq(t, im_lower_bound_int(values[..], 10), 4, "between")
    testing.expect_eq(t, im_lower_bound_int(values[..], 13), 5, "past them all")

    ui :: new_input_text_ui()
    defer free_ui(ui)
    g :: ui.g
    index : ImGuiTextIndex
    defer array_free(&index.offsets)
    text :: "ab\ncd\n"
    lines :: input_text_line_index_build(g, ImGuiInputTextFlags_Multiline, &index, text, text.count, 0, INT_MAX, null)
    testing.expect_eq(t, lines, 3, "a trailing new line starts a line")
    testing.expect_eq(t, index.offsets.count, 3, "each indexed")
    array_resize(&index.offsets, 0)
    zeroed :: "x\ny\0junk"
    built_end : usize = 0
    zeroed_lines :: input_text_line_index_build(
        g,
        ImGuiInputTextFlags_Multiline,
        &index,
        zeroed,
        null,
        0,
        INT_MAX,
        &built_end
    )
    testing.expect_eq(t, zeroed_lines, 2, "the inactive path stops at the terminator")
    testing.expect_eq(t, built_end, 3, "and gives its offset")
    array_resize(&index.offsets, 0)
    testing.expect_eq(
        t,
        input_text_line_index_build(g, ImGuiInputTextFlags_Multiline, &index, text, text.count, 0, 0, null),
        3,
        "lines past the most asked are counted"
    )
    testing.expect_eq(t, index.offsets.count, 1, "but not indexed")
    return .Ok
}
