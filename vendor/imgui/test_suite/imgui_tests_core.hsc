package imgui_test_suite

import testing from "std:testing"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_core.cpp: Copyright (c) 2018-2026 Omar Cornut, MIT
 * license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of.
 */

// [SECTION] Helpers

/**
 * What every window test needs: windows, their layout, items, IDs, styles, focus and scrolling. MAIN CODE isn't all
 * ported (FocusItem, SetKeyboardFocusHere, SetItemDefaultFocus, MemAlloc and MemFree are stubs), but these tests don't
 * call what's left; text_unformatted is the spike's. A test that draws Text, a Dummy or a window that may get a
 * scrollbar (Widgets: Main) says so in its own needs.
 */
WINDOW_TESTS_PORTED :: imgui.IMGUI_LAYOUT_PORTED
    && imgui.IMGUI_ITEM_SUBMISSION_PORTED
    && imgui.IMGUI_ID_STACK_PORTED
    && imgui.IMGUI_STYLING_PORTED
    && imgui.IMGUI_WINDOW_FOCUS_PORTED
    && imgui.IMGUI_SCROLLING_PORTED

/** g.NavWindow->ID, or 0 when no window is focused (where upstream would crash). */
nav_window_id :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImGuiID {
    match g.nav_window {
        case Some(window) => return window.id
        case None => return 0
    }
}

/** GetMainViewport()->Pos. */
main_viewport_pos :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImVec2 {
    match imgui.get_main_viewport(g) {
        case Some(viewport) => return viewport.pos
        case None => return f32.[0, 0]
    }
}

/** Yield until the test's frame count is at least frame; no frames if it already is. */
yield_until_frame :: fn(ctx : ptr[mut ImGuiTestContext], frame : i32) {
    if ctx.frame_count >= frame {
        return void
    }
    loop {
        yield(ctx)
    }
    while ctx.frame_count < frame
}

/** The other axis of the two, X for Y and Y for X. */
other_axis :: fn(axis : imgui.ImGuiAxis) -> imgui.ImGuiAxis {
    return if axis == .X { .Y } else { .X }
}

/** A size callback that changes nothing, where upstream passes none. */
size_callback_none :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {}

/** An axis as an index into an ImVec2. */
axis_index :: fn(axis : imgui.ImGuiAxis) -> usize {
    return if axis == .Y { 1 } else { 0 }
}

/** The common flags of the tests' windows. */
NO_SAVED :: imgui.ImGuiWindowFlags_NoSavedSettings

// [SECTION] window_empty

/** Test size of an empty window. */
window_empty #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_empty",
            gui_func = window_empty_gui,
            test_func = window_empty_test,
        }
    )
}

window_empty_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.end(g)
    return .Ok
}

window_empty_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)
    window :: imgui.find_window_by_name(g, "Test Window") or_return im_check(ctx, false)
    im_check_eq(ctx, window.size.x, style.window_padding.x * 2.0)?
    im_check_eq(
        ctx,
        window.size.y,
        imgui.get_font_size(g) + style.frame_padding.y * 2.0 + style.window_padding.y * 2.0
    )?
    im_check_eq(ctx, window.content_size, f32.[0, 0])?
    im_check_eq(ctx, window.scroll, f32.[0, 0])?
    return .Ok
}

// [SECTION] window_size_min

/*
 * We currently apply style.WindowMinSize on SetNextWindowSize(), but ImGuiWindowFlags_AlwaysAutoResize, as a side
 * effect of not needing style.WindowMinSize, bypasses it for SetNextWindowSize() (that has been changed on 2023/10/19
 * with e2035a5, fixed on 2023/11/15).
 */
window_size_min #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_min",
            gui_func = window_size_min_gui,
            test_func = window_size_min_test,
        }
    )
}

window_size_min_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.push_style_var(g, .WindowMinSize, f32.[40, 40])
    {
        _ = imgui.begin(g, "Test Window 1", flags = imgui.ImGuiWindowFlags_NoTitleBar)
        // Tested in the test function: after auto-resize it should be (40,40)
        imgui.end(g)
    }
    {
        _ = imgui.begin(
            g,
            "Test Window 2",
            flags = imgui.ImGuiWindowFlags_NoTitleBar | imgui.ImGuiWindowFlags_AlwaysAutoResize
        )
        // Tested in the test function: it should be WindowPadding*2.0f
        imgui.end(g)
    }
    {
        imgui.set_next_window_size(g, f32.[400, 10])
        _ = imgui.begin(g, "Test Window 3", flags = imgui.ImGuiWindowFlags_NoTitleBar)
        sz :: imgui.get_window_size(g)
        imgui.end(g)
        im_check_eq(ctx, sz, f32.[400, 40])?
    }
    {
        // Before 2023/10/19 the small height was accepted here
        imgui.set_next_window_size(g, f32.[400, 10])
        _ = imgui.begin(
            g,
            "Test Window 4",
            flags = imgui.ImGuiWindowFlags_NoTitleBar | imgui.ImGuiWindowFlags_AlwaysAutoResize
        )
        sz :: imgui.get_window_size(g)
        imgui.end(g)
        im_check_eq(ctx, sz, f32.[400, 10])?
    }
    {
        // BeginChild()
        imgui.set_next_window_size(g, f32.[400, 400])
        _ = imgui.begin(
            g,
            "Test Window 5",
            flags = imgui.ImGuiWindowFlags_NoTitleBar | imgui.ImGuiWindowFlags_AlwaysAutoResize
        )
        _ = imgui.begin_child(g, "child", f32.[200, 5], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
        sz :: imgui.get_window_size(g)
        imgui.end_child(g)
        imgui.end(g)
        im_check_eq(ctx, sz, f32.[200, 5])?
    }
    imgui.pop_style_var(g, 1)
    return .Ok
}

window_size_min_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_resize(ctx, "Test Window 1", f32.[-1.0, -1.0])
    window_1 :: get_window_by_ref(ctx, "Test Window 1") or_return im_check(ctx, false)
    window_2 :: get_window_by_ref(ctx, "Test Window 2") or_return im_check(ctx, false)
    im_check_eq(ctx, window_1.size, f32.[40, 40])?
    im_check_eq(ctx, window_2.size, imgui.get_style(ctx.ui_context).window_padding * 2.0)?
    return .Ok
}

// [SECTION] window_size_collapsed_1

/** Test that a window starting collapsed performs width/contents size measurement on its first few frames. */
window_size_collapsed_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "window", name = "window_size_collapsed_1", gui_func = window_size_collapsed_1_gui}
    )
}

window_size_collapsed_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_collapsed(g, true, .Appearing)
    _ = imgui.begin(g, "Issue 2336", flags = NO_SAVED)
    imgui.text(g, "This is some text")
    imgui.text(g, "This is some more text")
    imgui.text(g, "This is some more text again")

    w :: imgui.get_window_width(g)
    // We are past the warm-up frames already
    if ctx.frame_count == 0 {
        expected_w :: imgui.calc_text_size(g, "This is some more text again").x
            + imgui.get_style(g).window_padding.x * 2.0
        im_check_lt(ctx, abs(w - expected_w), 1.0)?
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] window_size_collapsed_2

/** Test a collapsed window doesn't show a scrollbar on expand. */
window_size_collapsed_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_collapsed_2",
            gui_func = window_size_collapsed_2_gui,
            test_func = window_size_collapsed_2_test,
        }
    )
}

window_size_collapsed_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[400, 200], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    if !is_warm_up_gui_frame(ctx) {
        im_check_eq_no_ret(ctx, imgui.get_current_window(g).scrollbar_y, false)
    }
    imgui.end(g)

    imgui.set_next_window_size(g, f32.[400, 200], .Appearing)
    _ = imgui.begin(g, "Test Window 2", flags = NO_SAVED)
    if !is_warm_up_gui_frame(ctx) {
        im_check_eq_no_ret(ctx, imgui.get_current_window(g).scrollbar_y, false)
    }
    for n in 0..<3 {
        imgui.text(g, "Test %", n)
    }
    imgui.end(g)
    return .Ok
}

window_size_collapsed_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    window_collapse(ctx, "", true)
    window_collapse(ctx, "", false)

    set_ref(ctx, "Test Window 2")
    window_collapse(ctx, "", true)
    window_collapse(ctx, "", false)
    return .Ok
}

// [SECTION] window_size_collapsed_3

/** Test that a collapsed window with AlwaysAutoResize still does set SkipItems. */
window_size_collapsed_3 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_collapsed_3",
            gui_func = window_size_collapsed_3_gui,
            test_func = window_size_collapsed_3_test,
        }
    )
}

window_size_collapsed_3_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    vars.bool_1 = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if vars.bool_1 {
        for n in 0..<10 {
            imgui.text(g, "Test line %", n)
        }
    }
    imgui.end(g)
    return .Ok
}

window_size_collapsed_3_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    yield(ctx, 2)
    // Begin() returns true
    im_check(ctx, vars.bool_1 == true)?
    // Collapse the window: Begin() returns false
    window_collapse(ctx, "", true)
    im_check(ctx, vars.bool_1 == false)?
    // Begin() returns true
    window_collapse(ctx, "", false)
    im_check(ctx, vars.bool_1 == true)?
    return .Ok
}

// [SECTION] window_size_collapsed_4

/**
 * Test preserving content sizes while collapsed, and effect of SetWindowCollapsed(),SetNextWindowCollapsed() API
 * (#7691).
 */
window_size_collapsed_4 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_collapsed_4",
            gui_func = window_size_collapsed_4_gui,
            test_func = window_size_collapsed_4_test,
        }
    )
}

window_size_collapsed_4_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if vars.step == 1 {
        imgui.set_next_window_collapsed(g, true, .None)
    }
    if vars.step == 2 {
        imgui.set_next_window_collapsed(g, false, .None)
    }
    if imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize) {
        _ = imgui.button(g, "Button", f32.[100, 100])
    }
    if vars.step == 1 {
        imgui.set_window_collapsed(g, true, .None)
    }
    if vars.step == 2 {
        imgui.set_window_collapsed(g, false, .None)
    }
    if !is_first_gui_frame(ctx) {
        im_check_eq(ctx, imgui.get_current_window(g).content_size, f32.[100, 100])?
    }
    imgui.end(g)
    return .Ok
}

window_size_collapsed_4_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    ctx.op_flags |= ImGuiTestOpFlags_NoAutoUncollapse
    set_ref(ctx, "Test Window")
    window_collapse(ctx, "", false)
    yield(ctx, 3)
    vars.step = 1
    yield(ctx, 3)
    vars.step = 2
    yield(ctx, 3)
    vars.step = 3
    yield(ctx, 3)
    vars.step = 4
    yield(ctx, 3)
    return .Ok
}

// [SECTION] window_size_contents

/** Test content sizes and its effect on scrollbar visibility. */
window_size_contents #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_COLOR_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_contents",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = window_size_contents_gui,
        }
    )
}

window_size_contents_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)
    {
        _ = imgui.begin(g, "Test Contents Size 1", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
        _ = imgui.color_button(g, "test", f32.[1, 0.4, 0, 1.0], imgui.ImGuiColorEditFlags_NoTooltip, f32.[150, 150])
        window :: imgui.get_current_window(g)
        if ctx.frame_count > 0 {
            im_check_eq(ctx, window.content_size, f32.[150.0, 150.0])?
        }
        imgui.end(g)
    }
    {
        imgui.set_next_window_content_size(g, f32.[150, 150])
        _ = imgui.begin(g, "Test Contents Size 2", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
        window :: imgui.get_current_window(g)
        if ctx.frame_count >= 0 {
            im_check_eq(ctx, window.content_size, f32.[150.0, 150.0])?
        }
        imgui.end(g)
    }
    {
        imgui.set_next_window_content_size(g, f32.[150, 150])
        imgui.set_next_window_size(
            g,
            f32.[150, 150] + style.window_padding * 2.0 + f32.[0.0, imgui.get_frame_height(g)]
        )
        _ = imgui.begin(g, "Test Contents Size 3", flags = NO_SAVED | imgui.ImGuiWindowFlags_None)
        window :: imgui.get_current_window(g)
        if ctx.frame_count >= 0 {
            im_check(ctx, window.scrollbar_y == false)?
            im_check_eq(ctx, window.scroll_max.y, 0.0)?
        }
        imgui.end(g)
    }
    {
        imgui.set_next_window_content_size(g, f32.[150, 150 + 1])
        imgui.set_next_window_size(
            g,
            f32.[150, 150] + style.window_padding * 2.0 + f32.[0.0, imgui.get_frame_height(g)]
        )
        _ = imgui.begin(g, "Test Contents Size 4", flags = NO_SAVED | imgui.ImGuiWindowFlags_None)
        window :: imgui.get_current_window(g)
        if ctx.frame_count >= 0 {
            im_check(ctx, window.scrollbar_y == true)?
            im_check_eq(ctx, window.scroll_max.y, 1.0)?
        }
        imgui.end(g)
    }

    if ctx.frame_count == 2 {
        finish(ctx)
    }
    return .Ok
}

// [SECTION] window_size_scrollbar

/** Test effect of ScrollbarX on vertical scroll and vice-versa (#1574). */
window_size_scrollbar #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_scrollbar",
            gui_func = window_size_scrollbar_gui,
            test_func = window_size_scrollbar_test,
        }
    )
}

window_size_scrollbar_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, vars.window_size)
    imgui.push_style_var(g, .WindowPadding, f32.[0.0, 0.0])
    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar | imgui.ImGuiWindowFlags_NoTitleBar
    )
    imgui.pop_style_var(g, 1)
    imgui.dummy(g, vars.item_size)
    imgui.end(g)
    return .Ok
}

window_size_scrollbar_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)

    vars.window_size = f32.[100, 100]
    vars.item_size = f32.[100, 100]
    yield(ctx, 2)
    im_check(ctx, window.scrollbar_x == false)?
    im_check(ctx, window.scrollbar_y == false)?

    vars.item_size = f32.[100, 101]
    yield(ctx, 2)
    im_check(ctx, window.scrollbar_x == true)?
    im_check(ctx, window.scrollbar_y == true)?

    vars.item_size = f32.[101, 100]
    yield(ctx, 2)
    im_check(ctx, window.scrollbar_x == true)?
    im_check(ctx, window.scrollbar_y == true)?
    return .Ok
}

// [SECTION] window_size_scrollbar_2

/** window_size_scrollbar_2's variables. */
SizeScrollbarVars :: struct {
    is_child : bool,
    set_size : bool,
    check_uncollapsed_scrollbar : bool,
    /** 0 = measured fixed content, 1 = explicit fixed content, 2/3/4 = available space -100/0/+100. */
    content_mode : i32,
    axis         : imgui.ImGuiAxis = .X,
    size         : imgui.ImVec2,
    item_size    : imgui.ImVec2    = f32.[50, 50],
    window_flags : imgui.ImGuiWindowFlags,
}

/** Test scrollbar visibility on the first frame of a programmatic resize (#8020, #7252). */
window_size_scrollbar_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_scrollbar_2",
            gui_func = window_size_scrollbar_2_gui,
            test_func = window_size_scrollbar_2_test,
        },
        SizeScrollbarVars.{}
    )
}

window_size_scrollbar_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[SizeScrollbarVars](ctx)
    if vars.is_child {
        imgui.set_next_window_size(g, f32.[600, 600])
        _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    }
    else {
        imgui.set_next_window_size(g, f32.[100, 100], .Appearing)
    }
    if vars.set_size {
        imgui.set_next_window_size(g, vars.size)
        vars.set_size = false
    }
    if vars.content_mode == 1 {
        imgui.set_next_window_content_size(g, vars.item_size)
    }
    window_flags :: NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar | vars.window_flags
    if vars.is_child {
        _ = imgui.begin_child(
            g,
            "Child",
            f32.[100, 100],
            imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_ResizeX | imgui.ImGuiChildFlags_ResizeY,
            window_flags
        )
    }
    else {
        _ = imgui.begin(g, "Test Window", flags = window_flags)
    }
    window :: imgui.get_current_window(g)
    if vars.check_uncollapsed_scrollbar && !window.collapsed {
        im_check_eq_no_ret(ctx, window.scrollbar_y, false)
    }
    item_size := vars.item_size
    if vars.content_mode >= 2 {
        offsets :: f32.[-100.0, 0.0, 100.0]
        a :: axis_index(vars.axis)
        item_size[a] = imgui.get_content_region_avail(g)[a] + offsets[cast[usize](vars.content_mode - 2) % 3]
    }
    imgui.dummy(g, item_size)
    if vars.is_child {
        imgui.end_child(g)
    }
    imgui.end(g)
    return .Ok
}

window_size_scrollbar_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[SizeScrollbarVars](ctx)
    children :: bool.[false, true]
    axes :: imgui.ImGuiAxis.[.X, .Y]
    for is_child in children {
        for axis in axes {
            for content_mode in 0..<5 {
                log_info(ctx, "Child %, axis %, content mode %", is_child, axis, content_mode)
                a :: axis_index(axis)
                b :: axis_index(other_axis(axis))
                vars.is_child = is_child
                vars.axis = axis
                vars.content_mode = cast[i32](content_mode)
                vars.item_size[a] = 300.0
                vars.item_size[b] = 50.0
                vars.size[a] = 200.0
                vars.size[b] = 50.0
                vars.set_size = true
                // Settle contents and clear horizontal scrollbar stabilization history between cases
                yield(ctx, 8)
                window :: window_info(ctx, if is_child { "//Test Window/Child" } else { "//Test Window" }).window
                    or_return im_check(ctx, false)
                scrollbar :: fn(window : ptr[mut imgui.ImGuiWindow], axis : imgui.ImGuiAxis) -> bool {
                    return if axis == .X { window.scrollbar_x } else { window.scrollbar_y }
                }
                im_check_eq(ctx, window.size[a], 200.0)?
                im_check_eq_no_ret(ctx, scrollbar(window, axis), vars.content_mode < 2 || vars.content_mode == 4)

                vars.size[a] = 400.0
                vars.set_size = true
                // Check the first resized frame, without waiting for scrollbar visibility to catch up
                yield(ctx)
                im_check_eq(ctx, window.size[a], 400.0)?
                im_check_eq_no_ret(ctx, scrollbar(window, axis), false)
                yield(ctx)

                /*
                 * Available + 100 always overflows: since 1.93.2 (19312), the enlargement heuristic creates a 1->0->1
                 * transition
                 */
                im_check_eq_no_ret(ctx, scrollbar(window, axis), vars.content_mode == 4)

                /*
                 * Explicit contents use the new size immediately. Measured contents use the previous size when
                 * shrinking, avoiding a false scrollbar when both the window and content filling its available space
                 * get smaller.
                 */
                vars.size[a] = 200.0
                vars.set_size = true
                yield(ctx)
                im_check_eq(ctx, window.size[a], 200.0)?
                im_check_eq_no_ret(ctx, scrollbar(window, axis), vars.content_mode == 1 || vars.content_mode == 4)
                yield(ctx)
                im_check_eq_no_ret(ctx, scrollbar(window, axis), vars.content_mode < 2 || vars.content_mode == 4)
            }
        }
    }

    // Both programmatic auto-fit and AlwaysAutoResize select the current size on their auto-fitted axes
    vars.is_child = false
    vars.content_mode = 0
    window :: get_window_by_ref(ctx, "//Test Window") or_return im_check(ctx, false)
    always_auto_resizes :: bool.[false, true]
    for axis in axes {
        a :: axis_index(axis)
        for always_auto_resize in always_auto_resizes {
            vars.window_flags = imgui.ImGuiWindowFlags_None
            vars.item_size = f32.[200, 200]
            vars.size = f32.[100, 100]
            vars.set_size = true
            yield(ctx, 8)
            if always_auto_resize {
                vars.window_flags = imgui.ImGuiWindowFlags_AlwaysAutoResize
            }
            else {
                vars.size[a] = 0.0
                vars.set_size = true
            }
            yield(ctx)
            im_check_gt(ctx, window.size[a], 200.0)?
            im_check_eq_no_ret(ctx, if axis == .X { window.scrollbar_x } else { window.scrollbar_y }, false)
        }
    }

    // Uncollapsing selects the current height even without an API size or auto-fit request
    vars.window_flags = imgui.ImGuiWindowFlags_None
    vars.size = f32.[500, 500]
    vars.set_size = true
    yield(ctx, 2)
    window_collapse_id(ctx, window.id, true)
    im_check_eq(ctx, window.collapsed, true)?
    // Check in the GUI function so window_collapse can't skip a transient scrollbar
    vars.check_uncollapsed_scrollbar = true
    window_collapse_id(ctx, window.id, false)
    im_check_eq(ctx, window.collapsed, false)?
    im_check_eq_no_ret(ctx, window.scrollbar_y, false)
    return .Ok
}

// [SECTION] window_size_unrounded

/** Test that non-integer size/position passed to window gets rounded down and not cause any drift. */
window_size_unrounded #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.IMGUI_VIEWPORTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_unrounded",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = window_size_unrounded_gui,
        }
    )
}

window_size_unrounded_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    viewport_pos :: main_viewport_pos(g)
    // #2067
    {
        imgui.set_next_window_pos(g, viewport_pos + f32.[401.0, 103.0], .Appearing)
        imgui.set_next_window_size(g, f32.[348.48, 400.0], .Appearing)
        _ = imgui.begin(g, "Issue 2067", flags = NO_SAVED)
        pos :: imgui.get_window_pos(g) - viewport_pos
        size :: imgui.get_window_size(g)
        im_check_no_ret(ctx, pos.x == 401.0 && pos.y == 103.0)
        im_check_no_ret(ctx, size.x == 348.0 && size.y == 400.0)
        imgui.end(g)
    }
    // Test that non-rounded size constraint are not altering pos/size (#2530)
    {
        imgui.set_next_window_pos(g, viewport_pos + f32.[401.0, 103.0], .Appearing)
        imgui.set_next_window_size(g, f32.[348.48, 400.0], .Appearing)
        // Upstream passes no callback; the parameter isn't optional yet, and one that changes nothing is the same
        imgui.set_next_window_size_constraints(
            g,
            f32.[475.200012, 0.0],
            f32.[475.200012, 100.4],
            size_callback_none,
            null
        )
        _ = imgui.begin(g, "Issue 2530", flags = NO_SAVED)
        pos :: imgui.get_window_pos(g)
        size :: imgui.get_window_size(g)
        im_check_eq(ctx, pos, viewport_pos + f32.[401.0, 103.0])?
        im_check_eq(ctx, size, f32.[475.0, 100.0])?
        imgui.end(g)
    }
    if ctx.frame_count == 2 {
        finish(ctx)
    }
    return .Ok
}

// [SECTION] window_size_constraints

/** Test window size constraints. */
window_size_constraints #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_constraints",
            gui_func = window_size_constraints_gui,
            test_func = window_size_constraints_test,
        }
    )
}

/** window_size_constraints' size callback: square, checking what it's given on the first frame. */
window_size_constraints_callback :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    ctx :: cast[ptr[mut ImGuiTestContext]](data.user_data)
    if is_first_gui_frame(ctx) {
        window :: imgui.get_current_window(ctx.ui_context)
        if im_check_eq(ctx, data.pos, window.pos) is_error {
            return void
        }
        if im_check_eq(ctx, data.current_size, window.size_full) is_error {
            return void
        }
    }
    side :: max(data.desired_size.x, data.desired_size.y)
    data.desired_size.x = side
    data.desired_size.y = side
}

window_size_constraints_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size_constraints(
        g,
        f32.[0, 0],
        f32.[500, 500],
        window_size_constraints_callback,
        ctx.heap_self
    )
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.text_unformatted(g, "Lorem ipsum dolor sit amet")
    imgui.end(g)
    return .Ok
}

window_size_constraints_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    for i in 0..<2 {
        window_resize(ctx, "Test Window", f32.[200.0 + cast[f32](i) * 100.0, 100.0])
        im_check_eq(ctx, window.size_full.x, 200.0 + cast[f32](i) * 100.0)?
        im_check_eq(ctx, window.size_full.y, 200.0 + cast[f32](i) * 100.0)?
    }
    return .Ok
}

// [SECTION] window_size_constraints_2

/** window_size_constraints_2's variables. */
WindowSizeConstraintsVars :: struct {
    aspect_ratio : f32 = 1.0,
    resize_axis_mask : i32 = -1,
    seen_masks : i32,
}

/** Test constrained border/corner resizing, including shrinking and stationary mouse input (#6210, #8028). */
window_size_constraints_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_VIEWPORTS_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_constraints_2",
            gui_func = window_size_constraints_2_gui,
            test_func = window_size_constraints_2_test,
        },
        WindowSizeConstraintsVars.{}
    )
}

/** window_size_constraints_2's size callback: an aspect ratio, recording the axes driving the resize. */
window_size_constraints_2_callback :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    ctx :: cast[ptr[mut ImGuiTestContext]](data.user_data)
    vars :: get_vars[WindowSizeConstraintsVars](ctx)
    if im_check_silent(ctx, data.resize_axis_mask >= 0 && data.resize_axis_mask <= 3) is_error {
        return void
    }
    vars.resize_axis_mask = data.resize_axis_mask
    vars.seen_masks |= 1 << cast[u32](data.resize_axis_mask)
    if data.resize_axis_mask == 2 {
        data.desired_size.x = data.desired_size.y * vars.aspect_ratio
    }
    else if data.resize_axis_mask == 1 || data.desired_size.x / vars.aspect_ratio > data.desired_size.y {
        data.desired_size.y = data.desired_size.x / vars.aspect_ratio
    }
    else {
        data.desired_size.x = data.desired_size.y * vars.aspect_ratio
    }
}

window_size_constraints_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowSizeConstraintsVars](ctx)
    vars.seen_masks = 0
    imgui.set_next_window_size_constraints(
        g,
        f32.[0, 0],
        f32.[imgui.FLT_MAX, imgui.FLT_MAX],
        window_size_constraints_2_callback,
        ctx.heap_self
    )
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoScrollbar)
    imgui.dummy(g, f32.[10, 10])
    imgui.end(g)
    return .Ok
}

/** A border or corner window_size_constraints_2 drags, and the axes it drives. */
ConstraintsGrab :: struct {
    grab_pos : imgui.ImVec2,
    axis_mask : i32,
}

window_size_constraints_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowSizeConstraintsVars](ctx)
    g.io.config_windows_resize_from_edges = true

    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    initial_pos :: main_viewport_pos(g) + f32.[200, 150]
    test_datas :: ConstraintsGrab.[
        // Left: keep right/top fixed, change height at bottom
        ConstraintsGrab.{grab_pos = f32.[0, 0.5], axis_mask = 1},
        // Right: keep left/top fixed, change height at bottom
        ConstraintsGrab.{grab_pos = f32.[1, 0.5], axis_mask = 1},
        // Top: keep left/bottom fixed, change width at right
        ConstraintsGrab.{grab_pos = f32.[0.5, 0], axis_mask = 2},
        // Bottom: keep left/top fixed, change width at right
        ConstraintsGrab.{grab_pos = f32.[0.5, 1], axis_mask = 2},
        // Lower-left: keep the opposite corner fixed
        ConstraintsGrab.{grab_pos = f32.[0, 1], axis_mask = 3},
        // Lower-right (upper corner grips are not enabled)
        ConstraintsGrab.{grab_pos = f32.[1, 1], axis_mask = 3}
    ]
    // Square, landscape, portrait
    aspect_ratios :: f32.[1.0, 2.0, 0.5]
    signs :: f32.[-1, 1]
    for aspect_ratio in aspect_ratios {
        for test_data in test_datas {
            for sign in signs {
                log_debug(
                    ctx,
                    "## Ratio %{.1}, grip/border (%{.1},%{.1}), direction %",
                    aspect_ratio,
                    test_data.grab_pos.x,
                    test_data.grab_pos.y,
                    sign
                )
                vars.aspect_ratio = aspect_ratio
                initial_size :: f32.[240 * aspect_ratio, 240]
                imgui.set_window_pos_window(g, window, initial_pos, .None)
                imgui.set_window_size_window(g, window, initial_size, .None)
                yield(ctx, 2)
                // Ordinary constraint evaluation has no directional preference
                im_check_eq(ctx, vars.seen_masks, 1 << 0)?

                mouse_pos := initial_pos + initial_size * test_data.grab_pos
                if test_data.axis_mask == 3 {
                    mouse_pos += f32.[if test_data.grab_pos.x == 0 { 2.0 } else { -2.0 }, -2.0]
                }
                delta := f32.[0, 0]
                delta.x = if (test_data.axis_mask & 1) != 0 { 40 * aspect_ratio * sign } else { 0 }
                delta.y = if (test_data.axis_mask & 2) != 0 {
                    (if test_data.axis_mask == 3 { 20.0 } else { 40.0 }) * sign
                }
                else {
                    0
                }
                if test_data.grab_pos.x == 0 {
                    delta.x = -delta.x
                }
                if test_data.grab_pos.y == 0 {
                    delta.y = -delta.y
                }
                expected_height :: 240 + (if test_data.axis_mask == 3 && sign < 0 { -20.0 } else { 40.0 * sign })
                expected_size :: f32.[expected_height * aspect_ratio, expected_height]
                expected_pos := initial_pos
                if test_data.grab_pos.x == 0 {
                    expected_pos.x += initial_size.x - expected_size.x
                }
                if test_data.grab_pos.y == 0 {
                    expected_pos.y += initial_size.y - expected_size.y
                }

                mouse_set_viewport(ctx, window)
                mouse_move_to_pos(ctx, mouse_pos)
                mouse_down(ctx, .Left)
                mouse_move_to_pos(ctx, mouse_pos + delta)
                for frame in 0..<4 {
                    im_check_eq(ctx, window.size, expected_size)?
                    im_check_eq(ctx, window.pos, expected_pos)?
                    im_check_eq(ctx, vars.resize_axis_mask, test_data.axis_mask)?
                    im_check_eq(ctx, vars.seen_masks, (1 << 0) | (1 << cast[u32](test_data.axis_mask)))?
                    // Check each stationary frame: a two-frame oscillation must not go unnoticed
                    yield(ctx)
                }
                mouse_up(ctx, .Left)
                yield(ctx)
                // The drag's mask must not leak into subsequent sizing calls
                im_check_eq(ctx, vars.seen_masks, 1 << 0)?
                im_check_eq(ctx, window.size, expected_size)?
                im_check_eq(ctx, window.pos, expected_pos)?
            }
        }
    }
    return .Ok
}

// [SECTION] window_size_constraints_autofit

/** Border double-click must apply the callback's complete result, on the double-click frame itself. */
window_size_constraints_autofit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_VIEWPORTS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_constraints_autofit",
            gui_func = window_size_constraints_autofit_gui,
            test_func = window_size_constraints_autofit_test,
        }
    )
}

/** window_size_constraints_autofit's size callback: square. */
window_size_constraints_autofit_callback :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    side :: max(data.desired_size.x, data.desired_size.y)
    data.desired_size.x = side
    data.desired_size.y = side
}

window_size_constraints_autofit_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size_constraints(
        g,
        f32.[0, 0],
        f32.[imgui.FLT_MAX, imgui.FLT_MAX],
        window_size_constraints_autofit_callback,
        null
    )
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoScrollbar)
    imgui.dummy(g, f32.[600, 550])
    if imgui.is_mouse_double_clicked(g, .Left) {
        size :: imgui.get_window_size(g)
        // A later Begin() could otherwise repair the discarded dimension and hide the bug
        im_check_eq_no_ret(ctx, size.x, size.y)
        im_check_gt_no_ret(ctx, size.x, 400.0)
    }
    imgui.end(g)
    return .Ok
}

/** A border window_size_constraints_autofit double-clicks, and the window's corner that must stay put. */
AutofitCase :: struct {
    grab_pos : imgui.ImVec2,
    pivot : imgui.ImVec2,
}

window_size_constraints_autofit_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    g.io.config_windows_resize_from_edges = true
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    test_cases :: AutofitCase.[
        // Left
        AutofitCase.{grab_pos = f32.[0, 0.5], pivot = f32.[1, 0]},
        // Right
        AutofitCase.{grab_pos = f32.[1, 0.5], pivot = f32.[0, 0]},
        // Top
        AutofitCase.{grab_pos = f32.[0.5, 0], pivot = f32.[0, 1]},
        // Bottom
        AutofitCase.{grab_pos = f32.[0.5, 1], pivot = f32.[0, 0]}
    ]
    for test_case in test_cases {
        initial_pos :: main_viewport_pos(g) + f32.[500, 350]
        imgui.set_window_pos_window(g, window, initial_pos, .None)
        imgui.set_window_size_window(g, window, f32.[400, 400], .None)
        yield(ctx, 2)
        mouse_set_viewport(ctx, window)
        mouse_teleport_to_pos(ctx, window.pos + window.size * test_case.grab_pos)
        mouse_double_click(ctx, .Left)
        im_check_eq(ctx, window.pos, initial_pos + (f32.[400, 400] - window.size) * test_case.pivot)?
    }
    return .Ok
}

// [SECTION] window_size_with_pos_pivot

/** window_size_with_pos_pivot's variables. */
WindowPosPivotResizeVars :: struct {
    anchor  : imgui.ImVec2    = f32.[800, 500],
    pivot   : imgui.ImVec2,
    cond    : imgui.ImGuiCond = .Always,
    set_pos : bool            = true,
    /** 0: none, 1: square, 2: steps of 7 pixels. */
    constraint : i32,
}

/** A resize handle window_size_with_pos_pivot drags: where on the window, and the axes it drives. */
WindowPosPivotResizeHandle :: struct {
    grab_pos_n : imgui.ImVec2,
    axis_mask : i32,
}

/** Whether a handle can't move with the window's position anchored at pivot. */
pivot_handle_is_pinned :: fn(handle : WindowPosPivotResizeHandle, pivot : imgui.ImVec2) -> bool {
    return ((handle.axis_mask & 1) != 0 && handle.grab_pos_n.x == pivot.x)
        || ((handle.axis_mask & 2) != 0 && handle.grab_pos_n.y == pivot.y)
}

/** Where the mouse grabs a handle on a window. */
pivot_handle_calc_pos :: fn(handle : WindowPosPivotResizeHandle, window : ptr[imgui.ImGuiWindow]) -> imgui.ImVec2 {
    mouse_pos := window.pos + window.size * handle.grab_pos_n
    if handle.axis_mask == 3 {
        mouse_pos += f32.[if handle.grab_pos_n.x == 0 { 2.0 } else { -2.0 }, -2.0]
    }
    return mouse_pos
}

/** The handles: left and right borders, upper and bottom borders, lower-left and lower-right corners. */
WINDOW_POS_PIVOT_RESIZE_HANDLES :: WindowPosPivotResizeHandle.[
    WindowPosPivotResizeHandle.{grab_pos_n = f32.[0.0, 0.5], axis_mask = 1},
    WindowPosPivotResizeHandle.{grab_pos_n = f32.[1.0, 0.5], axis_mask = 1},
    WindowPosPivotResizeHandle.{grab_pos_n = f32.[0.5, 0.0], axis_mask = 2},
    WindowPosPivotResizeHandle.{grab_pos_n = f32.[0.5, 1.0], axis_mask = 2},
    WindowPosPivotResizeHandle.{grab_pos_n = f32.[0.0, 1.0], axis_mask = 3},
    WindowPosPivotResizeHandle.{grab_pos_n = f32.[1.0, 1.0], axis_mask = 3}
]

/**
 * SetNextWindowPos() anchors manual resizing at its pivot, only on frames where its condition is honored (#9037,
 * #5053).
 */
window_size_with_pos_pivot #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_VIEWPORTS_PORTED
            && imgui.IMGUI_NAVIGATION_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_with_pos_pivot",
            gui_func = window_size_with_pos_pivot_gui,
            test_func = window_size_with_pos_pivot_test,
        },
        WindowPosPivotResizeVars.{}
    )
}

/** window_size_with_pos_pivot's size callback: square, or steps of 7 pixels. */
window_size_with_pos_pivot_callback :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    vars :: cast[ptr[mut WindowPosPivotResizeVars]](data.user_data)
    // Square
    if vars.constraint == 1 {
        if data.resize_axis_mask == 2 {
            data.desired_size.x = data.desired_size.y
        }
        else {
            data.desired_size.y = data.desired_size.x
        }
    }
    else // A step that doesn't align with the tested pivots
    {
        data.desired_size.x = imgui.im_floor(data.desired_size.x / 7.0 + 0.5) * 7.0
        data.desired_size.y = imgui.im_floor(data.desired_size.y / 7.0 + 0.5) * 7.0
    }
}

window_size_with_pos_pivot_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowPosPivotResizeVars](ctx)
    if vars.set_pos {
        imgui.set_next_window_pos(g, vars.anchor, vars.cond)
        // Upstream passes the pivot as set_next_window_pos's third argument, which the port's doesn't take yet
        g.next_window_data.pos_pivot_val = vars.pivot
    }
    if vars.constraint != 0 {
        imgui.set_next_window_size_constraints(
            g,
            f32.[0, 0],
            f32.[imgui.FLT_MAX, imgui.FLT_MAX],
            window_size_with_pos_pivot_callback,
            vars
        )
    }
    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_NoMove | imgui.ImGuiWindowFlags_NoScrollbar
    )
    imgui.dummy(g, f32.[40, 40])
    if vars.set_pos && vars.cond == .Always {
        // Check the resize frame itself, before the next Begin() can repair positioning
        im_check_eq_no_ret(
            ctx,
            imgui.get_window_pos(g),
            imgui.im_trunc_vec2(vars.anchor - imgui.get_window_size(g) * vars.pivot)
        )
    }
    imgui.end(g)
    return .Ok
}

/** A pivot window_size_with_pos_pivot tests, and which handles it drags (unconstrained, square) and auto-fits. */
PivotCase :: struct {
    pivot : imgui.ImVec2,
    /** Unconstrained/square. Bits index the six handles: left, right, top, bottom, lower-left, lower-right. */
    drag_mask : i32[2],
    auto_fit_mask : i32,
}

/** A case of window_size_with_pos_pivot's pixel rounding checks. */
RoundingCase :: struct {
    pivot      : imgui.ImVec2,
    handle     : usize,
    constraint : i32,
    fractional : bool,
}

window_size_with_pos_pivot_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowPosPivotResizeVars](ctx)
    g.io.config_windows_resize_from_edges = true
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    vars.anchor = main_viewport_pos(g) + f32.[800, 500]
    handles :: WINDOW_POS_PIVOT_RESIZE_HANDLES
    test_cases :: PivotCase.[
        // Pinned left/top; auto-fit opposite handles
        PivotCase.{pivot = f32.[0.0, 0.0], drag_mask = i32.[0x05, 0x00], auto_fit_mask = 0x2A},
        // Pinned corner activates adjacent border, with square constraint
        PivotCase.{pivot = f32.[1.0, 0.0], drag_mask = i32.[0x00, 0x20], auto_fit_mask = 0x10},
        // Fully pinned lower-left corner
        PivotCase.{pivot = f32.[0.0, 1.0], drag_mask = i32.[0x10, 0x00], auto_fit_mask = 0x00},
        // Pinned right/bottom/corner; top/left auto-fit
        PivotCase.{pivot = f32.[1.0, 1.0], drag_mask = i32.[0x2A, 0x00], auto_fit_mask = 0x05},
        // Every handle, both directions
        PivotCase.{pivot = f32.[0.5, 0.5], drag_mask = i32.[0x3F, 0x00], auto_fit_mask = 0x3F},
        // One pinned axis with constrained resizing of the other
        PivotCase.{pivot = f32.[0.0, 0.5], drag_mask = i32.[0x00, 0x10], auto_fit_mask = 0x00},
        // Every handle with asymmetric pivot and square constraint
        PivotCase.{pivot = f32.[0.25, 0.75], drag_mask = i32.[0x00, 0x3F], auto_fit_mask = 0x00}
    ]
    signs :: f32.[-1, 1]
    for test_case in test_cases {
        for test_data, handle_n in handles {
            for square in 0..<2 {
                for sign in signs {
                    if (test_case.drag_mask[square] & (1 << cast[u32](handle_n))) == 0 {
                        continue
                    }
                    pivot :: test_case.pivot
                    log_debug(
                        ctx,
                        "## Pivot (%{.2},%{.2}), handle (%{.1},%{.1}), square %, direction %",
                        pivot.x,
                        pivot.y,
                        test_data.grab_pos_n.x,
                        test_data.grab_pos_n.y,
                        square,
                        sign
                    )
                    vars.pivot = pivot
                    vars.constraint = cast[i32](square)
                    initial_size :: f32.[240, if square != 0 { 240.0 } else { 200.0 }]
                    imgui.set_window_size_window(g, window, initial_size, .None)
                    yield(ctx, 2)
                    pinned :: pivot_handle_is_pinned(test_data, pivot)
                    mouse_pos :: pivot_handle_calc_pos(test_data, window)
                    delta := f32.[0, 0]
                    expected_size := initial_size
                    for axis in 0..<2 {
                        if (test_data.axis_mask & (1 << cast[u32](axis))) != 0 {
                            delta[axis] = 40.0 * sign * (test_data.grab_pos_n[axis] - pivot[axis])
                            if !pinned {
                                expected_size[axis] += 40.0 * sign
                            }
                            else {
                                // Attempt to drag a pinned handle, too
                                delta[axis] = 40.0 * sign
                            }
                        }
                    }
                    if square != 0 && !pinned {
                        expected_size.x = 240.0 + 40.0 * sign
                        expected_size.y = 240.0 + 40.0 * sign
                    }
                    mouse_set_viewport(ctx, window)
                    mouse_move_to_pos(ctx, mouse_pos)
                    mouse_down(ctx, .Left)
                    if pinned && imgui.get_active_id(g) != 0 {
                        // A disabled corner grip may be covered by its enabled adjacent border
                        im_check_eq(ctx, test_data.axis_mask, 3)?
                        axis : usize = if test_data.grab_pos_n.x == pivot.x { 1 } else { 0 }
                        im_check_ne(ctx, test_data.grab_pos_n[axis], pivot[axis])?
                        border_n :: cast[i32](axis) * 2 + cast[i32](test_data.grab_pos_n[axis])
                        im_check_eq(ctx, imgui.get_active_id(g), imgui.get_window_resize_handle_id(window, border_n))?
                        expected_size[axis] += delta[axis] / (test_data.grab_pos_n[axis] - pivot[axis])
                        if square != 0 && axis == 0 {
                            expected_size.y = expected_size.x
                        }
                        else if square != 0 {
                            expected_size.x = expected_size.y
                        }
                    }
                    else if !pinned {
                        im_check(ctx, imgui.get_active_id(g) != 0)?
                    }
                    mouse_move_to_pos(ctx, mouse_pos + delta)
                    for frame in 0..<4 {
                        im_check_eq(ctx, window.size, expected_size)?
                        // Check every stationary frame to catch feedback loops
                        yield(ctx)
                    }
                    mouse_up(ctx, .Left)
                    im_check_eq(ctx, window.size, expected_size)?
                }
            }
        }
    }

    // Pixel-rounded positioning must not resize a window on click or feed back into stationary dragging
    rounding_cases :: RoundingCase.[
        // Odd size at center pivot: border/corner, X/Y and both sides
        RoundingCase.{pivot = f32.[0.50, 0.50], handle = 1, constraint = 0, fractional = false},
        RoundingCase.{pivot = f32.[0.50, 0.50], handle = 2, constraint = 0, fractional = false},
        RoundingCase.{pivot = f32.[0.50, 0.50], handle = 4, constraint = 0, fractional = false},
        RoundingCase.{pivot = f32.[0.50, 0.50], handle = 5, constraint = 0, fractional = false},
        // 299px regression; near-pinned edges amplify rounding errors
        RoundingCase.{pivot = f32.[0.99, 0.50], handle = 1, constraint = 0, fractional = false},
        RoundingCase.{pivot = f32.[0.99, 0.50], handle = 1, constraint = 0, fractional = true},
        RoundingCase.{pivot = f32.[0.01, 0.50], handle = 0, constraint = 0, fractional = true},
        RoundingCase.{pivot = f32.[0.50, 0.99], handle = 3, constraint = 0, fractional = true},
        RoundingCase.{pivot = f32.[0.50, 0.01], handle = 2, constraint = 0, fractional = true},
        // Fractional anchors and steps on borders and corners
        RoundingCase.{pivot = f32.[0.25, 0.75], handle = 0, constraint = 2, fractional = true},
        RoundingCase.{pivot = f32.[0.25, 0.75], handle = 2, constraint = 2, fractional = true},
        RoundingCase.{pivot = f32.[0.25, 0.75], handle = 4, constraint = 2, fractional = true},
        RoundingCase.{pivot = f32.[0.25, 0.75], handle = 5, constraint = 2, fractional = true},
        // Square constraint moving the other axis
        RoundingCase.{pivot = f32.[0.99, 0.50], handle = 1, constraint = 1, fractional = true},
        RoundingCase.{pivot = f32.[0.50, 0.99], handle = 3, constraint = 1, fractional = true},
        RoundingCase.{pivot = f32.[0.25, 0.75], handle = 4, constraint = 1, fractional = true}
    ]
    for test_case in rounding_cases {
        pivot :: test_case.pivot
        if test_case.handle >= handles.count {
            continue
        }
        test_data :: handles[test_case.handle]
        constraint :: test_case.constraint
        fractional :: test_case.fractional
        if pivot_handle_is_pinned(test_data, pivot) {
            continue
        }
        log_debug(
            ctx,
            "## Pivot (%{.2},%{.2}), handle (%{.1},%{.1}), fractional %, constraint %",
            pivot.x,
            pivot.y,
            test_data.grab_pos_n.x,
            test_data.grab_pos_n.y,
            fractional,
            constraint
        )
        vars.pivot = pivot
        vars.anchor = main_viewport_pos(g) + f32.[800, 500] + (if fractional { f32.[0.25, 0.75] } else { f32.[0, 0] })
        vars.constraint = constraint
        initial_size :: if constraint == 2 {
            f32.[301, 203]
        }
        else if constraint == 1 {
            f32.[299, 299]
        }
        else {
            f32.[299, 199]
        }
        imgui.set_window_size_window(g, window, initial_size, .None)
        yield(ctx, 2)
        mouse_pos :: pivot_handle_calc_pos(test_data, window)
        mouse_set_viewport(ctx, window)
        mouse_teleport_to_pos(ctx, mouse_pos)
        mouse_down(ctx, .Left)
        // No movement: including 299px with pivot 0.99, which previously collapsed to 200px
        im_check_eq(ctx, window.size, initial_size)?
        yield(ctx, 3)
        im_check_eq(ctx, window.size, initial_size)?

        delta :: f32.[
            if (test_data.axis_mask & 1) != 0 {
                if test_data.grab_pos_n.x == 0 {
                    -1.0
                }
                else {
                    1.0
                }
            }
            else {
                0.0
            },
            if (test_data.axis_mask & 2) != 0 {
                if test_data.grab_pos_n.y == 0 {
                    -1.0
                }
                else {
                    1.0
                }
            }
            else {
                0.0
            }
        ]
        for sign in signs {
            mouse_teleport_to_pos(ctx, mouse_pos + delta * sign)
            resized :: window.size
            for frame in 0..<4 {
                yield(ctx)
                // Check individual frames, including with step constraints
                im_check_eq(ctx, window.size, resized)?
            }
            if constraint != 2 {
                for axis in 0..<2 {
                    if (test_data.axis_mask & (1 << cast[u32](axis))) != 0 {
                        im_check_gt(ctx, (resized[axis] - initial_size[axis]) * sign, 0.0)?
                    }
                }
            }
            mouse_teleport_to_pos(ctx, mouse_pos)
            // Returning to the click location must restore the original size exactly
            im_check_eq(ctx, window.size, initial_size)?
        }
        mouse_up(ctx, .Left)
        im_check_eq(ctx, window.size, initial_size)?
    }

    vars.anchor = main_viewport_pos(g) + f32.[800, 500]

    // Ignored conditions and omitting SetNextWindowPos() must not leave a persistent anchor
    vars.constraint = 0
    vars.pivot = f32.[0, 0]
    conditions :: imgui.ImGuiCond.[.Once, .FirstUseEver, .Appearing, .Always]
    for cond in conditions {
        vars.cond = cond
        vars.set_pos = cond != .Always
        imgui.set_window_pos_window(g, window, vars.anchor - f32.[240, 200], .None)
        imgui.set_window_size_window(g, window, f32.[240, 200], .None)
        yield(ctx, 2)
        initial_pos :: window.pos
        mouse_move_to_pos(ctx, initial_pos + f32.[0, 100])
        mouse_drag_with_delta(ctx, f32.[-40, 0])
        im_check_eq(ctx, window.size, f32.[280, 200])?
        im_check_eq(ctx, window.pos, initial_pos - f32.[40, 0])?
    }

    // Double-click auto-fit must preserve the anchor on the click frame, including constraints on the other axis
    vars.set_pos = true
    vars.cond = .Always
    for test_case in test_cases {
        for test_data, handle_n in handles {
            for square in 0..<2 {
                if (test_case.auto_fit_mask & (1 << cast[u32](handle_n))) == 0 {
                    continue
                }
                pivot :: test_case.pivot
                if pivot_handle_is_pinned(test_data, pivot) {
                    continue
                }
                vars.pivot = pivot
                vars.constraint = cast[i32](square)
                imgui.set_window_size_window(g, window, f32.[240, 240], .None)
                yield(ctx, 2)
                mouse_pos :: pivot_handle_calc_pos(test_data, window)
                mouse_teleport_to_pos(ctx, mouse_pos)
                mouse_double_click(ctx, .Left)
                for axis in 0..<2 {
                    if square != 0 || (test_data.axis_mask & (1 << cast[u32](axis))) != 0 {
                        im_check_lt(ctx, window.size[axis], 240.0)?
                    }
                    else {
                        im_check_eq(ctx, window.size[axis], 240.0)?
                    }
                }
                if square != 0 {
                    im_check_eq(ctx, window.size.x, window.size.y)?
                }
            }
        }
    }

    // Starting SetNextWindowPos() or changing its pivot during a drag must immediately stop resizing a pinned handle
    vars.constraint = 0
    grab_positions :: imgui.ImVec2.[f32.[0, 0.5], f32.[0, 1]]
    for grab_pos in grab_positions {
        for set_pos in 0..<2 {
            vars.set_pos = set_pos != 0
            vars.pivot = f32.[0.5, 0.5]
            imgui.set_window_size_window(g, window, f32.[240, 200], .None)
            yield(ctx, 2)
            mouse_pos :: window.pos + window.size * grab_pos + f32.[1, -1]
            mouse_move_to_pos(ctx, mouse_pos)
            mouse_down(ctx, .Left)
            im_check(ctx, imgui.get_active_id(g) != 0)?
            vars.set_pos = true
            vars.pivot.x = 0
            yield(ctx)
            im_check_eq(ctx, window.size, f32.[240, 200])?
            yield(ctx)
            // Normal active-ID lifetime handling clears the skipped handle next frame
            im_check_eq(ctx, imgui.get_active_id(g), 0)?
            mouse_move_to_pos(ctx, mouse_pos - f32.[40, 40])
            im_check_eq(ctx, window.size, f32.[240, 200])?
            mouse_up(ctx, .Left)
        }
    }

    // Keyboard resizing also repositions from the final constrained size
    vars.pivot = f32.[0.5, 1]
    vars.constraint = 1
    imgui.set_window_size_window(g, window, f32.[240, 240], .None)
    yield(ctx, 2)
    g.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard
    set_input_mode(ctx, .Keyboard)
    window_focus(ctx, "Test Window")
    windowing_chord :: g.config_nav_windowing_key_next
    key_down(ctx, windowing_chord & imgui.ImGuiMod_Mask_)
    for n in 0..<g.windows_focus_order.count {
        if g.nav_windowing_target == window {
            break
        }
        key_press(ctx, windowing_chord & ~imgui.ImGuiMod_Mask_)
    }
    im_check(ctx, g.nav_windowing_target == window)?
    key_down(ctx, imgui.ImGuiMod_Shift)
    key_down(ctx, key(.RightArrow))
    sleep_no_skip(ctx, 0.05, 1.0 / 60.0)
    key_up(ctx, key(.RightArrow))
    im_check_gt(ctx, window.size.x, 240.0)?
    im_check_eq(ctx, window.size.x, window.size.y)?
    key_up(ctx, imgui.ImGuiMod_Shift)
    key_up(ctx, windowing_chord & imgui.ImGuiMod_Mask_)
    return .Ok
}

// [SECTION] window_size_auto_basic

/** Test basic window auto resize. */
window_size_auto_basic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "window", name = "window_size_auto_basic", gui_func = window_size_auto_basic_gui}
    )
}

window_size_auto_basic_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    /*
     * FIXME-TESTS: Ideally we'd like a variant with/without the if (Begin) here
     * FIXME: BeginChild() auto-resizes horizontally, this width is calculated by using data from previous frame. If
     * window was wider on previous frame child would permanently assume new width and that creates a feedback loop
     * keeping new size.
     */
    // Fixes test failing due to side-effects caused by other tests using window with same name
    imgui.set_next_window_size(g, f32.[1, 1], .Appearing)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text(g, if g.io.key_shift { "This is some longer text" } else { "Hello World" })
    _ = imgui.begin_child(g, "Child", f32.[0, 200], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    imgui.end_child(g)
    sz :: imgui.get_window_size(g)
    imgui.end(g)
    if ctx.frame_count >= 0 && ctx.frame_count <= 2 {
        style :: imgui.get_style(g)
        text_size :: imgui.calc_text_size(g, "Hello World")
        im_check_eq(ctx, cast[i32](sz.x), cast[i32](text_size.x + style.window_padding.x * 2.0))?
        im_check_eq(
            ctx,
            cast[i32](sz.y),
            cast[i32](imgui.get_frame_height(g)
                + text_size.y
                + style.item_spacing.y
                + 200.0
                + style.window_padding.y * 2.0)
        )?
    }
    return .Ok
}

// [SECTION] window_size_auto_single_axis

/*
 * Test auto-resizing on a single direction, namely the fact that if the other axis isn't auto-fitting it may need to
 * account for a scrollbar (#9060).
 */
window_size_auto_single_axis #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_auto_single_axis",
            gui_func = window_size_auto_single_axis_gui,
            test_func = window_size_auto_single_axis_test,
        }
    )
}

window_size_auto_single_axis_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    widths :: i32.[1, 5, 2, 3, 9, 6, 3, 1]
    for n in widths {
        // Upstream: Text("%*s|", n+10, ""), n+10 spaces then a bar
        line : u8[32]
        count :: min(cast[usize](n + 10), line.count - 1)
        for i in 0..<count {
            line[i] = 0x20
        }
        line[count] = 0x7C
        imgui.text_unformatted(g, string_of_bytes(line[0..<count + 1]))
    }
    imgui.end(g)
    return .Ok
}

window_size_auto_single_axis_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    // Same as window_resize(ctx, "", f32.[0.0, 0.0]) but more explicit
    item_double_click_id(ctx, imgui.get_window_resize_handle_id(window, 7))
    im_check_eq(ctx, window.scrollbar_x, false)?
    im_check_eq(ctx, window.scrollbar_y, false)?
    size_autofit_both :: window.size
    window_resize(ctx, "", f32.[window.size.x, window.size.y / 2.0])
    im_check_eq(ctx, window.scrollbar_x, false)?
    im_check_eq(ctx, window.scrollbar_y, true)?
    item_double_click_id(ctx, imgui.get_window_resize_handle_id(window, cast[i32](imgui.ImGuiDir.Right)))
    im_check_eq(ctx, window.size.x, size_autofit_both.x + imgui.get_style(ctx.ui_context).scrollbar_size)?
    im_check_eq(ctx, window.scrollbar_x, false)?
    im_check_eq(ctx, window.scrollbar_y, true)?
    item_double_click_id(ctx, imgui.get_window_resize_handle_id(window, 7))
    im_check_eq(ctx, window.size, size_autofit_both)?
    return .Ok
}

// [SECTION] window_size_auto_with_manual_resize

/** window_size_auto_with_manual_resize's variables. */
AutoManualResizeVars :: struct {
    auto_axis                 : imgui.ImGuiAxis = .X,
    explicit_handles          : bool            = true,
    content_size              : imgui.ImVec2    = f32.[120, 80],
    callback_output_axis_mask : i32,
}

/** Keep resize handles usable on the other axis while one axis auto-fits (#6382). */
window_size_auto_with_manual_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_NAVIGATION_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_auto_with_manual_resize",
            gui_func = window_size_auto_with_manual_resize_gui,
            test_func = window_size_auto_with_manual_resize_test,
        },
        AutoManualResizeVars.{}
    )
}

/** window_size_auto_with_manual_resize's size callback: records the axes driving the resize. */
window_size_auto_with_manual_resize_callback :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    vars :: cast[ptr[mut AutoManualResizeVars]](data.user_data)
    vars.callback_output_axis_mask = data.resize_axis_mask
}

window_size_auto_with_manual_resize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[AutoManualResizeVars](ctx)
    size := f32.[300, 300]
    match imgui.find_window_by_name(g, "Test Window") {
        case Some(window) => size = window.size_full
        case None => {}
    }
    size[axis_index(vars.auto_axis)] = 0.0
    imgui.set_next_window_size(g, size)
    if vars.explicit_handles {
        imgui.set_next_window_allow_resize_flags(g, 0xFF)
    }
    imgui.set_next_window_size_constraints(
        g,
        f32.[0, 0],
        f32.[imgui.FLT_MAX, imgui.FLT_MAX],
        window_size_auto_with_manual_resize_callback,
        vars
    )
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.dummy(g, vars.content_size)
    imgui.end(g)
    return .Ok
}

window_size_auto_with_manual_resize_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[AutoManualResizeVars](ctx)
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    g :: ctx.ui_context
    axes :: imgui.ImGuiAxis.[.X, .Y]
    for auto_axis in axes {
        a :: axis_index(auto_axis)
        b :: axis_index(other_axis(auto_axis))
        vars.auto_axis = auto_axis
        vars.explicit_handles = true
        for handle in 0..<8 {
            log_info(ctx, "Auto axis %, handle %", auto_axis, handle)
            vars.content_size = f32.[120, 80]
            imgui.set_window_pos_window(g, window, f32.[300, 200], .None)
            imgui.set_window_size_window(g, window, f32.[300, 300], .None)
            yield(ctx, 3)
            before_size :: window.size
            before_pos :: window.pos
            handle_axis_mask : i32 = if handle < 2 { 0x01 } else if handle < 4 { 0x02 } else { 0x03 }
            action_axis_mask :: handle_axis_mask & ~(1 << cast[u32](a))
            handle_id :: imgui.get_window_resize_handle_id(window, cast[i32](handle))
            mouse_move_id(ctx, handle_id)
            mouse_down(ctx, .Left)
            mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[30, 40])
            im_check_eq(ctx, window.size[a], before_size[a])?
            im_check_eq(ctx, window.pos[a], before_pos[a])?
            if action_axis_mask != 0 {
                im_check_ne(ctx, window.size[b], before_size[b])?
                im_check_eq(ctx, vars.callback_output_axis_mask, action_axis_mask)?
            }
            else {
                im_check_eq(ctx, window.size, before_size)?
            }
            held_size :: window.size
            // Stationary dragging must not override auto-fit or drift on the other axis
            yield(ctx, 2)
            im_check_eq(ctx, window.size, held_size)?
            vars.content_size[a] += 30.0
            yield(ctx, 2)
            im_check_gt(ctx, window.size[a], held_size[a])?
            im_check_eq(ctx, window.size[b], held_size[b])?
            mouse_up(ctx)

            before_autofit :: window.size
            item_double_click_id(ctx, handle_id)
            im_check_eq(ctx, window.size[a], before_autofit[a])?
            if action_axis_mask != 0 {
                im_check_lt(ctx, window.size[b], before_autofit[b])?
            }
            else {
                im_check_eq(ctx, window.size, before_autofit)?
            }
        }

        /*
         * With border resizing disabled, the default bottom-right grip still permits mouse/nav resizing on the other
         * axis
         */
        vars.explicit_handles = false
        g.io.config_windows_resize_from_edges = false
        yield(ctx, 2)
        im_check(ctx, item_exists_id(ctx, imgui.get_window_resize_handle_id(window, 7)))?
        before_grip :: window.size
        item_drag_with_delta_id(ctx, imgui.get_window_resize_handle_id(window, 7), f32.[30, 40])
        im_check_gt(ctx, window.size[b], before_grip[b])?
        im_check_eq(ctx, window.size[a], before_grip[a])?
        window_focus_id(ctx, window.id)
        key_down(ctx, key(imgui.ImGuiKey_NavGamepadMenu))
        im_check(ctx, g.nav_windowing_target == window)?
        size_before_nav :: window.size
        allowed_key :: if auto_axis == .X { imgui.ImGuiKey.GamepadDpadDown } else { imgui.ImGuiKey.GamepadDpadRight }
        blocked_key :: if auto_axis == .X { imgui.ImGuiKey.GamepadDpadRight } else { imgui.ImGuiKey.GamepadDpadDown }
        key_down(ctx, key(allowed_key))
        sleep_no_skip(ctx, 0.05, 1.0 / 60.0)
        im_check_gt(ctx, window.size[b], size_before_nav[b])?
        im_check_eq(ctx, window.size[a], size_before_nav[a])?
        key_up(ctx, key(allowed_key))
        size_after_nav :: window.size
        key_down(ctx, key(blocked_key))
        sleep_no_skip(ctx, 0.05, 1.0 / 60.0)
        im_check_eq(ctx, window.size, size_after_nav)?
        key_up(ctx, key(blocked_key))
        key_up(ctx, key(imgui.ImGuiKey_NavGamepadMenu))
        g.io.config_windows_resize_from_edges = true
    }
    return .Ok
}

// [SECTION] window_size_auto_uncollapse

/**
 * Test that uncollapsing an auto-resizing window does not go through a frame where the window is smaller than expected.
 */
window_size_auto_uncollapse #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_auto_uncollapse",
            gui_func = window_size_auto_uncollapse_gui,
            test_func = window_size_auto_uncollapse_test,
        }
    )
}

window_size_auto_uncollapse_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // FIXME-TESTS: Ideally we'd like a variant with/without the if (Begin) here
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text(g, "Some text\nOver two lines\nOver three lines")
    imgui.end(g)
    return .Ok
}

window_size_auto_uncollapse_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: imgui.find_window_by_name(ctx.ui_context, "Test Window") or_return im_check(ctx, false)
    ctx.op_flags |= ImGuiTestOpFlags_NoAutoUncollapse
    set_ref(ctx, "Test Window")
    window_collapse(ctx, "", false)
    log_debug(ctx, "Size % %, SizeFull % %", window.size.x, window.size.y, window.size_full.x, window.size_full.y)
    im_check_eq(ctx, window.size, window.size_full)?
    size_full_when_uncollapsed :: window.size_full
    window_collapse(ctx, "", true)
    log_debug(ctx, "Size % %, SizeFull % %", window.size.x, window.size.y, window.size_full.x, window.size_full.y)
    size_collapsed :: window.size
    im_check_gt(ctx, size_full_when_uncollapsed.y, size_collapsed.y)?
    im_check_eq(ctx, size_full_when_uncollapsed, window.size_full)?
    window_collapse(ctx, "", false)
    log_debug(ctx, "Size % %, SizeFull % %", window.size.x, window.size.y, window.size_full.x, window.size_full.y)
    // The window should have restored to full size
    im_check(ctx, window.size.y == size_full_when_uncollapsed.y)?
    yield(ctx)
    im_check_eq(ctx, window.size.y, size_full_when_uncollapsed.y)?
    return .Ok
}

// [SECTION] window_append_child

/** Test appending multiple times to a child window (bug #2282). */
window_append_child #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "window", name = "window_append_child", gui_func = window_append_child_gui}
    )
}

window_append_child_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.text(g, "Line 1")
    imgui.end(g)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.text(g, "Line 2")
    _ = imgui.begin_child(g, "Blah", f32.[0, 50], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    imgui.text(g, "Line 3")
    imgui.end_child(g)
    pos1 :: imgui.get_cursor_screen_pos(g)
    _ = imgui.begin_child(g, "Blah", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    imgui.text(g, "Line 4")
    imgui.end_child(g)
    pos2 :: imgui.get_cursor_screen_pos(g)
    // Append calls to BeginChild() shouldn't affect CursorPos in parent window
    im_check_eq(ctx, pos1, pos2)?
    imgui.text(g, "Line 5")
    pos3 :: imgui.get_cursor_screen_pos(g)
    _ = imgui.begin_child(g, "Blah", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    imgui.text(g, "Line 6")
    imgui.end_child(g)
    pos4 :: imgui.get_cursor_screen_pos(g)
    // Append calls to BeginChild() shouldn't affect CursorPos in parent window
    im_check_eq(ctx, pos3, pos4)?
    imgui.end(g)
    return .Ok
}

// [SECTION] window_append_status

/** Test IsItemXXX calls after an append-Begin() call (#7506). */
window_append_status #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_append_status",
            gui_func = window_append_status_gui,
            test_func = window_append_status_test,
        }
    )
}

window_append_status_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    vars.bool_1 = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
    imgui.text(g, "IsItemHovered = % (first)", vars.bool_1)
    window_rect := imgui.ImRect.{}
    match imgui.get_current_window_read(g) {
        case Some(window) => window_rect = imgui.window_rect(window)
        case None => {}
    }
    imgui.end(g)

    // Make sure we have an item in-between so that old last item isn't used
    imgui.set_next_window_pos(g, f32.[window_rect.max.x, window_rect.min.y])
    _ = imgui.begin(g, "Another window")
    _ = imgui.button(g, "Foobar")
    {
        _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
        vars.bool_2 = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
        imgui.text(g, "IsItemHovered = % (append)", vars.bool_2)
        imgui.end(g)
    }
    imgui.end(g)
    return .Ok
}

window_append_status_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "Test Window"))
    im_check(ctx, vars.bool_1 == true)?
    im_check(ctx, vars.bool_2 == true)?
    return .Ok
}

// [SECTION] window_append_status_child

/** Test IsItemXXX calls after an append-BeginChild() call (#8350). FIXME: Not thoroughly testing everything. */
window_append_status_child #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_append_status_child",
            gui_func = window_append_status_child_gui,
            test_func = window_append_status_child_test,
        }
    )
}

window_append_status_child_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.begin_child(
        g,
        "ChildWindow",
        f32.[200, 100],
        imgui.ImGuiChildFlags_FrameStyle,
        imgui.ImGuiWindowFlags_None
    )
    /*
     * This is undefined behavior, as normally this returns data for the title bar. We want to preserve the possibility
     * to have them on a child.
     */
    vars.bool_array[0] = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
    vars.bool_array[1] = imgui.is_item_visible(g)
    imgui.text(g, "Hello")
    imgui.end_child(g)
    vars.bool_array[2] = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
    vars.bool_array[3] = imgui.is_item_visible(g)
    _ = imgui.button(g, "Button")
    _ = imgui.begin_child(g, "ChildWindow", f32.[200, 100], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    // As above
    vars.bool_array[4] = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
    vars.bool_array[5] = imgui.is_item_visible(g)
    imgui.end_child(g)
    vars.bool_array[6] = imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
    vars.bool_array[7] = imgui.is_item_visible(g)

    for n in 0..<4 {
        imgui.text(g, "hovered: % visible: %", vars.bool_array[n * 2], vars.bool_array[n * 2 + 1])
    }

    imgui.end(g)
    return .Ok
}

window_append_status_child_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    mouse_move(ctx, "Test Window/Button")
    im_check(ctx, vars.bool_array[0] == false)?
    im_check(ctx, vars.bool_array[1] == false)?
    im_check(ctx, vars.bool_array[2] == false)?
    im_check(ctx, vars.bool_array[3] == true)?
    im_check(ctx, vars.bool_array[4] == false)?
    im_check(ctx, vars.bool_array[5] == false)?
    im_check(ctx, vars.bool_array[6] == false)?
    im_check(ctx, vars.bool_array[7] == true)?

    mouse_move_id(ctx, window_info(ctx, "Test Window/ChildWindow").id)
    im_check(ctx, vars.bool_array[0] == false)?
    im_check(ctx, vars.bool_array[1] == false)?
    im_check(ctx, vars.bool_array[2] == true)?
    im_check(ctx, vars.bool_array[3] == true)?
    im_check(ctx, vars.bool_array[4] == false)?
    im_check(ctx, vars.bool_array[5] == false)?
    im_check(ctx, vars.bool_array[6] == true)?
    im_check(ctx, vars.bool_array[7] == true)?
    return .Ok
}

// [SECTION] window_focus_1

/*
 * Test basic focus behavior. FIXME-TESTS: This in particular when combined with Docking should be tested with and
 * without ConfigDockingTabBarOnSingleWindows.
 */
window_focus_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_focus_1",
            gui_func = window_focus_1_gui,
            test_func = window_focus_1_test,
        }
    )
}

window_focus_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "AAAA", flags = NO_SAVED)
    imgui.end(g)
    _ = imgui.begin(g, "BBBB", flags = NO_SAVED)
    imgui.end(g)
    if (ctx.frame_count >= 20 && ctx.frame_count < 40) || ctx.frame_count >= 50 {
        _ = imgui.begin(g, "CCCC", flags = NO_SAVED)
        imgui.end(g)
        _ = imgui.begin(g, "DDDD", flags = NO_SAVED)
        imgui.end(g)
    }
    return .Ok
}

window_focus_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//BBBB"))?
    yield_until_frame(ctx, 19)
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//BBBB"))?
    yield_until_frame(ctx, 20)
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//DDDD"))?
    yield_until_frame(ctx, 30)
    window_focus(ctx, "//CCCC")
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//CCCC"))?
    yield_until_frame(ctx, 40)
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//CCCC"))?

    // When docked, it should NOT takes 1 extra frame to lose focus (fixed 2019/03/28)
    yield_until_frame(ctx, 41)
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//BBBB"))?

    yield_until_frame(ctx, 49)
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//BBBB"))?
    yield(ctx)
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//DDDD"))?
    return .Ok
}

// [SECTION] window_popup_focus

/** Test popup focus and right-click to close popups up to a given level. It runs over the demo window. */
window_popup_focus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "window", name = "window_popup_focus", test_func = window_popup_focus_test}
    )
}

window_popup_focus_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Popups & Modal windows")
    item_click(ctx, "Popups/Toggle..")

    popup_1 :: g.nav_window or_return im_check(ctx, false)
    set_ref_window(ctx, popup_1)
    item_click(ctx, "Stacked Popup")
    im_check(ctx, popup_1.was_active)?

    popup_2 :: g.nav_window or_return im_check(ctx, false)
    mouse_move(ctx, "Bream", ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoCheckHoveredId)
    // Close with right-click
    mouse_click(ctx, .Right)
    im_check(ctx, popup_1.was_active)?
    im_check(ctx, !popup_2.was_active)?
    im_check(ctx, g.nav_window == popup_1)?
    return .Ok
}

// [SECTION] window_popup_focus2

/*
 * Test an edge case of calling CloseCurrentPopup() after clicking it (#2880). Previously we would mistakenly handle the
 * click on EndFrame() while popup is already marked as closed, doing a double close.
 */
window_popup_focus2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_focus2",
            gui_func = window_popup_focus2_gui,
            test_func = window_popup_focus2_test,
        }
    )
}

window_popup_focus2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Stacked Modal Popups")
    if imgui.button(g, "Open Modal Popup 1") {
        _ = imgui.open_popup(g, "Popup1", imgui.ImGuiPopupFlags_None)
    }
    /*
     * Upstream passes p_open NULL, for no close button; the parameter isn't optional yet. Pass null once it is:
     * until then the modals have a close button, which the test doesn't click.
     */
    open_1 := true
    open_2 := true
    if imgui.begin_popup_modal(g, "Popup1", &open_1, NO_SAVED) {
        if imgui.button(g, "Open Modal Popup 2") {
            _ = imgui.open_popup(g, "Popup2", imgui.ImGuiPopupFlags_None)
        }
        imgui.set_next_window_size(g, f32.[100, 100])
        if imgui.begin_popup_modal(g, "Popup2", &open_2, NO_SAVED) {
            imgui.text(g, "Click anywhere")
            if imgui.is_mouse_clicked(g, .Left, false) {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_focus2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Stacked Modal Popups")
    item_click(ctx, "Open Modal Popup 1")
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//Popup1"))?
    im_check_eq(ctx, g.open_popup_stack.count, 1)?
    set_ref(ctx, "Popup1")
    item_click(ctx, "Open Modal Popup 2")
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//Popup2"))?
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    nav_window :: g.nav_window or_return im_check(ctx, false)
    mouse_set_viewport(ctx, nav_window)
    rect :: imgui.window_rect(nav_window)
    mouse_move_to_pos(ctx, imgui.rect_get_center(&rect))
    mouse_click(ctx, .Left)
    im_check_eq(ctx, g.open_popup_stack.count, 1)?
    im_check_eq(ctx, nav_window_id(g), get_id(ctx, "//Popup1"))?
    return .Ok
}

// [SECTION] window_popup_close_current

/** Test closing current popup. */
window_popup_close_current #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_MENU_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_close_current",
            gui_func = window_popup_close_current_gui,
            test_func = window_popup_close_current_test,
        }
    )
}

window_popup_close_current_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // FIXME: set_next_window_size(g, f32.[0, 0]) breaks with io.ConfigDockingAlwaysTabBar
    _ = imgui.begin(g, "Popups", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "Menu", true) {
            if imgui.begin_menu(g, "Submenu", true) {
                _ = imgui.menu_item(g, "Close1", "", false, true)
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }

    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        _ = imgui.menu_item(g, "Close2", "", false, true)
        if imgui.begin_menu(g, "Submenu2", true) {
            _ = imgui.menu_item(g, "Close3", "", false, true)
            imgui.end_menu(g)
        }
        imgui.end_popup(g)
    }

    imgui.end(g)
    return .Ok
}

window_popup_close_current_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Popups")
    im_check(ctx, g.open_popup_stack.count == 0)?
    menu_click(ctx, "Menu")
    im_check(ctx, g.open_popup_stack.count == 1)?
    menu_click(ctx, "Menu/Submenu")
    im_check(ctx, g.open_popup_stack.count == 2)?
    menu_click(ctx, "Menu/Submenu/Close1")
    im_check(ctx, g.open_popup_stack.count == 0)?

    item_click(ctx, "Open Popup")
    im_check(ctx, g.open_popup_stack.count == 1)?
    item_click(ctx, "//$FOCUSED/Close2")
    im_check(ctx, g.open_popup_stack.count == 0)?

    item_click(ctx, "//Popups/Open Popup")
    menu_click(ctx, "//$FOCUSED/Submenu2/Close3")
    im_check(ctx, g.open_popup_stack.count == 0)?
    return .Ok
}
