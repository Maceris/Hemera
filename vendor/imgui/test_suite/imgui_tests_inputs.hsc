package imgui_test_suite

import testing from "std:testing"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_inputs.cpp: Copyright (c) 2018-2026 Omar Cornut,
 * MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of.
 */

// [SECTION] Helpers

/** ImGuiMod_CtrlAfterMacTranslation: the mod Ctrl reads as, Super with macOS behaviors. */
ctrl_after_mac_translation :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiKeyChord {
    return if g.io.config_mac_osx_behaviors { imgui.ImGuiMod_Super } else { imgui.ImGuiMod_Ctrl }
}

/** A single ImGuiMod_ flag as the key the input functions take it as, as upstream's ImGuiKey values include them. */
mod_key :: fn(mod : imgui.ImGuiKeyChord) -> imgui.ImGuiKey {
    return cast[imgui.ImGuiKey](mod)
}

/** io.InputQueueCharacters.Size == 1 && io.InputQueueCharacters[0] == c. */
input_queue_is :: fn(io : ptr[imgui.ImGuiIO], c : u32) -> bool {
    return io.input_queue_characters.count == 1 && io.input_queue_characters[0] == c
}

// [SECTION] inputs_io_capture_on_release_not_owned

/** Test io.WantCaptureMouse button on frame where a button that's not owned by imgui is released (#1392). */
inputs_io_capture_on_release_not_owned #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_io_capture_on_release_not_owned",
            test_func = inputs_io_capture_on_release_not_owned_test,
        }
    )
}

inputs_io_capture_on_release_not_owned_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    mouse_move_to_void(ctx)
    mouse_down(ctx, .Left)
    im_check_eq(ctx, g.io.want_capture_mouse, false)?
    im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?

    mouse_move(ctx, "Dear ImGui Demo", ImGuiTestOpFlags_NoCheckHoveredId)
    im_check_eq(ctx, g.io.want_capture_mouse, false)?
    im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?

    // Include a yield
    mouse_up(ctx, .Left)
    // Test bug reported by #1392
    im_check_eq(ctx, g.io.want_capture_mouse, false)?

    yield(ctx)
    im_check_eq(ctx, g.io.want_capture_mouse, true)?
    return .Ok
}

// [SECTION] inputs_io_inputqueue

/** Test input queue trickling. */
inputs_io_inputqueue #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_io_inputqueue",
            gui_func = inputs_io_inputqueue_gui,
            test_func = inputs_io_inputqueue_test,
        }
    )
}

inputs_io_inputqueue_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_pos(g, f32.[80, 80])
    imgui.set_next_window_size(g, f32.[500, 500])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoResize)

    // Simulate InputText() without eating inputs
    if vars.bool_1 {
        g.platform_ime_data.want_text_input = true
        match imgui.get_main_viewport(g) {
            case Some(viewport) => g.platform_ime_data.viewport_id = viewport.id
            case None => {}
        }
    }
    // InputText() and SetKeyboardFocusHere() are commented out upstream: see the 2025/04/24 comment below.
    imgui.end(g)
    return .Ok
}

inputs_io_inputqueue_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    g :: ctx.ui_context
    io :: &g.io

    /*
     * Upstream sets ImGuiTestRunFlags_EnableRawInputs: the driver only queues events, so the test's own go through as
     * they are
     */
    yield(ctx)

    // MousePos -> 1 frame
    imgui.io_add_mouse_pos_event(io, 100.0, 100.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[100.0, 100.0])?

    // MousePos x3 -> 1 frame
    imgui.io_add_mouse_pos_event(io, 110.0, 110.0)
    imgui.io_add_mouse_pos_event(io, 120.0, 120.0)
    imgui.io_add_mouse_pos_event(io, 130.0, 130.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[130.0, 130.0])?

    // MousePos, MouseButton -> 1 frame
    imgui.io_add_mouse_pos_event(io, 140.0, 140.0)
    imgui.io_add_mouse_button_event(io, 0, true)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[140.0, 140.0])?
    im_check_eq(ctx, io.mouse_down[0], true)?
    imgui.io_add_mouse_button_event(io, 0, false)
    yield(ctx)

    // MouseButton | MousePos -> 2 frames
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_pos_event(io, 150.0, 150.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[140.0, 140.0])?
    im_check_eq(ctx, io.mouse_down[0], true)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[150.0, 150.0])?
    im_check_eq(ctx, io.mouse_down[0], true)?
    imgui.io_add_mouse_button_event(io, 0, false)
    yield(ctx)

    // MousePos, MouseButton | MousePos -> 2 frames
    imgui.io_add_mouse_pos_event(io, 100.0, 100.0)
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_pos_event(io, 110.0, 110.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[100.0, 100.0])?
    im_check_eq(ctx, io.mouse_down[0], true)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[110.0, 110.0])?
    im_check_eq(ctx, io.mouse_down[0], true)?
    imgui.io_add_mouse_button_event(io, 0, false)
    yield(ctx)

    // MouseButton down 0 | up 0 -> 2 frames
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_button_event(io, 0, false)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], true)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], false)?
    yield(ctx)

    // MouseButton down 0, down 1, up 0, up 1 -> 2 frames
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_button_event(io, 1, true)
    imgui.io_add_mouse_button_event(io, 0, false)
    imgui.io_add_mouse_button_event(io, 1, false)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], true)?
    im_check_eq(ctx, io.mouse_down[1], true)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], false)?
    im_check_eq(ctx, io.mouse_down[1], false)?
    yield(ctx)

    // MouseButton down 0 | up 0 | down 0 -> 3 frames
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_button_event(io, 0, false)
    imgui.io_add_mouse_button_event(io, 0, true)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], true)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], false)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], true)?
    imgui.io_add_mouse_button_event(io, 0, false)
    yield(ctx)

    /*
     * MouseButton double-click -> 4 frames
     * Ensure previous clicks are not counted
     */
    sleep_no_skip(ctx, 1.0, 1.0)
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_button_event(io, 0, false)
    imgui.io_add_mouse_button_event(io, 0, true)
    imgui.io_add_mouse_button_event(io, 0, false)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], true)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], false)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], true)?
    im_check(ctx, imgui.is_mouse_double_clicked(g, .Left))?
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[0], false)?

    // MousePos | MouseWheel -> 2 frame
    imgui.io_add_mouse_pos_event(io, 100.0, 100.0)
    imgui.io_add_mouse_wheel_event(io, 0.0, 1.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[100.0, 100.0])?
    im_check_eq(ctx, io.mouse_wheel, 0.0)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 1.0)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 0.0)?

    // MouseWheel, MouseWheel -> 1 frame
    imgui.io_add_mouse_wheel_event(io, 0.0, 1.0)
    imgui.io_add_mouse_wheel_event(io, 0.0, 1.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 2.0)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 0.0)?

    // MouseWheel | MousePos -> 2 frames
    imgui.io_add_mouse_wheel_event(io, 0.0, 2.0)
    imgui.io_add_mouse_pos_event(io, 110.0, 110.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[100.0, 100.0])?
    im_check_eq(ctx, io.mouse_wheel, 2.0)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[110.0, 110.0])?
    im_check_eq(ctx, io.mouse_wheel, 0.0)?
    yield(ctx)

    // MouseWheel | MouseButton -> 2 frames
    imgui.io_add_mouse_wheel_event(io, 0.0, 2.0)
    imgui.io_add_mouse_button_event(io, 1, true)
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 2.0)?
    im_check_eq(ctx, io.mouse_down[1], false)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 0.0)?
    im_check_eq(ctx, io.mouse_down[1], true)?
    imgui.io_add_mouse_button_event(io, 1, false)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[1], false)?

    // MouseButton | MouseWheel -> 2 frames
    imgui.io_add_mouse_button_event(io, 1, true)
    imgui.io_add_mouse_wheel_event(io, 0.0, 3.0)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[1], true)?
    im_check_eq(ctx, io.mouse_wheel, 0.0)?
    yield(ctx)
    im_check_eq(ctx, io.mouse_wheel, 3.0)?
    im_check_eq(ctx, io.mouse_down[1], true)?
    yield(ctx)
    imgui.io_add_mouse_button_event(io, 1, false)
    yield(ctx)
    im_check_eq(ctx, io.mouse_down[1], false)?

    // MousePos, Key -> 1 frame
    imgui.io_add_mouse_pos_event(io, 120.0, 120.0)
    imgui.io_add_key_event(io, .F, true)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[120.0, 120.0])?
    im_check_eq(ctx, imgui.is_key_pressed(g, .F), true)?
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_pressed(g, .F), false)?
    im_check_eq(ctx, imgui.is_key_down(g, .F), true)?
    imgui.io_add_key_event(io, .F, false)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .F), false)?

    // MouseButton Ctrl+Left = Right alias for macOS X (#2343)
    backup_is_osx :: io.config_mac_osx_behaviors
    for is_osx in 0..<2 {
        log_debug(ctx, "Testing Super+LeftClick atlas (osx=%)", is_osx)
        io.config_mac_osx_behaviors = is_osx != 0
        yield(ctx)
        if io.config_mac_osx_behaviors {
            // In a twisted plot of fate, because we feed raw input we use Ctrl here and not Super
            imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
            imgui.io_add_mouse_button_event(io, 0, true)
            yield(ctx)
            im_check_eq(ctx, io.mouse_down[0], false)?
            // Aliased
            im_check_eq(ctx, io.mouse_down[1], true)?
            yield(ctx, 3)
            im_check_eq(ctx, io.mouse_down[0], false)?
            // Still aliased
            im_check_eq(ctx, io.mouse_down[1], true)?
            imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
            yield(ctx)
            // Still aliased: ensure what's more sensible design for this
            im_check_eq(ctx, io.mouse_down[1], true)?
            imgui.io_add_mouse_button_event(io, 0, false)
            yield(ctx)
            // Still aliased for release
            im_check_eq(ctx, io.mouse_down[1], false)?
        }
        else {
            imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Super), true)
            imgui.io_add_mouse_button_event(io, 0, true)
            yield(ctx)
            im_check_eq(ctx, io.mouse_down[0], true)?
            // Not aliased
            im_check_eq(ctx, io.mouse_down[1], false)?
            yield(ctx, 3)
            im_check_eq(ctx, io.mouse_down[0], true)?
            // Still not aliased
            im_check_eq(ctx, io.mouse_down[1], false)?
            imgui.io_add_mouse_button_event(io, 0, false)
            yield(ctx)
            // Still not aliased for release
            im_check_eq(ctx, io.mouse_down[0], false)?
            imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Super), false)
        }
    }
    io.config_mac_osx_behaviors = backup_is_osx
    yield(ctx)

    // Key | MousePos -> 2 frames
    imgui.io_add_key_event(io, .G, true)
    imgui.io_add_mouse_pos_event(io, 130.0, 130.0)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_pressed(g, .G), true)?
    im_check_ne(ctx, io.mouse_pos, f32.[130.0, 130.0])?
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_pressed(g, .G), false)?
    im_check_eq(ctx, imgui.is_key_down(g, .G), true)?
    im_check_eq(ctx, io.mouse_pos, f32.[130.0, 130.0])?
    imgui.io_add_key_event(io, .G, false)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .G), false)?

    // Key Down | Key Up | Key Down -> 3 frames
    imgui.io_add_key_event(io, .H, true)
    imgui.io_add_key_event(io, .H, false)
    imgui.io_add_key_event(io, .H, true)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .H), true)?
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .H), false)?
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .H), true)?
    imgui.io_add_key_event(io, .H, false)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .H), false)?

    // Key down, Key down (other) -> 1 frame
    imgui.io_add_key_event(io, .I, true)
    imgui.io_add_key_event(io, .J, true)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .I), true)?
    im_check_eq(ctx, imgui.is_key_down(g, .J), true)?
    imgui.io_add_key_event(io, .I, false)
    imgui.io_add_key_event(io, .J, false)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .I), false)?
    im_check_eq(ctx, imgui.is_key_down(g, .J), false)?

    // Char -> 1 frame
    imgui.clear_active_id(g)
    imgui.io_add_input_character(io, 0x4C)
    yield(ctx)
    im_check(ctx, input_queue_is(io, 0x4C))?
    yield(ctx)
    im_check(ctx, io.input_queue_characters.count == 0)?

    // Test with and without active InputText()
    INPUT_TEXT_STEPS :: 2
    for step in 0..<INPUT_TEXT_STEPS {
        is_input_text_active :: step == 1
        /*
         * 2025/04/24: Clicking an InputText() here would be nice, but InputText() actually running means
         * InputQueueCharacters is emptied each run, and its convenient to test for its size.
         */
        // Simulate activated InputText()
        vars.bool_1 = is_input_text_active
        yield(ctx)

        /*
         * Here we submit ImGuiKey_K vs 'L' but the fact that they match or not is not a problem. Should probably
         * change them to match to avoid any doubt.
         */

        /*
         * Key down | MaybeChar-Char -> 1 frames when InputText() is active from IMGUI_VERSION_NUM >= 19102, 2 frames
         * before. Key down, MaybeChar-Char -> 1 frames otherwise.
         */
        imgui.io_add_key_event(io, .K, true)
        imgui.io_add_input_character(io, 0x4C)
        yield(ctx)
        im_check_eq(ctx, imgui.is_key_down(g, .K), true)?
        im_check(ctx, input_queue_is(io, 0x4C))?
        imgui.io_add_key_event(io, .K, false)
        yield(ctx)
        im_check(ctx, io.input_queue_characters.count == 0)?

        /*
         * Char | MaybeChar-Key -> 2 frames when InputText() is active from IMGUI_VERSION_NUM >= 19102, 2 frames
         * before. Char, MaybeChar-Key -> 1 frame otherwise.
         */
        imgui.io_add_input_character(io, 0x4C)
        imgui.io_add_key_event(io, .K, true)
        yield(ctx)
        im_check(ctx, input_queue_is(io, 0x4C))?
        im_check_eq(ctx, imgui.is_key_down(g, .K), true)?
        yield(ctx)
        im_check(ctx, io.input_queue_characters.count == 0)?
        imgui.io_add_key_event(io, .K, false)
        yield(ctx)

        /*
         * See #7889. NonChar-Key down | Char -> 2 frames when InputText() is active. NonChar-Key down, Char -> 1
         * frames otherwise.
         */
        imgui.io_add_key_event(io, .LeftArrow, true)
        imgui.io_add_input_character(io, 0x4C)
        yield(ctx)
        im_check_eq(ctx, imgui.is_key_down(g, .LeftArrow), true)?
        if is_input_text_active {
            im_check(ctx, io.input_queue_characters.count == 0)?
            yield(ctx)
        }
        im_check(ctx, input_queue_is(io, 0x4C))?
        imgui.io_add_key_event(io, .LeftArrow, false)
        yield(ctx)
        im_check(ctx, io.input_queue_characters.count == 0)?

        // Char | NonChar-Key -> 2 frames when InputText() is active. Char, NonChar-Key -> 1 frame otherwise.
        imgui.io_add_input_character(io, 0x4C)
        imgui.io_add_key_event(io, .LeftArrow, true)
        yield(ctx)
        im_check(ctx, input_queue_is(io, 0x4C))?
        if is_input_text_active {
            im_check_eq(ctx, imgui.is_key_down(g, .LeftArrow), false)?
            yield(ctx)
            im_check(ctx, io.input_queue_characters.count == 0)?
        }
        im_check_eq(ctx, imgui.is_key_down(g, .LeftArrow), true)?
        yield(ctx)
        imgui.io_add_key_event(io, .LeftArrow, false)
        yield(ctx)
    }

    // Key, KeyMods -> 1 frame
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?
    imgui.io_add_key_event(io, .K, true)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Shift), true)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .K), true)?
    im_check_eq(ctx, io.key_mods, ctrl_after_mac_translation(g) | imgui.ImGuiMod_Shift)?
    imgui.io_add_key_event(io, .K, false)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Shift), false)
    yield(ctx)

    // KeyMods, Key -> 1 frame
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Shift), true)
    imgui.io_add_key_event(io, .K, true)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .K), true)?
    im_check_eq(ctx, io.key_mods, ctrl_after_mac_translation(g) | imgui.ImGuiMod_Shift)?
    imgui.io_add_key_event(io, .K, false)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Shift), false)
    yield(ctx)

    // KeyMods | KeyMods (same) -> 2 frames
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
    yield(ctx)
    im_check_eq(ctx, io.key_mods, ctrl_after_mac_translation(g))?
    yield(ctx)
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?

    // KeyMods, KeyMods (different) -> 1 frame
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Shift), true)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Shift), false)
    yield(ctx)
    im_check_eq(ctx, io.key_mods, ctrl_after_mac_translation(g) | imgui.ImGuiMod_Shift)?
    yield(ctx)
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?

    // MousePos, KeyMods -> 1 frame
    imgui.io_add_mouse_pos_event(io, 200.0, 200.0)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[200.0, 200.0])?
    im_check(ctx, io.key_mods == ctrl_after_mac_translation(g))?
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
    yield(ctx)
    im_check(ctx, io.input_queue_characters.count == 0)?
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?

    // KeyMods | MousePos -> 2 frames
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), true)
    imgui.io_add_mouse_pos_event(io, 210.0, 210.0)
    imgui.io_add_key_event(io, mod_key(imgui.ImGuiMod_Ctrl), false)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[200.0, 200.0])?
    im_check(ctx, io.key_mods == ctrl_after_mac_translation(g))?
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[210.0, 210.0])?
    im_check(ctx, io.key_mods == imgui.ImGuiMod_None)?

    // MousePos | Char -> 2 frames
    imgui.io_add_mouse_pos_event(io, 220.0, 220.0)
    imgui.io_add_input_character(io, 0x42)
    yield(ctx)
    im_check_eq(ctx, io.mouse_pos, f32.[220.0, 220.0])?
    im_check(ctx, io.input_queue_characters.count == 0)?
    yield(ctx)
    im_check(ctx, input_queue_is(io, 0x42))?
    yield(ctx)
    im_check(ctx, io.input_queue_characters.count == 0)?

    /*
     * Test analog values with trickling. Upstream's engine sets _HasGamepad even in ImGuiTestRunFlags_EnableRawInputs
     * mode; the driver's context has it set from the start.
     */
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, false, 0.0)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_pressed(g, .GamepadLStickUp), false)?
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, true, 0.5)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_pressed(g, .GamepadLStickUp), true)?
    im_check_eq(ctx, imgui.get_key_data(g, .GamepadLStickUp).analog_value, 0.5)?
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, true, 0.6)
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, true, 0.7)
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, true, 0.8)
    yield(ctx)
    im_check_eq(ctx, imgui.is_key_down(g, .GamepadLStickUp), true)?
    im_check_eq(ctx, imgui.get_key_data(g, .GamepadLStickUp).analog_value, 0.8)?
    imgui.io_add_mouse_pos_event(io, 0.0, 0.0)
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, true, 0.81)
    imgui.io_add_mouse_pos_event(io, 10.0, 10.0)
    imgui.io_add_mouse_pos_event(io, 20.0, 20.0)
    imgui.io_add_key_analog_event(io, .GamepadLStickUp, true, 0.82)
    yield(ctx)
    im_check_eq(ctx, imgui.get_mouse_pos(g), f32.[20.0, 20.0])?
    im_check_eq(ctx, imgui.is_key_down(g, .GamepadLStickUp), true)?
    im_check_eq(ctx, imgui.get_key_data(g, .GamepadLStickUp).analog_value, 0.82)?
    return .Ok
}

// [SECTION] inputs_io_inputqueue_multi_context

/** Test IO with multiple-context (#6199, #6256). */
inputs_io_inputqueue_multi_context #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_io_inputqueue_multi_context",
            test_func = inputs_io_inputqueue_multi_context_test,
        }
    )
}

inputs_io_inputqueue_multi_context_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    c1 :: ctx.ui_context
    c2 :: imgui.create_context()
    c3 :: imgui.create_context()

    im_check(
        ctx,
        c1.input_events_queue.count == 0 && c2.input_events_queue.count == 0 && c3.input_events_queue.count == 0
    )?
    // Upstream's SetCurrentContext(NULL) here: the port has no current context, each IO reaches its own through io.ctx
    imgui.io_add_key_event(&c1.io, .Key1, true)
    imgui.io_add_key_event(&c2.io, .Key2, true)
    imgui.io_add_key_event(&c2.io, .Key2, false)
    imgui.io_add_key_event(&c3.io, .Key3, true)

    im_check(
        ctx,
        c1.input_events_queue.count == 1 && c2.input_events_queue.count == 2 && c3.input_events_queue.count == 1
    )?
    imgui.destroy_context(c3)
    imgui.destroy_context(c2)
    return .Ok
}

// [SECTION] inputs_io_inputqueue_filtering

/** Test input queue filtering of duplicates (#5599). */
inputs_io_inputqueue_filtering #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_io_inputqueue_filtering",
            test_func = inputs_io_inputqueue_filtering_test,
        }
    )
}

inputs_io_inputqueue_filtering_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    io :: &g.io

    /*
     * Upstream sets ImGuiTestRunFlags_EnableRawInputs: the driver only queues events, so the test's own go through as
     * they are
     */
    yield(ctx)

    imgui.io_add_mouse_pos_event(io, -imgui.FLT_MAX, -imgui.FLT_MAX)
    yield(ctx)
    im_check(ctx, g.input_events_queue.count == 0)?

    void_pos := find_existing_void_pos_on_viewport(ctx)
    if void_pos.x < 0 {
        void_pos = f32.[1.0, 1.0]
    }

    imgui.io_add_key_event(io, .Space, true)
    imgui.io_add_mouse_pos_event(io, void_pos.x, void_pos.y)
    imgui.io_add_mouse_button_event(io, 1, true)
    imgui.io_add_mouse_wheel_event(io, 0.0, 1.0)
    im_check(ctx, g.input_events_queue.count == 4)?

    // May interfere
    imgui.io_add_mouse_button_event(io, 1, true)
    imgui.io_add_mouse_pos_event(io, void_pos.x, void_pos.y)
    imgui.io_add_key_event(io, .Space, true)
    imgui.io_add_mouse_wheel_event(io, 0.0, 0.0)
    im_check(ctx, g.input_events_queue.count == 4)?

    yield(ctx, 4)
    im_check(ctx, g.input_events_queue.count == 0)?
    im_check(ctx, io.app_focus_lost == false)?
    imgui.io_add_focus_event(io, true)
    imgui.io_add_focus_event(io, true)
    im_check(ctx, g.input_events_queue.count == 0)?
    return .Ok
}

// [SECTION] inputs_io_mod_shortcut

// Test ImGuiMod_Shortcut redirect (#5923): upstream builds it only for IMGUI_VERSION_NUM < 19063, so it isn't ported.

// [SECTION] inputs_repeat_key

/**
 * Test key and key chord repeat behaviors and ImGuiInputFlags_RepeatUntilXXX flags. This has some overlap with
 * "inputs_routing_shortcut". Also see "inputs_repeat_typematic" for lower-level timing calculations.
 */
inputs_repeat_key #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_repeat_key",
            gui_func = inputs_repeat_key_gui,
            test_func = inputs_repeat_key_test,
        }
    )
}

inputs_repeat_key_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    counters :: &ctx.generic_vars.int_array
    k :: imgui.ImGuiKey.A
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    counters[0] += count_of(imgui.is_key_pressed_input_flags(g, k, imgui.ImGuiInputFlags_None))
    counters[1] += count_of(imgui.is_key_pressed_input_flags(g, k, imgui.ImGuiInputFlags_Repeat))
    counters[2] += count_of(imgui.is_key_pressed_input_flags(g, k, imgui.ImGuiInputFlags_RepeatUntilRelease))
    counters[3] += count_of(imgui.is_key_pressed_input_flags(g, k, imgui.ImGuiInputFlags_RepeatUntilKeyModsChange))
    counters[4] += count_of(
        imgui.is_key_pressed_input_flags(g, k, imgui.ImGuiInputFlags_RepeatUntilKeyModsChangeFromNone)
    )
    counters[5] += count_of(imgui.is_key_pressed_input_flags(g, k, imgui.ImGuiInputFlags_RepeatUntilOtherKeyPress))
    imgui.text(g, "% (_None)", counters[0])
    imgui.text(g, "% (_Repeat)", counters[1])
    imgui.text(g, "% (_RepeatUntilRelease)", counters[2])
    imgui.text(g, "% (_RepeatUntilKeyModsChange)", counters[3])
    imgui.text(g, "% (_RepeatUntilKeyModsChangeFromNone)", counters[4])
    imgui.text(g, "% (_RepeatUntilOtherKeyPress)", counters[5])
    imgui.end(g)
    return .Ok
}

/** memset(counters, 0, sizeof(int) * 6). */
clear_counters :: fn(counters : ptr[mut i32[16]]) {
    for n in 0..<6 {
        counters[n] = 0
    }
}

inputs_repeat_key_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    counters :: &ctx.generic_vars.int_array
    k :: imgui.ImGuiKey.A

    key_press(ctx, key(k))
    for n in 0..<6 {
        im_check_eq(ctx, counters[n], 1)?
    }
    clear_counters(counters)

    duration : f32 : 0.8
    repeat_count_for_duration :: 1
        + imgui.calc_typematic_repeat_amount(0.0, duration, g.io.key_repeat_delay, g.io.key_repeat_rate)
    repeat_count_for_duration_x2 :: 1
        + imgui.calc_typematic_repeat_amount(0.0, duration * 2, g.io.key_repeat_delay, g.io.key_repeat_rate)

    key_hold(ctx, key(k), duration)
    im_check_eq(ctx, counters[0], 1)?
    for n in 1..<6 {
        im_check_eq(ctx, counters[n], repeat_count_for_duration)?
    }
    clear_counters(counters)

    /*
     * Use KeySetEx() as we deal with precise timing (other functions add extra yields). Hold Key and press Ctrl
     * mid-way. IMPORTANT: we hold ImGuiMod_Ctrl down but test engine virtual backend doesn't emit a key for this.
     * Exact ImGuiMod_Ctrl <> ImGuiKey_LeftCtrl / ImGuiKey_Right synchronization is technically backend dependent as we
     * relay this ambiguity from OS layers themselves.
     */
    key_set_ex(ctx, key(k), true, duration)
    for n in 1..<6 {
        im_check_eq(ctx, counters[n], repeat_count_for_duration)?
    }
    // Press Ctrl
    key_set_ex(ctx, imgui.ImGuiMod_Ctrl, true, duration)
    im_check_eq(ctx, counters[2], repeat_count_for_duration_x2)?
    // _RepeatUntilKeyModsChange
    im_check_eq(ctx, counters[3], repeat_count_for_duration)?
    // _RepeatUntilKeyModsChangeFromNone
    im_check_eq(ctx, counters[4], repeat_count_for_duration)?
    /*
     * _RepeatUntilOtherKeyPress. <--- If this fails it can be because ImGuiMod_Ctrl isn't detected as a Key Press in
     * LastKeyboardKeyPressTime handling logic.
     */
    im_check_eq(ctx, counters[5], repeat_count_for_duration)?
    key_up(ctx, imgui.ImGuiMod_Ctrl | key(k))
    clear_counters(counters)

    /*
     * Hold Ctrl+Key and release Ctrl mid-way. _RepeatUntilKeyModsChangeFromNone behave differently in this direction,
     * as the behavior is useful for certain shortcut handling.
     */
    key_set_ex(ctx, imgui.ImGuiMod_Ctrl | key(k), true, duration)
    for n in 1..<6 {
        im_check_eq(ctx, counters[n], repeat_count_for_duration)?
    }
    // Release Ctrl
    key_set_ex(ctx, imgui.ImGuiMod_Ctrl, false, duration)
    im_check_eq(ctx, counters[2], repeat_count_for_duration_x2)?
    // _RepeatUntilKeyModsChange
    im_check_eq(ctx, counters[3], repeat_count_for_duration)?
    // _RepeatUntilKeyModsChangeFromNone
    im_check_eq(ctx, counters[4], repeat_count_for_duration_x2)?
    // _RepeatUntilOtherKeyPress
    im_check_eq(ctx, counters[5], repeat_count_for_duration_x2)?
    key_up(ctx, key(k))
    clear_counters(counters)

    // Hold Key and press another key
    key_set_ex(ctx, key(k), true, duration)
    for n in 1..<6 {
        im_check_eq(ctx, counters[n], repeat_count_for_duration)?
    }
    // Press any other key!
    key_set_ex(ctx, key(.UpArrow), true, duration)
    im_check_eq(ctx, counters[2], repeat_count_for_duration_x2)?
    // _RepeatUntilKeyModsChange
    im_check_eq(ctx, counters[3], repeat_count_for_duration_x2)?
    // _RepeatUntilKeyModsChangeFromNone
    im_check_eq(ctx, counters[4], repeat_count_for_duration_x2)?
    // _RepeatUntilOtherKeyPress
    im_check_eq(ctx, counters[5], repeat_count_for_duration)?
    key_up(ctx, key(k))
    key_up(ctx, key(.UpArrow))
    clear_counters(counters)
    return .Ok
}

// [SECTION] inputs_repeat_typematic

inputs_repeat_typematic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "inputs", name = "inputs_repeat_typematic", test_func = inputs_repeat_typematic_test}
    )
}

inputs_repeat_typematic_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    log_debug(ctx, "Regular repeat delay/rate")
    // Trigger @ 0.0f, 1.0f, 1.2f, 1.4f, etc.
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.00, 0.00, 1.0, 0.2), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.00, 0.99, 1.0, 0.2), 0)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.00, 1.0, 0.2), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.01, 1.0, 0.2), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.41, 1.0, 0.2), 3)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(1.01, 1.41, 1.0, 0.2), 2)

    // Trigger @ 0.0f, 1.1f, 1.3f, 1.5f, etc.
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.01, 1.1, 0.2), 0)

    // Trigger @ 0.0f, 0.1f, 1.1f, 2.1f, etc.
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.01, 0.1, 1.0), 0)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.11, 0.1, 1.0), 1)

    log_debug(ctx, "No repeat delay")
    // Trigger @ 0.0f, 0.2f, 0.4f, 0.6f, etc.
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.00, 0.00, 0.0, 0.2), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.19, 0.20, 0.0, 0.2), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.20, 0.20, 0.0, 0.2), 0)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.19, 1.01, 0.0, 0.2), 5)

    log_debug(ctx, "No repeat rate")
    // Trigger @ 0.0f, 1.0f
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.00, 0.00, 1.0, 0.0), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.99, 1.01, 1.0, 0.0), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(1.01, 2.00, 1.0, 0.0), 0)

    log_debug(ctx, "No repeat delay/rate")
    // Trigger @ 0.0f
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.00, 0.00, 0.0, 0.0), 1)
    im_check_eq_no_ret(ctx, imgui.calc_typematic_repeat_amount(0.01, 1.01, 0.0, 0.0), 0)
    return .Ok
}

// [SECTION] inputs_mouse_stationary_timer

inputs_mouse_stationary_timer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // ImGuiViewport::GetCenter comes with the popups section
    needs(t, WIDGET_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_mouse_stationary_timer",
            test_func = inputs_mouse_stationary_timer_test,
        }
    )
}

inputs_mouse_stationary_timer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    ref_pos :: imgui.viewport_get_center(viewport)

    log_debug(ctx, "MouseStationaryTimer = %", g.mouse_stationary_timer)
    mouse_move_to_pos(ctx, ref_pos)
    mouse_move_to_pos(ctx, ref_pos + f32.[10, 10])
    im_check_le(ctx, g.mouse_stationary_timer, g.io.delta_time * 3)?
    sleep_no_skip(ctx, 5.0, 1.0)
    im_check_ge(ctx, g.mouse_stationary_timer, 5.0)?

    // FIXME-TESTS: As we rework stationary timer logic, will want to test for high-framerates
    return .Ok
}

// [SECTION] inputs_owner_basic_1

/** Test SetKeyOwner(), TestKeyOwner(). */
inputs_owner_basic_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_basic_1",
            gui_func = inputs_owner_basic_1_gui,
            test_func = inputs_owner_basic_1_test,
        }
    )
}

inputs_owner_basic_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        _ = imgui.menu_item(g, "MenuItem", "", false, true)
        imgui.end_menu_bar(g)
    }
    _ = imgui.button(g, "Button Up")
    _ = imgui.checkbox(g, "Steal ImGuiKey_Home", &vars.bool_1)
    _ = imgui.color_button(
        g,
        "hello1",
        f32.[0.4, 0.4, 0.8, 1.0],
        imgui.ImGuiColorEditFlags_NoTooltip | imgui.ImGuiColorEditFlags_NoDragDrop,
        f32.[128, 128]
    )
    if vars.bool_1 {
        imgui.set_key_owner(g, .Home, imgui.get_item_id(g))
    }
    _ = imgui.button(g, "Button Down")
    imgui.end(g)
    return .Ok
}

inputs_owner_basic_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    im_check_eq(ctx, imgui.test_key_owner(g, .Home, imgui.ImGuiKeyOwner_NoOwner), true)?
    item_check(ctx, "Steal ImGuiKey_Home")

    im_check_eq(ctx, imgui.test_key_owner(g, .Home, imgui.ImGuiKeyOwner_NoOwner), false)?
    im_check_eq(ctx, imgui.test_key_owner(g, .Home, get_id(ctx, "hello1")), true)?
    im_check_eq(ctx, imgui.test_key_owner(g, .End, get_id(ctx, "hello1")), true)?
    im_check_eq(ctx, imgui.get_key_owner_data(g, .End).owner_curr, imgui.ImGuiKeyOwner_NoOwner)?
    key_press(ctx, key(.End))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "Button Down"))?
    key_press(ctx, key(.Home))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "Button Down"))?

    item_uncheck(ctx, "Steal ImGuiKey_Home")
    key_press(ctx, key(.Home))
    im_check_eq(ctx, g.nav_id, get_id(ctx, "Button Up"))?
    return .Ok
}

// [SECTION] inputs_owner_basic_2

/** Test SetKeyOwner(), TestKeyOwner() same frame behavior. */
inputs_owner_basic_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "inputs", name = "inputs_owner_basic_2", gui_func = inputs_owner_basic_2_gui}
    )
}

inputs_owner_basic_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    _ = imgui.button(g, "Button 1")
    im_check_eq_no_ret(ctx, imgui.test_key_owner(g, .A, imgui.ImGuiKeyOwner_NoOwner), is_first_gui_frame(ctx))
    im_check_eq_no_ret(ctx, imgui.test_key_owner(g, .A, imgui.get_item_id(g)), true)
    imgui.set_key_owner(g, .A, imgui.get_item_id(g))

    _ = imgui.button(g, "Button 2")
    // Can't check this on first frame since TestKeyOwner() is not checking OwnerNext
    if !is_first_gui_frame(ctx) {
        im_check_eq_no_ret(ctx, imgui.test_key_owner(g, .A, imgui.ImGuiKeyOwner_NoOwner), false)
        im_check_eq_no_ret(ctx, imgui.test_key_owner(g, .A, imgui.get_item_id(g)), false)
    }

    imgui.end(g)
    return .Ok
}

// [SECTION] inputs_owner_popup_overlap

/** Test release event of a Selectable() in a popup from being caught by parent window. */
inputs_owner_popup_overlap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_popup_overlap",
            gui_func = inputs_owner_popup_overlap_gui,
            test_func = inputs_owner_popup_overlap_test,
        }
    )
}

inputs_owner_popup_overlap_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }

    imgui.set_next_window_pos(g, imgui.get_cursor_screen_pos(g))
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        // Will take ownership on mouse down aka frame of double-click
        if imgui.selectable(
            g,
            "Front",
            false,
            imgui.ImGuiSelectableFlags_NoAutoClosePopups | imgui.ImGuiSelectableFlags_AllowDoubleClick,
            f32.[200, 200]
        ) {
            if imgui.is_mouse_double_clicked(g, .Left) {
                imgui.close_current_popup(g)
            }
        }
        imgui.end_popup(g)
    }

    /*
     * NB: This does not rely on SetKeyOwner() applying in same frame (since using _SelectOnRelease). Same frame
     * discard would happen because of ActiveId/HoveredId being set.
     */
    if imgui.selectable(g, "Back", false, imgui.ImGuiSelectableFlags_SelectOnRelease, f32.[200, 200]) {
        vars.count += 1
    }
    imgui.text(g, "Counter %", vars.count)

    imgui.end(g)
    return .Ok
}

inputs_owner_popup_overlap_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "Open Popup")
    set_ref(ctx, "//$FOCUSED")
    item_double_click(ctx, "Front")
    im_check(ctx, vars.count == 0)?
    return .Ok
}

// [SECTION] inputs_owner_override

/** Test overriding and next frame behavior. */
inputs_owner_override #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_override",
            gui_func = inputs_owner_override_gui,
            test_func = inputs_owner_override_test,
        }
    )
}

inputs_owner_override_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)

    _ = imgui.button(g, "Button 1")
    if vars.step >= 1 {
        imgui.set_key_owner(g, .Space, imgui.get_item_id(g))
    }

    owner_data :: imgui.get_key_owner_data(g, .Space)
    if vars.bool_1 {
        if vars.step == 0 {
            im_check_eq(ctx, owner_data.owner_curr, imgui.ImGuiKeyOwner_NoOwner)?
        }
        else if vars.step == 1 || vars.step == 2 {
            im_check_eq(ctx, owner_data.owner_curr, imgui.get_id(g, "Button 1"))?
        }
        /*
         * [2022-09-20]: changed SetKeyOwner() to alter OwnerCurr as well
         * else if (vars.Step == 2)
         *     IM_CHECK_EQ(owner_data->OwnerCurr, ImGui::GetID("Button 2"));
         */
        if vars.step >= 1 {
            im_check_eq(ctx, owner_data.owner_next, imgui.get_id(g, "Button 1"))?
        }
    }

    _ = imgui.button(g, "Button 2")
    if vars.step >= 2 {
        imgui.set_key_owner(g, .Space, imgui.get_item_id(g))
    }
    if vars.bool_1 && vars.step >= 2 {
        im_check_eq(ctx, owner_data.owner_next, imgui.get_id(g, "Button 2"))?
    }

    imgui.end(g)
    return .Ok
}

inputs_owner_override_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    for n in 0..<3 {
        log_info(ctx, "STEP %", n)
        vars.step = cast[i32](n)
        // Let run without checking
        vars.bool_1 = false
        yield(ctx, 2)
        // Start checking
        vars.bool_1 = true
        yield(ctx, 2)
    }
    return .Ok
}

// [SECTION] inputs_owner_lock_this_frame

/** Test ImGuiInputFlags_LockThisFrame for stealing inputs EVEN for calls that not requesting ownership test. */
inputs_owner_lock_this_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_lock_this_frame",
            gui_func = inputs_owner_lock_this_frame_gui,
            test_func = inputs_owner_lock_this_frame_test,
        }
    )
}

inputs_owner_lock_this_frame_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.button(g, "Button 1")
    owner_id :: imgui.get_item_id(g)

    if imgui.is_key_pressed(g, .A) {
        vars.int_array[0] += 1
    }
    imgui.set_key_owner(
        g,
        .A,
        if vars.step == 0 { owner_id } else { imgui.ImGuiKeyOwner_Any },
        imgui.ImGuiInputFlags_LockThisFrame
    )
    if imgui.is_key_pressed(g, .A) {
        vars.int_array[1] += 1
    }
    if imgui.is_key_pressed_input_flags(g, .A, imgui.ImGuiInputFlags_None, owner_id ~ 0x42424242) {
        vars.int_array[2] += 1
    }
    if imgui.is_key_pressed_input_flags(g, .A, imgui.ImGuiInputFlags_None, owner_id) {
        vars.int_array[3] += 1
    }
    imgui.text(g, "% % %", vars.int_array[0], vars.int_array[1], vars.int_array[2])

    imgui.end(g)
    return .Ok
}

inputs_owner_lock_this_frame_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    for step in 0..<2 {
        test_generic_vars_clear(vars)
        vars.step = cast[i32](step)
        yield(ctx)
        key_press(ctx, key(.A))
        key_press(ctx, key(.A))
        im_check_eq_no_ret(ctx, vars.int_array[0], 2)
        im_check_eq_no_ret(ctx, vars.int_array[1], 0)
        im_check_eq_no_ret(ctx, vars.int_array[2], 0)
        im_check_eq_no_ret(ctx, vars.int_array[3], if vars.step == 0 { 2 } else { 0 })
    }
    return .Ok
}

// [SECTION] inputs_owner_lock_until_release

/** Test ImGuiInputFlags_LockUntilRelease. */
inputs_owner_lock_until_release #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_lock_until_release",
            gui_func = inputs_owner_lock_until_release_gui,
            test_func = inputs_owner_lock_until_release_test,
        }
    )
}

inputs_owner_lock_until_release_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.button(g, "Button 1")
    owner_id :: imgui.get_item_id(g)

    if imgui.is_key_pressed(g, .A) {
        vars.int_array[0] += 1
        imgui.set_key_owner(
            g,
            .A,
            if vars.step == 0 { owner_id } else { imgui.ImGuiKeyOwner_Any },
            imgui.ImGuiInputFlags_LockUntilRelease
        )
    }
    if imgui.is_key_down(g, .A) {
        vars.int_array[1] += 1
    }
    if imgui.is_key_down_id(g, .A, owner_id ~ 0x42424242) {
        vars.int_array[2] += 1
    }
    if imgui.is_key_down_id(g, .A, owner_id) {
        vars.int_array[3] += 1
    }
    imgui.text(g, "% % %", vars.int_array[0], vars.int_array[1], vars.int_array[2])

    imgui.end(g)
    return .Ok
}

inputs_owner_lock_until_release_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    for step in 0..<2 {
        test_generic_vars_clear(vars)
        vars.step = cast[i32](step)
        yield(ctx)
        key_press(ctx, key(.A))
        im_check_eq_no_ret(ctx, vars.int_array[0], 1)
        im_check_eq_no_ret(ctx, vars.int_array[1], 0)
        im_check_eq_no_ret(ctx, vars.int_array[2], 0)
        im_check_eq_no_ret(ctx, vars.int_array[3], if vars.step == 0 { 1 } else { 0 })
        key_hold(ctx, key(.A), 1.0)
        im_check_eq_no_ret(ctx, vars.int_array[0], 2)
        im_check_eq_no_ret(ctx, vars.int_array[1], 0)
        im_check_eq_no_ret(ctx, vars.int_array[2], 0)
        if vars.step == 0 {
            im_check_gt_no_ret(ctx, vars.int_array[3], 2)
        }
        else {
            im_check_eq_no_ret(ctx, vars.int_array[3], 0)
        }
    }
    return .Ok
}

// [SECTION] inputs_owner_activeid_using_all_keys

/** Test SetActiveIdUsingAllKeyboardKeys(). */
inputs_owner_activeid_using_all_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_activeid_using_all_keys",
            gui_func = inputs_owner_activeid_using_all_keys_gui,
            test_func = inputs_owner_activeid_using_all_keys_test,
        }
    )
}

inputs_owner_activeid_using_all_keys_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if imgui.shortcut(g, key(.W)) {
        vars.int_array[0] += 1
    }
    _ = imgui.button(g, "behavior", f32.[100, 100])
    if imgui.is_item_active(g) {
        behavior_id :: imgui.get_item_id(g)
        imgui.set_active_id_using_all_keyboard_keys(g)
        if imgui.is_key_down_id(g, .W, behavior_id) {
            vars.int_array[1] += 1
        }
        if imgui.is_key_down_id(g, .S, behavior_id) {
            vars.int_array[2] += 1
        }
    }
    for n in 0..<3 {
        imgui.text(g, "%", vars.int_array[n])
    }
    imgui.end(g)
    return .Ok
}

inputs_owner_activeid_using_all_keys_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    // Dummy click to get focus
    item_click(ctx, "behavior")
    key_press(ctx, key(.W))
    im_check_eq(ctx, vars.int_array[0], 1)?
    im_check_eq(ctx, vars.int_array[1], 0)?
    key_press(ctx, key(.S))
    // No-op
    im_check_eq(ctx, vars.int_array[2], 0)?
    test_generic_vars_clear(vars)
    mouse_down(ctx)
    yield(ctx)
    im_check_eq(ctx, imgui.get_active_id(g), get_id(ctx, "behavior"))?
    // Caught by behavior
    key_press(ctx, key(.W))
    im_check_eq(ctx, vars.int_array[0], 0)?
    im_check_ge(ctx, vars.int_array[1], 1)?
    // Caught by behavior
    key_press(ctx, key(.S))
    im_check_ge(ctx, vars.int_array[2], 1)?
    return .Ok
}

// [SECTION] inputs_owner_mod_alt

/** General test claiming Alt to prevent menu opening. */
inputs_owner_mod_alt #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_MENU_PORTED && DRIVER_NAV_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_mod_alt",
            gui_func = inputs_owner_mod_alt_gui,
            test_func = inputs_owner_mod_alt_test,
        }
    )
}

inputs_owner_mod_alt_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        _ = imgui.menu_item(g, "MenuItem", "", false, true)
        imgui.end_menu_bar(g)
    }
    _ = imgui.button(g, "Button1")
    _ = imgui.button(g, "Button2")
    _ = imgui.set_item_key_owner(g, mod_key(imgui.ImGuiMod_Alt))
    imgui.end(g)
    return .Ok
}

inputs_owner_mod_alt_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")

    // Test Alt mod being captured
    mouse_move(ctx, "Button1")
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_layer == .Menu)?
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_layer == .Main)?

    mouse_move(ctx, "Button2")
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_layer == .Main)?

    // Also test with ImGuiKey_ModAlt (does specs enable allows that?)
    mouse_move(ctx, "Button1")
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_layer == .Menu)?
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_layer == .Main)?

    mouse_move(ctx, "Button2")
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_layer == .Main)?
    return .Ok
}

// [SECTION] inputs_owner_single_mod

/** General test with LeftXXX/RightXXX keys vs ModXXX. */
inputs_owner_single_mod #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_single_mod",
            gui_func = inputs_owner_single_mod_gui,
            test_func = inputs_owner_single_mod_test,
        }
    )
}

inputs_owner_single_mod_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    vars.owner_id = imgui.get_id(g, "OwnerID")
    if imgui.begin_menu_bar(g) {
        _ = imgui.menu_item(g, "MenuItem", "", false, true)
        imgui.end_menu_bar(g)
    }
    _ = imgui.button(g, "Button1")

    _ = imgui.radio_button(g, "SetKeyOwner(ModAlt)", &vars.step, 1)
    _ = imgui.radio_button(g, "SetKeyOwner(LeftAlt)", &vars.step, 2)
    _ = imgui.radio_button(g, "Shortcut(ModAlt)", &vars.step, 3)
    _ = imgui.radio_button(g, "Shortcut(LeftAlt)", &vars.step, 4)

    // Case 1: OK
    if vars.step == 1 {
        imgui.set_key_owner(g, mod_key(imgui.ImGuiMod_Alt), vars.owner_id)
    }

    // Case 2: KO: Doesn't inhibit Nav
    if vars.step == 2 {
        imgui.set_key_owner(g, .LeftAlt, vars.owner_id)
    }

    // Case 3: OK
    if vars.step == 3 && imgui.shortcut_id(g, imgui.ImGuiMod_Alt, imgui.ImGuiInputFlags_None, vars.owner_id) {
        vars.int_array[3] += 1
        imgui.text(g, "PRESSED")
    }

    // Case 4: KO : Shortcut works but doesn't inhibit Nav
    if vars.step == 4 && imgui.shortcut_id(g, key(.LeftAlt), imgui.ImGuiInputFlags_None, vars.owner_id) {
        vars.int_array[4] += 1
        imgui.text(g, "PRESSED")
    }

    imgui.end(g)
    return .Ok
}

inputs_owner_single_mod_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")

    // SetKeyOwner(ModAlt)
    vars.step = 1
    yield(ctx, 2)
    im_check_eq(ctx, imgui.get_key_owner(g, mod_key(imgui.ImGuiMod_Alt)), vars.owner_id)?
    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    key_press(ctx, key(.LeftAlt))
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?

    // SetKeyOwner(LeftAlt)

    // Shortcut(ModAlt)
    test_generic_vars_clear(vars)
    vars.step = 3
    yield(ctx, 2)
    im_check_eq(ctx, imgui.get_key_owner(g, mod_key(imgui.ImGuiMod_Alt)), imgui.ImGuiKeyOwner_NoOwner)?
    key_down(ctx, imgui.ImGuiMod_Alt)
    im_check_eq(ctx, imgui.get_key_owner(g, mod_key(imgui.ImGuiMod_Alt)), vars.owner_id)?
    im_check_eq(ctx, vars.int_array[3], 1)?
    key_up(ctx, imgui.ImGuiMod_Alt)
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    yield(ctx, 2)
    key_down(ctx, key(.LeftAlt))
    im_check_eq(ctx, imgui.get_key_owner(g, mod_key(imgui.ImGuiMod_Alt)), vars.owner_id)?
    im_check_eq(ctx, vars.int_array[3], 2)?
    key_up(ctx, key(.LeftAlt))
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?

    // Shortcut(LeftAlt)
    test_generic_vars_clear(vars)
    vars.step = 4
    yield(ctx, 2)
    im_check_eq(ctx, imgui.get_key_owner(g, .LeftAlt), imgui.ImGuiKeyOwner_NoOwner)?
    key_down(ctx, imgui.ImGuiMod_Alt)
    im_check_eq(ctx, imgui.get_key_owner(g, mod_key(imgui.ImGuiMod_Alt)), imgui.ImGuiKeyOwner_NoOwner)?
    im_check_eq(ctx, imgui.get_key_owner(g, .LeftAlt), vars.owner_id)?
    // Shortcut passed: TestEngine arbitrarily needs to turn loose ImGuiMod_Alt into some Alt key
    im_check_eq(ctx, vars.int_array[4], 1)?
    key_up(ctx, imgui.ImGuiMod_Alt)
    // No effect
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    yield(ctx, 2)
    key_down(ctx, key(.LeftAlt))
    im_check_eq(ctx, imgui.get_key_owner(g, mod_key(imgui.ImGuiMod_Alt)), imgui.ImGuiKeyOwner_NoOwner)?
    im_check_eq(ctx, imgui.get_key_owner(g, .LeftAlt), vars.owner_id)?
    // Shortcut passed
    im_check_eq(ctx, vars.int_array[4], 2)?
    key_up(ctx, key(.LeftAlt))
    // No effect
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Main)?
    yield(ctx, 2)
    key_down(ctx, key(.RightAlt))
    im_check_eq(ctx, vars.int_array[4], 2)?
    key_up(ctx, key(.RightAlt))
    // Toggle layer
    im_check_eq(ctx, g.nav_layer, imgui.ImGuiNavLayer.Menu)?
    return .Ok
}

// [SECTION] inputs_owner_button_behavior

/** Test special ButtonBehavior() flags. */
inputs_owner_button_behavior #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_LAYOUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_button_behavior",
            gui_func = inputs_owner_button_behavior_gui,
            test_func = inputs_owner_button_behavior_test,
        }
    )
}

inputs_owner_button_behavior_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)

    sz :: f32.[400, 0]

    vars.int_array[0] += count_of(imgui.button_ex(g, "Button _None##A1", sz))
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[0])
    vars.int_array[1] += count_of(
        imgui.button_ex(g, "Button _PressedOnRelease##A2", sz, imgui.ImGuiButtonFlags_PressedOnRelease)
    )
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[1])
    // testing order dependency
    vars.int_array[2] += count_of(imgui.button_ex(g, "Button _None##A3", sz))
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[2])
    imgui.spacing(g)

    vars.int_array[3] += count_of(
        imgui.button_ex(g, "Button _NoSetKeyOwner##B1", sz, imgui.ImGuiButtonFlags_NoSetKeyOwner)
    )
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[3])
    vars.int_array[4] += count_of(
        imgui.button_ex(g, "Button _PressedOnRelease##B2", sz, imgui.ImGuiButtonFlags_PressedOnRelease)
    )
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[4])
    vars.int_array[5] += count_of(
        imgui.button_ex(g, "Button _NoSetKeyOwner##B3", sz, imgui.ImGuiButtonFlags_NoSetKeyOwner)
    )
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[5])
    imgui.spacing(g)

    vars.int_array[6] += count_of(imgui.button_ex(g, "Button _None##C1", sz))
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[6])
    vars.int_array[7] += count_of(
        imgui.button_ex(
            g,
            "Button _PressedOnRelease | _NoTestKeyOwner##C2",
            sz,
            imgui.ImGuiButtonFlags_PressedOnRelease | imgui.ImGuiButtonFlags_NoTestKeyOwner
        )
    )
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[7])
    vars.int_array[8] += count_of(imgui.button_ex(g, "Button _None##C3", sz))
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_array[8])
    imgui.spacing(g)

    imgui.end(g)
    return .Ok
}

inputs_owner_button_behavior_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "Button _None##A1")
    im_check_eq(ctx, vars.int_array[0], 1)?
    test_generic_vars_clear(vars)

    item_drag_and_drop(ctx, "Button _None##A1", "Button _PressedOnRelease##A2")
    im_check_eq(ctx, vars.int_array[0], 0)?
    im_check_eq(ctx, vars.int_array[1], 0)?
    im_check_eq(ctx, vars.int_array[2], 0)?

    item_drag_and_drop(ctx, "Button _None##A3", "Button _PressedOnRelease##A2")
    im_check_eq(ctx, vars.int_array[0], 0)?
    im_check_eq(ctx, vars.int_array[1], 0)?
    im_check_eq(ctx, vars.int_array[2], 0)?

    item_drag_and_drop(ctx, "Button _NoSetKeyOwner##B1", "Button _PressedOnRelease##B2")
    im_check_eq(ctx, vars.int_array[3], 0)?
    im_check_eq(ctx, vars.int_array[4], 1)?
    im_check_eq(ctx, vars.int_array[5], 0)?
    test_generic_vars_clear(vars)

    item_drag_and_drop(ctx, "Button _NoSetKeyOwner##B3", "Button _PressedOnRelease##B2")
    im_check_eq(ctx, vars.int_array[3], 0)?
    // FIXME: Order matters because ActiveId is taken (not because of Owner)
    im_check_eq(ctx, vars.int_array[4], 0)?
    im_check_eq(ctx, vars.int_array[5], 0)?

    item_drag_and_drop(ctx, "Button _None##C1", "Button _PressedOnRelease | _NoTestKeyOwner##C2")
    im_check_eq(ctx, vars.int_array[6], 0)?
    im_check_eq(ctx, vars.int_array[7], 1)?
    im_check_eq(ctx, vars.int_array[8], 0)?
    test_generic_vars_clear(vars)

    item_drag_and_drop(ctx, "Button _None##C3", "Button _PressedOnRelease | _NoTestKeyOwner##C2")
    im_check_eq(ctx, vars.int_array[6], 0)?
    // FIXME: Order matters because ActiveId is taken (not because of Owner)
    im_check_eq(ctx, vars.int_array[7], 0)?
    im_check_eq(ctx, vars.int_array[8], 0)?
    return .Ok
}

// [SECTION] inputs_owner_all_keys_w_owner_unaware

/** inputs_owner_all_keys_w_owner_unaware's variables. */
InputsOwnerAllkeysTestVars :: struct {
    ctrl_down       : bool,
    shift_down      : bool,
    a_down          : bool,
    left_mouse_down : bool,
}

/**
 * Test SetActiveIdUsingAllKeyboardKeys() (via window dragging) dropping modifiers and blocking input-owner-unaware code
 * from accessing keys (#5888).
 */
inputs_owner_all_keys_w_owner_unaware #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_owner_all_keys_w_owner_unaware",
            gui_func = inputs_owner_all_keys_w_owner_unaware_gui,
            test_func = inputs_owner_all_keys_w_owner_unaware_test,
        },
        InputsOwnerAllkeysTestVars.{}
    )
}

inputs_owner_all_keys_w_owner_unaware_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputsOwnerAllkeysTestVars](ctx)
    imgui.set_next_window_size(g, f32.[100.0, 200.0])
    _ = imgui.begin(g, "Test", flags = NO_SAVED)
    vars.ctrl_down = imgui.is_key_down(g, mod_key(imgui.ImGuiMod_Ctrl))
    vars.shift_down = imgui.is_key_down(g, mod_key(imgui.ImGuiMod_Shift))
    vars.a_down = imgui.is_key_down(g, .A)
    vars.left_mouse_down = imgui.is_mouse_clicked(g, .Left) || imgui.is_mouse_dragging(g, .Left)
    imgui.end(g)
    return .Ok
}

inputs_owner_all_keys_w_owner_unaware_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputsOwnerAllkeysTestVars](ctx)
    io :: &ctx.ui_context.io

    /*
     * Start dragging the window. This is a slightly minified version of ImGuiTestContext::WindowMove(), we can't use
     * it since we want the mouse to stay down
     */
    window :: get_window_by_ref(ctx, "Test") or_return im_check(ctx, false)
    ref :: window.id
    window_focus_id(ctx, ref)
    window_collapse_id(ctx, ref, false)
    mouse_set_viewport(ctx, window)
    mouse_move_to_pos(ctx, get_window_titlebar_point_id(ctx, ref))

    // Hold shift before drag to disable docking (and test shift)
    im_check(ctx, !io.config_docking_with_shift)?
    key_down(ctx, imgui.ImGuiMod_Shift)

    old_pos :: window.pos
    mouse_down(ctx, .Left)
    mouse_move_to_pos(ctx, io.mouse_pos + f32.[10.0, 0.0])
    im_check_ne(ctx, old_pos, window.pos)?

    // Hold keys and ensure they're detected along with shift and left mouse (both held earlier)
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    key_down(ctx, key(.A))
    vars^ = InputsOwnerAllkeysTestVars.{}
    yield(ctx)
    im_check(ctx, vars.ctrl_down)?
    im_check(ctx, vars.shift_down)?
    im_check(ctx, vars.a_down)?
    im_check(ctx, vars.left_mouse_down)?

    key_up(ctx, key(.A))
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    mouse_up(ctx, .Left)
    key_up(ctx, imgui.ImGuiMod_Shift)
    return .Ok
}

// [SECTION] inputs_routing_1

/** inputs_routing_1's, inputs_routing_over_active's, inputs_routing_shortcut's and the like's variables. */
InputRoutingVars :: struct {
    flags         : imgui.ImGuiInputFlags,
    is_routing    : bool[26],
    steal_owner   : bool,
    pressed_count : i32[26],
    key_chord     : imgui.ImGuiKeyChord = imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.A),
    /** "Hello" at first: make_input_routing_vars sets it. */
    str : u8[64],
    owner_id : imgui.ImGuiID,
}

/** InputRoutingVars as upstream's defaults make it: Str is "Hello". */
make_input_routing_vars :: fn() -> InputRoutingVars {
    vars := InputRoutingVars.{}
    buffer_set(vars.str, "Hello")
    return vars
}

/** InputRoutingVars::Clear(). */
input_routing_vars_clear :: fn(vars : ptr[mut InputRoutingVars]) {
    for n in 0..<26 {
        vars.is_routing[n] = false
        vars.pressed_count[n] = 0
    }
}

/** InputRoutingVars::TestIsRoutingOnly(): only scope idx routes the chord; none if it's -1. */
input_routing_vars_test_is_routing_only :: fn(
    ctx : ptr[mut ImGuiTestContext],
    vars : ptr[InputRoutingVars],
    idx : i32
) -> testing.Outcome {
    if idx != -1 {
        im_check_eq(ctx, vars.is_routing[cast[usize](idx) % 26], true)?
    }
    for routing, n in vars.is_routing {
        if cast[i32](n) != idx {
            im_check_silent(ctx, routing == false)?
        }
    }
    return .Ok
}

/** InputRoutingVars::TestIsPressedOnly(): only scope idx saw the chord pressed; none if it's -1. */
input_routing_vars_test_is_pressed_only :: fn(
    ctx : ptr[mut ImGuiTestContext],
    vars : ptr[InputRoutingVars],
    idx : i32
) -> testing.Outcome {
    if idx != -1 {
        im_check_gt(ctx, vars.pressed_count[cast[usize](idx) % 26], 0)?
    }
    for count, n in vars.pressed_count {
        if cast[i32](n) != idx {
            im_check_silent(ctx, count == 0)?
        }
    }
    return .Ok
}

/** The scope index of a scope's letter, 'A' to 'Z'. */
alpha_to_idx :: fn(c : u8) -> i32 {
    assert(c >= 0x41 && c <= 0x5A, "a scope's name is a letter from A to Z")
    return cast[i32](c) - 0x41
}

inputs_routing_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_routing_1",
            gui_func = inputs_routing_1_gui,
            test_func = inputs_routing_1_test,
        },
        make_input_routing_vars()
    )
}

/** inputs_routing_1's DoRoute(): the scope polls the chord through Shortcut(). */
inputs_routing_1_do_route :: fn(g : ptr[mut imgui.ImGuiContext], vars : ptr[mut InputRoutingVars], scope_name_c : u8) {
    idx :: cast[usize](alpha_to_idx(scope_name_c))
    // , ImGuiInputFlags_RouteFocused);
    is_routing :: imgui.test_shortcut_routing(g, vars.key_chord, 0)
    shortcut_pressed :: imgui.shortcut(g, vars.key_chord)
    vars.is_routing[idx % 26] = is_routing
    vars.pressed_count[idx % 26] += count_of(shortcut_pressed)
    imgui.text(g, "Routing: % %", count_of(is_routing), if shortcut_pressed { "PRESSED" } else { "..." })
}

/** inputs_routing_1's DoRouteForItem(): the scope polls the chord for an item. */
inputs_routing_1_do_route_for_item :: fn(
    g : ptr[mut imgui.ImGuiContext],
    vars : ptr[mut InputRoutingVars],
    scope_name_c : u8,
    id : imgui.ImGuiID
) {
    idx :: cast[usize](alpha_to_idx(scope_name_c))
    is_routing :: imgui.test_shortcut_routing(g, vars.key_chord, id)
    // ImGuiInputFlags_RouteAlways); // Use _RouteAlways to poll only, no side-effect
    shortcut_pressed :: imgui.shortcut_id(g, vars.key_chord, imgui.ImGuiInputFlags_None, id)
    vars.is_routing[idx % 26] = is_routing
    vars.pressed_count[idx % 26] += count_of(shortcut_pressed)
    imgui.text(g, "Routing: % %", count_of(is_routing), if shortcut_pressed { "PRESSED" } else { "..." })
}

inputs_routing_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)

    _ = imgui.begin(g, "WindowA")
    imgui.text(g, "Chord: %", imgui.get_key_chord_name(g, vars.key_chord))
    _ = imgui.button(g, "WindowA")
    inputs_routing_1_do_route(g, vars, 0x41)

    /*
     * if (ImGui::Shortcut(ImGuiMod_Ctrl | ImGuiKey_A))
     *    ImGui::Text("PRESSED 111");
     */

    /*
     * TODO: Write a test for that
     * ImGui::Text("Down: %d", ImGui::InputRoutingSubmit2(ImGuiKey_DownArrow));
     */

    _ = imgui.input_text(g, "InputTextB", vars.str)
    inputs_routing_1_do_route_for_item(g, vars, 0x42, imgui.get_item_id(g))

    _ = imgui.button(g, "ButtonC")
    _ = imgui.begin_child(g, "ChildD", f32.[-imgui.FLT_MIN, 100], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "ChildD")
    imgui.end_child(g)
    _ = imgui.begin_child(g, "ChildE", f32.[-imgui.FLT_MIN, 100], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "ChildE")
    inputs_routing_1_do_route(g, vars, 0x45)
    imgui.end_child(g)
    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "PopupF", imgui.ImGuiPopupFlags_None)
    }

    if imgui.begin_popup(g, "PopupF", imgui.ImGuiWindowFlags_None) {
        _ = imgui.button(g, "PopupF")
        inputs_routing_1_do_route(g, vars, 0x46)
        _ = imgui.input_text(g, "InputTextG", vars.str)
        inputs_routing_1_do_route_for_item(g, vars, 0x47, imgui.get_item_id(g))
        imgui.end_popup(g)
    }

    imgui.end(g)

    /*
     * Upstream's commented-out WindowH, WindowN and their children (and a TODO for NodeTabBarL+DockedWindowM) aren't
     * ported.
     */
    return .Ok
}

inputs_routing_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)

    set_ref(ctx, "WindowA")

    // A
    item_click(ctx, "WindowA")
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x41))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, -1)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x41))
    input_routing_vars_clear(vars)

    // B: verify catching CTRL+A
    item_click(ctx, "InputTextB")
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x42))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, -1)
    input_state := imgui.get_input_text_state(g, get_id(ctx, "InputTextB"))
    match input_state {
        case Some(state) => im_check(ctx, imgui.input_text_state_has_selection(state) == false)?
        case None => im_check(ctx, false)?
    }
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x42))
    input_state = imgui.get_input_text_state(g, get_id(ctx, "InputTextB"))
    match input_state {
        case Some(state) => im_check(ctx, imgui.input_text_state_has_selection(state) == true)?
        case None => im_check(ctx, false)?
    }
    input_routing_vars_clear(vars)

    // B: verify other shortcut CTRL+B when B is active but not using it.
    vars.key_chord = imgui.ImGuiMod_Ctrl | key(.B)
    yield(ctx, 2)
    /*
     * Not caught by anyone
     * Should be None but we call Shortcut() for item making it a side-effect
     */
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x42))
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.B))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x42))
    vars.key_chord = imgui.ImGuiMod_Ctrl | key(.A)
    input_routing_vars_clear(vars)

    // D: Focus child which does no polling/routing: parent A gets it: results are same as A
    item_click(ctx, "**/ChildD")
    yield(ctx)
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x41))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, -1)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x41))
    input_routing_vars_clear(vars)

    // E: Focus child which does its polling/routing
    item_click(ctx, "**/ChildE")
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x45))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, -1)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x45))
    input_routing_vars_clear(vars)

    // F: Open Popup
    item_click(ctx, "Open Popup")
    // Appearing route requires a frame to establish
    yield(ctx)
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x46))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, -1)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x46))
    input_routing_vars_clear(vars)

    // G: verify popup's input text catching CTRL+A
    item_click(ctx, "**/InputTextG")
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x47))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, -1)
    input_state = imgui.get_input_text_state(g, imgui.get_active_id(g))
    match input_state {
        case Some(state) => im_check(ctx, imgui.input_text_state_has_selection(state) == false)?
        case None => im_check(ctx, false)?
    }
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x47))
    input_state = imgui.get_input_text_state(g, imgui.get_active_id(g))
    match input_state {
        case Some(state) => im_check(ctx, imgui.input_text_state_has_selection(state) == true)?
        case None => im_check(ctx, false)?
    }
    input_routing_vars_clear(vars)

    // G: verify other shortcut CTRL+B when G is active but not using it, and F is not using it either.
    vars.key_chord = imgui.ImGuiMod_Ctrl | key(.B)
    yield(ctx, 2)
    /*
     * Not caught by anyone
     * Should be None but we call Shortcut() for item making it a side-effect
     */
    _ = input_routing_vars_test_is_routing_only(ctx, vars, alpha_to_idx(0x47))
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.B))
    _ = input_routing_vars_test_is_pressed_only(ctx, vars, alpha_to_idx(0x47))
    vars.key_chord = imgui.ImGuiMod_Ctrl | key(.A)
    input_routing_vars_clear(vars)
    return .Ok
}

// [SECTION] inputs_routing_over_active

/**
 * Additional tests for ImGuiInputFlags_RouteOverActive (the "inputs_routing_1" test above is too large and should be
 * split imho).
 */
inputs_routing_over_active #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_routing_over_active",
            gui_func = inputs_routing_over_active_gui,
            test_func = inputs_routing_over_active_test,
        },
        make_input_routing_vars()
    )
}

inputs_routing_over_active_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.button(g, "Button 1")
    _ = imgui.input_text(g, "InputText 1", vars.str)

    ctrl_z_parent :: imgui.shortcut(
        g,
        imgui.ImGuiMod_Ctrl | key(.Z),
        imgui.ImGuiInputFlags_RouteOverActive | imgui.ImGuiInputFlags_Repeat
    )
    ctrl_y_parent :: imgui.shortcut(
        g,
        imgui.ImGuiMod_Ctrl | key(.Y),
        imgui.ImGuiInputFlags_RouteOverActive | imgui.ImGuiInputFlags_Repeat
    )
    imgui.text(g, if ctrl_z_parent { "Ctrl+Z PARENT" } else { "" })
    imgui.text(g, if ctrl_y_parent { "Ctrl+Y PARENT" } else { "" })
    vars.pressed_count[0] += count_of(ctrl_z_parent)
    vars.pressed_count[1] += count_of(ctrl_y_parent)

    _ = imgui.begin_child(g, "Child", f32.[0.0, 200.0], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button 2")
    _ = imgui.input_text(g, "InputText 2", vars.str)
    ctrl_z_child :: imgui.shortcut(
        g,
        imgui.ImGuiMod_Ctrl | key(.Z),
        imgui.ImGuiInputFlags_RouteOverActive | imgui.ImGuiInputFlags_Repeat
    )
    imgui.text(g, if ctrl_z_child { "Ctrl+Z CHILD" } else { "" })
    vars.pressed_count[2] += count_of(ctrl_z_child)
    imgui.end_child(g)

    ctrl_c_global :: imgui.shortcut(
        g,
        imgui.ImGuiMod_Ctrl | key(.C),
        imgui.ImGuiInputFlags_RouteGlobal | imgui.ImGuiInputFlags_Repeat
    )
    imgui.text(g, if ctrl_c_global { "Ctrl+C GLOBAL" } else { "" })
    vars.pressed_count[3] += count_of(ctrl_c_global)
    ctrl_a_global :: imgui.shortcut(
        g,
        imgui.ImGuiMod_Ctrl | key(.A),
        imgui.ImGuiInputFlags_RouteGlobal | imgui.ImGuiInputFlags_RouteOverActive | imgui.ImGuiInputFlags_Repeat
    )
    imgui.text(g, if ctrl_a_global { "Ctrl+A GLOBAL" } else { "" })
    vars.pressed_count[4] += count_of(ctrl_a_global)

    imgui.end(g)

    _ = imgui.begin(g, "Another Window", flags = NO_SAVED)
    _ = imgui.button(g, "Button")
    _ = imgui.input_text(g, "InputText", vars.str)
    imgui.end(g)
    return .Ok
}

inputs_routing_over_active_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)

    /*
     * [1] Test ImGuiInputFlags_RouteGlobal with and without ImGuiInputFlags_RouteOverActive. We focus "Another Window"
     * and test shortcuts called from "Test Window".
     */
    set_ref(ctx, "Another Window")

    // Button() does not submit shortcuts
    item_click(ctx, "Button")
    // uses ImGuiInputFlags_RouteGlobal
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.C))
    im_check_eq(ctx, vars.pressed_count[3], 1)?
    // uses ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverActive
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    im_check_eq(ctx, vars.pressed_count[4], 1)?
    mouse_down(ctx, .Left)
    im_check_eq(ctx, imgui.get_active_id(g), get_id(ctx, "Button"))?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.C))
    im_check_eq(ctx, vars.pressed_count[3], 2)?
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    im_check_eq(ctx, vars.pressed_count[4], 2)?
    mouse_up(ctx, .Left)

    // InputText() keeps active and submit both Ctrl+C and CTRL+A shortcut
    vars.pressed_count[3] = 0
    vars.pressed_count[4] = 0
    item_click(ctx, "InputText")
    im_check_eq(ctx, imgui.get_active_id(g), get_id(ctx, "InputText"))?
    // uses ImGuiInputFlags_RouteGlobal
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.C))
    im_check_eq(ctx, vars.pressed_count[3], 0)?
    // uses ImGuiInputFlags_RouteGlobal | ImGuiInputFlags_RouteOverActive
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
    im_check_eq(ctx, vars.pressed_count[4], 1)?
    key_press(ctx, key(.Escape))

    /*
     * [2] Test ImGuiInputFlags_RouteFocused with ImGuiInputFlags_RouteOverActive, all in "Test Window". This is the
     * part that's supported since IMGUI_VERSION_NUM >= 19236
     */
    set_ref(ctx, "Test Window")
    item_click(ctx, "InputText 1")
    im_check_eq(ctx, imgui.get_active_id(g), get_id(ctx, "InputText 1"))?
    // uses ImGuiInputFlags_RouteFocused | ImGuiInputFlags_RouteOverActive
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Y))
    im_check_eq(ctx, vars.pressed_count[0], 1)?
    im_check_eq(ctx, vars.pressed_count[1], 1)?
    im_check_eq(ctx, vars.pressed_count[2], 0)?
    child :: window_info(ctx, "//Test Window/Child").window or_return im_check(ctx, false)
    set_ref_window(ctx, child)
    item_click(ctx, "InputText 2")
    im_check_eq(ctx, imgui.get_active_id(g), get_id(ctx, "InputText 2"))?
    // uses ImGuiInputFlags_RouteFocused | ImGuiInputFlags_RouteOverActive
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Z))
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Y))
    im_check_eq(ctx, vars.pressed_count[0], 1)?
    im_check_eq(ctx, vars.pressed_count[1], 2)?
    im_check_eq(ctx, vars.pressed_count[2], 1)?
    return .Ok
}

// [SECTION] inputs_routing_shortcut

/**
 * Additional tests for Shortcut(), notably of underlying ImGuiInputFlags_RepeatUntilKeyModsChange behavior. Notably,
 * test cases of releasing a mod key not triggering the other shortcut when Repeat is on.
 */
inputs_routing_shortcut #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_routing_shortcut",
            gui_func = inputs_routing_shortcut_gui,
            test_func = inputs_routing_shortcut_test,
        },
        make_input_routing_vars()
    )
}

inputs_routing_shortcut_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    /*
     * Upstream calls Shortcut(ImGuiKey_W, vars.OwnerID, ImGuiInputFlags_Repeat), which C++ resolves to the internal
     * Shortcut(key_chord, flags, owner_id): OwnerID is the flags, and ImGuiInputFlags_Repeat the owner ID.
     */
    _ = imgui.button(g, "Button0")
    if imgui.shortcut_id(
        g,
        key(.W),
        cast[imgui.ImGuiInputFlags](vars.owner_id),
        cast[imgui.ImGuiID](imgui.ImGuiInputFlags_Repeat)
    ) {
        vars.pressed_count[0] += 1
    }

    _ = imgui.begin_child(g, "Child1", f32.[100, 100], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button1")
    if imgui.shortcut_id(
        g,
        key(.W) | imgui.ImGuiMod_Ctrl,
        cast[imgui.ImGuiInputFlags](vars.owner_id),
        cast[imgui.ImGuiID](imgui.ImGuiInputFlags_Repeat)
    ) {
        vars.pressed_count[1] += 1
    }
    imgui.end_child(g)

    imgui.text(g, "Count: % (W)", vars.pressed_count[0])
    imgui.text(g, "Count: % (Ctrl+W)", vars.pressed_count[1])

    imgui.end(g)
    return .Ok
}

inputs_routing_shortcut_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputRoutingVars](ctx)

    set_ref(ctx, "Test Window")
    for step_n in 0..<2 {
        log_info(ctx, "STEP %: %", step_n, if step_n != 0 { "With owner_id" } else { "Without owner_id" })
        vars.pressed_count[0] = 0
        vars.pressed_count[1] = 0

        item_click(ctx, "Button0")
        key_press(ctx, key(.W))
        im_check_eq(ctx, vars.pressed_count[0], 1)?
        im_check_eq(ctx, vars.pressed_count[1], 0)?
        item_click(ctx, "**/Button1")
        key_press(ctx, key(.W))
        im_check_eq(ctx, vars.pressed_count[0], 2)?
        im_check_eq(ctx, vars.pressed_count[1], 0)?
        key_press(ctx, key(.W) | imgui.ImGuiMod_Ctrl)
        im_check_eq(ctx, vars.pressed_count[0], 2)?
        im_check_eq(ctx, vars.pressed_count[1], 1)?

        // Test Ctrl down, W down, Ctrl up -> verify that W shortcut is not triggered.
        key_down(ctx, imgui.ImGuiMod_Ctrl)
        key_down(ctx, key(.W))
        im_check_eq(ctx, vars.pressed_count[0], 2)?
        im_check_eq(ctx, vars.pressed_count[1], 2)?
        key_up(ctx, imgui.ImGuiMod_Ctrl)
        sleep_no_skip(ctx, 0.5, 0.1)
        // Verify that W shortcut didn't trigger.
        im_check_eq(ctx, vars.pressed_count[0], 2)?
        im_check_eq(ctx, vars.pressed_count[1], 2)?
        key_down(ctx, imgui.ImGuiMod_Ctrl)
        key_up(ctx, imgui.ImGuiMod_Ctrl)
        im_check_eq(ctx, vars.pressed_count[0], 2)?
        // Verify that Ctrl+W shortcut didn't trigger
        im_check_eq(ctx, vars.pressed_count[1], 2)?
        key_up(ctx, key(.W))
    }
    return .Ok
}

// [SECTION] inputs_routing_shortcut_no_owners

/**
 * Test that key ownership is verified along with routing. There's a possibility of a third-party setting key-owner
 * without routing.
 */
inputs_routing_shortcut_no_owners #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_routing_shortcut_no_owners",
            gui_func = inputs_routing_shortcut_no_owners_gui,
            test_func = inputs_routing_shortcut_no_owners_test,
        },
        make_input_routing_vars()
    )
}

inputs_routing_shortcut_no_owners_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    vars.pressed_count[0] += count_of(imgui.shortcut(g, imgui.ImGuiMod_Ctrl | key(.W)))
    if vars.steal_owner {
        imgui.set_key_owner(g, .W, imgui.get_id(g, "SomeOwner"))
    }
    imgui.end(g)
    return .Ok
}

inputs_routing_shortcut_no_owners_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[InputRoutingVars](ctx)
    set_ref(ctx, "Test Window")
    /*
     * Upstream's ItemClick("") has no flags. Begin reports the window as an item of its own ID, so the driver's
     * mouse_move_item takes it for an item and wants it hovered, which a window never is (g.HoveredId stays 0 over its
     * empty space): NoCheckHoveredId until the driver checks a window's own item as it does a window.
     */
    item_click(ctx, "", .Left, ImGuiTestOpFlags_NoCheckHoveredId)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.W))
    im_check_eq(ctx, vars.pressed_count[0], 1)?
    vars.steal_owner = true
    yield(ctx)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.W))
    im_check_eq(ctx, vars.pressed_count[0], 1)?
    return .Ok
}

// [SECTION] inputs_routing_char_filter

/**
 * Test how shortcut that could characters are filtered out when an item is active that reads characters e.g.
 * InputText().
 */
inputs_routing_char_filter #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WIDGET_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "inputs",
            name = "inputs_routing_char_filter",
            gui_func = inputs_routing_char_filter_gui,
            test_func = inputs_routing_char_filter_test,
        },
        make_input_routing_vars()
    )
}

inputs_routing_char_filter_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    _ = imgui.checkbox_flags_t(g, "ImGuiInputFlags_RouteGlobal", &vars.flags, imgui.ImGuiInputFlags_RouteGlobal)
    _ = imgui.input_text(g, "buf", vars.str)
    // Filtered
    vars.pressed_count[0] += count_of(imgui.shortcut(g, key(.G), vars.flags))
    // Pass
    vars.pressed_count[1] += count_of(imgui.shortcut(g, imgui.ImGuiMod_Ctrl | key(.G), vars.flags))
    // Filtered
    vars.pressed_count[2] += count_of(imgui.shortcut(g, imgui.ImGuiMod_Alt | key(.G), vars.flags))
    // Currently pass / Should be filtered?
    vars.pressed_count[3] += count_of(imgui.shortcut(g, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Alt | key(.G), vars.flags))
    // Currently pass / Should be filtered?
    vars.pressed_count[4] += count_of(
        imgui.shortcut(g, imgui.ImGuiMod_Shift | imgui.ImGuiMod_Alt | key(.G), vars.flags)
    )
    // Pass
    vars.pressed_count[5] += count_of(imgui.shortcut(g, key(.F1), vars.flags))
    imgui.text(g, "% - Shortcut(ImGuiKey_G)", vars.pressed_count[0])
    imgui.text(g, "% - Shortcut(ImGuiMod_Ctrl | ImGuiKey_G)", vars.pressed_count[1])
    imgui.text(g, "% - Shortcut(ImGuiMod_Alt | ImGuiKey_G)", vars.pressed_count[2])
    imgui.text(g, "% - Shortcut(ImGuiMod_Ctrl | ImGuiMod_Alt | ImGuiKey_G)", vars.pressed_count[3])
    imgui.text(g, "% - Shortcut(ImGuiMod_Shift | ImGuiMod_Alt | ImGuiKey_G)", vars.pressed_count[4])
    imgui.text(g, "% - Shortcut(ImGuiKey_F1)", vars.pressed_count[5])
    imgui.end(g)
    return .Ok
}

inputs_routing_char_filter_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[InputRoutingVars](ctx)
    set_ref(ctx, "Test Window")

    for step in 0..<4 {
        log_info(ctx, "STEP %", step)

        // Emit presses with no active id
        is_active :: (step & 1) != 0
        is_global :: (step & 2) != 0

        vars.flags = if is_global { imgui.ImGuiInputFlags_RouteGlobal } else { imgui.ImGuiInputFlags_RouteFocused }
        yield(ctx, 2)

        item_click(ctx, "buf")
        if !is_active {
            key_press(ctx, key(.Escape))
        }

        key_press(ctx, key(.G))
        _ = input_routing_vars_test_is_pressed_only(ctx, vars, if is_active { -1 } else { 0 })
        input_routing_vars_clear(vars)
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.G))
        _ = input_routing_vars_test_is_pressed_only(ctx, vars, 1)
        input_routing_vars_clear(vars)
        key_press(ctx, imgui.ImGuiMod_Alt | key(.G))
        _ = input_routing_vars_test_is_pressed_only(ctx, vars, if is_active { -1 } else { 2 })
        input_routing_vars_clear(vars)

        key_press(ctx, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Alt | key(.G))
        _ = input_routing_vars_test_is_pressed_only(ctx, vars, 3)

        // Alt is eaten on OSX (unless Ctrl is also pressed)
        if g.io.config_mac_osx_behaviors == false {
            input_routing_vars_clear(vars)
            key_press(ctx, imgui.ImGuiMod_Shift | imgui.ImGuiMod_Alt | key(.G))
            _ = input_routing_vars_test_is_pressed_only(ctx, vars, 4)
        }

        input_routing_vars_clear(vars)
        key_press(ctx, key(.F1))
        _ = input_routing_vars_test_is_pressed_only(ctx, vars, 5)
        input_routing_vars_clear(vars)
    }
    return .Ok
}

// [SECTION] inputs_keychord_name

inputs_keychord_name #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WIDGET_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "inputs", name = "inputs_keychord_name", test_func = inputs_keychord_name_test}
    )
}

inputs_keychord_name_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    im_check_str_eq(ctx, imgui.get_key_chord_name(g, key(.None)), "None")?
    im_check_str_eq(ctx, imgui.get_key_chord_name(g, key(.A)), "A")?
    im_check_str_eq(ctx, imgui.get_key_chord_name(g, key(.A) | imgui.ImGuiMod_Ctrl), "Ctrl+A")?
    im_check_str_eq(ctx, imgui.get_key_chord_name(g, key(.LeftCtrl)), "LeftCtrl")?
    im_check_str_eq(ctx, imgui.get_key_chord_name(g, imgui.ImGuiMod_Ctrl | key(.LeftCtrl)), "LeftCtrl")?
    im_check_str_eq(ctx, imgui.get_key_chord_name(g, imgui.ImGuiMod_Ctrl), "Ctrl")?
    im_check_str_eq(
        ctx,
        imgui.get_key_chord_name(g, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Shift | key(.LeftCtrl)),
        "Shift+LeftCtrl"
    )?
    return .Ok
}

// [SECTION] inputs_routing_basic

// Inside #if 0 upstream: not ported.

// [SECTION] inputs_routing_shortcuts

// Inside #if 0 upstream: not ported.
