package imgui_test_suite

import imgui from ".."

/*
 * What imgui_tests_nav.hsc adds to the driver: navigation's own actions (NavActivate() and NavInput() on the item
 * navigation is on), and ItemAction() on one item. They act through the IO event queue as the other input methods do,
 * with the keys Dear ImGui's navigation reads (NavUpdate): Space activates and Enter asks for text input from the
 * keyboard; the gamepad's activate button does both, held past NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY for the second.
 */

// [SECTION] Navigation

/**
 * How long the gamepad's activate button is held for NavInput(), in seconds: past Dear ImGui's
 * NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY (0.20), by a frame.
 */
NAV_INPUT_GAMEPAD_HOLD : f32 : 0.20 + FRAME_DELTA_TIME

/**
 * NavActivate(): activate the item navigation is on, as pressing the activate key does: Space, or the gamepad's
 * activate button (by io.config_nav_swap_gamepad_buttons) when the input mode is the gamepad. A frame for the press
 * and one for the release.
 */
nav_key_activate :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if ctx.input_mode == .Gamepad {
        key_press(ctx, key(imgui.imgui_key_nav_gamepad_activate(ctx.ui_context)))
    }
    else {
        key_press(ctx, key(.Space))
    }
}

/**
 * NavInput(): ask the item navigation is on for text input, as navigation does (ImGuiActivateFlags_PreferInput): Enter
 * from the keyboard, or with the gamepad, the activate button held past NAV_ACTIVATE_INPUT_WITH_GAMEPAD_DELAY. A text
 * field turns active for editing; a button is pressed.
 */
nav_key_input :: fn(ctx : ptr[mut ImGuiTestContext]) {
    if ctx.input_mode == .Gamepad {
        key_hold(ctx, key(imgui.imgui_key_nav_gamepad_activate(ctx.ui_context)), NAV_INPUT_GAMEPAD_HOLD)
    }
    else {
        key_press(ctx, key(.Enter))
    }
}

// [SECTION] Acting on an item

/**
 * ItemAction(): do an action to one item, as item_action_all does to each it gathers: move the mouse over it (Hover,
 * which mouse_move does with the flags given), click it, open or close it, check or uncheck it, activate it for text
 * input or with navigation. An action that doesn't apply (opening an item that's open) does nothing.
 *
 * @param ctx The test's context.
 * @param action What to do.
 * @param ref The item.
 * @param flags The options of the actions it goes through (NoFocusWindow keeps a popup over the item open).
 */
item_action :: fn(
    ctx : ptr[mut ImGuiTestContext],
    action : ImGuiTestAction,
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    id :: item_ref_id(ctx, ref, flags)
    match action {
        case .Hover => mouse_move_id(ctx, id, flags)
        case .Click => item_click_id(ctx, id, .Left, flags)
        case _ => {
            info :: item_info_id(ctx, id, flags)
            if info.id != 0 {
                _ = item_act(ctx, action, info)
            }
        }
    }
}

/**
 * Give a move request navigation forwarded to the next frame the frame it lands in: a move that found nothing in a
 * window that wraps or loops (NavMoveRequestTryWrapping, menus) is scored again from the window's other side the frame
 * after, and its result applied the frame after that, a frame later than an ordinary move. key_up calls it, so one
 * key_press moves across a wrap as it does elsewhere. No frame runs when no forwarded request is in flight.
 */
nav_settle_forwarded_move :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if g.nav_move_submitted && (g.nav_move_flags & imgui.ImGuiNavMoveFlags_Forwarded) != 0 {
        yield(ctx)
    }
}
