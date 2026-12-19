package imgui_test_suite

import runtime from "base:runtime"
import strings from "std:strings"
import testing from "std:testing"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_widgets_inputtext.cpp: Copyright (c) 2018-2026
 * Omar Cornut, MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of. Upstream's Str is the driver's TestStr, and
 * InputText over one is input_text_str (driver_inputtext.hsc).
 */

/*
 * Ideas/Specs for future tests
 * It is important we take the habit to write those down.
 * - Even if we don't implement the test right away: they allow us to remember edge cases and interesting things to
 *   test.
 * - Even if they will be hard to actually implement/automate, they still allow us to manually check things.
 * TODO: Tests: InputText: read-only + callback (#4762)
 * TODO: Tests: InputTextMultiline(): (ImDrawList) position of text (#4794)
 */

// [SECTION] Helpers

/** What every InputText test needs: the widget tests' sections, InputText, and the Text and Main widgets beside it. */
INPUT_TEXT_TESTS_PORTED :: WIDGET_TESTS_PORTED
    && imgui.WIDGETS_INPUT_TEXT_PORTED
    && imgui.WIDGETS_TEXT_PORTED
    && imgui.WIDGETS_MAIN_PORTED

/** StrVars: a test's one string. */
StrVars :: struct {
    str : TestStr,
}

/** StrVars' destructor. */
str_vars_free :: fn(vars : ptr[mut StrVars]) {
    test_str_free(&vars.str)
}

/** strlen() of a C string in a byte buffer. */
c_string_length :: fn(buffer : u8[]) -> i32 {
    return cast[i32](c_string(buffer).count)
}

/** strcat(): text appended to the C string in a byte buffer, cut to leave room for its 0. */
buffer_append :: fn(buf : mut u8[], text : string) {
    length :: c_string(buf).count
    bytes :: string_bytes(text)
    end := length
    for c in bytes {
        if end + 1 >= buf.count || end >= buf.count {
            break
        }
        buf[end] = c
        end += 1
    }
    if end < buf.count {
        buf[end] = 0
    }
}

/** memcpy() of one byte buffer into another, as many bytes as both have. */
buffer_copy :: fn(dst : mut u8[], src : u8[]) {
    for i in 0..<min(dst.count, src.count) {
        dst[i] = src[i]
    }
}

/**
 * Let a test's Ctrl chords mean Ctrl: upstream defaults io.ConfigMacOSXBehaviors to true on macOS, where its shortcuts
 * are Cmd's, and the suite's tests press Ctrl.
 */
use_ctrl_shortcuts :: fn(ctx : ptr[mut ImGuiTestContext]) {
    ctx.ui_context.io.config_mac_osx_behaviors = false
}

// [SECTION] widgets_inputtext_basic

/** Test InputText widget */
widgets_inputtext_basic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_basic",
            gui_func = widgets_inputtext_basic_gui,
            test_func = widgets_inputtext_basic_test,
        }
    )
}

widgets_inputtext_basic_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text(
        g,
        "InputText",
        vars.str_1,
        if vars.bool_1 { imgui.ImGuiInputTextFlags_ReadOnly } else { imgui.ImGuiInputTextFlags_None }
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_basic_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    state :: &g.input_text_state
    use_ctrl_shortcuts(ctx)

    set_ref(ctx, "Test Window")

    for step in 0..<2 {
        g.io.config_input_text_enter_keep_active = step == 1
        yield(ctx)

        // Insert
        buffer_set(vars.str_1, "Hello")
        item_click(ctx, "InputText")
        key_chars_append_enter(ctx, "World123\u{A9}")
        im_check_str_eq(ctx, c_string(vars.str_1), "HelloWorld123\u{A9}")?
        im_check_eq(ctx, state.text_len, 15)?
        // IM_CHECK_EQ(state.CurLenW, 14);

        // Delete
        item_click(ctx, "InputText")
        key_press(ctx, key(.End))
        // Select last two characters
        key_press(ctx, imgui.ImGuiMod_Shift | key(.LeftArrow), 2)
        // Delete selection and two more characters
        key_press(ctx, key(.Backspace), 3)
        key_press(ctx, key(.Enter))
        im_check_str_eq(ctx, c_string(vars.str_1), "HelloWorld")?
        im_check_eq(ctx, state.text_len, 10)?
        /*
         * IM_CHECK_EQ(state.CurLenW, 10);
         * In case of io.ConfigInputTextEnterKeepActive
         */
        key_press(ctx, key(.Escape))

        // Insert, Cancel
        item_click(ctx, "InputText")
        key_press(ctx, key(.End))
        key_chars(ctx, "XXXXX")
        key_press(ctx, key(.Escape))
        im_check_str_eq(ctx, c_string(vars.str_1), "HelloWorld")?
        im_check_eq(ctx, state.text_len, 10)?
        // IM_CHECK_EQ(state.CurLenW, 10);

        // Delete, Cancel
        item_click(ctx, "InputText")
        key_press(ctx, key(.End))
        key_press(ctx, key(.Backspace), 5)
        key_press(ctx, key(.Escape))
        im_check_str_eq(ctx, c_string(vars.str_1), "HelloWorld")?
        im_check_eq(ctx, state.text_len, 10)?
        // IM_CHECK_EQ(state.CurLenW, 10);

        // Read-only mode
        buffer_set(vars.str_1, "Some read-only text.")
        vars.bool_1 = true
        yield(ctx)
        item_click(ctx, "InputText")
        // <-- Should be unused while read-only. (ImVector::clear() frees its memory.)
        runtime.array_free(&state.text_a)
        key_chars_append_enter(ctx, "World123")
        /*
         * Upstream compares buf with vars.Str1, which are the same buffer: the port checks the text the buffer should
         * still hold.
         */
        im_check_str_eq(ctx, c_string(vars.str_1), "Some read-only text.")?
        im_check_eq(ctx, state.text_len, 20)?
        // IM_CHECK_EQ(state.CurLenW, 20);

        /*
         * Disable Read-only flag while active and while state->TextA was not used (#9354)
         * <-- Should be unused while read-only.
         */
        runtime.array_free(&state.text_a)
        state.text_len = 0
        item_click(ctx, "InputText")
        /*
         * Upstream checks here that TextA is still cleared (IM_CHECK(state.TextA.Data == NULL)): it leaves TextA alone
         * while a field is read-only. The port copies a read-only field's text into text_a every frame it's active
         * (input_text_state_load_read_only_text, as its text_src can't view the caller's buffer), so the click has
         * filled it again, and the check doesn't hold by design. The rest checks that turning read-only off keeps
         * the text.
         */
        vars.bool_1 = false
        yield(ctx, 2)
        im_check_str_eq(ctx, c_string(vars.str_1), "Some read-only text.")?
        im_check_eq(ctx, state.text_len, 20)?

        // Space as key (instead of Space as character) -> check not conflicting with Nav Activate (#4552)
        vars.bool_1 = false
        item_click(ctx, "InputText")
        key_chars_replace(ctx, "Hello")
        im_check(ctx, imgui.get_active_id(g) == get_id(ctx, "InputText"))?
        // Should not add text, should not validate
        key_press(ctx, key(.Space))
        im_check(ctx, imgui.get_active_id(g) == get_id(ctx, "InputText"))?
        im_check_str_eq(ctx, c_string(vars.str_1), "Hello")?
    }
    return .Ok
}

// [SECTION] widgets_inputtext_undo_redo

/** widgets_inputtext_undo_redo's variables. */
InputTextUndoRedoVars :: struct {
    str_1 : u8[256],
    str_large : u8[..],
}

/** InputTextUndoRedoVars' destructor. */
input_text_undo_redo_vars_free :: fn(vars : ptr[mut InputTextUndoRedoVars]) {
    runtime.array_free(&vars.str_large)
}

/** Test InputText undo/redo ops, in particular related to issue we had with stb_textedit undo/redo buffers */
widgets_inputtext_undo_redo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_undo_redo",
            gui_func = widgets_inputtext_undo_redo_gui,
            test_func = widgets_inputtext_undo_redo_test,
        },
        InputTextUndoRedoVars.{},
        input_text_undo_redo_vars_free
    )
}

widgets_inputtext_undo_redo_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextUndoRedoVars](ctx)
    if vars.str_large.count == 0 {
        runtime.array_resize(&vars.str_large, 10000)
    }
    imgui.set_next_window_size(g, f32.[imgui.get_font_size(g) * 50, 0.0])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text(g, "strlen() = %", c_string_length(vars.str_large[0..<vars.str_large.count]))
    _ = imgui.input_text(g, "Other", vars.str_1, imgui.ImGuiInputTextFlags_None)
    _ = imgui.input_text_multiline(
        g,
        "InputText",
        vars.str_large[0..<vars.str_large.count],
        f32.[-1, imgui.get_font_size(g) * 20],
        imgui.ImGuiInputTextFlags_None
    )
    imgui.end(g)
    // DebugInputTextState();
    return .Ok
}

widgets_inputtext_undo_redo_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // https://github.com/nothings/stb/issues/321
    vars :: get_vars[InputTextUndoRedoVars](ctx)
    g :: ctx.ui_context
    use_ctrl_shortcuts(ctx)

    /*
     * Start with a 350 characters buffer.
     * For this test we don't inject the characters via pasting or key-by-key in order to precisely control the
     * undo/redo state.
     */
    if vars.str_large.count == 0 {
        runtime.array_resize(&vars.str_large, 10000)
    }
    im_check_eq(ctx, c_string_length(vars.str_large[0..<vars.str_large.count]), 0)?
    for n in 0..<10 {
        buffer_append(vars.str_large[0..<vars.str_large.count], "xxxxxxx abcdefghijklmnopqrstuvwxyz\n")
    }
    im_check_eq(ctx, c_string_length(vars.str_large[0..<vars.str_large.count]), 350)?

    set_ref(ctx, "Test Window")
    // This is to ensure stb_textedit_clear_state() gets called (clear the undo buffer, etc.)
    item_click(ctx, "Other")
    item_click(ctx, "InputText")

    input_text_state :: &g.input_text_state
    undo_state :: &input_text_state.stb.undostate
    im_check_eq(ctx, input_text_state.id, g.active_id)?
    im_check_eq(ctx, cast[i32](undo_state.undo_point), 0)?
    im_check_eq(ctx, undo_state.undo_char_point, 0)?
    im_check_eq(ctx, cast[i32](undo_state.redo_point), imgui.IMSTB_TEXTEDIT_UNDOSTATECOUNT)?
    im_check_eq(ctx, undo_state.redo_char_point, imgui.IMSTB_TEXTEDIT_UNDOCHARCOUNT)?
    // Test designed for this value
    im_check_eq(ctx, cast[i32](imgui.IMSTB_TEXTEDIT_UNDOCHARCOUNT), 999)?

    /*
     * Insert 350 characters via 10 paste operations
     * We use paste operations instead of key-by-key insertion so we know our undo buffer will contains 10 undo points.
     */
    /*
     * const char line_buf[26+8+1+1] = "xxxxxxx abcdefghijklmnopqrstuvwxyz\n"; // 8+26+1 = 35
     * ImGui::SetClipboardText(line_buf);
     * IM_CHECK(strlen(line_buf) == 35);
     * ctx->KeyPress(ImGuiMod_Ctrl | ImGuiKey_V, 10);
     */

    /*
     * Select all, copy, paste 3 times
     * Select all
     */
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    // Copy
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.C))
    // Go to end, clear selection
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.End))
    sleep_standard(ctx)
    for n in 0..<3 {
        // Paste append three times
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.V))
        sleep_standard(ctx)
    }
    len := c_string_length(vars.str_large[0..<vars.str_large.count])
    im_check_eq(ctx, len, 350 * 4)?
    im_check_eq(ctx, cast[i32](undo_state.undo_point), 3)?
    im_check_eq(ctx, undo_state.undo_char_point, 0)?

    // Undo x2
    im_check(ctx, cast[i32](undo_state.redo_point) == imgui.IMSTB_TEXTEDIT_UNDOSTATECOUNT)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    len = c_string_length(vars.str_large[0..<vars.str_large.count])
    im_check_eq(ctx, len, 350 * 2)?
    im_check_eq(ctx, cast[i32](undo_state.undo_point), 1)?
    im_check_eq(ctx, cast[i32](undo_state.redo_point), imgui.IMSTB_TEXTEDIT_UNDOSTATECOUNT - 2)?
    im_check_eq(ctx, undo_state.redo_char_point, imgui.IMSTB_TEXTEDIT_UNDOCHARCOUNT - 350 * 2)?

    // Undo x1 should call stb_textedit_discard_redo()
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    len = c_string_length(vars.str_large[0..<vars.str_large.count])
    im_check_eq(ctx, len, 350 * 1)?
    return .Ok
}

// [SECTION] widgets_inputtext_undo_reset

/** Test undo stack reset when contents change while widget is inactive. (#4947's second bug, #2890) */
widgets_inputtext_undo_reset #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_undo_reset",
            gui_func = widgets_inputtext_undo_reset_gui,
            test_func = widgets_inputtext_undo_reset_test,
        },
        StrVars.{},
        str_vars_free
    )
}

widgets_inputtext_undo_reset_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[StrVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = input_text_str(g, "Field1", &vars.str, imgui.ImGuiInputTextFlags_CallbackHistory)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_undo_reset_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[StrVars](ctx)
    stb :: g.input_text_state.stb

    set_ref(ctx, "Test Window")
    item_click(ctx, "Field1")
    key_chars_append(ctx, "Hello, world!")
    im_check_gt(ctx, cast[i32](stb.undostate.undo_point), 0)?
    key_press(ctx, key(.Escape))
    test_str_set(&vars.str, "Foobar")
    item_click(ctx, "Field1")
    im_check_eq(ctx, cast[i32](stb.undostate.undo_point), 0)?
    return .Ok
}

// [SECTION] widgets_inputtext_undo_callback

/** widgets_inputtext_undo_callback's callback: History inserts ", world!" at the cursor. */
widgets_inputtext_undo_callback_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackHistory {
        imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, ", world!")
    }
    return 0
}

/** Test undo/redo operations with modifications from callback. (#4947, #4949) */
widgets_inputtext_undo_callback #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_undo_callback",
            gui_func = widgets_inputtext_undo_callback_gui,
            test_func = widgets_inputtext_undo_callback_test,
        },
        StrVars.{},
        str_vars_free
    )
}

widgets_inputtext_undo_callback_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[StrVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = input_text_str(
        g,
        "Field1",
        &vars.str,
        imgui.ImGuiInputTextFlags_CallbackHistory,
        widgets_inputtext_undo_callback_callback
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_undo_callback_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[StrVars](ctx)
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field1")
    key_chars_append(ctx, "Hello")
    // Trigger modification from callback.
    key_press(ctx, key(.DownArrow))
    im_check_str_eq(ctx, test_str_c_str(&vars.str), "Hello, world!")?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, test_str_c_str(&vars.str), "Hello")?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Y))
    im_check_str_eq(ctx, test_str_c_str(&vars.str), "Hello, world!")?
    return .Ok
}

// [SECTION] widgets_inputtext_undo_selection

/**
 * Undo/redo with forward and backward UTF-8 selections remains collapsed after restoring text.
 * Initially aiming to test https://github.com/nothings/stb/commit/2ccb29a4eee06ac97f7e846d50a160893577a339
 * but actually the different is not observable from the ImGui layer as our wrapper already did that.
 */
widgets_inputtext_undo_selection #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // DebugTextEncoding is in the metrics section
    needs(t, INPUT_TEXT_TESTS_PORTED && imgui.IMGUI_METRICS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_undo_selection",
            gui_func = widgets_inputtext_undo_selection_gui,
            test_func = widgets_inputtext_undo_selection_test,
        }
    )
}

widgets_inputtext_undo_selection_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.input_text(g, "Field", ctx.generic_vars.str_1)

    // 2-bytes + 2-bytes, random characters
    imgui.debug_text_encoding(g, "\u{e9}\u{3a9}")

    imgui.end(g)
    return .Ok
}

widgets_inputtext_undo_selection_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")

    key_chars_replace(ctx, "A")
    imgui.set_clipboard_text(g, "\u{e9}\u{3a9}")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.V))

    state :: imgui.get_input_text_state(g, get_id(ctx, "Field")) or_return im_check(ctx, false)
    im_check_str_eq(ctx, c_string(ctx.generic_vars.str_1), "A\u{e9}\u{3a9}")?
    for reverse in 0..<2 {
        key_press(ctx, key(if reverse != 0 { .End } else { .Home }))
        key_press(ctx, imgui.ImGuiMod_Shift | key(if reverse != 0 { .Home } else { .End }))
        im_check(ctx, imgui.input_text_state_has_selection(state))?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
        im_check_str_eq(ctx, c_string(ctx.generic_vars.str_1), "A")?
        im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 1)?
        im_check_eq(ctx, imgui.input_text_state_get_selection_start(state), 1)?
        im_check_eq(ctx, imgui.input_text_state_get_selection_end(state), 1)?
        key_press(ctx, key(if reverse != 0 { .End } else { .Home }))
        key_press(ctx, imgui.ImGuiMod_Shift | key(if reverse != 0 { .Home } else { .End }))
        im_check(ctx, imgui.input_text_state_has_selection(state))?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Y))
        im_check_str_eq(ctx, c_string(ctx.generic_vars.str_1), "A\u{e9}\u{3a9}")?
        im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 5)?
        im_check_eq(ctx, imgui.input_text_state_get_selection_start(state), 5)?
        im_check_eq(ctx, imgui.input_text_state_get_selection_end(state), 5)?
    }
    return .Ok
}

// [SECTION] widgets_inputtext_text_ownership

/** Test InputText vs user ownership of data */
widgets_inputtext_text_ownership #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // LogToBuffer and LogFinish are in the logging section
    needs(t, INPUT_TEXT_TESTS_PORTED && imgui.IMGUI_LOGGING_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_text_ownership",
            gui_func = widgets_inputtext_text_ownership_gui,
            test_func = widgets_inputtext_text_ownership_test,
        }
    )
}

widgets_inputtext_text_ownership_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.log_to_buffer(g, -1)
    // Remove label to simplify the capture/comparison
    _ = imgui.input_text(g, "##InputText", vars.str_1)
    buffer_set(vars.str_2, imgui.text_buffer_c_str(&g.log_buffer))
    imgui.log_finish(g)
    imgui.text(g, "Captured: \"%\"", c_string(vars.str_2))
    imgui.end(g)
    return .Ok
}

widgets_inputtext_text_ownership_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    im_check_str_eq(ctx, c_string(vars.str_2), "{ }")?
    buffer_set(vars.str_1, "Hello")
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_2), "{ Hello }")?
    item_click(ctx, "##InputText")
    key_chars_append(ctx, "1")
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello1")?
    im_check_str_eq(ctx, c_string(vars.str_2), "{ Hello1 }")?

    // Because the item is active, it owns the source data, so:
    buffer_set(vars.str_1, "Overwritten")
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello1")?
    im_check_str_eq(ctx, c_string(vars.str_2), "{ Hello1 }")?

    // Test ImGuiInputTextState::ReloadUserBufXXX functions (#2890)
    buffer_set(vars.str_1, "OverwrittenAgain")
    input_state :: imgui.get_input_text_state(g, get_id(ctx, "##InputText")) or_return im_check(ctx, false)
    imgui.input_text_state_reload_user_buf_and_select_all(input_state)
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), "OverwrittenAgain")?
    im_check_str_eq(ctx, c_string(vars.str_2), "{ OverwrittenAgain }")?

    // Verify reverted value
    key_press(ctx, key(.Escape))
    im_check_eq(ctx, g.active_id, 0)?
    // ReloadUserBufAndSelectAll() shouldn't have overrided revert
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello")?

    /*
     * At his point the InputTextState->ID should be holding on the last active state,
     * so we verify that InputText() is picking up external changes.
     */
    buffer_set(vars.str_1, "Hello2")
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello2")?
    im_check_str_eq(ctx, c_string(vars.str_2), "{ Hello2 }")?
    return .Ok
}

// [SECTION] widgets_inputtext_id_conflict

/** Test that InputText doesn't go havoc when activated via another item */
widgets_inputtext_id_conflict #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        INPUT_TEXT_TESTS_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_id_conflict",
            gui_func = widgets_inputtext_id_conflict_gui,
            test_func = widgets_inputtext_id_conflict_test,
        }
    )
}

widgets_inputtext_id_conflict_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[imgui.get_font_size(g) * 50, 0.0])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if vars.step == 0 {
        if ctx.frame_count < 50 {
            _ = imgui.button(g, "Hello")
        }
        else {
            _ = imgui.input_text(g, "Hello", vars.str_1)
        }
    }
    if vars.step == 1 {
        if vars.int_1 == 0 {
            if imgui.begin_combo(g, "Hello", "Previews") {
                _ = imgui.selectable(g, "Dummy")
                imgui.end_combo(g)
            }
        }
        else {
            _ = imgui.input_int(g, "Hello", &vars.int_1, 0, 100, imgui.ImGuiInputTextFlags_CharsNoBlank)
        }
    }
    if vars.step == 2 {
        _ = imgui.input_text_multiline(g, "Hello", vars.str_1, f32.[0, 0])
    }
    imgui.end(g)
    return .Ok
}

widgets_inputtext_id_conflict_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)

    // Toggling from Button() to InputText()
    set_ref(ctx, "Test Window")
    item_hold_for_frames(ctx, "Hello", 100)
    item_click(ctx, "Hello")
    state := imgui.get_input_text_state(g, get_id(ctx, "Hello")) or_return im_check(ctx, false)
    im_check(ctx, state.stb.single_line == 1)?

    // Toggling from InputInt() to BeginCombo() (#6304)
    vars.step = 1
    vars.int_1 = 1
    yield(ctx)
    item_click(ctx, "Hello")
    key_chars_replace(ctx, "0")
    yield(ctx, 2)

    // Toggling from single to multiline is a little bit ill-defined
    vars.step = 2
    yield(ctx)
    item_click(ctx, "Hello")
    state = imgui.get_input_text_state(g, get_id(ctx, "Hello")) or_return im_check(ctx, false)
    im_check(ctx, state.stb.single_line == 0)?
    return .Ok
}

// [SECTION] widgets_inputtext_tab_double_insertion

/** Test that InputText doesn't append two tab characters if the backend supplies both tab key and character */
widgets_inputtext_tab_double_insertion #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_tab_double_insertion",
            gui_func = widgets_inputtext_tab_double_insertion_gui,
            test_func = widgets_inputtext_tab_double_insertion_test,
        }
    )
}

widgets_inputtext_tab_double_insertion_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text(g, "Field", vars.str_1, imgui.ImGuiInputTextFlags_AllowTabInput)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_tab_double_insertion_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    imgui.io_add_input_character(&ctx.ui_context.io, cast[u32]('\t'))
    key_press(ctx, key(.Tab))
    im_check_str_eq(ctx, c_string(vars.str_1), "\t")?
    return .Ok
}

// [SECTION] widgets_inputtext_esc_revert

/** Test input clearing action (ESC key) being undoable (#3008). */
widgets_inputtext_esc_revert #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_esc_revert",
            gui_func = widgets_inputtext_esc_revert_gui,
            test_func = widgets_inputtext_esc_revert_test,
        }
    )
}

widgets_inputtext_esc_revert_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, vars.use_mixed_value)
    _ = imgui.input_text(g, "Field", vars.str_1)
    imgui.pop_item_flag(g)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_esc_revert_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    for step in 0..<4 {
        log_debug(ctx, "STEP %", step)
        initial_value :: if (step & 1) == 0 { "" } else { "initial" }
        vars.use_mixed_value = (step & 2) != 0
        if vars.use_mixed_value {
            continue
        }

        buffer_set(vars.str_1, initial_value)
        set_ref(ctx, "Test Window")
        item_input(ctx, "Field")
        key_chars_replace(ctx, "text")
        im_check_str_eq(ctx, c_string(vars.str_1), "text")?
        // Reset input to initial value.
        key_press(ctx, key(.Escape))
        im_check_str_eq(ctx, c_string(vars.str_1), initial_value)?
        item_input(ctx, "Field")
        // Undo
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
        im_check_str_eq(ctx, c_string(vars.str_1), "text")?
        // Unfocus otherwise test_n==1 strcpy will fail
        key_press(ctx, key(.Enter))
    }
    return .Ok
}

// [SECTION] widgets_inputtext_esc_clear

/**
 * Test ImGuiInputTextFlags_EscapeClearsAll (#5688)
 * FIXME-TESTS: Possible edge cases when mismatch of internal vs user buffer.
 */
widgets_inputtext_esc_clear #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_esc_clear",
            gui_func = widgets_inputtext_esc_clear_gui,
            test_func = widgets_inputtext_esc_clear_test,
        }
    )
}

widgets_inputtext_esc_clear_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    ret_val :: imgui.input_text(g, "InputText", vars.str_1, imgui.ImGuiInputTextFlags_EscapeClearsAll)
    test_generic_item_status_query_inc(g, &vars.status, ret_val)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_esc_clear_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "InputText")
    key_chars(ctx, "H")
    key_chars(ctx, "ello")
    im_check_ge(ctx, vars.status.ret_value, 2)?
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello")?
    test_generic_item_status_clear(&vars.status)

    // First ESC press clears buffer, notify of change if any
    key_press(ctx, key(.Escape))
    im_check_eq(ctx, vars.status.ret_value, 1)?
    im_check_eq(ctx, vars.status.deactivated, 0)?
    im_check_str_eq(ctx, c_string(vars.str_1), "")?
    im_check_eq(ctx, g.active_id, get_id(ctx, "InputText"))?
    test_generic_item_status_clear(&vars.status)

    // Second ESC deactivate item
    key_press(ctx, key(.Escape))
    im_check_eq(ctx, vars.status.ret_value, 0)?
    im_check_eq(ctx, vars.status.deactivated, 1)?
    im_check_str_eq(ctx, c_string(vars.str_1), "")?
    im_check_eq(ctx, g.active_id, 0)?
    return .Ok
}

// [SECTION] widgets_inputtext_cursor

/** widgets_inputtext_cursor's, widgets_inputtext_cursor_prevnext_words', and others' variables. */
InputTextCursorVars :: struct {
    str : TestStr,
    /*int Cursor = 0;*/
    line_count : i32 = 10,
    password : TestStr,
}

/** InputTextCursorVars' destructor. */
input_text_cursor_vars_free :: fn(vars : ptr[mut InputTextCursorVars]) {
    test_str_free(&vars.str)
    test_str_free(&vars.password)
}

/**
 * Test input text multiline cursor movement: left, up, right, down, origin, end, ctrl+origin, ctrl+end, page up, page
 * down
 * Test on multi-byte characters, first-line selection, and empty buffers
 * TODO Test input text multiline cursor with selection: left, up, right, down, origin, end, ctrl+origin, ctrl+end,
 * page up, page down
 * TODO Test input text multiline scroll movement only: ctrl + (left, up, right, down)
 * TODO Test input text multiline page up/page down history ?
 */
widgets_inputtext_cursor #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_cursor",
            gui_func = widgets_inputtext_cursor_gui,
            test_func = widgets_inputtext_cursor_test,
        },
        InputTextCursorVars.{},
        input_text_cursor_vars_free
    )
}

widgets_inputtext_cursor_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCursorVars](ctx)

    height :: cast[f32](vars.line_count) * 0.5 * imgui.get_font_size(g)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = input_text_multiline_str(g, "Field", &vars.str, f32.[300, height], imgui.ImGuiInputTextFlags_EnterReturnsTrue)
    match imgui.get_input_text_state(g, get_id(ctx, "//Test Window/Field")) {
        case Some(state) => imgui.text(g, "Stb Cursor: %", state.stb.cursor)
        case None => {}
    }
    imgui.end(g)
    return .Ok
}

/** SetCursorPosition(): the stb cursor put somewhere, forgetting the column Up and Down keep. */
inputtext_set_cursor_position :: fn(stb : ptr[mut imgui.ImStbTexteditState], cursor : i32) {
    stb.cursor = cursor
    stb.has_preferred_x = 0
}

widgets_inputtext_cursor_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCursorVars](ctx)
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")

    test_str_clear(&vars.str)
    char_count_per_line :: 10
    for n in 0..<vars.line_count {
        // \n is part of our char_count_per_line
        for c in 0..<char_count_per_line - 1 {
            storage : u8[16]
            test_str_append(&vars.str, format_into(storage, "%", n))
        }
        if n < vars.line_count - 1 {
            test_str_append(&vars.str, "\n")
        }
    }

    item_input(ctx, "Field")

    state :: imgui.get_input_text_state(g, get_id(ctx, "Field")) or_return im_check(ctx, false)
    stb :: state.stb
    im_check_eq(ctx, state.line_count, vars.line_count)?
    // vars.Cursor = stb.cursor;

    page_size :: (vars.line_count / 2) - 1

    cursor_pos_begin_of_first_line :: 0
    cursor_pos_end_of_first_line :: char_count_per_line - 1
    cursor_pos_middle_of_first_line :: char_count_per_line / 2
    cursor_pos_end_of_last_line :: test_str_length(&vars.str)
    cursor_pos_begin_of_last_line :: cursor_pos_end_of_last_line - char_count_per_line + 1
    // const int cursor_pos_middle_of_last_line = cursor_pos_end_of_last_line - char_count_per_line / 2;
    cursor_pos_middle :: test_str_length(&vars.str) / 2

    // Do all the test twice: with no trailing \n, and with.
    for i in 0..<2 {
        has_trailing_line_feed :: i == 1
        if has_trailing_line_feed {
            inputtext_set_cursor_position(stb, cursor_pos_end_of_last_line)
            key_chars_append(ctx, "\n")
        }
        eof :: test_str_length(&vars.str)

        // Begin of File
        inputtext_set_cursor_position(stb, 0)
        key_press(ctx, key(.UpArrow))
        im_check_eq(ctx, stb.cursor, 0)?
        inputtext_set_cursor_position(stb, 0)
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, stb.cursor, 0)?
        inputtext_set_cursor_position(stb, 0)
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, stb.cursor, char_count_per_line)?
        inputtext_set_cursor_position(stb, 0)
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, stb.cursor, 1)?

        // End of first line
        inputtext_set_cursor_position(stb, cursor_pos_end_of_first_line)
        key_press(ctx, key(.UpArrow))
        // stb_textedit 1.15: Up on the first row moves to its start.
        im_check_eq(ctx, stb.cursor, 0)?
        inputtext_set_cursor_position(stb, cursor_pos_end_of_first_line)
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_first_line - 1)?
        inputtext_set_cursor_position(stb, cursor_pos_end_of_first_line)
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_first_line + char_count_per_line)?
        inputtext_set_cursor_position(stb, cursor_pos_end_of_first_line)
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_first_line + 1)?

        // Begin of last line
        inputtext_set_cursor_position(stb, cursor_pos_begin_of_last_line)
        key_press(ctx, key(.UpArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_begin_of_last_line - char_count_per_line)?
        inputtext_set_cursor_position(stb, cursor_pos_begin_of_last_line)
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_begin_of_last_line - 1)?
        inputtext_set_cursor_position(stb, cursor_pos_begin_of_last_line)
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, stb.cursor, if has_trailing_line_feed { eof } else { cursor_pos_end_of_last_line })?
        inputtext_set_cursor_position(stb, cursor_pos_begin_of_last_line)
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_begin_of_last_line + 1)?

        // End of last line
        inputtext_set_cursor_position(stb, cursor_pos_end_of_last_line)
        key_press(ctx, key(.UpArrow))
        // Issue #6000
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_last_line - char_count_per_line)?
        inputtext_set_cursor_position(stb, cursor_pos_end_of_last_line)
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_last_line - 1)?
        inputtext_set_cursor_position(stb, cursor_pos_end_of_last_line)
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, stb.cursor, if has_trailing_line_feed { eof } else { cursor_pos_end_of_last_line })?
        inputtext_set_cursor_position(stb, cursor_pos_end_of_last_line)
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_last_line + (if has_trailing_line_feed { 1 } else { 0 }))?

        // In the middle of the content
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, key(.UpArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_middle - char_count_per_line)?
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_middle - 1)?
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, key(.DownArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_middle + char_count_per_line)?
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, stb.cursor, cursor_pos_middle + 1)?

        // Home/End to go to beginning/end of the line
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, key(.Home))
        im_check_eq(ctx, stb.cursor, ((vars.line_count / 2) - 1) * char_count_per_line)?
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, key(.End))
        im_check_eq(ctx, stb.cursor, (vars.line_count / 2) * char_count_per_line - 1)?

        // Ctrl+Home/End to go to beginning/end of the text
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
        im_check_eq(ctx, stb.cursor, 0)?
        inputtext_set_cursor_position(stb, cursor_pos_middle)
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.End))
        im_check_eq(ctx, stb.cursor, cursor_pos_end_of_last_line + (if has_trailing_line_feed { 1 } else { 0 }))?

        // PageUp/PageDown
        inputtext_set_cursor_position(stb, cursor_pos_begin_of_first_line)
        key_press(ctx, key(.PageDown))
        im_check_eq(ctx, stb.cursor, cursor_pos_begin_of_first_line + char_count_per_line * page_size)?
        key_press(ctx, key(.PageUp))
        im_check_eq(ctx, stb.cursor, cursor_pos_begin_of_first_line)?

        inputtext_set_cursor_position(stb, cursor_pos_middle_of_first_line)
        key_press(ctx, key(.PageDown))
        im_check_eq(ctx, stb.cursor, cursor_pos_middle_of_first_line + char_count_per_line * page_size)?
        key_press(ctx, key(.PageDown))
        im_check_eq(ctx, stb.cursor, cursor_pos_middle_of_first_line + char_count_per_line * page_size * 2)?
        key_press(ctx, key(.PageDown))
        im_check_eq(ctx, stb.cursor, eof)?

        /*
         * We started PageDown from the middle of a line, so even if we're at the end (with X = 0),
         * PageUp should bring us one page up to the middle of the line
         */
        // Round up cursor position to decimal only
        cursor_pos_begin_current_line :: (stb.cursor / char_count_per_line) * char_count_per_line
        key_press(ctx, key(.PageUp))
        im_check_eq(
            ctx,
            stb.cursor,
            cursor_pos_begin_current_line - (page_size * char_count_per_line) + (char_count_per_line / 2)
        )?
        // eof - (char_count_per_line * page_size) + (char_count_per_line / 2) + (has_trailing_line_feed ? 0 : 1));
    }

    // Up/PageUp on the first line moves to its start, including when extending a selection.
    for utf8 in 0..<2 {
        line :: if utf8 != 0 { "\u{e9}\u{e9}\u{e9}" } else { "abc" }
        storage : u8[32]
        key_chars_replace(ctx, format_into(storage, "%\n%", line, line))
        keys :: imgui.ImGuiKey.[.UpArrow, .PageUp]
        for k in keys {
            for select in 0..<2 {
                key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
                key_press(ctx, key(.RightArrow), 2)
                start :: imgui.input_text_state_get_cursor_pos(state)
                im_check_eq(ctx, start, if utf8 != 0 { 4 } else { 2 })?
                key_press(ctx, key(k) | (if select != 0 { imgui.ImGuiMod_Shift } else { imgui.ImGuiMod_None }))
                im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
                im_check_eq(ctx, imgui.input_text_state_has_selection(state), select != 0)?
                if select != 0 {
                    im_check_eq(ctx, imgui.input_text_state_get_selection_start(state), start)?
                    im_check_eq(ctx, imgui.input_text_state_get_selection_end(state), 0)?
                }
            }
        }
    }

    // UTF-8: Up/Down from EOF, with and without a trailing newline. Positions are byte offsets.
    key_chars_replace(ctx, "\u{e9}\u{e9}\u{e9}\n\u{e9}\u{e9}\u{e9}")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.End))
    key_press(ctx, key(.UpArrow))
    // End of first line.
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?
    key_press(ctx, key(.DownArrow))
    // End of second line.
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 13)?
    key_chars(ctx, "\n")
    key_press(ctx, key(.DownArrow), 2)
    // Empty final line.
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 14)?
    key_press(ctx, key(.UpArrow))
    // Start of second line.
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 7)?

    // Cursor positioning after new line. Broken line indexing may produce incorrect results in such case.
    key_chars_replace_enter(ctx, "foo")
    im_check_eq(ctx, stb.cursor, 4)?

    // Empty buffer
    key_chars_replace(ctx, "")
    im_check_eq(ctx, stb.cursor, 0)?
    im_check_eq(ctx, state.text_len, 0)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, stb.cursor, 0)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, stb.cursor, 0)?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, stb.cursor, 0)?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, stb.cursor, 0)?
    key_press(ctx, key(.PageUp))
    im_check_eq(ctx, stb.cursor, 0)?
    key_press(ctx, key(.PageDown))
    im_check_eq(ctx, stb.cursor, 0)?
    im_check(ctx, !imgui.input_text_state_has_selection(state))?

    /*
     * Extra test for #6783, long line trailed with \n, pressing down.
     * This is almost exercised elsewhere but didn't crash with small values until we added bound-check in
     * STB_TEXTEDIT_GETCHAR() too.
     */
    key_chars_replace(ctx, "Click this text then press down-arrow twice to cause an assert.\n")
    im_check_eq(ctx, stb.cursor, state.text_len)?
    key_press(ctx, key(.DownArrow))
    return .Ok
}

// [SECTION] widgets_inputtext_cursor_prevnext_words

/** InputTextCursorVars as widgets_inputtext_cursor_prevnext_words starts it. */
make_input_text_cursor_prevnext_words_vars :: fn() -> InputTextCursorVars {
    vars := InputTextCursorVars.{}
    test_str_set(&vars.str, "Hello world. Foo.bar!!!")
    return vars
}

/** Test CTRL+arrow and other word boundaries functions */
widgets_inputtext_cursor_prevnext_words #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_cursor_prevnext_words",
            gui_func = widgets_inputtext_cursor_prevnext_words_gui,
            test_func = widgets_inputtext_cursor_prevnext_words_test,
        },
        make_input_text_cursor_prevnext_words_vars(),
        input_text_cursor_vars_free
    )
}

widgets_inputtext_cursor_prevnext_words_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCursorVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = input_text_multiline_str(g, "Field", &vars.str)
    cursor_pos := -1
    match imgui.get_input_text_state(g, get_id(ctx, "//Test Window/Field")) {
        case Some(state) => cursor_pos = imgui.input_text_state_get_cursor_pos(state)
        case None => {}
    }
    imgui.text(g, "CursorPos: %", cursor_pos)
    _ = imgui.checkbox(g, "ConfigMacOSXBehaviors", &g.io.config_mac_osx_behaviors)
    imgui.end(g)
    return .Ok
}

/** KeyPressAndDebugPrint(): press a chord, then log the text with a "|" where the cursor is. */
inputtext_key_press_and_debug_print :: fn(
    ctx : ptr[mut ImGuiTestContext],
    state : ptr[imgui.ImGuiInputTextState],
    str : ptr[TestStr],
    key_chord : imgui.ImGuiKeyChord
) {
    key_press(ctx, key_chord)
    text :: test_str_c_str(str)
    cursor :: min(cast[usize](max(imgui.input_text_state_get_cursor_pos(state), 0)), text.count)
    // Only valid when using ASCII only.
    log_debug(ctx, "\"%|%\"", strings.slice(text, 0, cursor), strings.slice(text, cursor, text.count))
}

widgets_inputtext_cursor_prevnext_words_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCursorVars](ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    state :: imgui.get_input_text_state(g, get_id(ctx, "//Test Window/Field")) or_return im_check(ctx, false)
    str :: &vars.str

    /*
     * Action   VS(Win)                     Firefox(Win)        XCode(OSX)                  Firefox(OSX)
     * ------------------------------------------------------------------------------------------------------
     *         |Hello                      |Hello              |Hello                       ==
     * Ctrl->   Hello |world                ==                  Hello|                      ==
     * Ctrl->   Hello world|.               (skip)              Hello world|.               ==
     * Ctrl->   Hello world. |Foo           ==                  (skip)                      (skip)
     * Ctrl->   Hello world. Foo|.bar       (skip)              Hello world. Foo|.bar       (skip)
     * Ctrl->   Hello world. Foo.|bar       ==                  (skip)                      (skip)
     * Ctrl->   Hello world. Foo.bar|       (skip)              Hello world. Foo.bar|       ==
     * Ctrl->   Hello world. Foo.bar!!!|    ==                  (next line word)            (eol)
     *
     *          Hello world. Foo.bar!!!|    ==                  Hello world. Foo.bar!!!|    ==
     * Ctrl<-   Hello world. Foo.bar|!!!    (skip)              (skip)                      (skip)
     * Ctrl<-   Hello world. Foo.|bar!!!    ==                  Hello world. Foo.|bar!!!    (skip)
     * Ctrl<-   Hello world. Foo|.bar!!!    (skip)              (skip)                      (skip)
     * Ctrl<-   Hello world. |Foo.bar!!!    ==                  Hello world. |Foo.bar!!!    ==
     * Ctrl<-   Hello world|. Foo.bar!!!    (skip)              (skip)                      (skip)
     * Ctrl<-   Hello |world. Foo.bar!!!    ==                  Hello |world. Foo.bar!!!    ==
     * Ctrl<-   |Hello world. Foo.bar!!!    ==                  Hello world. Foo.bar!!!     ==
     *
     * (*) Firefox: tested GitHub, Google, WhatsApp text fields with same results.
     */

    // Hello world. Foo.bar!!!

    for os_mode in 0..<2 {
        g.io.config_mac_osx_behaviors = if os_mode == 0 { false } else { true }
        // for behavior change to update
        yield(ctx)
        is_osx :: g.io.config_mac_osx_behaviors
        chord_word_prev :: (if is_osx { imgui.ImGuiMod_Alt } else { imgui.ImGuiMod_Ctrl }) | key(.LeftArrow)
        chord_word_next :: (if is_osx { imgui.ImGuiMod_Alt } else { imgui.ImGuiMod_Ctrl }) | key(.RightArrow)
        log_info(ctx, "Testing with io.ConfigMacOSXBehaviors = %", is_osx)

        // [SET 1]
        key_chars_replace(ctx, "Hello world. Foo.bar!!!")
        inputtext_key_press_and_debug_print(ctx, state, str, key(.Home))
        // "|Hello "
        im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
        if !is_osx {
            // Windows
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello |"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "|Hello "
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
            for n in 0..<5 {
                inputtext_key_press_and_debug_print(ctx, state, str, key(.RightArrow))
            }
            // "Hello| "
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 5)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello |"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello world|." // VS(Win) does this, GitHub-Web(Win) doesn't.
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello world. |"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello world. Foo|."    // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello world. Foo.|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3 + 1)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello world. Foo.bar|" // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3 + 1 + 3)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello world. Foo.bar!!!|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3 + 1 + 3 + 3)?

            key_press(ctx, key(.End))
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            //  "Hello world. Foo.bar|!!!" // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3 + 1 + 3)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            //  "Hello world. Foo.|bar!!!"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3 + 1)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            //  "Hello world. Foo|.bar!!!" // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2 + 3)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            //  "Hello world. |Foo.bar!!!"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5 + 2)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            //  "Hello world|. Foo.bar!!!" // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6 + 5)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            //  "Hello |world. Foo.bar!!!"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "|Hello world. Foo.bar!!!"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "|Hello world. Foo.bar!!!" // (no-op)
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
        }
        else {
            // OSX
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "Hello|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 5)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "|Hello "
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
            for n in 0..<5 {
                inputtext_key_press_and_debug_print(ctx, state, str, key(.RightArrow))
            }
            // "Hello| "
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 5)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "Hello world.| " // FIXME: Not matching desirable OSX behavior.
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 5 + 1 + 5 + 1)?

            // FIXME-TODO: More tests needed.
        }

        /*
         * [SET 2: multibytes codepoints]
         * "HARO- SEKAI. " (with double-width space)
         */
        key_chars_replace(ctx, "\u{30CF}\u{30ED}\u{30FC}\u{3000}\u{4E16}\u{754C}\u{3002}")
        inputtext_key_press_and_debug_print(ctx, state, str, key(.Home))
        // "|HARO- "
        im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
        if !is_osx {
            // Windows
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            //  "HARO- |"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "|HARO- "
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
            for n in 0..<3 {
                inputtext_key_press_and_debug_print(ctx, state, str, key(.RightArrow))
            }
            // "HARO-| "
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 3 * 3)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "HARO- |"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "HARO- SEKAI|." // VS(Win) does this, GitHub-Web(Win) doesn't.
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3 + 2 * 3)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "HARO- SEKAI.|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3 + 3 * 3)?

            /*
             * ... not duplicating all tests, we just want basic coverage that multi-byte UTF-8 codepoints are correctly
             * taken into account.
             */

            key_press(ctx, key(.End))
            // "HARO- SEKAI.|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3 + 3 * 3)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "HARO- SEKAI|." // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3 + 2 * 3)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "HARO- |"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 4 * 3)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "!HARO- SEKAI."
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?

            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // (no-op)
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
        }

        /*
         * [SET 3]
         * Delete all, Extra Test with Multiple Spaces
         */
        key_chars_replace(ctx, "Hello     world.....HELLO")
        inputtext_key_press_and_debug_print(ctx, state, str, key(.Home))
        // "|Hello     World"
        im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
        if !is_osx {
            // Windows
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "Hello     |world"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 10)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "Hello     world|"   // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 15)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "Hello     world.....|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 20)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_next)
            // "Hello     world.....HELLO|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 25)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "Hello     world.....|"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 20)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "Hello     world|"   // VS-Win: STOP, GitHubWeb-Win: SKIP
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 15)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "Hello     |world"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 10)?
            inputtext_key_press_and_debug_print(ctx, state, str, chord_word_prev)
            // "|Hello     World"
            im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
        }
        else {
            // FIXME-TODO
        }
    }
    return .Ok
}

// [SECTION] widgets_inputtext_password

/** Verify that text selection does not leak spaces in password fields. (#4155) */
widgets_inputtext_password #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_password",
            gui_func = widgets_inputtext_password_gui,
            test_func = widgets_inputtext_password_test,
        },
        InputTextCursorVars.{},
        input_text_cursor_vars_free
    )
}

widgets_inputtext_password_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCursorVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = input_text_str(g, "Password", &vars.password, imgui.ImGuiInputTextFlags_Password)
    match imgui.get_input_text_state(g, get_id(ctx, "//Test Window/Password")) {
        case Some(state) => imgui.text(g, "Stb Cursor: %", state.stb.cursor)
        case None => {}
    }
    imgui.end(g)
    return .Ok
}

widgets_inputtext_password_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Password")
    key_chars_append_enter(ctx, "Totally not Password123")
    item_double_click(ctx, "Password")
    state :: imgui.get_input_text_state(g, get_id(ctx, "Password")) or_return im_check(ctx, false)
    // Verify flags are persistent (#5724)
    im_check(ctx, (state.flags & imgui.ImGuiInputTextFlags_Password) != 0)?
    stb :: state.stb
    im_check_eq(ctx, stb.select_start, 0)?
    im_check_eq(ctx, stb.select_end, 23)?
    im_check_eq(ctx, stb.cursor, 23)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.LeftArrow))
    im_check_eq(ctx, stb.cursor, 0)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.RightArrow))
    im_check_eq(ctx, stb.cursor, 23)?
    return .Ok
}

// [SECTION] widgets_inputtext_scrolling

/** Test that scrolling preserve cursor and selection */
widgets_inputtext_scrolling #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_scrolling",
            gui_func = widgets_inputtext_scrolling_gui,
            test_func = widgets_inputtext_scrolling_test,
        },
        InputTextCursorVars.{},
        input_text_cursor_vars_free
    )
}

widgets_inputtext_scrolling_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCursorVars](ctx)

    height :: 5 * imgui.get_font_size(g)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = input_text_multiline_str(g, "Field", &vars.str, f32.[300, height], imgui.ImGuiInputTextFlags_EnterReturnsTrue)
    match imgui.get_input_text_state(g, get_id(ctx, "//Test Window/Field")) {
        case Some(state) => imgui.text(g, "CursorPos: %", imgui.input_text_state_get_cursor_pos(state))
        case None => {}
    }
    imgui.end(g)
    return .Ok
}

widgets_inputtext_scrolling_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_input(ctx, "Field")
    for n in 0..<10 {
        storage : u8[32]
        key_chars_append(ctx, format_into(storage, "Line %\n", n))
    }
    // Extra test for #6783
    key_press(ctx, key(.DownArrow))
    key_down(ctx, imgui.ImGuiMod_Shift)
    key_press(ctx, key(.UpArrow))
    key_up(ctx, imgui.ImGuiMod_Shift)

    child_window :: window_info(ctx, "//Test Window/Field").window or_return im_check(ctx, false)
    selection_len :: cast[i32]("Line 9\n".count)

    for n in 0..<3 {
        state :: imgui.get_input_text_state(g, get_id(ctx, "Field")) or_return im_check(ctx, false)
        im_check(ctx, imgui.input_text_state_has_selection(state))?
        im_check(ctx, abs(state.stb.select_end - state.stb.select_start) == selection_len)?
        im_check(ctx, state.stb.select_end == state.stb.cursor)?
        im_check(ctx, state.stb.cursor == state.text_len - selection_len)?
        if n == 1 {
            scroll_to_bottom_id(ctx, child_window.id)
        }
        else {
            scroll_to_top_id(ctx, child_window.id)
        }
    }

    state :: imgui.get_input_text_state(g, get_id(ctx, "Field")) or_return im_check(ctx, false)
    im_check(ctx, child_window.scroll.y == 0.0)?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, state.stb.cursor, state.text_len)?
    im_check_eq(ctx, child_window.scroll.y, child_window.scroll_max.y)?
    return .Ok
}

// [SECTION] widgets_inputtext_filters

/** widgets_inputtext_filters' variables. */
InputTextFilterVars :: struct {
    default_   : TestStr,
    decimal    : TestStr,
    scientific : TestStr,
    hex        : TestStr,
    uppercase  : TestStr,
    no_blank   : TestStr,
    custom     : TestStr,
}

/** InputTextFilterVars' destructor. */
input_text_filter_vars_free :: fn(vars : ptr[mut InputTextFilterVars]) {
    test_str_free(&vars.default_)
    test_str_free(&vars.decimal)
    test_str_free(&vars.scientific)
    test_str_free(&vars.hex)
    test_str_free(&vars.uppercase)
    test_str_free(&vars.no_blank)
    test_str_free(&vars.custom)
}

/** TextFilters::FilterImGuiLetters(): return 0 (pass) if the character is 'i' or 'm' or 'g' or 'u' or 'i' */
filter_imgui_letters :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_char < 256 {
        for c in string_bytes("imgui") {
            if cast[u32](c) == data.event_char {
                return 0
            }
        }
    }
    return 1
}

/** Test named filters */
widgets_inputtext_filters #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_filters",
            gui_func = widgets_inputtext_filters_gui,
            test_func = widgets_inputtext_filters_test,
        },
        InputTextFilterVars.{},
        input_text_filter_vars_free
    )
}

widgets_inputtext_filters_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextFilterVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = input_text_str(g, "default", &vars.default_)
    _ = input_text_str(g, "decimal", &vars.decimal, imgui.ImGuiInputTextFlags_CharsDecimal)
    _ = input_text_str(g, "scientific", &vars.scientific, imgui.ImGuiInputTextFlags_CharsScientific)
    _ = input_text_str(
        g,
        "hexadecimal",
        &vars.hex,
        imgui.ImGuiInputTextFlags_CharsHexadecimal | imgui.ImGuiInputTextFlags_CharsUppercase
    )
    _ = input_text_str(g, "uppercase", &vars.uppercase, imgui.ImGuiInputTextFlags_CharsUppercase)
    _ = input_text_str(g, "no blank", &vars.no_blank, imgui.ImGuiInputTextFlags_CharsNoBlank)
    _ = input_text_str(
        g,
        "\"imgui\" letters",
        &vars.custom,
        imgui.ImGuiInputTextFlags_CallbackCharFilter,
        filter_imgui_letters
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_filters_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputTextFilterVars](ctx)
    input_text :: "Some fancy Input Text in 0.. 1.. 2.. 3!"
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "default")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.default_), input_text)?

    item_click(ctx, "decimal")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.decimal), "0..1..2..3")?

    // , are replaced by . in decimal and scientific fields (#6719, #2278)
    item_click(ctx, "decimal")
    key_chars_replace_enter(ctx, ".,.,")
    im_check_str_eq(ctx, test_str_c_str(&vars.decimal), "....")?

    item_click(ctx, "scientific")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.scientific), "ee0..1..2..3")?

    item_click(ctx, "hexadecimal")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.hex), "EFACE0123")?

    item_click(ctx, "uppercase")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.uppercase), "SOME FANCY INPUT TEXT IN 0.. 1.. 2.. 3!")?

    item_click(ctx, "no blank")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.no_blank), "SomefancyInputTextin0..1..2..3!")?

    item_click(ctx, "\"imgui\" letters")
    key_chars_append_enter(ctx, input_text)
    im_check_str_eq(ctx, test_str_c_str(&vars.custom), "mui")?
    return .Ok
}

// [SECTION] widgets_inputtext_callback_misc

/** widgets_inputtext_callback_misc's variables. */
InputTextCallbackHistoryVars :: struct {
    completion_buffer : TestStr,
    history_buffer    : TestStr,
    edit_buffer       : TestStr,
    edit_count        : i32,
}

/** InputTextCallbackHistoryVars' destructor. */
input_text_callback_history_vars_free :: fn(vars : ptr[mut InputTextCallbackHistoryVars]) {
    test_str_free(&vars.completion_buffer)
    test_str_free(&vars.history_buffer)
    test_str_free(&vars.edit_buffer)
}

/** Funcs::MyCallback(): widgets_inputtext_callback_misc's completion, history and edit callback. */
widgets_inputtext_callback_misc_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackCompletion {
        // Append lots of text to avoid relying on existing capacity
        imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, ".......................................")
    }
    else if data.event_flag == imgui.ImGuiInputTextFlags_CallbackHistory {
        if data.event_key == .UpArrow {
            imgui.input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
            imgui.input_text_callback_data_insert_chars(data, 0, "Pressed Up!")
            imgui.input_text_callback_data_select_all(data)
        }
        else if data.event_key == .DownArrow {
            imgui.input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
            imgui.input_text_callback_data_insert_chars(data, 0, "Pressed Down!")
            imgui.input_text_callback_data_select_all(data)
        }
    }
    else if data.event_flag == imgui.ImGuiInputTextFlags_CallbackEdit {
        // Toggle casing of first character
        if data.buf.count > 0 {
            c :: data.buf[0]
            if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') {
                data.buf[0] = c ~ 32
            }
        }
        data.buf_dirty = true

        // Increment a counter
        p_edit_count :: cast[ptr[mut i32]](data.user_data)
        p_edit_count^ = p_edit_count^ + 1
    }
    return 0
}

/** Test completion and history */
widgets_inputtext_callback_misc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_callback_misc",
            gui_func = widgets_inputtext_callback_misc_gui,
            test_func = widgets_inputtext_callback_misc_test,
        },
        InputTextCallbackHistoryVars.{},
        input_text_callback_history_vars_free
    )
}

widgets_inputtext_callback_misc_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextCallbackHistoryVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = input_text_str(
        g,
        "Completion",
        &vars.completion_buffer,
        imgui.ImGuiInputTextFlags_CallbackCompletion,
        widgets_inputtext_callback_misc_callback
    )
    _ = input_text_str(
        g,
        "History",
        &vars.history_buffer,
        imgui.ImGuiInputTextFlags_CallbackHistory,
        widgets_inputtext_callback_misc_callback
    )
    _ = input_text_str(
        g,
        "Edit",
        &vars.edit_buffer,
        imgui.ImGuiInputTextFlags_CallbackEdit,
        widgets_inputtext_callback_misc_callback,
        &vars.edit_count
    )
    imgui.same_line(g)
    imgui.text(g, "(%)", vars.edit_count)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_callback_misc_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputTextCallbackHistoryVars](ctx)
    use_ctrl_shortcuts(ctx)

    set_ref(ctx, "Test Window")
    item_click(ctx, "Completion")
    key_chars_append(ctx, "Hello World")
    im_check_str_eq(ctx, test_str_c_str(&vars.completion_buffer), "Hello World")?
    key_press(ctx, key(.Tab))
    im_check_str_eq(ctx, test_str_c_str(&vars.completion_buffer), "Hello World.......................................")?
    // Regression between 19113 and 19120
    key_chars(ctx, "!!")
    im_check_str_eq(
        ctx,
        test_str_c_str(&vars.completion_buffer),
        "Hello World.......................................!!"
    )?

    key_chars_replace(ctx, "Hello World")
    im_check_str_eq(ctx, test_str_c_str(&vars.completion_buffer), "Hello World")?
    key_press(ctx, key(.Tab))
    im_check_str_eq(ctx, test_str_c_str(&vars.completion_buffer), "Hello World.......................................")?

    // Test undo after callback changes
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, test_str_c_str(&vars.completion_buffer), "Hello World")?

    // FIXME: Not testing History callback :)
    item_click(ctx, "History")
    key_chars_append(ctx, "ABCDEF")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "ABCDE")?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "ABC")?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Y))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "ABCD")?
    key_press(ctx, key(.UpArrow))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "Pressed Up!")?
    key_press(ctx, key(.DownArrow))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "Pressed Down!")?

    // Test undo after callback changes
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "Pressed Up!")?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, test_str_c_str(&vars.history_buffer), "ABCD")?

    item_click(ctx, "Edit")
    im_check_str_eq(ctx, test_str_c_str(&vars.edit_buffer), "")?
    im_check_eq(ctx, vars.edit_count, 0)?
    key_chars_append(ctx, "h")
    im_check_str_eq(ctx, test_str_c_str(&vars.edit_buffer), "H")?
    im_check_eq(ctx, vars.edit_count, 1)?
    key_chars_append(ctx, "e")
    im_check_str_eq(ctx, test_str_c_str(&vars.edit_buffer), "he")?
    im_check_eq(ctx, vars.edit_count, 2)?
    key_chars_append(ctx, "llo")
    im_check_str_eq(ctx, test_str_c_str(&vars.edit_buffer), "Hello")?
    /*
     * If running fast, "llo" will be considered as one edit only: the driver types a whole string in one frame, as
     * upstream's engine does at ImGuiTestRunSpeed_Fast.
     */
    im_check_le(ctx, vars.edit_count, 3)?
    return .Ok
}

// [SECTION] widgets_inputtext_callback_replace

/** widgets_inputtext_callback_replace's callback: "abc" before the cursor becomes a selected "HAO!". */
widgets_inputtext_callback_replace_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.cursor_pos >= 3 && cast[usize](data.cursor_pos) <= data.buf.count {
        rest :: c_string(data.buf[cast[usize](data.cursor_pos - 3)..<data.buf.count])
        if strings.equal(rest, "abc") {
            imgui.input_text_callback_data_delete_chars(data, data.cursor_pos - 3, 3)
            // HAO!
            imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, "\u{597D}!")
            data.selection_start = data.cursor_pos - 4
            data.selection_end = data.cursor_pos
            return 1
        }
    }
    return 0
}

/** Test character replacement in callback (inspired by https://github.com/ocornut/imgui/pull/3587) */
widgets_inputtext_callback_replace #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_callback_replace",
            gui_func = widgets_inputtext_callback_replace_gui,
            test_func = widgets_inputtext_callback_replace_test,
        }
    )
}

widgets_inputtext_callback_replace_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text(
        g,
        "Hello",
        vars.str_1,
        if vars.bool_1 { imgui.ImGuiInputTextFlags_None } else { imgui.ImGuiInputTextFlags_CallbackAlways },
        widgets_inputtext_callback_replace_callback
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_callback_replace_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_input(ctx, "Hello")
    state :: &ctx.ui_context.input_text_state
    im_check(ctx, state.id == get_id(ctx, "Hello"))?
    key_chars_append(ctx, "ab")
    im_check(ctx, state.text_len == 2)?

    // IM_CHECK(state->CurLenW == 2);
    im_check_str_eq(ctx, input_text_state_text_a(state), "ab")?
    im_check(ctx, state.stb.cursor == 2)?
    key_chars_append(ctx, "c")
    // (callback triggers here)
    im_check(ctx, state.text_len == 3 + 1)?
    // IM_CHECK(state->CurLenW == 1);
    im_check_str_eq(ctx, input_text_state_text_a(state), "\u{597D}!")?
    /*
     * IM_CHECK(state->TextW.Data[0] == 0x597D);
     * IM_CHECK(state->TextW.Data[1] == 0);
     */
    im_check(ctx, state.stb.cursor == 3 + 1)?
    im_check(ctx, state.stb.select_start == 0 && state.stb.select_end == 3 + 1)?

    /*
     * Test undo after callback changes
     * Disable callback otherwise "abc" after undo will immediately we rewritten
     */
    vars.bool_1 = true
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    im_check_str_eq(ctx, input_text_state_text_a(state), "abc")?
    return .Ok
}

// [SECTION] widgets_inputtext_callback_resize

/** Test resize callback (#3009, #2006, #1443, #1008) */
widgets_inputtext_callback_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_callback_resize",
            gui_func = widgets_inputtext_callback_resize_gui,
            test_func = widgets_inputtext_callback_resize_test,
        },
        StrVars.{},
        str_vars_free
    )
}

widgets_inputtext_callback_resize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[StrVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if input_text_str(g, "Field1", &vars.str, imgui.ImGuiInputTextFlags_EnterReturnsTrue) {
        im_check_eq(ctx, test_str_capacity(&vars.str), 4 + 5)?
        im_check_str_eq(ctx, test_str_c_str(&vars.str), "abcdhello")?
    }
    str_local_unsaved := make_test_str("abcd")
    defer test_str_free(&str_local_unsaved)
    if input_text_str(g, "Field2", &str_local_unsaved, imgui.ImGuiInputTextFlags_EnterReturnsTrue) {
        im_check_eq(ctx, test_str_capacity(&str_local_unsaved), 4 + 5)?
        im_check_str_eq(ctx, test_str_c_str(&str_local_unsaved), "abcdhello")?
    }
    imgui.end(g)
    return .Ok
}

widgets_inputtext_callback_resize_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[StrVars](ctx)
    use_ctrl_shortcuts(ctx)
    test_str_set(&vars.str, "abcd")
    im_check_eq(ctx, test_str_capacity(&vars.str), 4)?
    set_ref(ctx, "Test Window")
    item_input(ctx, "Field1")
    key_chars_append_enter(ctx, "hello")
    item_input(ctx, "Field2")
    key_chars_append_enter(ctx, "hello")
    return .Ok
}

// [SECTION] widgets_inputtext_callback_resize2

/** widgets_inputtext_callback_resize2's callback: History inserts "foo"; Resize grows the Str in user_data. */
widgets_inputtext_callback_resize2_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    str :: cast[ptr[mut TestStr]](data.user_data)
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackHistory {
        imgui.input_text_callback_data_insert_chars(data, 0, "foo")
    }
    else if data.event_flag == imgui.ImGuiInputTextFlags_CallbackResize {
        assert(
            data.buf.count == str.data.count
                && (data.buf.count == 0 || cast[rawptr](&data.buf[0]) == cast[rawptr](&str.data[0])),
            "the buffer InputText resizes is the Str's"
        )
        test_str_reserve(str, data.buf_text_len + 1)
        data.buf = test_str_buf(str)
    }
    return 0
}

/** Test resize callback being triggered from within callback (#4784) */
widgets_inputtext_callback_resize2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_callback_resize2",
            gui_func = widgets_inputtext_callback_resize2_gui,
            test_func = widgets_inputtext_callback_resize2_test,
        },
        StrVars.{},
        str_vars_free
    )
}

widgets_inputtext_callback_resize2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[StrVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text(
        g,
        "Field1",
        test_str_buf(&vars.str),
        imgui.ImGuiInputTextFlags_CallbackHistory | imgui.ImGuiInputTextFlags_CallbackResize,
        widgets_inputtext_callback_resize2_callback,
        &vars.str
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_callback_resize2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[StrVars](ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field1")
    key_press(ctx, key(.DownArrow))
    im_check_str_eq(ctx, test_str_c_str(&vars.str), "foo")?
    return .Ok
}

// [SECTION] widgets_inputtext_callback_resize3

/** widgets_inputtext_callback_resize3's callback: Completion replaces the text with 20 characters. */
widgets_inputtext_callback_resize3_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackCompletion {
        imgui.input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
        // Insert 20
        imgui.input_text_callback_data_insert_chars(data, 0, "12345678901234567890")
    }
    return 0
}

/** Test resize a callback bug (#8689) */
widgets_inputtext_callback_resize3 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_callback_resize3",
            gui_func = widgets_inputtext_callback_resize3_gui,
            test_func = widgets_inputtext_callback_resize3_test,
        },
        StrVars.{},
        str_vars_free
    )
}

widgets_inputtext_callback_resize3_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Use our Str* variant from imgui_te_utils.h
    vars :: get_vars[StrVars](ctx)
    // Simulate std::string growth which goes from just under our test data to just over
    test_str_reserve(&vars.str, if test_str_empty(&vars.str) { 15 } else { 31 })
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = input_text_str(
        g,
        "Field1",
        &vars.str,
        imgui.ImGuiInputTextFlags_CallbackCompletion,
        widgets_inputtext_callback_resize3_callback
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_callback_resize3_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field1")
    // 16 in one input
    imgui.set_clipboard_text(g, "abcdefghijklmnop")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.V))
    // ctx->KeyChars("abcdefghijklmnop");
    state :: imgui.get_input_text_state(g, get_id(ctx, "Field1")) or_return im_check(ctx, false)
    im_check_eq(ctx, state.text_a.count, 16 + 1)?
    key_press(ctx, key(.Tab))
    im_check_ge(ctx, state.text_a.count, 20 + 1)?
    im_check_ge(ctx, state.text_a.capacity, 20 + 1)?
    key_press(ctx, key(.Enter))
    return .Ok
}

// [SECTION] widgets_inputtext_insert_truncate

/** widgets_inputtext_insert_truncate's callback: Completion replaces the selection with "22222". */
widgets_inputtext_insert_truncate_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackCompletion {
        if data.selection_end != data.selection_start {
            imgui.input_text_callback_data_delete_chars(
                data,
                min(data.selection_start, data.selection_end),
                abs(data.selection_end - data.selection_start)
            )
        }
        imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, "22222")
    }
    return 0
}

/** Test truncate / partial insertion both via Ctrl+V and via callback (#9029) */
widgets_inputtext_insert_truncate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_insert_truncate",
            gui_func = widgets_inputtext_insert_truncate_gui,
            test_func = widgets_inputtext_insert_truncate_test,
        }
    )
}

widgets_inputtext_insert_truncate_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    // Room for 10 ASCII chars
    _ = imgui.input_text(
        g,
        "Field",
        vars.str_1[0..<10 + 1],
        imgui.ImGuiInputTextFlags_CallbackCompletion,
        widgets_inputtext_insert_truncate_callback
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_insert_truncate_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")

    for n in 0..<2 {
        item_input(ctx, "Field")
        key_chars_replace(ctx, "00000111")

        imgui.set_clipboard_text(g, "22222")
        if n == 0 {
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.V))
        }
        else {
            key_press(ctx, key(.Tab))
        }
        im_check_str_eq(ctx, c_string(vars.str_1), "0000011122")?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
        im_check_str_eq(ctx, c_string(vars.str_1), "00000111")?
        // Select trailing "11"
        key_press(ctx, imgui.ImGuiMod_Shift | key(.LeftArrow), 2)
        if n == 0 {
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.V))
        }
        else {
            key_press(ctx, key(.Tab))
        }
        im_check_str_eq(ctx, c_string(vars.str_1), "0000012222")?
        if n == 0 {
            // callback version does it in 1 operation
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
            im_check_str_eq(ctx, c_string(vars.str_1), "000001")?
        }
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
        im_check_str_eq(ctx, c_string(vars.str_1), "00000111")?
    }
    return .Ok
}

// [SECTION] widgets_inputtext_insert_truncate_2

/** Test truncate in the middle of UTF-8 (#9029) */
widgets_inputtext_insert_truncate_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_insert_truncate_2",
            gui_func = widgets_inputtext_insert_truncate_2_gui,
            test_func = widgets_inputtext_insert_truncate_2_test,
        }
    )
}

widgets_inputtext_insert_truncate_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text(g, "Field", vars.str_1[0..<4 + 1])
    imgui.end(g)
    return .Ok
}

widgets_inputtext_insert_truncate_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_input(ctx, "Field")
    // "AA' + valid 3 bytes sequence
    key_chars_replace(ctx, "AA\u{20A1}")
    im_check_str_eq(ctx, c_string(vars.str_1), "AA")?
    // "BB" + invalid 3 bytes sequence: "BB\xe2\x28\xa1", which a string literal can't hold
    invalid := u8.[0x42, 0x42, 0xE2, 0x28, 0xA1]
    key_chars_replace(ctx, string_of_bytes(invalid[0..<invalid.count]))
    im_check_str_eq(ctx, c_string(vars.str_1), "BB")?
    // "CC" + valid 4 bytes sequence
    key_chars_replace(ctx, "CC\u{1033C}")
    im_check_str_eq(ctx, c_string(vars.str_1), "CC")?
    // "CCCC" + valid 4 bytes sequence
    key_chars_replace(ctx, "CCCC\u{1033C}")
    im_check_str_eq(ctx, c_string(vars.str_1), "CCCC")?
    return .Ok
}

// [SECTION] widgets_inputtext_nav

/** Test for Nav interference */
widgets_inputtext_nav #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_nav",
            gui_func = widgets_inputtext_nav_gui,
            test_func = widgets_inputtext_nav_test,
        }
    )
}

widgets_inputtext_nav_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    sz :: f32.[50, 0]
    _ = imgui.button(g, "UL", sz)
    imgui.same_line(g)
    _ = imgui.button(g, "U", sz)
    imgui.same_line(g)
    _ = imgui.button(g, "UR", sz)
    _ = imgui.button(g, "L", sz)
    imgui.same_line(g)
    imgui.set_next_item_width(g, sz.x)
    _ = imgui.input_text(g, "##Field", vars.str_1, imgui.ImGuiInputTextFlags_AllowTabInput)
    imgui.same_line(g)
    _ = imgui.button(g, "R", sz)
    _ = imgui.button(g, "DL", sz)
    imgui.same_line(g)
    _ = imgui.button(g, "D", sz)
    imgui.same_line(g)
    _ = imgui.button(g, "DR", sz)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_nav_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_click(ctx, "##Field")
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "##Field"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "##Field"))?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "U"))?
    key_press(ctx, key(.DownArrow))
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "D"))?
    return .Ok
}

// [SECTION] widgets_inputtext_zero_buffer

/** Test InputText widget with zero size buffer */
widgets_inputtext_zero_buffer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_zero_buffer",
            gui_func = widgets_inputtext_zero_buffer_gui,
            test_func = widgets_inputtext_zero_buffer_test,
        }
    )
}

widgets_inputtext_zero_buffer_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    buf : u8[1]
    _ = imgui.input_text(g, "Field", buf[0..<0])
    imgui.end(g)
    return .Ok
}

widgets_inputtext_zero_buffer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    return .Ok
}

// [SECTION] widgets_inputtext_temp_buffer

/** Test InputText widget with user a buffer on stack, reading/writing past end of buffer. */
widgets_inputtext_temp_buffer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_temp_buffer",
            gui_func = widgets_inputtext_temp_buffer_gui,
            test_func = widgets_inputtext_temp_buffer_test,
        }
    )
}

widgets_inputtext_temp_buffer_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    // "foo\0xxxxx"
    buf := u8.['f', 'o', 'o', 0, 'x', 'x', 'x', 'x', 'x', 0]
    if imgui.input_text(g, "Field", buf[0..<7], imgui.ImGuiInputTextFlags_EnterReturnsTrue) {
        im_check_str_eq(ctx, c_string(buf[0..<buf.count]), "foobar")?
        // Buffer padding not overwritten
        im_check_str_eq(ctx, c_string(buf[7..<buf.count]), "xx")?
    }
    imgui.end(g)
    return .Ok
}

widgets_inputtext_temp_buffer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    key_chars_append_enter(ctx, "barrr")
    return .Ok
}

// [SECTION] widgets_inputtext_temp_buffer_2

/** Test reverting with an InputText widget with user a buffer on stack. (#8915) */
widgets_inputtext_temp_buffer_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Tab takes the navigation's deactivation path
    needs(
        t,
        INPUT_TEXT_TESTS_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_temp_buffer_2",
            gui_func = widgets_inputtext_temp_buffer_2_gui,
            test_func = widgets_inputtext_temp_buffer_2_test,
        }
    )
}

widgets_inputtext_temp_buffer_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    // i_stored is vars.int_1, i_tmp vars.int_2
    vars.int_2 = vars.int_1

    is_multiline :: (vars.step % 4) == 2
    is_liveedit :: (vars.step & 4) == 0

    imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInputScalar, is_liveedit)
    if imgui.input_int(g, "Field1", &vars.int_2, 1, 100, imgui.ImGuiInputTextFlags_None) {
        if imgui.is_item_deactivated_after_edit(g) {
            vars.int_1 = vars.int_2
        }
    }
    imgui.pop_item_flag(g)

    // s_stored is vars.str_1, s_tmp vars.str_2
    buffer_copy(vars.str_2, vars.str_1)

    imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInputText, is_liveedit)
    ret :: if is_multiline {
        imgui.input_text_multiline(g, "Field2", vars.str_2, f32.[0, 0], vars.input_text_flags)
    }
    else {
        imgui.input_text(g, "Field2", vars.str_2, vars.input_text_flags)
    }
    imgui.pop_item_flag(g)
    if ret {
        if imgui.is_item_deactivated_after_edit(g) {
            buffer_copy(vars.str_1, vars.str_2)
        }
    }

    imgui.end(g)
    return .Ok
}

widgets_inputtext_temp_buffer_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")

    for step in 0..<8 {
        is_enter_keep_active :: (step % 2) == 1
        is_multiline :: (step % 4) == 2
        is_liveedit :: (step & 4) == 0
        ctx.ui_context.io.config_input_text_enter_keep_active = is_enter_keep_active
        vars.step = cast[i32](step)
        yield(ctx)

        // i_stored is vars.int_1, i_tmp vars.int_2
        item_click(ctx, "Field1")
        key_chars_replace_enter(ctx, "123")
        im_check_eq(ctx, vars.int_1, 123)?
        item_click(ctx, "Field1")
        key_chars_replace(ctx, "200")
        im_check_eq(ctx, vars.int_1, 123)?
        if is_liveedit {
            im_check_eq(ctx, vars.int_2, 200)?
        }
        else {
            im_check_eq(ctx, vars.int_2, 123)?
        }
        key_press(ctx, key(.Escape))
        im_check_eq(ctx, vars.int_1, 123)?
        im_check_eq(ctx, vars.int_2, 123)?

        for sub_step in 0..<3 {
            vars.input_text_flags = if sub_step == 0 {
                imgui.ImGuiInputTextFlags_None
            }
            else {
                imgui.ImGuiInputTextFlags_EscapeClearsAll
            }
            yield(ctx)

            // s_stored is vars.str_1, s_tmp vars.str_2
            item_click(ctx, "Field2")
            s_step1 :: if sub_step == 0 || sub_step == 1 { "abc" } else { "" }
            key_chars_replace(ctx, s_step1)
            key_press(ctx, if is_multiline { imgui.ImGuiMod_Ctrl | key(.Enter) } else { key(.Enter) })
            im_check_str_eq(ctx, c_string(vars.str_1), s_step1)?

            // Testing with Tab as it takes the deactivation path (#9308, #8915)
            item_click(ctx, "Field2")
            key_chars_replace(ctx, "eee")
            im_check_str_eq(ctx, c_string(vars.str_1), s_step1)?
            if is_liveedit {
                im_check_str_eq(ctx, c_string(vars.str_2), "eee")?
            }
            else {
                im_check_str_eq(ctx, c_string(vars.str_2), s_step1)?
            }
            key_press(ctx, key(.Tab))
            im_check_str_eq(ctx, c_string(vars.str_1), "eee")?
            im_check_str_eq(ctx, c_string(vars.str_2), "eee")?
            buffer_set(vars.str_1, s_step1)

            item_click(ctx, "Field2")
            key_chars_replace(ctx, "fff")
            im_check_str_eq(ctx, c_string(vars.str_1), s_step1)?
            if is_liveedit {
                im_check_str_eq(ctx, c_string(vars.str_2), "fff")?
            }
            else {
                im_check_str_eq(ctx, c_string(vars.str_2), s_step1)?
            }
            key_press(ctx, key(.Escape))
            im_check_str_eq(ctx, c_string(vars.str_1), s_step1)?

            // Caller copy from tmp->stored on IsItemDeactivatedAfter(), then stored->tmp next frame.
            if (vars.input_text_flags & imgui.ImGuiInputTextFlags_EscapeClearsAll) != 0 {
                if is_liveedit == false {
                    continue
                }
            }

            if (vars.input_text_flags & imgui.ImGuiInputTextFlags_EscapeClearsAll) != 0 {
                im_check_str_eq(ctx, c_string(vars.str_2), "")?
            }
            else {
                im_check_str_eq(ctx, c_string(vars.str_2), s_step1)?
            }
        }
    }
    return .Ok
}

// [SECTION] widgets_inputtext_clipboard

/** Test InputText clipboard functions. */
widgets_inputtext_clipboard #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_clipboard",
            gui_func = widgets_inputtext_clipboard_gui,
            test_func = widgets_inputtext_clipboard_test,
        }
    )
}

widgets_inputtext_clipboard_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text(g, "Field", vars.str_1, imgui.ImGuiInputTextFlags_EnterReturnsTrue)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_clipboard_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    clipboard_text := imgui.get_clipboard_text(g)
    im_check_str_eq(ctx, clipboard_text, "")?
    set_ref(ctx, "Test Window")

    for variant in 0..<2 {
        // State reset.
        imgui.clear_active_id(g)
        yield(ctx)
        buffer_set(vars.str_1, "Hello, world!")

        chord_copy :: if variant == 0 { imgui.ImGuiMod_Ctrl | key(.C) } else { imgui.ImGuiMod_Ctrl | key(.Insert) }
        chord_cut :: if variant == 0 { imgui.ImGuiMod_Ctrl | key(.X) } else { imgui.ImGuiMod_Ctrl | key(.Delete) }
        chord_paste :: if variant == 0 { imgui.ImGuiMod_Ctrl | key(.V) } else { imgui.ImGuiMod_Shift | key(.Insert) }

        // Copying without selection.
        item_click(ctx, "Field")
        key_press(ctx, chord_copy)
        clipboard_text = imgui.get_clipboard_text(g)
        im_check_str_eq(ctx, clipboard_text, "Hello, world!")?

        // Copying with selection.
        item_click(ctx, "Field")
        key_press(ctx, key(.Home))
        // Seek to and select first word
        for i in 0..<5 {
            key_press(ctx, imgui.ImGuiMod_Shift | key(.RightArrow))
        }
        key_press(ctx, chord_copy)
        clipboard_text = imgui.get_clipboard_text(g)
        im_check_str_eq(ctx, clipboard_text, "Hello")?

        // Cut a selection.
        item_click(ctx, "Field")
        key_press(ctx, key(.Home))
        // Seek to and select first word
        for i in 0..<5 {
            key_press(ctx, imgui.ImGuiMod_Shift | key(.RightArrow))
        }
        key_press(ctx, chord_cut)
        clipboard_text = imgui.get_clipboard_text(g)
        im_check_str_eq(ctx, clipboard_text, "Hello")?
        im_check_str_eq(ctx, c_string(vars.str_1), ", world!")?

        // Paste over selection.
        item_click(ctx, "Field")
        // həˈlō
        imgui.set_clipboard_text(g, "h\u{259}\u{2C8}l\u{14D}")
        key_press(ctx, key(.Home))
        key_press(ctx, chord_paste)
        im_check_str_eq(ctx, c_string(vars.str_1), "h\u{259}\u{2C8}l\u{14D}, world!")?

        // Paste carriage return into single line input (#8459)
        item_input_value_str(ctx, "Field", "")
        item_input(ctx, "Field")
        imgui.set_clipboard_text(g, "this is a\nsentence")
        key_press(ctx, chord_paste)
        im_check_str_eq(ctx, c_string(vars.str_1), "this is a sentence")?
    }
    return .Ok
}

// [SECTION] widgets_inputtext_hover

/** Test for IsItemHovered() on InputTextMultiline() (#1370, #3851) */
widgets_inputtext_hover #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_hover",
            gui_func = widgets_inputtext_hover_gui,
            test_func = widgets_inputtext_hover_test,
        }
    )
}

widgets_inputtext_hover_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0])
    im_check_eq(ctx, imgui.get_item_id(g), imgui.get_id(g, "Field"))?
    vars.bool_1 = imgui.is_item_hovered(g)
    imgui.text(g, "hovered: %", count_of(vars.bool_1))
    imgui.end(g)
    return .Ok
}

widgets_inputtext_hover_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    mouse_move(ctx, "Field")
    im_check(ctx, vars.bool_1 == true)?
    return .Ok
}

// [SECTION] widgets_inputtext_multiline_status

/** Test for IsItemXXX() calls on InputTextMultiline() */
widgets_inputtext_multiline_status #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_multiline_status",
            gui_func = widgets_inputtext_multiline_status_gui,
            test_func = widgets_inputtext_multiline_status_test,
        }
    )
}

widgets_inputtext_multiline_status_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0])
    // IM_CHECK_EQ(ImGui::GetItemID(), ImGui::GetID("Field"));
    test_generic_item_status_query_set(g, &vars.status, false)
    imgui.text(g, "IsItemActive: %", vars.status.active)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_multiline_status_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    im_check(ctx, vars.bool_1 == false)?
    item_click(ctx, "Field")
    input_id :: get_id(ctx, "Field")
    im_check_eq(ctx, g.active_id, input_id)?
    im_check(ctx, vars.status.active == 1)?
    key_chars_replace(ctx, "1\n2\n3\n4\n5\n6\n\u{7}\n8\n9\n10\n11\n12\n13\n14\n15\n")
    window :: window_info(ctx, "Field").window or_return im_check(ctx, false)
    scrollbar_id :: imgui.get_window_scrollbar_id(g, window, .Y)
    mouse_move_id(ctx, scrollbar_id)
    mouse_down(ctx, .Left)
    im_check_eq(ctx, g.active_id, scrollbar_id)?
    im_check(ctx, vars.status.active == 1)?
    mouse_up(ctx, .Left)
    im_check_eq(ctx, g.active_id, input_id)?
    im_check(ctx, vars.status.active == 1)?
    return .Ok
}

// [SECTION] widgets_inputtext_multiline_refocus

/** Test refocusing while active (#4761, #7870), extra to "nav_focus_api" */
widgets_inputtext_multiline_refocus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // SetKeyboardFocusHere() goes through the navigation's move requests
    needs(t, INPUT_TEXT_TESTS_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_multiline_refocus",
            gui_func = widgets_inputtext_multiline_refocus_gui,
            test_func = widgets_inputtext_multiline_refocus_test,
        }
    )
}

widgets_inputtext_multiline_refocus_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.input_text_multiline(
        g,
        "Field",
        vars.str_1,
        f32.[0, 0],
        imgui.ImGuiInputTextFlags_CtrlEnterForNewLine | imgui.ImGuiInputTextFlags_EnterReturnsTrue
    ) {
        imgui.set_keyboard_focus_here(g, -1)
    }
    imgui.end(g)
    return .Ok
}

widgets_inputtext_multiline_refocus_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    input_id :: get_id(ctx, "Field")
    item_click(ctx, "Field")
    im_check_eq(ctx, g.active_id, input_id)?
    key_chars(ctx, "Hello")
    key_press(ctx, key(.Enter))
    im_check_eq(ctx, g.active_id, input_id)?
    return .Ok
}

// [SECTION] widgets_inputtext_multiline_enter

/** Test for Enter key in InputTextMultiline() used for both entering child and input */
widgets_inputtext_multiline_enter #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_multiline_enter",
            gui_func = widgets_inputtext_multiline_enter_gui,
            test_func = widgets_inputtext_multiline_enter_test,
        }
    )
}

widgets_inputtext_multiline_enter_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.button(g, "Above")
    _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0])
    _ = imgui.button(g, "Below")
    imgui.end(g)
    return .Ok
}

widgets_inputtext_multiline_enter_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    input_id :: get_id(ctx, "Field")
    item_click(ctx, "Above")
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.active_id, 0)?
    key_press(ctx, key(.Enter))
    im_check_eq(ctx, g.active_id, input_id)?
    key_chars(ctx, "Hello")
    key_press(ctx, key(.Enter))
    key_chars(ctx, "World")
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello\nWorld")?
    key_press(ctx, key(.Enter) | imgui.ImGuiMod_Ctrl)
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, 0)?
    im_check_eq(ctx, g.nav_id, input_id)?

    key_press(ctx, key(.Tab))
    key_press(ctx, key(.Tab) | imgui.ImGuiMod_Shift)
    im_check_eq(ctx, g.active_id, input_id)?
    /*
     * The Shift+Tab activates the field on the frame the key is let go of, the last one key_press runs. InputText
     * skips its keys on the frame it's activated (ActiveIdIsJustActivated) and its Ctrl+A route takes a frame more
     * to apply, so Ctrl+A on the next frame would be lost. Upstream's test passes, so its engine must run more frames
     * around a key press than the driver's key_press does: this one stands in for them.
     */
    yield(ctx)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    key_press(ctx, key(.Delete))
    im_check_str_eq(ctx, c_string(vars.str_1), "")?
    key_chars(ctx, "Hello")
    key_press(ctx, key(.Enter))
    key_chars(ctx, "World")
    im_check_str_eq(ctx, c_string(vars.str_1), "Hello\nWorld")?
    return .Ok
}

// [SECTION] widgets_inputtext_multiline_tab

/** Test nav Tabbing and Tab character InputTextMultiline() */
widgets_inputtext_multiline_tab #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_multiline_tab",
            gui_func = widgets_inputtext_multiline_tab_gui,
            test_func = widgets_inputtext_multiline_tab_test,
        }
    )
}

widgets_inputtext_multiline_tab_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.button(g, "Above")
    input_text_flags :: if vars.bool_1 {
        imgui.ImGuiInputTextFlags_AllowTabInput
    }
    else {
        imgui.ImGuiInputTextFlags_None
    }
    _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0], input_text_flags)
    _ = imgui.button(g, "Below")
    imgui.end(g)
    return .Ok
}

widgets_inputtext_multiline_tab_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    input_id :: get_id(ctx, "Field")

    // ImGuiInputTextFlags_None
    vars.bool_1 = false
    item_click(ctx, "Above")
    // Highlight Appears
    key_press(ctx, key(.Tab))
    key_press(ctx, key(.Tab))
    yield(ctx)
    im_check_eq(ctx, g.active_id, input_id)?
    im_check_eq(ctx, g.nav_id, input_id)?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "Below"))?
    im_check_eq(ctx, g.active_id, 0)?

    // ImGuiInputTextFlags_None
    vars.bool_1 = true
    item_click(ctx, "Above")
    // Highlight Appears
    key_press(ctx, key(.Tab))
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, input_id)?
    // NOT activated
    im_check_eq(ctx, g.active_id, 0)?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "Below"))?
    im_check_eq(ctx, g.active_id, 0)?
    return .Ok
}

// [SECTION] widgets_inputtext_multiline_linecount

/** widgets_inputtext_multiline_linecount's variables. */
InputTextMultilineCountVars :: struct {
    flags : imgui.ImGuiInputTextFlags,
    window : ptr[mut imgui.ImGuiWindow]?,
    buf : TestStr,
}

/** InputTextMultilineCountVars' destructor. */
input_text_multiline_count_vars_free :: fn(vars : ptr[mut InputTextMultilineCountVars]) {
    test_str_free(&vars.buf)
}

/** Test consistent line count */
widgets_inputtext_multiline_linecount #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_multiline_linecount",
            gui_func = widgets_inputtext_multiline_linecount_gui,
            test_func = widgets_inputtext_multiline_linecount_test,
        },
        InputTextMultilineCountVars.{},
        input_text_multiline_count_vars_free
    )
}

widgets_inputtext_multiline_linecount_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextMultilineCountVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = input_text_multiline_str(g, "Field", &vars.buf, f32.[500, 0], vars.flags)
    // For debugging
    state :: imgui.get_input_text_state(g, imgui.get_item_id(g))
    _ = imgui.begin_child(g, "Field")
    window :: imgui.get_current_window(g)
    vars.window = window
    imgui.end_child(g)
    line_count := -1
    match state {
        case Some(s) => line_count = s.line_count
        case None => {}
    }
    imgui.text(g, "state->LineCount = %", line_count)
    padding_y :: imgui.get_style(g).frame_padding.y * 2.0
    imgui.text(
        g,
        "window->ContentSize = %{.6} => %{.2} lines",
        window.content_size.y,
        (window.content_size.y - padding_y) / imgui.get_text_line_height(g)
    )
    imgui.end(g)
    return .Ok
}

widgets_inputtext_multiline_linecount_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextMultilineCountVars](ctx)
    use_ctrl_shortcuts(ctx)
    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    key_press(ctx, key(.Escape))
    state :: imgui.get_input_text_state(g, get_id(ctx, "Field")) or_return im_check(ctx, false)
    window :: vars.window or_return im_check(ctx, false)
    padding_y :: imgui.get_style(g).frame_padding.y * 2.0

    for n in 0..<4 {
        test_while_active :: (n % 2) == 1
        is_wordwrap :: (n % 4) == 2
        // no actual word-wrapping expected
        vars.flags = if is_wordwrap { imgui.ImGuiInputTextFlags_WordWrap } else { imgui.ImGuiInputTextFlags_None }
        yield(ctx)

        // No trailing \n, widget inactive
        item_input(ctx, "Field")
        key_chars_replace(ctx, "aaaa\nbbb\nccc")
        yield(ctx)
        if test_while_active {
            im_check_eq(ctx, state.line_count, 3)?
        }
        else {
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
        }
        im_check_eq(ctx, window.content_size.y, imgui.get_text_line_height(g) * 3 + padding_y)?

        item_input(ctx, "Field")
        key_chars_replace(ctx, "aaaa\nbbb\nccc\na")
        yield(ctx)
        if test_while_active {
            im_check_eq(ctx, state.line_count, 4)?
        }
        else {
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
        }
        im_check_eq(ctx, window.content_size.y, imgui.get_text_line_height(g) * 4 + padding_y)?

        item_input(ctx, "Field")
        key_chars_replace(ctx, "aaaa\nbbb\nccc\n")
        yield(ctx)
        if test_while_active {
            im_check_eq(ctx, state.line_count, 4)?
        }
        else {
            key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Enter))
        }
        im_check_eq(ctx, window.content_size.y, imgui.get_text_line_height(g) * 4 + padding_y)?
    }
    return .Ok
}

// [SECTION] widgets_inputtext_special_key_chars

/**
 * Test handling of Tab/Enter/Space keys events also emitting text events. (#2467, #1336)
 * Backends are inconsistent in behavior: some don't send a text event for Tab and Enter (but still send it for Space)
 */
widgets_inputtext_special_key_chars #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_special_key_chars",
            gui_func = widgets_inputtext_special_key_chars_gui,
            test_func = widgets_inputtext_special_key_chars_test,
        }
    )
}

widgets_inputtext_special_key_chars_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0], imgui.ImGuiInputTextFlags_AllowTabInput)
    imgui.end(g)
    return .Ok
}

widgets_inputtext_special_key_chars_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")
    item_click(ctx, "Field")
    /*
     * Upstream sets ImGuiTestRunFlags_EnableRawInputs here, so its engine stops submitting input events of its own:
     * the driver submits none but what a test asks for, so there's nothing to turn off.
     */
    yield(ctx)

    imgui.io_add_key_event(&g.io, .Tab, true)
    imgui.io_add_input_character(&g.io, cast[u32]('\t'))
    yield(ctx)
    imgui.io_add_key_event(&g.io, .Tab, false)
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), "\t")?
    imgui.io_add_key_event(&g.io, .Backspace, true)
    yield(ctx)
    imgui.io_add_key_event(&g.io, .Backspace, false)
    yield(ctx)

    imgui.io_add_key_event(&g.io, .Enter, true)
    imgui.io_add_input_character(&g.io, cast[u32]('\r'))
    yield(ctx)
    imgui.io_add_key_event(&g.io, .Enter, false)
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), "\n")?
    imgui.io_add_key_event(&g.io, .Backspace, true)
    yield(ctx)
    imgui.io_add_key_event(&g.io, .Backspace, false)
    yield(ctx)

    imgui.io_add_key_event(&g.io, .Space, true)
    imgui.io_add_input_character(&g.io, cast[u32](' '))
    yield(ctx)
    imgui.io_add_key_event(&g.io, .Space, false)
    yield(ctx)
    im_check_str_eq(ctx, c_string(vars.str_1), " ")?
    return .Ok
}

// [SECTION] widgets_inputtext_deactivate_apply

/** widgets_inputtext_deactivate_apply's variables. */
InputTextDeactivateVars :: struct {
    use_temp_var       : bool,
    use_live_edit      : bool,
    use_mixed_value    : bool,
    value              : imgui.ImVec4,
    activated_frame    : i32 = -1,
    activated_field    : i32 = -1,
    edited_ret_frame   : i32 = -1,
    edited_ret_field   : i32 = -1,
    edited_query_frame : i32 = -1,
    edited_query_field : i32 = -1,
    deactivated_frame  : i32 = -1,
    deactivated_field  : i32 = -1,
    status             : ImGuiTestGenericItemStatus[3],
}

/** Test application of value on DeactivateAfterEdit frame (#4714) */
widgets_inputtext_deactivate_apply #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Tab and Shift+Tab move to the next and previous items through the navigation
    needs(
        t,
        INPUT_TEXT_TESTS_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_deactivate_apply",
            gui_func = widgets_inputtext_deactivate_apply_gui,
            test_func = widgets_inputtext_deactivate_apply_test,
        },
        InputTextDeactivateVars.{}
    )
}

/**
 * What widgets_inputtext_deactivate_apply's GUI records after each of its fields: the field's status, and the frame
 * and field of what happened to it.
 */
deactivate_apply_query :: fn(
    g : ptr[mut imgui.ImGuiContext],
    vars : ptr[mut InputTextDeactivateVars],
    field : i32,
    ret : bool,
    temp_var : imgui.ImVec4
) {
    for &status, n in vars.status {
        if cast[i32](n) == field {
            test_generic_item_status_query_inc(g, status, ret)
        }
    }
    if ret {
        vars.edited_ret_frame = imgui.get_frame_count(g)
        vars.edited_ret_field = field
    }
    if imgui.is_item_edited(g) {
        vars.edited_query_frame = imgui.get_frame_count(g)
        vars.edited_query_field = field
    }
    if imgui.is_item_activated(g) {
        vars.activated_frame = imgui.get_frame_count(g)
        vars.activated_field = field
    }
    if imgui.is_item_deactivated_after_edit(g) {
        vars.deactivated_frame = imgui.get_frame_count(g)
        vars.deactivated_field = field
    }
    if imgui.is_item_deactivated_after_edit(g) && vars.use_temp_var {
        vars.value = temp_var
    }
}

widgets_inputtext_deactivate_apply_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextDeactivateVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.checkbox(g, "Use Temp Var", &vars.use_temp_var)

    temp_var := vars.value
    p :: if vars.use_temp_var { &temp_var } else { &vars.value }

    imgui.push_item_flag(g, imgui.ImGuiItemFlags_LiveEditOnInputScalar, vars.use_live_edit)
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_MixedValue, vars.use_mixed_value)

    ret := imgui.input_float(g, "x", &p[0], 0, 0, "%{.3}", 0)
    deactivate_apply_query(g, vars, 0, ret, temp_var)

    ret = imgui.input_float(g, "y", &p[1], 0, 0, "%{.3}", 0)
    deactivate_apply_query(g, vars, 1, ret, temp_var)

    ret = imgui.input_float(g, "z", &p[2], 0, 0, "%{.3}", 0)
    deactivate_apply_query(g, vars, 2, ret, temp_var)

    imgui.text(g, "Value %{.3} %{.3} %{.3} %{.3}", vars.value.x, vars.value.y, vars.value.z, vars.value.w)
    imgui.text(g, "temp_var %{.3} %{.3} %{.3} %{.3}", temp_var.x, temp_var.y, temp_var.z, temp_var.w)
    imgui.text(g, "Activated frame %, field %", vars.activated_frame, vars.activated_field)
    imgui.text(g, "Edited (ret) frame %, field %", vars.edited_ret_frame, vars.edited_ret_field)
    imgui.text(g, "Edited (query) frame %, field %", vars.edited_query_frame, vars.edited_query_field)
    imgui.text(g, "DeactivatedAfterEdit frame %, field %", vars.deactivated_frame, vars.deactivated_field)

    imgui.pop_item_flag(g)
    imgui.pop_item_flag(g)

    imgui.end(g)
    return .Ok
}

widgets_inputtext_deactivate_apply_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputTextDeactivateVars](ctx)
    use_ctrl_shortcuts(ctx)

    set_ref(ctx, "Test Window")

    for step_variants in 0..<4 {
        vars.use_live_edit = (step_variants & 1) != 0
        vars.use_mixed_value = (step_variants & 2) != 0
        for step in 0..<3 {
            log_info(
                ctx,
                "STEP %, LiveEdit %, MixedMode %",
                step,
                count_of(vars.use_live_edit),
                count_of(vars.use_mixed_value)
            )

            vars.use_temp_var = step > 0
            if step == 0 {
                window_resize(ctx, "", f32.[300, imgui.get_frame_height(g) * 20])
            }

            /*
             * For step 2 we test an edge case where deactivated InputText() is immediately clipped out.
             * FIXME-TESTS: Since this is solved by ItemAdd() clipping rules, it's possible a similar issue can be
             * recreated with clipper.
             */
            if step == 2 {
                window_resize(ctx, "", f32.[300, imgui.get_frame_height(g)])
            }

            vars.value = f32.[0, 0, 0, 0]
            item_click(ctx, "y")
            // Input value but don't press enter
            key_chars_replace(ctx, "123.0")
            if vars.use_temp_var == false {
                im_check_eq(ctx, vars.value.y, if vars.use_live_edit { cast[f32](123.0) } else { cast[f32](0.0) })?
            }
            // Click Next item
            item_click(ctx, "z")
            im_check_eq(ctx, vars.value.y, cast[f32](123.0))?
            im_check(ctx, vars.deactivated_field == 1)?
            key_press(ctx, key(.Escape))

            vars.value = f32.[0, 0, 0, 0]
            item_click(ctx, "y")
            // Input value but don't press enter
            key_chars_replace(ctx, "123.0")
            // Click Previous item
            item_click(ctx, "x")
            im_check_eq(ctx, vars.value.y, cast[f32](123.0))?
            im_check(ctx, vars.deactivated_field == 1)?
            key_press(ctx, key(.Escape))

            vars.value = f32.[0, 0, 0, 0]
            item_click(ctx, "y")
            // Input value but don't press enter
            key_chars_replace(ctx, "123.0")
            // Tab to Next Item
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, vars.value.y, cast[f32](123.0))?
            im_check(ctx, vars.deactivated_field == 1)?
            key_press(ctx, key(.Escape))

            vars.value = f32.[0, 0, 0, 0]
            item_click(ctx, "y")
            // Input value but don't press enter
            key_chars_replace(ctx, "123.0")
            // Tab to previous item
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq(ctx, vars.value.y, cast[f32](123.0))?
            im_check(ctx, vars.deactivated_field == 1)?
            key_press(ctx, key(.Escape))
        }
    }
    return .Ok
}

// [SECTION] widgets_inputtext_wordwrap_1

/** Test word-wrapping ImGuiInputTextFlags_WordWrap (#3237 #952 #1062) */
widgets_inputtext_wordwrap_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, INPUT_TEXT_TESTS_PORTED && imgui.WIDGETS_DRAG_PORTED && imgui.WIDGETS_DATA_TYPE_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "widgets",
            name = "widgets_inputtext_wordwrap_1",
            gui_func = widgets_inputtext_wordwrap_1_gui,
            test_func = widgets_inputtext_wordwrap_1_test,
        }
    )
}

widgets_inputtext_wordwrap_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if vars.width == 0.0 {
        vars.width = 120.0
    }

    if imgui.small_button(g, "Pattern 1") {
        //  0..17, 18..40, 41..66
        buffer_set(vars.str_1, "Aaaaa Aaaaa AAAAA\n  Bbbbbb Bbbbbb BBBBBB\nCcccccc Cccccccc CCCCCCCC\n")
    }
    if imgui.small_button(g, "Pattern 2") {
        //  0..17, 18..42, 43..58
        buffer_set(vars.str_1, "Aaaaa Aaaaa AAAAA\n  Bbbbbbbbb Bbbbbb BBBBB\nCcccccccc Cccccccc CCCCCC\n")
    }

    _ = imgui.drag_float(g, "Width", &vars.width, 1.0, 0.0, 200.0)

    imgui.push_style_var(g, .FramePadding, f32.[0.0, 0.0])
    input_text_flags :: imgui.ImGuiInputTextFlags_WordWrap
    imgui.set_next_item_width(g, vars.width)
    _ = imgui.input_text_multiline(g, "Field", vars.str_1, f32.[0, 0], input_text_flags)
    imgui.pop_style_var(g)

    match imgui.get_input_text_state(g, imgui.get_item_id(g)) {
        case Some(state) => {
            imgui.text(g, "Cursor %/%", imgui.input_text_state_get_cursor_pos(state), state.text_len)
            imgui.text(g, "LineCount: %", state.line_count)
            imgui.text(g, "LastMoveLR: %", state.last_move_direction_lr)
            imgui.text(g, "PreferredX: %{.0}", imgui.input_text_state_get_preferred_offset_x(state))
        }
        case None => {}
    }

    imgui.end(g)
    return .Ok
}

/** ImGuiDir_Left and ImGuiDir_Right as ImGuiInputTextState.last_move_direction_lr holds them. */
DIR_LEFT_LR :: cast[i8](imgui.ImGuiDir.Left)
DIR_RIGHT_LR :: cast[i8](imgui.ImGuiDir.Right)

widgets_inputtext_wordwrap_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    use_ctrl_shortcuts(ctx)
    vars.width = imgui.calc_text_size(g, "Ccccccc Cccccccc CCCCCCCC").x + 10.0 + imgui.get_style(g).scrollbar_size

    set_ref(ctx, "Test Window")
    item_click(ctx, "Pattern 1")
    item_click(ctx, "Field")

    // ALL UP/DOWN KEYS USAGE ARE ASSUMING A MONOSPACE FONT

    /*
     * [No wrapping yet]
     * Aaaaa Aaaaa AAAAA           //  0..17
     *   Bbbbbb Bbbbbb BBBBBB      // 18..40
     * Ccccccc Cccccccc CCCCCCCC   // 41..66
     */
    state :: imgui.get_input_text_state(g, get_id(ctx, "Field")) or_return im_check(ctx, false)
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 67)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 67)?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 66)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 41)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 41)?
    key_press(ctx, key(.LeftArrow))
    // after last B
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 40)?
    key_press(ctx, key(.DownArrow))
    // assume monospace font
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 66 - 3)?
    key_press(ctx, key(.UpArrow))
    // after last B
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 40)?
    key_press(ctx, key(.UpArrow))
    // after last A
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17)?

    /*
     * [Wrapping 1]
     * Aaaaa Aaaaa AAAAA    //  0..17
     *   Bbbbbb Bbbbbb_     // 18..34
     * BBBBBB               // 34..40
     * Ccccccc Cccccccc_    // 41..58
     * CCCCCCCC             // 58..66
     */
    vars.width = imgui.calc_text_size(g, "Aaaaa Aaaaa AAAAA ").x + imgui.get_style(g).scrollbar_size
    yield(ctx, 2)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.End))
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 66)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 58)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 41)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 41)?
    key_press(ctx, key(.End))
    // 58  // After second "Ccccccc" *before* space.
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 57 + 1)?
    key_press(ctx, key(.LeftArrow))
    key_press(ctx, key(.End))
    // 58
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 57 + 1)?
    key_press(ctx, key(.End))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 66)?
    key_press(ctx, key(.UpArrow))
    // After first "Ccccccc"
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 40 + 1 + 8)?
    key_press(ctx, key(.UpArrow))
    // after last B
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 40)?
    key_press(ctx, key(.UpArrow))
    // after first "  Bbbbbb"
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17 + 1 + 8)?

    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
    key_press(ctx, key(.End))
    // after last "AAAAA"
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17)?
    key_press(ctx, key(.DownArrow))
    // after mid "Bbbbb_"
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 34)?
    key_press(ctx, key(.UpArrow))
    // back
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17)?

    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.End))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 67)?
    im_check_eq(ctx, imgui.input_text_state_get_preferred_offset_x(state), cast[f32](-1.0))?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_RIGHT_LR)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 58)?
    im_check_eq(ctx, imgui.input_text_state_get_preferred_offset_x(state), cast[f32](0.0))?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?

    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
    im_check_eq(ctx, imgui.input_text_state_get_preferred_offset_x(state), cast[f32](-1.0))?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 18)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 34)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 18)?
    state.last_move_direction_lr = DIR_RIGHT_LR
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 34)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?

    /*
     * [Wrapping 2]
     * Aaaaa_    //  0..6
     * Aaaaa_    //  6..12
     * AAAAA     // 12..17
     * __Bbbbbb  // 18..26
     * _Bbbbbb   // 26..34
     * BBBBBB    // 34..40
     * Ccccccc_  // 41..49
     * Cccccccc  // 49..57
     * _CCCCCCCC // 57..66
     */
    vars.width = imgui.calc_text_size(g, "Aaaaa    ").x + imgui.get_style(g).scrollbar_size
    yield(ctx, 2)
    item_click(ctx, "Field")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?
    key_press(ctx, key(.End))
    // On wrapping-point
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 12)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_RIGHT_LR)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17)?
    key_press(ctx, key(.Home))
    // On wrapping-point
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 12)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?

    // Up from the end of the first wrapped row.
    key_press(ctx, key(.End))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_RIGHT_LR)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?

    // Shift+Up from the same wrapping-point, on the start side of the second row.
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 6)?
    im_check_eq(ctx, state.last_move_direction_lr, DIR_LEFT_LR)?
    key_press(ctx, imgui.ImGuiMod_Shift | key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
    im_check_eq(ctx, imgui.input_text_state_get_selection_start(state), 6)?
    im_check_eq(ctx, imgui.input_text_state_get_selection_end(state), 0)?

    /*
     * [Wrapping 3]
     * Aaaaa Aaaaa AAAAA
     *   Bbbbbbbbb Bbbbbb BBBBB
     * Ccccccccc Cccccccc CCCCCC
     * ->
     * Aaaaa Aaaaa AAAAA    //  0..17
     *   Bbbbbbbbb_         // 18..30
     * Bbbbbb BBBBB         // 30..42
     * Ccccccccc_           // 43..53
     * Cccccccc CCCCCC      // 53..68
     */
    vars.width = imgui.calc_text_size(g, "Aaaaa Aaaaa AAAAA").x + 4 + imgui.get_style(g).scrollbar_size
    item_click(ctx, "Pattern 2")
    yield(ctx, 2)
    item_click(ctx, "Field")
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Home))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
    key_press(ctx, key(.End))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 30)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 42)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 53)?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 68)?
    key_press(ctx, key(.DownArrow))
    // \n
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 69)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 68)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 53)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 42)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 30)?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 17)?
    key_press(ctx, key(.UpArrow))
    // stb_textedit 1.15: Up on the first row moves to its start.
    im_check_eq(ctx, imgui.input_text_state_get_cursor_pos(state), 0)?
    return .Ok
}
