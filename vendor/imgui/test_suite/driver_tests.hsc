package imgui_test_suite

import testing from "std:testing"
import imgui from ".."

/*
 * The driver's own tests, over what the port has now: frames, the hooks, and references. They don't move the mouse or
 * press keys, since the IO event queue isn't ported yet.
 */

/** What a frame test's GUI function saw. */
FrameVars :: struct {
    gui_frames : i32,
    warm_up_frames : i32,
    first_frames : i32,
}

frames_gui_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[FrameVars](ctx)
    vars.gui_frames += 1
    if is_warm_up_gui_frame(ctx) {
        vars.warm_up_frames += 1
    }
    if is_first_gui_frame(ctx) {
        vars.first_frames += 1
    }
    return .Ok
}

frames_test_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[FrameVars](ctx)
    im_check_eq(ctx, ctx.frame_count, 0)?
    im_check_eq(ctx, vars.gui_frames, 3)?
    im_check_eq(ctx, vars.warm_up_frames, 2)?
    im_check_eq(ctx, vars.first_frames, 1)?
    yield(ctx, 2)
    im_check_eq(ctx, ctx.frame_count, 2)?
    im_check_eq(ctx, vars.gui_frames, 5)?
    im_check_eq(ctx, vars.warm_up_frames, 2)?
    return .Ok
}

/** The GUI function runs on two warm-up frames and frame 0 before the test function, and once per yield after. */
driver_frames #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "driver",
            name = "driver_frames",
            gui_func = frames_gui_func,
            test_func = frames_test_func,
        },
        FrameVars.{}
    )
}

frames_no_warm_up_test_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[FrameVars](ctx)
    im_check_eq(ctx, ctx.frame_count, 0)?
    im_check_eq(ctx, vars.gui_frames, 1)?
    im_check_eq(ctx, vars.warm_up_frames, 0)?
    return .Ok
}

/** With ImGuiTestFlags_NoGuiWarmUp, the GUI function runs only on frame 0 before the test function. */
driver_frames_no_warm_up #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "driver",
            name = "driver_frames_no_warm_up",
            flags = ImGuiTestFlags_NoGuiWarmUp,
            gui_func = frames_gui_func,
            test_func = frames_no_warm_up_test_func,
        },
        FrameVars.{}
    )
}

frames_auto_finish_test_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[FrameVars](ctx)
    if vars.gui_frames < 10 {
        return .Ok
    }
    finish(ctx)
    return .Ok
}

finish_gui_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[FrameVars](ctx)
    vars.gui_frames += 1
    if vars.gui_frames >= 10 {
        finish(ctx)
    }
    return .Ok
}

/** With ImGuiTestFlags_NoAutoFinish, frames run until the GUI function calls finish. */
driver_no_auto_finish #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "driver",
            name = "driver_no_auto_finish",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = finish_gui_func,
            test_func = frames_auto_finish_test_func,
        },
        FrameVars.{}
    )
}

/** The items test's window. */
items_gui_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_NoSavedSettings)
    _ = imgui.button(g, "OK")
    imgui.push_id_int(g, 5)
    _ = imgui.button(g, "Five")
    imgui.pop_id(g)
    _ = imgui.button(g, "A/B")
    imgui.end(g)
    return .Ok
}

items_test_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_id :: imgui.im_hash_str("Test Window", 0)
    ok_id :: imgui.im_hash_str("OK", window_id)

    // References
    set_ref(ctx, "Test Window")
    im_check_eq(ctx, ctx.ref_id, window_id)?
    im_check_eq(ctx, get_id(ctx, "OK"), ok_id)?
    im_check_eq(ctx, get_id(ctx, "//Test Window/OK"), ok_id)?
    im_check_eq(ctx, get_id(ctx, "/OK"), ok_id)?
    five_bytes :: u8.[5, 0, 0, 0]
    five_seed :: imgui.im_hash_data(five_bytes[0..<4], window_id)
    im_check_eq(ctx, get_id(ctx, "$$5/Five"), imgui.im_hash_str("Five", five_seed))?
    im_check_eq(ctx, get_id(ctx, "A\\/B"), imgui.im_hash_str("A/B", window_id))?

    // What the hooks recorded
    ok :: item_info(ctx, "OK")
    im_check_eq(ctx, ok.id, ok_id)?
    im_check(ctx, ok.window != null)?
    im_check(ctx, ok.rect_full.max.x > ok.rect_full.min.x)?
    im_check_eq(ctx, test_item_info_debug_label(&ok), "OK")?
    im_check_eq(ctx, item_info(ctx, "$$5/Five").id, get_id(ctx, "$$5/Five"))?
    im_check_eq(ctx, item_info(ctx, "A\\/B").id, get_id(ctx, "A\\/B"))?
    im_check(ctx, item_exists(ctx, "OK"))?
    im_check(ctx, !item_exists(ctx, "Missing"))?
    im_check_eq(ctx, item_info(ctx, "Missing", ImGuiTestOpFlags_NoError).id, 0)?

    // Windows
    im_check_eq(ctx, window_info(ctx, "//Test Window").id, window_id)?
    match get_window_by_ref(ctx, "//Test Window") {
        case Some(window) => im_check_eq(ctx, window.id, window_id)?
        case None => im_check(ctx, false)?
    }
    return .Ok
}

/** The hooks record a window's items, and references name them as push_id would. */
driver_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(
        t,
        ImGuiTest.{category = "driver", name = "driver_items", gui_func = items_gui_func, test_func = items_test_func}
    )
}

failing_test_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    im_check_no_ret(ctx, false)
    im_check_eq(ctx, 1, 2)?
    im_check(ctx, false)?
    return .Ok
}

/** A failed check is passed on to the #test function's state, and an IM_CHECK that fails ends the test function. */
driver_failures_pass_on #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    inner := testing.T.{name = "inner"}
    outcome :: run_test(&inner, ImGuiTest.{category = "driver", name = "failing", test_func = failing_test_func})
    testing.require(t, outcome is_error, "the run failed")?
    return testing.require_eq(t, inner.failure_count, 2, "both checks before the return failed, and not the last")
}

click_gui_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_NoSavedSettings)
    if imgui.button(g, "OK") {
        vars.int_1 += 1
    }
    vars.bool_1 = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
    _ = imgui.button(g, "Other")
    imgui.end(g)
    return .Ok
}

click_test_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    mouse_move(ctx, "OK")
    im_check(ctx, vars.bool_1)?
    im_check_eq(ctx, vars.int_1, 0)?
    item_click(ctx, "OK")
    im_check_eq(ctx, vars.int_1, 1)?
    item_click(ctx, "OK")
    im_check_eq(ctx, vars.int_1, 2)?
    mouse_move(ctx, "Other")
    im_check(ctx, !vars.bool_1)?
    item_click(ctx, "Other")
    im_check_eq(ctx, vars.int_1, 2)?
    return .Ok
}

/** The mouse goes through the IO event queue: moving over a button hovers it, and clicking it presses it once. */
driver_item_click #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "driver",
            name = "driver_item_click",
            gui_func = click_gui_func,
            test_func = click_test_func,
        }
    )
}
