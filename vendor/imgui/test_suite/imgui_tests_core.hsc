package imgui_test_suite

import runtime from "base:runtime"
import math from "std:math"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import unicode from "std:unicode"
import imgui_demo from "vendor:imgui/demo"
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
        imgui.set_next_window_size_constraints(g, f32.[475.200012, 0.0], f32.[475.200012, 100.4], null, null)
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
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "window",
            name = "window_popup_focus",
            test_func = window_popup_focus_test,
        }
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
    if imgui.begin_popup_modal(g, "Popup1", null, NO_SAVED) {
        if imgui.button(g, "Open Modal Popup 2") {
            _ = imgui.open_popup(g, "Popup2", imgui.ImGuiPopupFlags_None)
        }
        imgui.set_next_window_size(g, f32.[100, 100])
        if imgui.begin_popup_modal(g, "Popup2", null, NO_SAVED) {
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

/** What the popup tests below all need: popups, and the buttons they're opened with. */
POPUP_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && DRIVER_INPUT_PORTED
    && imgui.IMGUI_POPUPS_PORTED
    && imgui.WIDGETS_MAIN_PORTED

// [SECTION] window_popup_close_above

/** Test closing of popups above a window that was clicked with a right mouse button. */
window_popup_close_above #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_close_above",
            gui_func = window_popup_close_above_gui,
            test_func = window_popup_close_above_test,
        }
    )
}

window_popup_close_above_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open modal", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup_modal(g, "Modal", null, imgui.ImGuiWindowFlags_None) {
        if imgui.button(g, "Open popup1", f32.[0, 0]) {
            _ = imgui.open_popup(g, "Popup1", imgui.ImGuiPopupFlags_None)
        }
        if imgui.begin_popup(g, "Popup1", imgui.ImGuiWindowFlags_None) {
            if imgui.button(g, "Open popup2", f32.[0, 0]) {
                _ = imgui.open_popup(g, "Popup2", imgui.ImGuiPopupFlags_None)
            }
            if imgui.begin_popup(g, "Popup2", imgui.ImGuiWindowFlags_None) {
                if imgui.button(g, "Close", f32.[0, 0]) {
                    imgui.close_current_popup(g)
                }
                imgui.end_popup(g)
            }
            if imgui.button(g, "Close", f32.[0, 0]) {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }
        if imgui.button(g, "Close", f32.[0, 0]) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_close_above_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    item_click(ctx, "//Test Window/Open modal")
    item_click(ctx, "//$FOCUSED/Open popup1")
    popup1 :: g.nav_window or_return im_check(ctx, false)
    item_click(ctx, "//$FOCUSED/Open popup2")
    im_check(ctx, g.nav_window != popup1)?
    im_check_eq(ctx, g.open_popup_stack.count, 3)?
    mouse_set_viewport(ctx, popup1)
    mouse_move_to_pos(ctx, popup1.pos + f32.[5, 5])
    mouse_click(ctx, .Right)
    im_check(ctx, g.nav_window == popup1)?
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    return .Ok
}

// [SECTION] window_popup_close_with_void

/** Test closing of popups by clicking on void (#7654). */
window_popup_close_with_void #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_close_with_void",
            gui_func = window_popup_close_with_void_gui,
            test_func = window_popup_close_with_void_test,
        }
    )
}

window_popup_close_with_void_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open modal", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup_modal(g, "Modal", null, imgui.ImGuiWindowFlags_None) {
        if imgui.button(g, "Open popup", f32.[0, 0]) {
            _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
        }
        if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
            if imgui.button(g, "Close popup", f32.[0, 0]) {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }
        if imgui.button(g, "Close modal", f32.[0, 0]) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_close_with_void_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    item_click(ctx, "Test Window/Open modal")
    item_click(ctx, "//$FOCUSED/Open popup")
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    mouse_move_to_void(ctx)
    mouse_click(ctx, .Left)
    im_check_eq(ctx, g.open_popup_stack.count, 1)?
    item_click(ctx, "//$FOCUSED/Close modal")
    im_check_eq(ctx, g.open_popup_stack.count, 0)?
    return .Ok
}

// [SECTION] window_popup_close_signal

/** Test input and output value of *p_open (#6900). */
window_popup_close_signal #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_close_signal",
            gui_func = window_popup_close_signal_gui,
            test_func = window_popup_close_signal_test,
        }
    )
}

window_popup_close_signal_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open modal", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
        vars.bool_1 = true
    }
    vars.bool_2 = false
    if imgui.begin_popup_modal(g, "Modal", &vars.bool_1, imgui.ImGuiWindowFlags_None) {
        // Visible
        vars.bool_2 = true
        if imgui.button(g, "Close", f32.[0, 0]) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_close_signal_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    // Test p_open as output signal when closing from Window Close button
    item_click(ctx, "//Test Window/Open modal")
    // Open
    im_check_eq(ctx, vars.bool_1, true)?
    // BeginPopupModal() returned true
    im_check_eq(ctx, vars.bool_2, true)?
    window_close(ctx, "//$FOCUSED")
    yield(ctx)
    // Closed
    im_check_eq(ctx, vars.bool_1, false)?
    // BeginPopupModal() returned false
    im_check_eq(ctx, vars.bool_2, false)?
    im_check_eq(ctx, g.open_popup_stack.count, 0)?

    // Test p_open as output signal when closing from API
    item_click(ctx, "//Test Window/Open modal")
    im_check_eq(ctx, vars.bool_1, true)?
    im_check_eq(ctx, vars.bool_2, true)?
    item_click(ctx, "//$FOCUSED/Close")
    yield(ctx)
    im_check_eq(ctx, vars.bool_1, false)?
    im_check_eq(ctx, vars.bool_2, false)?
    im_check_eq(ctx, g.open_popup_stack.count, 0)?

    // Test p_open as input signal
    item_click(ctx, "//Test Window/Open modal")
    im_check_eq(ctx, vars.bool_1, true)?
    im_check_eq(ctx, vars.bool_2, true)?
    yield(ctx, 2)
    im_check_eq(ctx, vars.bool_2, true)?
    vars.bool_1 = false
    yield(ctx)
    im_check_eq(ctx, vars.bool_1, false)?
    im_check_eq(ctx, vars.bool_2, false)?
    return .Ok
}

// [SECTION] window_popup_on_void

/** Test BeginPopupContextVoid(). */
window_popup_on_void #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.WIDGETS_SELECTABLE_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_on_void",
            gui_func = window_popup_on_void_gui,
            test_func = window_popup_on_void_test,
        }
    )
}

window_popup_on_void_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    vars.bool_1 = false
    if imgui.begin_popup_context_void(g, "testpopup", vars.popup_flags) {
        vars.bool_1 = true
        _ = imgui.selectable(g, "Close", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
        imgui.end_popup(g)
    }

    if vars.bool_2 {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
        vars.bool_2 = false
    }
    if imgui.begin_popup_modal(g, "Modal", null, imgui.ImGuiWindowFlags_None) {
        _ = imgui.selectable(g, "Close", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
        imgui.end_popup(g)
    }
    return .Ok
}

window_popup_on_void_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    g :: ctx.ui_context

    // Clear focus
    vars.popup_flags = imgui.ImGuiPopupFlags_MouseButtonRight
    mouse_click_on_void(ctx, .Left)
    im_check(ctx, g.nav_window == null)?

    // Open popup with right-click
    mouse_click_on_void(ctx, .Right)
    im_check(ctx, vars.bool_1 == true)?
    im_check(ctx, g.nav_window != null)?
    // Verify this doesn't make the Debug window appear
    debug_window :: imgui.find_window_by_name(g, "Debug##Default") or_return im_check(ctx, false)
    im_check(ctx, debug_window.was_active == false)?

    // Close popup, verify NULL NavWindow was restored (#2517)
    mouse_click_on_void(ctx, .Left)
    im_check(ctx, vars.bool_1 == false)?
    im_check(ctx, g.nav_window == null)?

    // Try with inverse buttons
    vars.popup_flags = imgui.ImGuiPopupFlags_MouseButtonLeft
    mouse_click_on_void(ctx, .Left)
    im_check(ctx, vars.bool_1 == true)?
    mouse_click_on_void(ctx, .Right)
    im_check(ctx, vars.bool_1 == false)?
    im_check(ctx, g.nav_window == null)?

    /*
     * Try with a blocking modal
     * Open modal
     */
    vars.bool_2 = true
    yield(ctx, 2)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "//Modal"))?
    mouse_click_on_void(ctx, .Left)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "//Modal"))?
    item_click(ctx, "//Modal/Close")
    return .Ok
}

// [SECTION] window_popup_open_after

/** Test opening a popup after BeginPopup(), while window is out of focus. (#4308) */
window_popup_open_after #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_open_after",
            gui_func = window_popup_open_after_gui,
            test_func = window_popup_open_after_test,
        }
    )
}

window_popup_open_after_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window", null, NO_SAVED)
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        imgui.text(g, "...")
        imgui.end_popup(g)
    }
    _ = imgui.button(g, "Open", f32.[0, 0])
    _ = imgui.open_popup_on_item_click(g, "Popup", imgui.ImGuiPopupFlags_MouseButtonRight)
    imgui.end(g)
    return .Ok
}

window_popup_open_after_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Window")
    // Ensure no window is focused.
    mouse_click_on_void(ctx)
    // Open popup without focusing window.
    item_click(ctx, "Open", .Right, ImGuiTestOpFlags_NoFocusWindow)
    im_check(ctx, g.open_popup_stack.count == 1)?
    if g.open_popup_stack.count < 1 {
        return im_check(ctx, false)
    }
    popup_window :: g.open_popup_stack[0].window or_return im_check(ctx, false)
    im_check_eq(ctx, popup_window.id, popup_get_window_id(ctx, "Popup"))?
    return .Ok
}

// [SECTION] window_popup_reopen

/** Test reopening an open popup (#1497, #1533). */
window_popup_reopen #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_reopen",
            gui_func = window_popup_reopen_gui,
            test_func = window_popup_reopen_test,
        }
    )
}

window_popup_reopen_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if vars.bool_1 {
        _ = imgui.open_popup(g, "TestPopup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "TestPopup", imgui.ImGuiWindowFlags_None) {
        // Upstream's vars.Pos, which the generic variables here don't have: vec2 stands in
        vars.vec2 = imgui.get_window_pos(g)
        imgui.text(g, "HELLO\nWORLD")
        imgui.end_popup(g)
    }
    return .Ok
}

window_popup_reopen_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    viewport :: imgui.main_viewport_p(g)

    pos1 :: viewport.work_pos + f32.[40, 40]
    mouse_teleport_to_pos(ctx, pos1)
    im_check(ctx, imgui.is_popup_open(g, "TestPopup", imgui.ImGuiPopupFlags_None) == false)?
    // Open
    vars.bool_1 = true
    yield(ctx)
    vars.bool_1 = false
    im_check(ctx, imgui.is_popup_open(g, "TestPopup", imgui.ImGuiPopupFlags_None) == true)?
    im_check(ctx, imgui.rect_contains(imgui.ImRect.{min = pos1, max = pos1 + f32.[30, 30]}, vars.vec2))?

    pos2 :: viewport.work_pos + f32.[100, 100]
    mouse_teleport_to_pos(ctx, pos2)
    // Still open
    im_check(ctx, imgui.is_popup_open(g, "TestPopup", imgui.ImGuiPopupFlags_None) == true)?
    im_check(ctx, imgui.rect_contains(imgui.ImRect.{min = pos1, max = pos1 + f32.[30, 30]}, vars.vec2))?
    // Reopen
    vars.bool_1 = true
    yield(ctx)
    vars.bool_1 = false
    im_check(ctx, imgui.is_popup_open(g, "TestPopup", imgui.ImGuiPopupFlags_None) == true)?
    im_check(ctx, imgui.rect_contains(imgui.ImRect.{min = pos2, max = pos2 + f32.[30, 30]}, vars.vec2))?
    return .Ok
}

// [SECTION] window_popup_menu

/** window_popup_menu's variables. */
WindowPopupMenuTestVars :: struct {
    use_modal : bool,
    first_open : bool,
    second_open : bool,
}

/** Test menus in a popup window (PR #3496). */
window_popup_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        POPUP_TESTS_PORTED && imgui.WIDGETS_MENU_PORTED && imgui.WIDGETS_LAYOUT_PORTED && imgui.WIDGETS_TEXT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_menu",
            gui_func = window_popup_menu_gui,
            test_func = window_popup_menu_test,
        },
        WindowPopupMenuTestVars.{}
    )
}

window_popup_menu_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowPopupMenuTestVars](ctx)
    vars.first_open = false
    vars.second_open = false
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open Menu Popup", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Menu Popup", imgui.ImGuiPopupFlags_None)
    }

    popup_open :: if vars.use_modal {
        imgui.begin_popup_modal(g, "Menu Popup", null, imgui.ImGuiWindowFlags_MenuBar)
    }
    else {
        imgui.begin_popup(g, "Menu Popup", imgui.ImGuiWindowFlags_MenuBar)
    }
    if popup_open {
        if imgui.begin_menu_bar(g) {
            if imgui.begin_menu(g, "First", true) {
                vars.first_open = true
                _ = imgui.menu_item(g, "Lorem", "", false, true)
                imgui.end_menu(g)
            }
            if imgui.begin_menu(g, "Second", true) {
                vars.second_open = true
                _ = imgui.menu_item(g, "Ipsum", "", false, true)
                imgui.end_menu(g)
            }
            imgui.end_menu_bar(g)
        }
        if imgui.is_key_pressed(g, .Escape, true) {
            imgui.close_current_popup(g)
        }
        imgui.dummy(g, f32.[100, 50])
        imgui.end_popup(g)
    }

    _ = imgui.checkbox(g, "Is Modal", &vars.use_modal)
    imgui.text(g, "% %", count_of(vars.first_open), count_of(vars.second_open))
    imgui.end(g)
    return .Ok
}

window_popup_menu_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[WindowPopupMenuTestVars](ctx)
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    g :: ctx.ui_context
    for variant in 0..<2 {
        vars.use_modal = variant == 1
        log_debug(ctx, "Testing with %", if vars.use_modal { "modal" } else { "popup" })
        item_click(ctx, "//Test Window/Open Menu Popup")
        found :: if vars.use_modal {
            get_window_by_ref(ctx, "//Menu Popup")
        }
        else {
            get_window_by_ref_id(ctx, popup_get_window_id(ctx, "//Test Window/Menu Popup"))
        }
        popup :: found or_return im_check(ctx, false)
        set_ref(ctx, imgui.window_name(popup))
        // Nothing is open.
        im_check_eq(ctx, vars.first_open, false)?
        im_check_eq(ctx, vars.second_open, false)?

        /*
         * Test menu opening by hovering a menu item while a menu is already open.
         * Click and open first menu.
         */
        item_click(ctx, "##MenuBar/First")
        im_check_eq(ctx, vars.first_open, true)?
        im_check_eq(ctx, vars.second_open, false)?
        // Hover and open second menu.
        mouse_move(ctx, "##MenuBar/Second", ImGuiTestOpFlags_NoFocusWindow)
        im_check_eq(ctx, vars.first_open, false)?
        im_check_eq(ctx, vars.second_open, true)?
        // Hover and open first menu again.
        mouse_move(ctx, "##MenuBar/First", ImGuiTestOpFlags_NoFocusWindow)
        im_check_eq(ctx, vars.first_open, true)?
        im_check_eq(ctx, vars.second_open, false)?

        /*
         * Test closing a menu by clicking menu item that opens this menu (#3496).
         * Click it again to close.
         */
        item_click(ctx, "##MenuBar/First", .Left, ImGuiTestOpFlags_NoFocusWindow)
        im_check_eq(ctx, vars.first_open, false)?
        im_check_eq(ctx, vars.second_open, false)?

        /*
         * Test closing open menu by clicking popup window body.
         * Click and open first menu.
         */
        item_click(ctx, "##MenuBar/First")
        mouse_set_viewport(ctx, popup)
        // Clicking window outside of menu closes it.
        popup_rect :: imgui.window_rect(popup)
        mouse_move_to_pos(ctx, imgui.rect_get_br(&popup_rect) - f32.[20.0, 20.0])
        mouse_click(ctx)
        // FIXME: Closing menu by clicking on popup window.
        im_check_eq(ctx, vars.first_open, false)?
        im_check(ctx, g.open_popup_stack.count == 1)?
        im_check_eq(ctx, vars.second_open, false)?
        im_check_eq(ctx, popup.active, true)?

        if vars.use_modal {
            window_rect :: imgui.window_rect(window)
            window_move_id(ctx, popup.id, imgui.rect_get_tr(&window_rect))
        }

        /*
         * Test closing a menu by clicking popup's parent window body.
         * Click and open first menu.
         */
        item_click(ctx, "##MenuBar/First")
        mouse_set_viewport(ctx, window)
        // Clicking parent window of menu popup closes it.
        window_rect :: imgui.window_rect(window)
        mouse_move_to_pos(ctx, imgui.rect_get_bl(&window_rect) + f32.[20.0, -20.0])
        mouse_click(ctx)
        // FIXME: Closing menu by clicking on a window under the modal
        if vars.use_modal {
            // Fixed by #7654
            im_check_eq(ctx, g.open_popup_stack.count, 1)?
        }
        im_check_eq(ctx, vars.first_open, false)?
        im_check_eq(ctx, vars.second_open, false)?
        im_check_eq(ctx, popup.active, vars.use_modal)?
        if !popup.active {
            // Reopen popup if it was closed.
            item_click(ctx, "//Test Window/Open Menu Popup")
        }

        /*
         * Test closing a menu by clicking on empty space.
         * Click and reopen first menu.
         */
        item_click(ctx, "##MenuBar/First")
        // Clicking outside of menu closes it.
        mouse_click_on_void(ctx)
        // FIXME: Currently does not work with modals.
        if !vars.use_modal {
            im_check_eq(ctx, vars.first_open, false)?
            im_check_eq(ctx, vars.second_open, false)?
        }
        im_check_eq(ctx, popup.active, vars.use_modal)?
    }
    return .Ok
}

// [SECTION] window_popup_want_capture

/** Test behavior of io.WantCaptureMouse and io.WantCaptureMouseUnlessPopupClose with popups. (#4480) */
window_popup_want_capture #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_want_capture",
            gui_func = window_popup_want_capture_gui,
            test_func = window_popup_want_capture_test,
        }
    )
}

window_popup_want_capture_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open Popup", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.button(g, "Open Modal", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
    }

    imgui.set_next_window_pos(g, imgui.get_window_pos(g) + f32.[imgui.get_window_width(g), 0.0])
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        imgui.text_unformatted(g, "...")
        imgui.end_popup(g)
    }

    imgui.set_next_window_pos(g, imgui.get_window_pos(g) + f32.[imgui.get_window_width(g), 0.0])
    if imgui.begin_popup_modal(g, "Modal", null, imgui.ImGuiWindowFlags_None) {
        imgui.text_unformatted(g, "...")
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_want_capture_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    io :: &g.io
    set_ref(ctx, "Test Window")
    item_click(ctx, "Open Popup")
    popup :: g.nav_window or_return im_check(ctx, false)
    mouse_set_viewport(ctx, popup)
    mouse_move_to_pos(ctx, popup.pos + f32.[10, 10])
    im_check(ctx, io.want_capture_mouse == true)?
    im_check(ctx, io.want_capture_mouse_unless_popup_close == true)?
    mouse_move_to_void(ctx)
    im_check(ctx, io.want_capture_mouse == true)?
    im_check(ctx, io.want_capture_mouse_unless_popup_close == false)?
    popup_close_all(ctx)

    item_click(ctx, "Open Modal")
    modal :: g.nav_window or_return im_check(ctx, false)
    mouse_set_viewport(ctx, modal)
    mouse_move_to_pos(ctx, modal.pos + f32.[10, 10])
    im_check(ctx, io.want_capture_mouse == true)?
    im_check(ctx, io.want_capture_mouse_unless_popup_close == true)?
    mouse_move_to_void(ctx)
    im_check(ctx, g.hovered_window == null)?
    im_check(ctx, io.want_capture_mouse == true)?
    im_check(ctx, io.want_capture_mouse_unless_popup_close == true)?

    // Move to button behind, verify it is inhibited
    mouse_move(ctx, "//Test Window/Open Modal", ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoCheckHoveredId)
    im_check(ctx, g.hovered_window == null)?
    im_check(ctx, io.want_capture_mouse == true)?
    im_check(ctx, io.want_capture_mouse_unless_popup_close == true)?

    popup_close_all(ctx)
    return .Ok
}

// [SECTION] window_popup_nested_interruptions

/** window_popup_nested_interruptions' variables. */
WindowPopupNestedInterruptionsVars :: struct {
    is_modal_popup  : bool[2],
    open_popup      : bool[2],
    variant         : i32,
    show_interrupts : bool,
}

/*
 * Test popups not being interrupted by various appearing elements. (#4317) Its docking checks (upstream's
 * IMGUI_HAS_DOCK) run once docking is ported.
 */
window_popup_nested_interruptions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        POPUP_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
            && imgui.WIDGETS_COMBO_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_nested_interruptions",
            gui_func = window_popup_nested_interruptions_gui,
            test_func = window_popup_nested_interruptions_test,
        },
        WindowPopupNestedInterruptionsVars.{}
    )
}

window_popup_nested_interruptions_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowPopupNestedInterruptionsVars](ctx)

    if is_gui_func_only(ctx) {
        vars.show_interrupts = g.io.key_ctrl
    }

    if vars.show_interrupts {
        if vars.variant == 1 {
            // Remain open when main menu bar is appearing.
            _ = imgui.begin_main_menu_bar(g)
            imgui.end_main_menu_bar(g)
        }
        else if vars.variant == 2 {
            // Modal remains open when unrelated window is appearing, popup closes.
            _ = imgui.begin(g, "FocusOnAppearing", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
            imgui.text_unformatted(g, "...")
            imgui.end(g)
        }
        else if vars.variant == 3 {
            // Remain open when unrelated no-focus window is appearing.
            _ = imgui.begin(
                g,
                "NoFocusOnAppearing",
                null,
                NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_NoFocusOnAppearing
            )
            imgui.text_unformatted(g, "...")
            imgui.end(g)
        }
        else if vars.variant == 4 {
            // Remain open when tooltip is appearing.
            imgui.set_tooltip(g, "...")
        }
    }

    _ = imgui.begin(g, "Interrupts", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    if is_gui_func_only(ctx) {
        interrupt_kind := string.[
            "0. Nested Windows from Popup/Modal",
            "1. MainMenuBar",
            "2. Window without _NoFocusOnAppearing",
            "3. Window with _NoFocusOnAppearing",
            "4. Tooltip"
        ]
        _ = imgui.checkbox(g, "Popup1 is modal", &vars.is_modal_popup[0])
        _ = imgui.checkbox(g, "Popup2 is modal", &vars.is_modal_popup[1])
        _ = imgui.combo_str_array(
            g,
            "Interrupt Kind",
            &vars.variant,
            interrupt_kind[0..<interrupt_kind.count],
            cast[i32](interrupt_kind.count)
        )
        _ = imgui.checkbox(g, "Show interrupts (Hold CTRL)", &vars.show_interrupts)
    }

    spacing :: imgui.im_floor(imgui.get_font_size(g) * 2.0)
    pos := imgui.get_window_pos(g) + f32.[spacing, imgui.get_window_size(g).y + spacing]
    imgui.set_next_window_pos(g, pos, .Appearing)

    is_open := if vars.is_modal_popup[0] {
        imgui.begin_popup_modal(g, "Popup1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    }
    else {
        imgui.begin_popup(g, "Popup1", NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    }
    if is_open {
        imgui.text(g, "This is Popup1%", if vars.is_modal_popup[0] { " (modal)" } else { "" })

        if imgui.button(g, "Close", f32.[0, 0]) || imgui.is_key_pressed(g, .Escape, true) {
            imgui.close_current_popup(g)
        }

        if imgui.button(g, "Open Popup2", f32.[0, 0]) || vars.open_popup[1] {
            vars.open_popup[1] = false
            _ = imgui.open_popup(g, "Popup2", imgui.ImGuiPopupFlags_None)
        }

        if vars.variant == 0 {
            // Newly appearing windows should appear above this window.
            pos += f32.[spacing, spacing]
            imgui.set_next_window_pos(g, pos, .Appearing)
            imgui.set_next_window_size(g, f32.[100, 200], .Appearing)
            _ = imgui.begin(g, "Window0", null, imgui.ImGuiWindowFlags_None)
            imgui.text_unformatted(g, "Another window.")
            imgui.end(g)

            // Remain open when one or more windows are created from within a popup. Windows also are movable.
            if vars.show_interrupts {
                pos += f32.[spacing, spacing]
                imgui.set_next_window_pos(g, pos, .Appearing)
                imgui.set_next_window_size(g, f32.[100, 200], .Appearing)
                _ = imgui.begin(g, "Window1", null, NO_SAVED)
                _ = imgui.begin_child(g, "C", f32.[100, 10], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)

                // A window nested inside of a child window.
                pos += f32.[spacing, spacing]
                imgui.set_next_window_pos(g, pos, .Appearing)
                imgui.set_next_window_size(g, f32.[100, 200], .Appearing)
                _ = imgui.begin(g, "Window2", null, NO_SAVED)
                imgui.end(g)

                imgui.end_child(g)
                imgui.end(g)
            }
        }

        // A second popup layer. Another popup is opened, one
        pos += f32.[spacing, spacing]
        imgui.set_next_window_pos(g, pos, .Appearing)

        flags_2 :: NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize | imgui.ImGuiWindowFlags_MenuBar
        is_open = if vars.is_modal_popup[1] {
            imgui.begin_popup_modal(g, "Popup2", null, flags_2)
        }
        else {
            imgui.begin_popup(g, "Popup2", flags_2)
        }
        if is_open {
            if imgui.begin_menu_bar(g) {
                if imgui.begin_menu(g, "File", true) {
                    _ = imgui.menu_item(g, "...", "", false, true)
                    imgui.end_menu(g)
                }
                imgui.end_menu_bar(g)
            }
            imgui.text(g, "This is Popup2%", if vars.is_modal_popup[1] { " (modal)" } else { "" })
            if imgui.button(g, "Close Popup2", f32.[0, 0]) || imgui.is_key_pressed(g, .Escape, true) {
                imgui.close_current_popup(g)
            }

            pos += f32.[spacing, spacing]
            imgui.set_next_window_pos(g, pos, .Appearing)
            imgui.set_next_window_size(g, f32.[100, 200], .Appearing)
            _ = imgui.begin(g, "Window3", null, NO_SAVED)
            _ = imgui.button(g, "Button", f32.[0, 0])
            imgui.end(g)

            imgui.end_popup(g)
        }

        imgui.end_popup(g)
    }

    if imgui.button(g, "Open Popup1", f32.[0, 0]) || vars.open_popup[0] {
        vars.open_popup[0] = false
        _ = imgui.open_popup(g, "Popup1", imgui.ImGuiPopupFlags_None)
    }

    imgui.end(g)
    return .Ok
}

/** window_popup_nested_interruptions' FindWindowDisplayIndex: a window's place in the display order, -1 if none. */
nested_interruptions_display_index :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> i32 {
    window :: get_window_by_ref(ctx, ref) or_return -1
    return imgui.find_window_display_index(ctx.ui_context, window)
}

/** window_popup_nested_interruptions' OpenPopup: open popup n from the GUI function. */
nested_interruptions_open_popup :: fn(ctx : ptr[mut ImGuiTestContext], n : usize) {
    vars :: get_vars[WindowPopupNestedInterruptionsVars](ctx)
    if n < vars.open_popup.count {
        vars.open_popup[n] = true
    }
    yield(ctx, 2)
}

/** window_popup_nested_interruptions' SetShowInterrupts. */
nested_interruptions_set_show_interrupts :: fn(ctx : ptr[mut ImGuiTestContext], visible : bool) {
    get_vars[WindowPopupNestedInterruptionsVars](ctx).show_interrupts = visible
    yield(ctx, 2)
}

window_popup_nested_interruptions_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowPopupNestedInterruptionsVars](ctx)
    window_move_dest :: main_viewport_pos(g) + f32.[300.0, 300.0]

    for popup_kind in 0..<4 {
        vars.is_modal_popup[0] = (popup_kind & 1) != 0
        vars.is_modal_popup[1] = (popup_kind & 2) != 0
        vars.variant = 0

        /*
         * .
         * └── Popup1                                                   // Remains open on interaction with nested
         * window
         *     ├── Window0                                              // Newly appearing windows must appear above this window
         *     └── Window1                                              // Appears, is freely interactable with
         *         └── C                                                // Child window
         *             └── Window2                                      // Appears, is freely interactable with
         */
        nested_interruptions_open_popup(ctx, 0)
        popup1_found :: if vars.is_modal_popup[0] {
            get_window_by_ref(ctx, "Popup1")
        }
        else {
            get_window_by_ref_id(ctx, popup_get_window_id(ctx, "Interrupts/Popup1"))
        }
        popup1 :: popup1_found or_return im_check(ctx, false)
        window0 :: get_window_by_ref(ctx, "Window0") or_return im_check(ctx, false)
        im_check(ctx, g.nav_window == window0)?
        im_check_eq(ctx, popup1.active, true)?
        // "Window1" and "Window2" appear
        nested_interruptions_set_show_interrupts(ctx, true)
        window1 :: get_window_by_ref(ctx, "Window1") or_return im_check(ctx, false)
        window2 :: get_window_by_ref(ctx, "Window2") or_return im_check(ctx, false)
        im_check_lt(
            ctx,
            imgui.find_window_display_index(g, popup1),
            nested_interruptions_display_index(ctx, "Window0")
        )?
        im_check_lt(
            ctx,
            nested_interruptions_display_index(ctx, "Window0"),
            nested_interruptions_display_index(ctx, "Window1")
        )?
        im_check_lt(
            ctx,
            nested_interruptions_display_index(ctx, "Window1"),
            nested_interruptions_display_index(ctx, "Window2")
        )?
        im_check_ne(ctx, window1.pos, window_move_dest)?
        im_check_ne(ctx, window2.pos, window_move_dest)?
        // Avoid forceful FocusWindow()
        window_move(ctx, "Window1", window_move_dest, f32.[0.0, 0.0], ImGuiTestOpFlags_NoFocusWindow)
        window_move(ctx, "Window2", window_move_dest, f32.[0.0, 0.0], ImGuiTestOpFlags_NoFocusWindow)
        // Window can move
        im_check_eq(ctx, window1.pos, window_move_dest)?
        im_check_eq(ctx, window2.pos, window_move_dest)?
        // Popup/modal remains active
        im_check_eq(ctx, popup1.active, true)?
        // Upstream's IMGUI_HAS_DOCK: until docking is ported
        if imgui.IMGUI_DOCKING_PORTED {
            no_error :: ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoError
            dock_into(ctx, "Window0", "Interrupts", .None, false, no_error)
            // Failure to dock into window that does not belong to begin stack of current popup
            im_check(ctx, window_is_undocked_or_standalone(window0))?
            dock_into(ctx, "Window0", "Hello, world!", .None, false, no_error)
            im_check(ctx, window_is_undocked_or_standalone(window0))?
            dock_clear(ctx, "Interrupts", "Window0", "Window1", "Window2")
        }
        nested_interruptions_set_show_interrupts(ctx, false)
        popup_close_all(ctx)

        /*
         * .
         * └── Popup1                                 // Remains open on interaction with nested window
         *     ├── Window0                            // Newly appearing windows must appear above this window
         *     ├── Window1                            // Appears
         *     │   └── C                              // Child window
         *     │       └── Window2                    // Appears
         *     └── Popup2                             // Blocks interactions with appearing windows when its a modal, or closes when its a popup
         *         └── Window3                        // Can not dock into any other window
         */
        nested_interruptions_open_popup(ctx, 0)
        im_check(ctx, g.nav_window == window0)?
        im_check_eq(ctx, popup1.active, true)?
        nested_interruptions_open_popup(ctx, 1)
        window3 :: get_window_by_ref(ctx, "Window3") or_return im_check(ctx, false)
        popup2_found :: if vars.is_modal_popup[1] {
            get_window_by_ref(ctx, "Popup2")
        }
        else {
            get_window_by_ref_id(ctx, popup_get_window_id_id(ctx, get_id_seed(ctx, "Popup2", popup1.id)))
        }
        popup2 :: popup2_found or_return im_check(ctx, false)
        im_check(ctx, g.nav_window == window3)?
        im_check_eq(ctx, popup2.active, true)?
        // FIXME: MenuClick() does not work well with menus inside of a popup.
        {
            storage : u8[128]
            menu_ref := text_buffer.make(storage)
            text_buffer.append_format(&menu_ref, "//%/##MenuBar/File", imgui.window_name(popup2))
            item_click(ctx, text_buffer.as_string(&menu_ref))
        }
        // Upstream's IMGUI_HAS_DOCK: until docking is ported
        if imgui.IMGUI_DOCKING_PORTED {
            no_error :: ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoError
            dock_into(ctx, "Window3", "Interrupts", .None, false, no_error)
            // Can not dock into windows that belong to same begin stack, but are below parent popup
            im_check(ctx, window_is_undocked_or_standalone(window3))?
            dock_into(ctx, "Window3", "Hello, world!", .None, false, no_error)
            // Can not dock into windows whose begin stack does not intersect with begin stack of payload window
            im_check(ctx, window_is_undocked_or_standalone(window3))?
            // Ensure DockInto() does not try to hide (and kill) a popup
            popup2_rect :: imgui.window_rect(popup2)
            window0.pos = imgui.rect_get_tr(&popup2_rect) + f32.[20, 0]
            dock_into(ctx, "Window3", "Window0", .None, false, no_error)
            // Can not dock into windows that belong to same begin stack, but are below parent popup
            im_check(ctx, window_is_undocked_or_standalone(window3))?
            dock_clear(ctx, "Interrupts", "Window0", "Window3")
        }
        // "Window1" and "Window2" appear
        nested_interruptions_set_show_interrupts(ctx, true)
        im_check_lt(
            ctx,
            imgui.find_window_display_index(g, popup1),
            nested_interruptions_display_index(ctx, "Window0")
        )?
        im_check_lt(
            ctx,
            nested_interruptions_display_index(ctx, "Window0"),
            nested_interruptions_display_index(ctx, "Window1")
        )?
        im_check_lt(
            ctx,
            nested_interruptions_display_index(ctx, "Window1"),
            nested_interruptions_display_index(ctx, "Window2")
        )?
        if vars.is_modal_popup[1] {
            // Appearing windows go below a modal
            im_check_lt(
                ctx,
                nested_interruptions_display_index(ctx, "Window2"),
                imgui.find_window_display_index(g, popup2)
            )?
            // Popup's window remains active as long as popup is active
            im_check_eq(ctx, window3.active, true)?
        }
        else {
            // but above a popup (which gets deactivated)
            im_check_gt(
                ctx,
                nested_interruptions_display_index(ctx, "Window2"),
                imgui.find_window_display_index(g, popup2)
            )?
            // Popup's window gets deactivated together with a popup
            im_check_eq(ctx, window3.active, false)?
        }
        window_move(ctx, "Window1", window_move_dest, f32.[0.0, 0.0], ImGuiTestOpFlags_NoFocusWindow)
        window_move(ctx, "Window2", window_move_dest, f32.[0.0, 0.0], ImGuiTestOpFlags_NoFocusWindow)
        if vars.is_modal_popup[1] {
            // Window interactions blocked by modal
            im_check_ne(ctx, window1.pos, window_move_dest)?
            im_check_ne(ctx, window2.pos, window_move_dest)?
            // Modal remains active
            im_check_eq(ctx, popup2.active, true)?
        }
        else {
            // Windows can move
            im_check_eq(ctx, window1.pos, window_move_dest)?
            im_check_eq(ctx, window2.pos, window_move_dest)?
            // Popup is closed
            im_check_eq(ctx, popup2.active, false)?
        }
        // Popup/modal remains active
        im_check_eq(ctx, popup1.active, true)?
        // Upstream's IMGUI_HAS_DOCK: until docking is ported
        if imgui.IMGUI_DOCKING_PORTED {
            nested_interruptions_open_popup(ctx, 1)
            // Ensure DockInto() does not try to hide (and kill) a popup
            popup2_rect :: imgui.window_rect(popup2)
            window1.pos = imgui.rect_get_tr(&popup2_rect) + f32.[20, 0]
            dock_into(
                ctx,
                "Window3",
                "Window1",
                .None,
                false,
                ImGuiTestOpFlags_NoFocusWindow | ImGuiTestOpFlags_NoError
            )
            // Window1 is blocked by Popup2
            im_check(ctx, window_is_undocked_or_standalone(window3))?
            dock_clear(ctx, "Window1", "Window3")
        }
        nested_interruptions_set_show_interrupts(ctx, false)
        popup_close_all(ctx)

        /*
         * .
         * ├── MainMenuBar|FocusOnAppearing                             // Appears
         * └── Popup1                                                   // Remains open when modal, gets closed when
         * popup
         */
        for i in 0..<2 {
            /*
             * 1. MainMenuBar appears
             * 2. Unrelated window without _NoFocusOnAppearing flag appears
             */
            vars.variant += 1
            nested_interruptions_open_popup(ctx, 0)
            im_check(ctx, g.nav_window == popup1)?
            im_check_eq(ctx, popup1.active, true)?
            // Window appears
            nested_interruptions_set_show_interrupts(ctx, true)
            if vars.is_modal_popup[0] {
                // Modal state remains unchanged
                im_check(ctx, g.nav_window == popup1)?
                im_check_eq(ctx, popup1.active, true)?
            }
            else {
                nav_window :: g.nav_window or_return im_check(ctx, false)
                if vars.variant == 1 {
                    // Popup closes as window does not have _NoFocus flag
                    im_check_eq(ctx, imgui.window_name(nav_window), "Interrupts")?
                }
                else {
                    im_check_eq(ctx, imgui.window_name(nav_window), "FocusOnAppearing")?
                }
                im_check_eq(ctx, popup1.active, false)?
            }
            nested_interruptions_set_show_interrupts(ctx, false)
            popup_close_all(ctx)
        }

        /*
         * .
         * ├── NoFocusOnAppearing|Tooltip                               // Appears
         * └── Popup1                                                   // Remains open when modal, gets closed when
         * popup
         */
        for i in 0..<2 {
            /*
             * 3. Unrelated window with _NoFocusOnAppearing flag appears
             * 4. Tooltip appears
             */
            vars.variant += 1
            nested_interruptions_open_popup(ctx, 0)
            im_check(ctx, g.nav_window == popup1)?
            im_check_eq(ctx, popup1.active, true)?
            // _NoFocusOnAppearing window appears
            nested_interruptions_set_show_interrupts(ctx, true)
            // Popup/modal state remains unchanged
            im_check(ctx, g.nav_window == popup1)?
            im_check_eq(ctx, popup1.active, true)?
            nested_interruptions_set_show_interrupts(ctx, false)
            popup_close_all(ctx)
        }
    }
    return .Ok
}

// [SECTION] window_popup_nested_interruptions_2

/*
 * Simple version of window_popup_nested_interruptions_1 with nested modal to ensure that focused window appears behind
 * LOWEST modal.
 */
window_popup_nested_interruptions_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_nested_interruptions_2",
            gui_func = window_popup_nested_interruptions_2_gui,
            test_func = window_popup_nested_interruptions_2_test,
        }
    )
}

window_popup_nested_interruptions_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.get_io(g).key_shift {
        _ = imgui.begin(g, "Test Window 1", null, NO_SAVED)
        imgui.end(g)
    }

    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    if imgui.button(g, "Open Modal 1", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Modal 1", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup_modal(g, "Modal 1", null, imgui.ImGuiWindowFlags_None) {
        if imgui.button(g, "Open Modal 2", f32.[0, 0]) {
            _ = imgui.open_popup(g, "Modal 2", imgui.ImGuiPopupFlags_None)
        }
        if imgui.button(g, "Close", f32.[0, 0]) {
            imgui.close_current_popup(g)
        }
        if imgui.begin_popup_modal(g, "Modal 2", null, imgui.ImGuiWindowFlags_None) {
            if imgui.button(g, "Close", f32.[0, 0]) {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_nested_interruptions_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    item_click(ctx, "//Test Window 2/Open Modal 1")
    modal_1 :: get_window_by_ref(ctx, "//$FOCUSED") or_return im_check(ctx, false)
    item_click(ctx, "//$FOCUSED/Open Modal 2")
    modal_2 :: get_window_by_ref(ctx, "//$FOCUSED") or_return im_check(ctx, false)
    key_down(ctx, imgui.ImGuiMod_Shift)
    window_1 :: get_window_by_ref(ctx, "//Test Window 1") or_return im_check(ctx, false)
    im_check_lt(ctx, imgui.find_window_display_index(g, window_1), imgui.find_window_display_index(g, modal_2))?
    im_check_lt(ctx, imgui.find_window_display_index(g, window_1), imgui.find_window_display_index(g, modal_1))?
    return .Ok
}

// [SECTION] window_popup_nested_begin

/** Test Begin() nested inside a popup, IsWindowContentHoverable() previously didn't handle that well. */
window_popup_nested_begin #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_nested_begin",
            gui_func = window_popup_nested_begin_gui,
            test_func = window_popup_nested_begin_test,
        }
    )
}

window_popup_nested_begin_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    if imgui.button(g, "Open Popup", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }

    if imgui.begin_popup_modal(g, "Popup", null, imgui.ImGuiWindowFlags_None) {
        imgui.text(g, "Hello from popup")

        popup_rect :: imgui.window_rect(imgui.get_current_window(g))
        imgui.set_next_window_pos(g, imgui.rect_get_bl(&popup_rect))
        _ = imgui.begin(g, "Nested Window", null, NO_SAVED)
        _ = imgui.button(g, "Button", f32.[0, 0])
        imgui.end(g)

        imgui.end_popup(g)
    }

    imgui.end(g)
    return .Ok
}

window_popup_nested_begin_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    item_click(ctx, "//Test Window/Open Popup")

    window_focus(ctx, "//Nested Window")
    mouse_move(ctx, "//Nested Window/Button", ImGuiTestOpFlags_NoFocusWindow)

    window_focus(ctx, "//Popup")
    mouse_move(ctx, "//Nested Window/Button", ImGuiTestOpFlags_NoFocusWindow)
    return .Ok
}

// [SECTION] window_popup_reopen_with_mouse

/** Test popups reopening at same position. (#4936) */
window_popup_reopen_with_mouse #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_reopen_with_mouse",
            gui_func = window_popup_reopen_with_mouse_gui,
            test_func = window_popup_reopen_with_mouse_test,
        }
    )
}

window_popup_reopen_with_mouse_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    _ = imgui.begin_menu_bar(g)
    if imgui.begin_menu(g, "File", true) {
        _ = imgui.menu_item(g, "Exit", "", false, true)
        imgui.end_menu(g)
    }
    imgui.end_menu_bar(g)
    _ = imgui.button(g, "Open Popup", f32.[0, 0])
    _ = imgui.open_popup_on_item_click(g, "Popup", imgui.ImGuiPopupFlags_MouseButtonRight)
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        imgui.end_popup(g)
    }

    _ = imgui.button(g, "Open Modal", f32.[0, 0])
    _ = imgui.open_popup_on_item_click(g, "Modal", imgui.ImGuiPopupFlags_MouseButtonRight)
    if imgui.begin_popup_modal(g, "Modal", null, imgui.ImGuiWindowFlags_None) {
        if imgui.is_key_pressed(g, .Escape, true) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_reopen_with_mouse_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")

    for variant in 0..<3 {
        /*
         * 1. Open via a popup via button.
         * 2. Open via a modal via button.
         */
        yield(ctx)
        log_debug(ctx, "Variant %", variant)
        mouse_move(ctx, if variant == 0 { "Open Popup" } else { "Open Modal" })
        test_window :: g.hovered_window or_return im_check(ctx, false)
        mouse_click(ctx, .Right)
        mouse_pos :: g.io.mouse_pos
        popup :: g.nav_window or_return im_check(ctx, false)
        kind_flag :: if variant == 0 { imgui.ImGuiWindowFlags_Popup } else { imgui.ImGuiWindowFlags_Modal }
        im_check(ctx, (popup.flags & kind_flag) != 0)?
        pos :: popup.pos
        // Try mess with popup state by opening unrelated popup at different position
        menu_click(ctx, "File/Exit")
        mouse_set_viewport(ctx, test_window)
        mouse_move_to_pos(ctx, mouse_pos)
        mouse_click(ctx, .Right)
        im_check_eq(ctx, popup.active, true)?
        im_check(ctx, (popup.flags & kind_flag) != 0)?
        im_check_eq(ctx, popup.pos, pos)?
        popup_close_one(ctx)
    }
    return .Ok
}

// [SECTION] window_popup_child_without_input_blocking

/** Test popups + child flag (#6915, #718). */
window_popup_child_without_input_blocking #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        POPUP_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED && imgui.WIDGETS_SELECTABLE_PORTED && DRIVER_NAV_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_child_without_input_blocking",
            gui_func = window_popup_child_without_input_blocking_gui,
            test_func = window_popup_child_without_input_blocking_test,
        }
    )
}

window_popup_child_without_input_blocking_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if is_first_gui_frame(ctx) {
        vars.bool_1 = true
    }
    if !vars.bool_1 {
        return .Ok
    }
    _ = imgui.begin(g, "Test Window", &vars.bool_1, NO_SAVED)
    is_input_text_enter_pressed :: imgui.input_text(
        g,
        "Input",
        vars.str_1[0..<vars.str_1.count],
        imgui.ImGuiInputTextFlags_EnterReturnsTrue,
        null,
        null
    )
    is_input_text_active :: imgui.is_item_active(g)
    is_input_text_activated :: imgui.is_item_activated(g)
    if is_input_text_activated {
        _ = imgui.open_popup(g, "##popup", imgui.ImGuiPopupFlags_None)
    }

    imgui.set_next_window_pos(g, f32.[imgui.get_item_rect_min(g).x, imgui.get_item_rect_max(g).y])
    popup_flags :: imgui.ImGuiWindowFlags_NoTitleBar
        | imgui.ImGuiWindowFlags_NoMove
        | imgui.ImGuiWindowFlags_NoResize
        | imgui.ImGuiWindowFlags_ChildWindow
    if imgui.begin_popup(g, "##popup", popup_flags) {
        autocomplete :: string.["cats", "dogs", "rabbits", "turtles"]
        for word in autocomplete {
            if imgui.selectable(g, word, false, imgui.ImGuiSelectableFlags_None, f32.[0, 0]) {
                imgui.clear_active_id(g)
                imgui.im_strncpy(vars.str_1[0..<vars.str_1.count], word, vars.str_1.count)
            }
        }
        if is_input_text_enter_pressed || (!is_input_text_active && !imgui.is_window_focused(g)) {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_popup_child_without_input_blocking_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    item_click(ctx, "Input")
    key_chars(ctx, "aa")
    im_check_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "aa")?
    // FIXME-TESTS: cats should be highlighted and not skipped
    key_press(ctx, key(.DownArrow))
    key_press(ctx, key(.Enter))
    im_check_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "dogs")?
    window_close(ctx, "")
    // Asserted prior to 2023/10/12
    yield(ctx, 2)
    return .Ok
}

// [SECTION] window_popup_from_shortcut

/**
 * Test opening a popup from a shortcut. In particular this repros a crash bug fixed in 1.92.3 in
 * NavCalcPreferredRefPos().
 */
window_popup_from_shortcut #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.IMGUI_NAVIGATION_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_popup_from_shortcut",
            gui_func = window_popup_from_shortcut_gui,
            test_func = window_popup_from_shortcut_test,
        }
    )
}

window_popup_from_shortcut_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_item_shortcut(g, imgui.ImGuiMod_Ctrl | key(.F1), imgui.ImGuiInputFlags_RouteGlobal)
    if imgui.button(g, "Open", f32.[0, 0]) {
        _ = imgui.open_popup(g, "blah", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "blah", imgui.ImGuiWindowFlags_None) {
        imgui.end_popup(g)
    }
    return .Ok
}

window_popup_from_shortcut_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    imgui.focus_window(ctx.ui_context, null)
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.F1))
    return .Ok
}

// [SECTION] window_modal_begin_after

/** Test immediate window creation after modal opens. (#4920) */
window_modal_begin_after #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "window", name = "window_modal_begin_after", gui_func = window_modal_begin_after_gui}
    )
}

window_modal_begin_after_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window 1", null, NO_SAVED)
    _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    if imgui.begin_popup_modal(g, "Popup", null, imgui.ImGuiWindowFlags_None) {
        imgui.end_popup(g)
    }
    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    imgui.end(g)
    imgui.end(g)
    return .Ok
}

// [SECTION] window_modal_bounds_exceeding_work_area

/** Test position of modal too tall for work area. (#5843) */
window_modal_bounds_exceeding_work_area #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, POPUP_TESTS_PORTED && imgui.WIDGETS_MENU_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_modal_bounds_exceeding_work_area",
            gui_func = window_modal_bounds_exceeding_work_area_gui,
            test_func = window_modal_bounds_exceeding_work_area_test,
        }
    )
}

window_modal_bounds_exceeding_work_area_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin_main_menu_bar(g) {
        imgui.end_main_menu_bar(g)
    }

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open Modal", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
    }

    // Upstream's IMGUI_HAS_VIEWPORT
    imgui.set_next_window_viewport(g, imgui.main_viewport_p(g).id)
    if imgui.begin_popup_modal(g, "Modal", null, NO_SAVED) {
        imgui.dummy(g, f32.[1.0, imgui.get_io(g).display_size.y * 1.5])
        imgui.end_popup(g)
    }

    imgui.end(g)
    return .Ok
}

window_modal_bounds_exceeding_work_area_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    io :: imgui.get_io(g)
    style :: imgui.get_style(g)
    io.config_windows_move_from_title_bar_only = true
    yield(ctx)

    item_click(ctx, "//Test Window/Open Modal")

    window :: get_window_by_ref(ctx, "Modal") or_return im_check(ctx, false)
    viewport :: imgui.main_viewport_p(g)

    work_rect :: imgui.viewport_p_get_work_rect(viewport)
    main_rect := imgui.viewport_p_get_main_rect(viewport)
    visibility_padding :: f32.[
        max(style.display_safe_area_padding.x, style.display_window_padding.x),
        max(style.display_safe_area_padding.y, style.display_window_padding.y)
    ]
    main_rect.min += visibility_padding
    main_rect.max -= visibility_padding

    // Ensure the modal is fully within the working area both while it is settling and once it's settled
    for i in 0..<3 {
        rect :: imgui.window_rect(window)
        im_check(ctx, imgui.rect_contains_rect(&work_rect, rect) || imgui.rect_contains_rect(&main_rect, rect))?
        yield(ctx)
    }
    return .Ok
}

// [SECTION] window_skipitems_basic

/** Test basic SkipItems behavior on regular and ImGuiWindowFlags_AlwaysAutoResize windows. */
window_skipitems_basic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_skipitems_basic",
            gui_func = window_skipitems_basic_gui,
            test_func = window_skipitems_basic_test,
        }
    )
}

window_skipitems_basic_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window 1", flags = NO_SAVED)
    imgui.text(g, "Dummy text")
    imgui.end(g)
    _ = imgui.begin(g, "Test Window 2", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text(g, "Dummy text")
    imgui.end(g)
    return .Ok
}

window_skipitems_basic_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Upstream sets ImGuiTestOpFlags_NoAutoUncollapse in the test's flags, meaning it for its actions
    ctx.op_flags |= ImGuiTestOpFlags_NoAutoUncollapse
    set_ref(ctx, "Test Window 1")
    window1 :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    window_collapse(ctx, "", false)
    im_check(ctx, window1.skip_items == false)?
    window_collapse(ctx, "", true)
    im_check(ctx, window1.skip_items == true)?
    window_collapse(ctx, "", false)

    set_ref(ctx, "Test Window 2")
    window2 :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    window_collapse(ctx, "", false)
    im_check(ctx, window2.skip_items == false)?
    window_collapse(ctx, "", true)
    im_check(ctx, window2.skip_items == true)?
    window_collapse(ctx, "", false)
    return .Ok
}

// [SECTION] window_skipitems_child

/** Test that child window outside the visible section of their parent are clipped. */
window_skipitems_child #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_skipitems_child",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = window_skipitems_child_gui,
        }
    )
}

window_skipitems_child_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.set_cursor_pos(g, f32.[0, 0])
    _ = imgui.begin_child(g, "Child 1", f32.[100, 100], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    if ctx.frame_count == 2 {
        im_check_eq(ctx, imgui.get_current_window(g).skip_items, false)?
    }
    imgui.end_child(g)
    imgui.set_cursor_pos(g, f32.[300, 300])
    _ = imgui.begin_child(g, "Child 2", f32.[100, 100], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    if ctx.frame_count == 2 {
        im_check_eq(ctx, imgui.get_current_window(g).skip_items, true)?
    }
    imgui.end_child(g)
    imgui.end(g)
    if ctx.frame_count == 2 {
        finish(ctx)
    }
    return .Ok
}

// [SECTION] window_child_layout_autoresize

/** Test ImGuiWindowFlags_AlwaysAutoResize with child windows. */
window_child_layout_autoresize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_child_layout_autoresize",
            gui_func = window_child_layout_autoresize_gui,
            test_func = window_child_layout_autoresize_test,
        }
    )
}

window_child_layout_autoresize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Debug")
    _ = imgui.drag_int(g, "Lines Count", &vars.count, 0.2, 0, 100, "%d", imgui.ImGuiSliderFlags_None)
    imgui.end(g)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    imgui.set_next_window_size_constraints(
        g,
        f32.[0.0, 0.0],
        f32.[imgui.FLT_MAX, imgui.get_text_line_height_with_spacing(g) * 10],
        null,
        null
    )

    // , ImGuiWindowFlags_AlwaysAutoResize);
    _ = imgui.begin_child(
        g,
        "Child 1",
        f32.[-imgui.FLT_MIN, 0.0],
        imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_AutoResizeY,
        imgui.ImGuiWindowFlags_None
    )
    for n in 0..<vars.count {
        imgui.text(g, "Line %", n)
    }
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

window_child_layout_autoresize_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    vars.count = 5
    yield(ctx)
    // Set width
    window_resize(ctx, "//Test Window", f32.[200.0, 200.0])
    // Then auto-fit
    window_resize(ctx, "//Test Window", f32.[-1.0, -1.0])
    window :: window_info(ctx, "//Test Window").window or_return im_check(ctx, false)
    child :: window_info(ctx, "//Test Window/Child 1").window or_return im_check(ctx, false)

    style :: imgui.get_style(g)
    im_check_eq(ctx, child.size.x, window.size.x - style.window_padding.y * 2.0)?
    im_check_eq(
        ctx,
        child.size.y,
        imgui.get_text_line_height(g) * 5 + style.item_spacing.y * 4 + style.window_padding.y * 2.0
    )?

    vars.count = 20
    yield(ctx)
    // Auto-fit
    window_resize(ctx, "//Test Window", f32.[-1.0, -1.0])
    im_check_eq(ctx, child.size.x, window.size.x - style.window_padding.y * 2.0)?
    im_check_eq(ctx, child.size.y, imgui.get_text_line_height_with_spacing(g) * 10)?
    return .Ok
}

// [SECTION] window_child_layout_size

/** Test that child window correctly affect contents size based on how their size was specified. */
window_child_layout_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_child_layout_size",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = window_child_layout_size_gui,
        }
    )
}

window_child_layout_size_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    imgui.text(g, "Hi")
    _ = imgui.begin_child(g, "Child 1", f32.[100, 100], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    imgui.end_child(g)
    if ctx.frame_count == 2 {
        im_check_eq(
            ctx,
            imgui.get_current_window(g).content_size,
            f32.[100, 100 + imgui.get_text_line_height_with_spacing(g)]
        )?
        finish(ctx)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] window_child_maxsize

/** Test child maximum size not clamped (#7063). Test child menu maximum size clamped to viewport (#7287). */
window_child_maxsize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_child_maxsize",
            gui_func = window_child_maxsize_gui,
            test_func = window_child_maxsize_test,
        }
    )
}

window_child_maxsize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File", true) {
            _ = imgui.menu_item(g, "Item1", "", false, true)
            if imgui.begin_menu(g, "Submenu", true) {
                _ = imgui.menu_item(g, "Item2", "", false, true)
                for n in 0..<100 {
                    imgui.text(g, "Filler")
                }
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    _ = imgui.begin_child(
        g,
        "Child 0",
        f32.[0.0, 0.0],
        imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_AutoResizeX | imgui.ImGuiChildFlags_AutoResizeY,
        imgui.ImGuiWindowFlags_None
    )
    imgui.dummy(g, f32.[500, 10000])
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

window_child_maxsize_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    child :: window_info(ctx, "//Test Window/Child 0").window or_return im_check(ctx, false)
    im_check_eq(ctx, child.size, f32.[500, 10000] + imgui.get_style(ctx.ui_context).window_padding * 2.0)?

    set_ref(ctx, "Test Window")

    menu_click(ctx, "File/Submenu")
    menu :: window_info(ctx, "//$FOCUSED").window or_return im_check(ctx, false)
    viewport :: menu.viewport or_return im_check(ctx, false)
    im_check_lt(ctx, menu.size.y, viewport.size.y)?
    return .Ok
}

// [SECTION] window_child_resize

/** Test ImGuiChildFlags_ResizeX. */
window_child_resize #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_child_resize",
            gui_func = window_child_resize_gui,
            test_func = window_child_resize_test,
        }
    )
}

window_child_resize_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    if imgui.button(g, "Set width to 200") {
        imgui.set_next_window_size(g, f32.[200, -imgui.FLT_MIN])
    }

    _ = imgui.begin_child(
        g,
        "Child 1",
        f32.[150, -imgui.FLT_MIN],
        imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_ResizeX,
        imgui.ImGuiWindowFlags_None
    )
    for n in 0..<20 {
        storage : u8[32]
        label := text_buffer.make(storage)
        text_buffer.append_format(&label, "Object %", n)
        _ = imgui.selectable(g, text_buffer.as_string(&label), false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
    }
    _ = imgui.selectable(g, "Object with Long Name", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
    imgui.end_child(g)
    imgui.same_line(g)
    _ = imgui.begin_child(
        g,
        "Child 2",
        f32.[150, -imgui.FLT_MIN],
        imgui.ImGuiChildFlags_None,
        imgui.ImGuiWindowFlags_None
    )
    imgui.text(g, "Contents")
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

window_child_resize_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)
    set_ref(ctx, "Test Window")
    child1 :: window_info(ctx, "Child 1").window or_return im_check(ctx, false)
    child2 :: window_info(ctx, "Child 2").window or_return im_check(ctx, false)

    // Without scrollbar
    window_resize(ctx, "", f32.[500.0, 30 * imgui.get_text_line_height_with_spacing(g)])
    window_resize_id(ctx, child1.id, f32.[300.0, child1.size.y])
    window_resize_id(ctx, child1.id, f32.[100.0, child1.size.y])
    mouse_double_click(ctx, .Left)
    im_check_eq(ctx, child1.scrollbar_y, false)?
    im_check_eq(ctx, child1.size.x, imgui.calc_text_size(g, "Object with Long Name").x + style.window_padding.x * 2.0)?

    // Scrollbar
    window_resize(ctx, "", f32.[500.0, 3 * imgui.get_frame_height_with_spacing(g)])
    window_resize_id(ctx, child1.id, f32.[300.0, child1.size.y])
    window_resize_id(ctx, child1.id, f32.[100.0, child1.size.y])
    mouse_double_click(ctx, .Left)
    im_check_eq(ctx, child1.scrollbar_y, true)?
    im_check_eq(
        ctx,
        child1.size.x,
        imgui.calc_text_size(g, "Object with Long Name").x + style.window_padding.x * 2.0 + style.scrollbar_size
    )?

    item_click(ctx, "Set width to 200")
    im_check_eq(ctx, child1.size.x, 200.0)?
    return .Ok
}

// [SECTION] window_child_resize_relative_mode

/** window_child_resize_relative_mode's variables. */
ChildResizeScrollVars :: struct {
    handle : i32 = 7,
}

/*
 * Test relative resizing mode. Parent scrolling must not feed back into border/corner resizing, including stationary
 * dragging.
 */
window_child_resize_relative_mode #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_child_resize_relative_mode",
            gui_func = window_child_resize_relative_mode_gui,
            test_func = window_child_resize_relative_mode_test,
        },
        ChildResizeScrollVars.{}
    )
}

window_child_resize_relative_mode_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ChildResizeScrollVars](ctx)
    imgui.set_next_window_size(g, f32.[500, 500], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar)
    imgui.set_cursor_pos(g, f32.[150, 150])
    imgui.set_next_window_allow_resize_flags(g, 1 << cast[u32](vars.handle))
    _ = imgui.begin_child(
        g,
        "Child",
        f32.[240, 200],
        imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_ResizeX | imgui.ImGuiChildFlags_ResizeY,
        imgui.ImGuiWindowFlags_NoScrollbar
    )
    imgui.dummy(g, f32.[40, 40])
    imgui.end_child(g)
    imgui.set_cursor_pos(g, f32.[800, 800])
    imgui.dummy(g, f32.[1, 1])
    imgui.end(g)
    return .Ok
}

window_child_resize_relative_mode_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ChildResizeScrollVars](ctx)
    set_ref(ctx, "Test Window")
    parent :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    child :: window_info(ctx, "Child").window or_return im_check(ctx, false)
    handles :: i32.[1, 3, 7]
    signs :: f32.[-1, 1]
    for handle in handles {
        for axis in 0..<2 {
            if handle != 7 && handle / 2 != cast[i32](axis) {
                continue
            }
            log_debug(ctx, "Handle %, scrolling axis %", handle, axis)
            // Enable both axes for the setup resize.
            vars.handle = 7
            yield(ctx)
            scroll_to_x_id(ctx, parent.id, 0.0)
            scroll_to_y_id(ctx, parent.id, 0.0)
            window_resize_id(ctx, child.id, f32.[240, 200])
            vars.handle = handle
            yield(ctx, 2)
            mouse_move_id(ctx, imgui.get_window_resize_handle_id(child, handle))
            mouse_down(ctx, .Left)
            im_check_eq(ctx, imgui.get_active_id(g), imgui.get_window_resize_handle_id(child, handle))?
            initial_size :: child.size
            // Keep the resize grip held.
            scroll_to_id(
                ctx,
                parent.id,
                if axis == 0 { imgui.ImGuiAxis.X } else { imgui.ImGuiAxis.Y },
                20.0,
                ImGuiTestOpFlags_NoFocusWindow
            )
            for frame in 0..<4 {
                yield(ctx)
                im_check_eq(ctx, child.size, initial_size)?
            }
            im_check_eq(ctx, parent.scroll[axis], 20.0)?

            // The other corner axis must still resize in either direction.
            if handle == 7 {
                for sign in signs {
                    delta := f32.[0, 0]
                    delta[if axis == 0 { 1 } else { 0 }] = 20.0 * sign
                    expected_size :: child.size + delta
                    mouse_move_to_pos(ctx, g.io.mouse_pos + delta)
                    im_check_eq(ctx, child.size, expected_size)?
                }
            }

            // Moving toward the displaced handle must not resize it; moving away must resume resizing.
            delta := f32.[0, 0]
            delta[axis] = -5.0
            mouse_move_to_pos(ctx, g.io.mouse_pos + delta)
            im_check_eq(ctx, child.size, initial_size)?
            delta[axis] = 5.0
            mouse_move_to_pos(ctx, g.io.mouse_pos + delta)
            im_check_eq(ctx, child.size, initial_size + delta)?

            // Explicit mouse-wheel scrolling restores absolute tracking instead of leaving a gap.
            mouse_wheel(ctx, if axis == 0 { f32.[1, 0] } else { f32.[0, 1] })
            im_check_eq(ctx, parent.scroll[axis], 0.0)?
            for frame in 0..<4 {
                im_check_eq(ctx, child.size, initial_size)?
                yield(ctx)
            }
            mouse_up(ctx, .Left)
        }
    }
    return .Ok
}

// [SECTION] window_scroll_001

/** Test that basic SetScrollHereY call scrolls all the way (#1804). Test expected value of ScrollMaxY. */
window_scroll_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_001",
            gui_func = window_scroll_001_gui,
            test_func = window_scroll_001_test,
        }
    )
}

window_scroll_001_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[0.0, 500])
    _ = imgui.begin(g, "Test Scrolling", flags = NO_SAVED)
    for n in 0..<100 {
        imgui.text(g, "Hello %\n", n)
    }
    imgui.set_scroll_here_y(g, 0.0)
    imgui.end(g)
    return .Ok
}

window_scroll_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window :: imgui.find_window_by_name(g, "Test Scrolling") or_return im_check(ctx, false)
    style :: imgui.get_style(g)

    im_check(ctx, window.content_size.y > 0.0)?
    scroll_y :: window.scroll.y
    scroll_max_y :: window.scroll_max.y
    log_debug(ctx, "scroll_y = %", scroll_y)
    log_debug(ctx, "scroll_max_y = %", scroll_max_y)
    log_debug(ctx, "window->SizeContents.y = %", window.content_size.y)

    im_check_no_ret(ctx, scroll_y > 0.0)
    im_check_no_ret(ctx, scroll_y == scroll_max_y)

    // Newer definition of SizeContents as per 1.71
    expected_size_contents_y :: 100 * imgui.get_text_line_height_with_spacing(g) - style.item_spacing.y
    im_check_float_eq(ctx, window.content_size.y, expected_size_contents_y)?
    im_check_float_eq(ctx, window.content_size.y, expected_size_contents_y)?

    expected_scroll_max_y :: expected_size_contents_y
        + window.window_padding.y * 2.0
        - imgui.rect_get_height(&window.inner_rect)
    im_check_float_eq(ctx, scroll_max_y, expected_scroll_max_y)?
    return .Ok
}

// [SECTION] window_scroll_002

/** Test that ScrollMax values are correctly zero (we had/have bugs where they are seldomly == BorderSize). */
window_scroll_002 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_002",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = window_scroll_002_gui,
        }
    )
}

window_scroll_002_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(
        g,
        "Test Scrolling 1",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysHorizontalScrollbar | imgui.ImGuiWindowFlags_AlwaysAutoResize
    )
    imgui.dummy(g, f32.[200, 200])
    window1 :: imgui.get_current_window(g)
    im_check_eq_no_ret(ctx, window1.scroll_max.x, 0.0)
    im_check_eq_no_ret(ctx, window1.scroll_max.y, 0.0)
    imgui.end(g)

    _ = imgui.begin(
        g,
        "Test Scrolling 2",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar | imgui.ImGuiWindowFlags_AlwaysAutoResize
    )
    imgui.dummy(g, f32.[200, 200])
    window2 :: imgui.get_current_window(g)
    im_check_eq_no_ret(ctx, window2.scroll_max.x, 0.0)
    im_check_eq_no_ret(ctx, window2.scroll_max.y, 0.0)
    imgui.end(g)

    if ctx.frame_count == 2 {
        finish(ctx)
    }
    return .Ok
}

// [SECTION] window_scroll_003

/** Test that SetScrollY/GetScrollY values are matching. You'd think this would be obvious! Think again! */
window_scroll_003 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_003",
            gui_func = window_scroll_003_gui,
            test_func = window_scroll_003_test,
        }
    )
}

window_scroll_003_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(
        g,
        "Test Scrolling 3",
        flags = NO_SAVED | (if vars.step == 1 { imgui.ImGuiWindowFlags_MenuBar } else { imgui.ImGuiWindowFlags_None })
    )
    if vars.step == 1 && imgui.begin_menu_bar(g) {
        imgui.end_menu_bar(g)
    }
    for n in 0..<100 {
        imgui.text(g, "Line %", n)
    }
    imgui.end(g)
    return .Ok
}

window_scroll_003_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    window :: imgui.find_window_by_name(g, "Test Scrolling 3") or_return im_check(ctx, false)
    window_resize(ctx, "//Test Scrolling 3", f32.[200.0, imgui.get_text_line_height(g) * 50.0])

    for step in 0..<2 {
        vars.step = cast[i32](step)
        yield(ctx)
        imgui.set_scroll_y_window(window, 0.0)
        yield(ctx)
        im_check_eq(ctx, window.scroll.y, 0.0)?
        yield(ctx)
        imgui.set_scroll_y_window(window, 100.0)
        yield(ctx)
        im_check_eq(ctx, window.scroll.y, 100.0)?
    }
    return .Ok
}

// [SECTION] window_scroll_latency

/** window_scroll_latency's variables. */
WindowScrollLatencyTestVars :: struct {
    test_step : i32,
    scroll_target : imgui.ImVec2,
    got_scroll : imgui.ImVec2,
}

/** Test scroll functions are delayed to next frame except SetNextWindowScroll which applies immediately (#1526). */
window_scroll_latency #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_latency",
            gui_func = window_scroll_latency_gui,
            test_func = window_scroll_latency_test,
        },
        WindowScrollLatencyTestVars.{}
    )
}

window_scroll_latency_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowScrollLatencyTestVars](ctx)

    imgui.set_next_window_size(g, f32.[100.0, 100.0])
    if vars.test_step == 1 {
        imgui.set_next_window_scroll(g, vars.scroll_target)
    }
    _ = imgui.begin(g, "Test", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoResize)
    imgui.dummy(g, f32.[500.0, 500.0])
    if vars.test_step == 2 {
        imgui.set_scroll_x(g, vars.scroll_target.x)
    }
    else if vars.test_step == 3 {
        imgui.set_scroll_y(g, vars.scroll_target.y)
    }
    else if vars.test_step == 4 {
        imgui.set_scroll_here_x(g, 0.5)
    }
    else if vars.test_step == 5 {
        imgui.set_scroll_here_y(g, 0.5)
    }
    else if vars.test_step == 6 {
        imgui.set_scroll_from_pos_x(g, vars.scroll_target.x, 0.5)
    }
    else if vars.test_step == 7 {
        imgui.set_scroll_from_pos_y(g, vars.scroll_target.y, 0.5)
    }

    if vars.test_step != 0 {
        vars.got_scroll = f32.[imgui.get_scroll_x(g), imgui.get_scroll_y(g)]
        vars.test_step = 0
    }
    imgui.end(g)
    return .Ok
}

window_scroll_latency_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[WindowScrollLatencyTestVars](ctx)

    for test_step in 1..=7 {
        log_debug(ctx, "Sub test %/7", test_step)

        // Reset the window's scroll
        vars.test_step = 1
        vars.scroll_target = f32.[0.0, 0.0]
        yield(ctx)

        window :: get_window_by_ref(ctx, "Test") or_return im_check(ctx, false)
        im_check_eq(ctx, window.scroll, f32.[0.0, 0.0])?

        // Perform the corresponding scroll action in the GUI function
        vars.test_step = cast[i32](test_step)
        vars.scroll_target = f32.[100.0, 200.0]
        vars.got_scroll = f32.[0, 0]
        yield(ctx)

        // Scroll from SetNextWindowScroll should apply immediately
        if test_step == 1 {
            im_check_eq(ctx, vars.got_scroll, f32.[100.0, 200.0])?
            continue
        }

        // For all other subtests, the scroll is not reflected in the API until the next frame
        im_check_eq(ctx, vars.got_scroll, f32.[0.0, 0.0])?
        // Don't set scroll, just capture it
        vars.test_step = -1
        yield(ctx)

        /*
         * Ensure the appropriate axis moved
         * (Exact scroll values don't matter for this test, just ensure far/near zero)
         */
        if test_step % 2 == 0 {
            im_check_gt(ctx, vars.got_scroll.x, 1.0)?
            im_check_float_eq(ctx, vars.got_scroll.y, 0.0)?
        }
        else {
            im_check_float_eq(ctx, vars.got_scroll.x, 0.0)?
            im_check_gt(ctx, vars.got_scroll.y, 1.0)?
        }
    }
    return .Ok
}

// [SECTION] window_scroll_tracking

/** window_scroll_tracking's variables. */
ScrollTrackingVars :: struct {
    variant : i32,
    /** Upstream's FullyVisible[30][30], indexed y * 30 + x. */
    fully_visible : bool[900],
    track_x : i32,
    track_y : i32,
}

/** Test that SetScrollHereXX functions make items fully visible. Regardless of WindowPadding and ItemSpacing values. */
window_scroll_tracking #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_tracking",
            gui_func = window_scroll_tracking_gui,
            test_func = window_scroll_tracking_test,
        },
        ScrollTrackingVars.{}
    )
}

window_scroll_tracking_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ScrollTrackingVars](ctx)

    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.button(g, "Track 0,0") {
        vars.track_x = 0
        vars.track_y = 0
    }
    if imgui.button(g, "Track 29,0") {
        vars.track_x = 29
        vars.track_y = 0
    }
    if imgui.button(g, "Track 0,29") {
        vars.track_x = 0
        vars.track_y = 29
    }
    if imgui.button(g, "Track 29,29") {
        vars.track_x = 29
        vars.track_y = 29
    }
    // if imgui.button(g, "Track 2,20") { vars.track_x = 2; vars.track_y = 20; }

    if (vars.variant & 1) != 0 {
        imgui.push_style_var(g, .WindowPadding, f32.[1, 1])
    }
    if (vars.variant & 2) != 0 {
        imgui.push_style_var(g, .ItemSpacing, f32.[1, 1])
    }
    _ = imgui.begin_child(
        g,
        "Scrolling",
        f32.[500, 500],
        imgui.ImGuiChildFlags_Borders,
        imgui.ImGuiWindowFlags_AlwaysHorizontalScrollbar | imgui.ImGuiWindowFlags_HorizontalScrollbar
    )

    for y in 0..<30 {
        for x in 0..<30 {
            if x > 0 {
                imgui.same_line(g)
            }
            storage : u8[64]
            label := text_buffer.make(storage)
            text_buffer.append_format(
                &label,
                "% Item x% y%###%,%",
                count_of(vars.fully_visible[y * 30 + x]),
                x,
                y,
                x,
                y
            )
            _ = imgui.button(g, text_buffer.as_string(&label))
            if vars.track_x == cast[i32](x) && vars.track_y == cast[i32](y) {
                imgui.set_scroll_here_x(g, cast[f32](vars.track_x) / 29.0)
                imgui.set_scroll_here_y(g, cast[f32](vars.track_y) / 29.0)
            }

            clip_rect :: imgui.get_current_window(g).clip_rect
            item_rect :: g.last_item_data.rect
            vars.fully_visible[y * 30 + x] = imgui.rect_contains_rect(&clip_rect, item_rect)
        }
    }
    vars.track_x = -1
    vars.track_y = -1

    imgui.end_child(g)
    if (vars.variant & 1) != 0 {
        imgui.pop_style_var(g, 1)
    }
    if (vars.variant & 2) != 0 {
        imgui.pop_style_var(g, 1)
    }

    imgui.end(g)
    return .Ok
}

window_scroll_tracking_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ScrollTrackingVars](ctx)
    set_ref(ctx, "Test Window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    for variant in 0..<4 {
        vars.variant = cast[i32](variant)
        yield(ctx)

        item_click(ctx, "Track 29,29")
        im_check_eq(ctx, vars.fully_visible[29 * 30 + 29], true)?
        im_check_eq(ctx, vars.fully_visible[0], false)?
        im_check_eq(ctx, window.scroll.x, window.scroll_max.x)?
        im_check_eq(ctx, window.scroll.y, window.scroll_max.y)?

        item_click(ctx, "Track 0,29")
        im_check_eq(ctx, vars.fully_visible[29 * 30 + 0], true)?
        im_check_eq(ctx, window.scroll.x, 0.0)?
        im_check_eq(ctx, window.scroll.y, window.scroll_max.y)?

        item_click(ctx, "Track 29,0")
        im_check_eq(ctx, vars.fully_visible[0 * 30 + 29], true)?
        im_check_eq(ctx, window.scroll.y, 0.0)?

        item_click(ctx, "Track 0,0")
        im_check_eq(ctx, vars.fully_visible[0], true)?
        im_check_eq(ctx, vars.fully_visible[29 * 30 + 29], false)?
        im_check_eq(ctx, window.scroll.x, 0.0)?
        im_check_eq(ctx, window.scroll.y, 0.0)?
    }
    return .Ok
}

// [SECTION] window_scroll_while_resizing

/*
 * Test that nested auto-fit window doesn't have scrollbar while resizing (FIXME-TESTS: Also test non-zero ScrollMax
 * when implemented).
 */
window_scroll_while_resizing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_while_resizing",
            flags = ImGuiTestFlags_NoAutoFinish,
            gui_func = window_scroll_while_resizing_gui,
            test_func = window_scroll_while_resizing_test,
        }
    )
}

window_scroll_while_resizing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Scrolling", flags = NO_SAVED)
    imgui.text(g, "Below is a child window")
    _ = imgui.begin_child(g, "blah", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_HorizontalScrollbar)
    child_window :: imgui.get_current_window(g)
    imgui.end_child(g)
    im_check(ctx, child_window.scrollbar_y == false)?
    if !is_warm_up_gui_frame(ctx) {
        window :: imgui.get_current_window(g)
        im_check(ctx, window.scrollbar_y == false)?
        /*
         * FIXME-TESTS: 1.71 I would like to make this change but unsure of side effects yet
         * im_check(ctx, window.scroll_max.y == 0.0)?
         */
        if ctx.frame_count == 2 {
            finish(ctx)
        }
    }
    imgui.end(g)
    return .Ok
}

window_scroll_while_resizing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_resize(ctx, "Test Scrolling", f32.[400, 400])
    window_resize(ctx, "Test Scrolling", f32.[100, imgui.get_frame_height_with_spacing(ctx.ui_context) * 3])
    return .Ok
}

// [SECTION] window_scroll_visibility

/** window_scroll_visibility's variables. */
ScrollVisibilityVars :: struct {
    in_size                   : imgui.ImVec2,
    in_declared_content_size  : imgui.ImVec2,
    in_submitted_content_size : imgui.ImVec2,
    in_submitted_content_auto : bool,
    in_window_flags           : imgui.ImGuiWindowFlags,
    /** Upstream's OutWindow, by ID: the variables are copied, so they hold no pointers. */
    out_window_id : imgui.ImGuiID,
    out_scrollbar_y_ored : bool,
}

/** Test scrollbar visibility. */
window_scroll_visibility #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_visibility",
            gui_func = window_scroll_visibility_gui,
            test_func = window_scroll_visibility_test,
        },
        ScrollVisibilityVars.{}
    )
}

window_scroll_visibility_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ScrollVisibilityVars](ctx)
    if vars.in_size.x >= 0.0 || vars.in_size.y >= 0.0 {
        imgui.set_next_window_size(g, vars.in_size)
    }
    if vars.in_declared_content_size.x >= 0.0 || vars.in_declared_content_size.y >= 0.0 {
        imgui.set_next_window_content_size(g, vars.in_declared_content_size)
    }
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | vars.in_window_flags)
    if vars.in_submitted_content_auto {
        imgui.dummy(g, imgui.get_content_region_avail(g))
    }
    else if vars.in_submitted_content_size.x >= 0.0 || vars.in_submitted_content_size.y >= 0.0 {
        imgui.dummy(g, vars.in_submitted_content_size)
    }
    vars.out_window_id = imgui.get_current_window(g).id
    vars.out_scrollbar_y_ored |= imgui.get_current_window(g).scrollbar_y
    imgui.end(g)
    return .Ok
}

window_scroll_visibility_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ScrollVisibilityVars](ctx)
    vars.in_window_flags |= imgui.ImGuiWindowFlags_NoTitleBar
    style :: imgui.get_style(ctx.ui_context)

    vars.in_size = f32.[100, 100]
    vars.in_declared_content_size = f32.[-1.0, -1.0]
    vars.in_submitted_content_size = f32.[-1.0, -1.0]
    yield(ctx)
    window :: imgui.find_window_by_id(ctx.ui_context, vars.out_window_id) or_return im_check(ctx, false)
    im_check_eq(ctx, window.scrollbar_y, false)?

    // use SetNextWindowContentSize()
    vars.in_size = f32.[100, 100]
    vars.in_declared_content_size = f32.[50.0, 100.0 - style.window_padding.y * 2.0]
    vars.in_submitted_content_size = f32.[-1.0, -1.0]
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, false)?
    vars.in_declared_content_size.y += 1.0
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, true)?

    // use Dummy() actual contents submission
    vars.in_size = f32.[100, 100]
    vars.in_declared_content_size = f32.[-1.0, -1.0]
    vars.in_submitted_content_size = f32.[50.0, 100.0 - style.window_padding.y * 2.0]
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, false)?
    vars.in_submitted_content_size.y += 1.0
    yield(ctx)
    // Take one frame to measure contents size!
    im_check_eq(ctx, window.scrollbar_y, false)?
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, true)?

    // submit a Dummy() filling all available space
    vars.in_size = f32.[100, 100]
    vars.in_declared_content_size = f32.[-1.0, -1.0]
    vars.in_submitted_content_size = f32.[-1.0, -1.0]
    vars.in_submitted_content_auto = true
    yield(ctx, 2)
    im_check_eq(ctx, window.scrollbar_y, false)?
    vars.in_size = f32.[90, 90]
    yield(ctx)
    vars.in_size = f32.[80, 80]
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, false)?
    vars.in_size = f32.[-1.0, -1.0]
    vars.out_scrollbar_y_ored = false
    window_resize(ctx, "//Test Window", f32.[50, 50])
    // Verify that scrollbar never appears
    im_check_eq(ctx, vars.out_scrollbar_y_ored, false)?

    /*
     * Verify reaction to altered size and contents size (#7252)
     * FIXME-TESTS: We should/could cover more cases by tracking bugs corrected related to the setup of ScrollbarY flag.
     */
    vars.in_size = f32.[100, 100]
    vars.in_declared_content_size = f32.[100.0, 100.0 - style.window_padding.y * 2.0]
    vars.in_submitted_content_size = f32.[100.0, 100.0 - style.window_padding.y * 2.0]
    vars.in_submitted_content_auto = false
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, false)?
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, false)?
    // ...increase contents
    vars.in_size.y += 50.0
    vars.in_declared_content_size.y += 50.0
    vars.in_submitted_content_size.y += 50.0
    yield(ctx)
    // Expected/ideal
    im_check_eq(ctx, window.scrollbar_y, false)?
    yield(ctx)
    im_check_eq(ctx, window.scrollbar_y, false)?
    return .Ok
}

// [SECTION] window_scroll_wheel

/** Test window scrolling using mouse wheel. */
window_scroll_wheel #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_wheel",
            gui_func = window_scroll_wheel_gui,
            test_func = window_scroll_wheel_test,
        }
    )
}

window_scroll_wheel_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[100, 100], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar)
    imgui.dummy(g, f32.[200, 200])
    imgui.end(g)
    return .Ok
}

window_scroll_wheel_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    imgui.set_scroll_x_window(window, 0)
    imgui.set_scroll_y_window(window, 0)
    yield(ctx)

    mouse_set_viewport(ctx, window)
    rect :: imgui.window_rect(window)
    mouse_move_to_pos(ctx, imgui.rect_get_center(&rect))
    im_check_eq(ctx, window.scroll.x, 0.0)?
    im_check_eq(ctx, window.scroll.y, 0.0)?
    // Scroll down
    mouse_wheel_y(ctx, -5.0)
    im_check_eq(ctx, window.scroll.x, 0.0)?
    im_check_gt(ctx, window.scroll.y, 0.0)?
    // Scroll up
    mouse_wheel_y(ctx, 5.0)
    im_check_eq(ctx, window.scroll.x, 0.0)?
    im_check_eq(ctx, window.scroll.y, 0.0)?

    for n in 0..<2 {
        if n == 0 {
            // Scroll right (horizontal scroll)
            mouse_wheel_x(ctx, -5.0)
        }
        else {
            key_down(ctx, imgui.ImGuiMod_Shift)
            // Scroll right (shift + vertical scroll)
            mouse_wheel_y(ctx, -5.0)
            key_up(ctx, imgui.ImGuiMod_Shift)
        }
        im_check_gt(ctx, window.scroll.x, 0.0)?
        im_check_eq(ctx, window.scroll.y, 0.0)?
        if n == 0 {
            // Scroll left (horizontal scroll)
            mouse_wheel_x(ctx, 5.0)
        }
        else {
            key_down(ctx, imgui.ImGuiMod_Shift)
            // Scroll left (shift + vertical scroll)
            mouse_wheel_y(ctx, 5.0)
            key_up(ctx, imgui.ImGuiMod_Shift)
        }
        im_check_eq(ctx, window.scroll.x, 0.0)?
        im_check_eq(ctx, window.scroll.y, 0.0)?
    }
    return .Ok
}

// [SECTION] window_scroll_wheel_lock

/** Test window scrolling lock (g.WheelingWindow) using mouse wheel over a child window. TODO: test #3795, #4559 */
window_scroll_wheel_lock #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_LAYOUT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_wheel_lock",
            gui_func = window_scroll_wheel_lock_gui,
            test_func = window_scroll_wheel_lock_test,
        }
    )
}

window_scroll_wheel_lock_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[200.0, 200.0], .Always)
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar)
    imgui.set_cursor_pos_x(g, imgui.get_current_window(g).size.y * 0.5)
    _ = imgui.button(g, "Top")
    _ = imgui.button(g, "Left")
    imgui.same_line(g)
    _ = imgui.begin_child(
        g,
        "Child",
        f32.[100.0, 1000.0],
        imgui.ImGuiChildFlags_Borders,
        NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar
    )
    imgui.dummy(g, f32.[80.0, 1000.0 + 80.0])
    imgui.end_child(g)
    imgui.same_line(g)
    imgui.dummy(g, f32.[80.0, 1000.0 + 80.0])
    imgui.end(g)
    return .Ok
}

window_scroll_wheel_lock_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    child :: window_info(ctx, "Test Window/Child").window or_return im_check(ctx, false)
    g :: ctx.ui_context
    imgui.set_scroll_x_window(window, 0)
    imgui.set_scroll_y_window(window, 0)
    imgui.set_scroll_x_window(child, 0)
    imgui.set_scroll_y_window(child, 0)
    yield(ctx)

    set_ref(ctx, "Test Window")
    im_check_eq(ctx, window.scroll.y, 0.0)?
    im_check_eq(ctx, child.scroll.y, 0.0)?

    // Test vertical scrolling. Scroll operation goes over child window but does not scroll it.
    mouse_move(ctx, "Top")
    // Not hovering child initially
    im_check(ctx, g.hovered_window == window)?
    mouse_wheel_y(ctx, -3.0)
    // FIXME-TESTS: g.HoveredWindow needs extra frame to update.
    yield(ctx)
    // Main window was scrolled
    im_check_gt(ctx, window.scroll.y, 0.0)?
    // Child window was not scrolled
    im_check_eq(ctx, child.scroll.y, 0.0)?
    // Scroll operation left mouse over over child (assume child is big enough)
    im_check(ctx, g.hovered_window == child)?

    // Pause for a while and perform scroll operation when cursor is hovering child. Now child is scrolled.
    prev_scroll_y :: window.scroll.y
    sleep_no_skip(ctx, 2.0, 0.5)
    mouse_wheel_y(ctx, -3.0)
    im_check_eq(ctx, window.scroll.y, prev_scroll_y)?
    im_check_gt(ctx, child.scroll.y, 0.0)?
    // Still hovering child
    im_check(ctx, g.hovered_window == child)?

    // Test horizontal scrolling. With horizontal mouse wheel input or vertical mouse wheel input + shift.
    imgui.set_scroll_y_window(window, 0)
    imgui.set_scroll_y_window(child, 0)

    for n in 0..<2 {
        imgui.set_scroll_x_window(window, 0)
        imgui.set_scroll_x_window(child, 0)
        yield(ctx)
        im_check_eq(ctx, window.scroll.x, 0.0)?
        im_check_eq(ctx, child.scroll.x, 0.0)?

        // Scroll operation goes over child window but does not scroll it.
        mouse_set_viewport(ctx, child)
        // FIXME-TESTS: Lack of mouse movement makes child window take scroll input as if mouse hovered it.
        mouse_move_to_pos(ctx, child.pos)
        mouse_move(ctx, "Left")
        // Not hovering child initially
        im_check(ctx, g.hovered_window == window)?
        if n == 0 {
            // Wheel (horizontal)
            mouse_wheel_x(ctx, -3.0)
            // FIXME-TESTS: g.HoveredWindow needs extra frame to update.
            yield(ctx)
        }
        else {
            // Wheel (vertical) + shift
            key_down(ctx, imgui.ImGuiMod_Shift)
            mouse_wheel_y(ctx, -3.0)
            key_up(ctx, imgui.ImGuiMod_Shift)
        }
        prev_scroll_x :: window.scroll.x
        // Main window was scrolled
        im_check_gt(ctx, window.scroll.x, 0.0)?
        // Child window was not scrolled
        im_check_eq(ctx, child.scroll.x, 0.0)?
        // Scroll operation happened over child
        im_check(ctx, g.hovered_window == child)?

        // Pause for a while and perform scroll operation when cursor is hovering child. Now child is scrolled.
        sleep_no_skip(ctx, 2.0, 1.0 / 2.0)
        if n == 0 {
            mouse_wheel_x(ctx, -3.0)
        }
        else {
            key_down(ctx, imgui.ImGuiMod_Shift)
            mouse_wheel_y(ctx, -3.0)
            key_up(ctx, imgui.ImGuiMod_Shift)
            yield(ctx)
        }
        im_check_eq(ctx, window.scroll.x, prev_scroll_x)?
        im_check_gt(ctx, child.scroll.x, 0.0)?
        // Still hovering child
        im_check(ctx, g.hovered_window == child)?
    }
    return .Ok
}

// [SECTION] window_scroll_wheel_lock_2

/** Test window scrolling lock (g.WheelingWindow) using mouse wheel over a child window (#3795, #4559). */
window_scroll_wheel_lock_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_scroll_wheel_lock_2",
            gui_func = window_scroll_wheel_lock_2_gui,
            test_func = window_scroll_wheel_lock_2_test,
        }
    )
}

window_scroll_wheel_lock_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[200.0, 200.0], .Always)
    // | ImGuiWindowFlags_AlwaysAutoResize
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_HorizontalScrollbar)

    _ = imgui.button(g, "Button 1")

    _ = imgui.begin_child(g, "Child", f32.[0.0, 200.0], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    _ = imgui.button(g, "Button 2")
    imgui.text(
        g,
        "this is a long line of text. this is a long line of text. this is a long line of text. this is a long line of text. "
    )
    imgui.end_child(g)
    for n in 0..<20 {
        // Upstream: Text("%*s some extra contents", n, ""), n spaces first
        storage : u8[64]
        line := text_buffer.make(storage)
        for i in 0..<n {
            text_buffer.append(&line, " ")
        }
        text_buffer.append(&line, " some extra contents")
        imgui.text_unformatted(g, text_buffer.as_string(&line))
    }
    imgui.end(g)
    return .Ok
}

window_scroll_wheel_lock_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    child :: window_info(ctx, "Test Window/Child").window or_return im_check(ctx, false)
    g :: ctx.ui_context
    imgui.set_scroll_x_window(window, 0)
    imgui.set_scroll_y_window(window, 0)
    imgui.set_scroll_x_window(child, 0)
    imgui.set_scroll_y_window(child, 0)
    yield(ctx)

    set_ref(ctx, "Test Window")
    im_check_eq(ctx, window.scroll, f32.[0.0, 0.0])?
    im_check_eq(ctx, child.scroll, f32.[0.0, 0.0])?

    // Test horizontal scroll
    mouse_move(ctx, "**/Button 2")
    // FIXME
    mouse_wheel_x(ctx, -10.0)
    yield(ctx)
    im_check_eq(ctx, window.scroll.x, 0.0)?
    im_check_gt(ctx, child.scroll.x, 0.0)?
    im_check(ctx, g.wheeling_window == child)?

    // Verify we are locked
    mouse_wheel_y(ctx, 1.0)
    im_check_eq(ctx, window.scroll.y, 0.0)?
    im_check_eq(ctx, child.scroll.y, 0.0)?
    im_check(ctx, g.wheeling_window == child)?
    sleep_no_skip(ctx, 2.0, 0.5)
    im_check(ctx, g.wheeling_window == null)?
    imgui.set_scroll_x_window(child, 0)
    imgui.set_scroll_y_window(window, 0)
    yield(ctx)

    // Test ambiguous scrolling (#3795, #4459)
    im_check_eq(ctx, window.scroll.y, 0.0)?
    mouse_wheel(ctx, f32.[1.0, -10.0])
    /*
     * im_check_eq(ctx, window.scroll.y, 0.0)? // This assume that MouseWheel() only did a single Yield() after
     * injecting value, might change.
     */
    yield(ctx)
    im_check_gt(ctx, window.scroll.y, 0.0)?

    imgui.set_scroll_x_window(child, 0)
    imgui.set_scroll_y_window(window, 0)
    sleep_no_skip(ctx, 2.0, 0.5)
    im_check(ctx, g.wheeling_window == null)?
    mouse_move(ctx, "**/Button 2")
    mouse_wheel(ctx, f32.[-10.0, 1.0])
    /*
     * im_check_eq(ctx, child.scroll.x, 0.0)? // This assume that MouseWheel() only did a single Yield() after
     * injecting value, might change.
     */
    yield(ctx)
    im_check_gt(ctx, child.scroll.x, 0.0)?

    /*
     * Test for trashed inertia (#3795)
     * "When you scroll quickly with the touchpad and "lift" your fingers, the "virtual" wheel still
     * has inertial, which should probably NOT "reset" the timer to full 0.8s WHEN the "inertial" did
     * NOT have any visible effect (scrolling past limit): because when an user did scroll, if the
     * inertia "continues" to ... "non"-scrolling, then the user probably expects a quick "scrolling
     * on another axe" to execute. which will not if the previous axis was still locked."
     */
    imgui.set_scroll_x_window(child, 0)
    imgui.set_scroll_y_window(window, 0)
    sleep_no_skip(ctx, 2.0, 0.5)
    mouse_wheel_y(ctx, -1.0)
    yield(ctx)
    mouse_wheel_y(ctx, -0.1)
    im_check(ctx, g.wheeling_window == window)?
    yield(ctx)
    timer0 :: g.wheeling_window_release_timer
    sleep_no_skip(ctx, timer0 * 0.9, timer0 * 0.9)
    for n in 0..<20 {
        /*
         * Value tuned so we can watch the timer reducing down from WINDOWS_MOUSE_WHEEL_SCROLL_LOCK_TIMER
         * - Each wheeling raise the timer by 0.05 * WINDOWS_MOUSE_WHEEL_SCROLL_LOCK_TIMER
         * - Each yield() + sleep reduces it, normally with those values the decrease should be larger than the
         *   increase.
         */
        mouse_wheel_y(ctx, -0.05)
        log_debug(ctx, "WheelingWindowReleaseTimer = %{.3} after wheeling", g.wheeling_window_release_timer)
        sleep_no_skip(ctx, 0.05, 0.05)
        yield(ctx)
    }
    timer1 :: g.wheeling_window_release_timer
    im_check(ctx, timer1 < timer0)?
    im_check(ctx, timer1 == 0.0)?
    im_check(ctx, g.wheeling_window == null)?
    im_check_gt(ctx, window.scroll.y, 0.0)?
    // FIXME
    mouse_wheel_x(ctx, -10.0)
    yield(ctx)
    /*
     * im_check(ctx, g.wheeling_window == child)? // Incorrectly assumed that cursor was overchild before using
     * MouseWheelX()
     */
    im_check(ctx, g.wheeling_window != null)?
    return .Ok
}

// [SECTION] window_move

/*
 * Test window moving. The #test can't be named window_move, upstream's name, as the driver's WindowMove is.
 */
window_move_suite_test #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "window", name = "window_move", gui_func = window_move_gui, test_func = window_move_test}
    )
}

window_move_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[0, 0])
    _ = imgui.begin(g, "Movable Window", flags = NO_SAVED)
    imgui.text_unformatted(g, "Lorem ipsum dolor sit amet")
    imgui.end(g)
    return .Ok
}

window_move_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    viewport_pos :: main_viewport_pos(g)
    window :: get_window_by_ref(ctx, "Movable Window") or_return im_check(ctx, false)
    // Upstream checks the hovered viewport too, with ImGuiBackendFlags_HasMouseHoveredViewport: there's one viewport
    window_move(ctx, "Movable Window", viewport_pos + f32.[0, 0])
    im_check(ctx, window.pos == viewport_pos + f32.[0, 0])?
    window_move(ctx, "Movable Window", viewport_pos + f32.[100, 0])
    im_check(ctx, window.pos == viewport_pos + f32.[100, 0])?
    window_move(ctx, "Movable Window", viewport_pos + f32.[50, 100])
    im_check(ctx, window.pos == viewport_pos + f32.[50, 100])?
    return .Ok
}

// [SECTION] window_pos_pivot

/** Test explicit window positioning. */
window_pos_pivot #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.IMGUI_POPUPS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_pos_pivot",
            gui_func = window_pos_pivot_gui,
            test_func = window_pos_pivot_test,
        }
    )
}

window_pos_pivot_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if vars.show_window_1 == false {
        return .Ok
    }
    imgui.set_next_window_size(g, f32.[0, 0])
    imgui.set_next_window_pos(g, vars.pos, vars.cond, vars.pivot)
    _ = imgui.begin(g, "Movable Window", flags = NO_SAVED)
    imgui.text_unformatted(g, "Lorem ipsum dolor sit amet")
    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "Pivot Popup", imgui.ImGuiPopupFlags_None)
    }
    imgui.set_next_window_pos(g, vars.pos, vars.cond, vars.pivot)
    if imgui.begin_popup_modal(g, "Pivot Popup", null, imgui.ImGuiWindowFlags_AlwaysAutoResize | NO_SAVED) {
        imgui.text_unformatted(g, "Lorem ipsum dolor sit amet")
        if imgui.button(g, "Close") {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

window_pos_pivot_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    vars.show_window_1 = true
    vars.cond = .Always
    yield(ctx)

    window :: get_window_by_ref(ctx, "Movable Window") or_return im_check(ctx, false)
    // Test all pivot combinations.
    for n in 0..<4 {
        // Test collapsed and uncollapsed windows.
        for c in 0..<2 {
            // Ensure window is tested within a visible viewport.
            vars.pos = main_viewport_pos(g) + window.size + f32.[1, 1]
            vars.pivot = f32.[if (n & 1) != 0 { 1.0 } else { 0.0 }, if (n & 2) != 0 { 1.0 } else { 0.0 }]
            /*
             * Because initial vars.Pos is unset, during warm up frames viewport will create its own viewport hence
             * fast switches... we could avoid it by initializing vars.Pos
             */
            yield(ctx, 2)
            window_collapse(ctx, "", c != 0)
            yield(ctx)
            im_check_eq(ctx, window.pos, vars.pos - window.size * vars.pivot)?
        }
    }

    // Verify conditional
    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    vars.cond = .Appearing
    vars.pos = viewport.pos + viewport.size * 0.5
    vars.pivot = f32.[0.0, 0.0]
    yield(ctx)
    im_check(ctx, imgui.im_length_sqr(window.pos - vars.pos) > 1.0)?
    vars.show_window_1 = false
    yield(ctx)
    vars.show_window_1 = true
    yield(ctx)
    im_check(ctx, imgui.im_length_sqr(window.pos - vars.pos) <= 1.0)?

    // A conditional pivot request must survive size measurement on each popup opening. (#9568)
    window_collapse(ctx, "Movable Window", false)
    vars.cond = .Appearing
    vars.pivot = f32.[1.0, 1.0]
    popup_pos := imgui.ImVec2.[f32.[0, 0], f32.[0, 0]]
    expected_pos := imgui.ImVec2.[f32.[0, 0], f32.[0, 0]]
    for n in 0..<2 {
        item_click(ctx, "//Movable Window/Open Popup")
        yield(ctx, 2)
        popup :: get_window_by_ref(ctx, "Pivot Popup") or_return im_check(ctx, false)
        popup_pos[n] = popup.pos
        expected_pos[n] = vars.pos - popup.size * vars.pivot
        item_click(ctx, "//Pivot Popup/Close")
    }
    for n in 0..<2 {
        im_check_eq_no_ret(ctx, popup_pos[n], expected_pos[n])
    }
    return .Ok
}

// [SECTION] window_resizing

/** A drag window_resizing does, and what it expects of it. */
WindowResizingData :: struct {
    /** window->Pos + window->Size * grab_pos */
    grab_pos    : imgui.ImVec2,
    drag_dir    : imgui.ImVec2,
    expect_pos  : imgui.ImVec2,
    expect_size : imgui.ImVec2,
}

/** Test window resizing from edges and corners. */
window_resizing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_resizing",
            gui_func = window_resizing_gui,
            test_func = window_resizing_test,
        }
    )
}

window_resizing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    g.style.window_min_size = f32.[10, 10]
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED | imgui.ImGuiWindowFlags_NoCollapse)
    imgui.text_unformatted(g, "Lorem ipsum dolor sit amet")
    imgui.end(g)
    return .Ok
}

window_resizing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    test_datas :: WindowResizingData.[
        // From top edge go up
        WindowResizingData.{
            grab_pos = f32.[0.5, 0],
            drag_dir = f32.[0, -10],
            expect_pos = f32.[100, 90],
            expect_size = f32.[200, 60],
        },
        // From top-right corner, no resize, window is moved
        WindowResizingData.{
            grab_pos = f32.[1, 0],
            drag_dir = f32.[10, -10],
            expect_pos = f32.[110, 90],
            expect_size = f32.[200, 50],
        },
        // From right edge go right
        WindowResizingData.{
            grab_pos = f32.[1, 0.5],
            drag_dir = f32.[10, 0],
            expect_pos = f32.[100, 100],
            expect_size = f32.[210, 50],
        },
        // From bottom-right corner go right-down
        WindowResizingData.{
            grab_pos = f32.[1, 1],
            drag_dir = f32.[10, 10],
            expect_pos = f32.[100, 100],
            expect_size = f32.[210, 60],
        },
        // From bottom edge go down
        WindowResizingData.{
            grab_pos = f32.[0.5, 1],
            drag_dir = f32.[0, 10],
            expect_pos = f32.[100, 100],
            expect_size = f32.[200, 60],
        },
        // From bottom-left corner go left-down
        WindowResizingData.{
            grab_pos = f32.[0, 1],
            drag_dir = f32.[-10, 10],
            expect_pos = f32.[90, 100],
            expect_size = f32.[210, 60],
        },
        // From left edge go left
        WindowResizingData.{
            grab_pos = f32.[0, 0.5],
            drag_dir = f32.[-10, 0],
            expect_pos = f32.[90, 100],
            expect_size = f32.[210, 50],
        },
        // From left-top edge, no resize, window is moved
        WindowResizingData.{
            grab_pos = f32.[0, 0],
            drag_dir = f32.[-10, -10],
            expect_pos = f32.[90, 90],
            expect_size = f32.[200, 50],
        }
    ]

    dock_clear(ctx, "Test Window")

    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    for test_data in test_datas {
        imgui.set_window_pos_window(g, window, f32.[100, 100], .None)
        imgui.set_window_size_window(g, window, f32.[200, 50], .None)
        yield(ctx)
        mouse_set_viewport(ctx, window)
        mouse_move_to_pos(ctx, window.pos + (window.size - f32.[1.0, 1.0]) * test_data.grab_pos)
        mouse_drag_with_delta(ctx, test_data.drag_dir)
        im_check_eq(ctx, window.size, test_data.expect_size)?
        im_check_eq(ctx, window.pos, test_data.expect_pos)?
    }
    return .Ok
}

// [SECTION] window_size_with_nav_handles

/** window_size_with_nav_handles' variables. */
NavResizeVars :: struct {
    mask     : i32 = 0xFF,
    anchored : bool,
    square   : bool,
    pivot    : imgui.ImVec2,
}

/** A case of window_size_with_nav_handles. */
NavResizeTestData :: struct {
    mask : i32,
    axes : i32,
    corner : imgui.ImVec2,
    /** 0: none, 1: center, 2: opposite corner. */
    anchor_mode : i32,
    square : i32,
}

/** Gamepad resizing follows the available mouse handles, including their direction and anchor. */
window_size_with_nav_handles #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED && imgui.IMGUI_NAVIGATION_PORTED && DRIVER_INPUT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_size_with_nav_handles",
            gui_func = window_size_with_nav_handles_gui,
            test_func = window_size_with_nav_handles_test,
        },
        NavResizeVars.{}
    )
}

/** window_size_with_nav_handles' size callback: square. */
window_size_with_nav_handles_callback :: fn(data : ptr[mut imgui.ImGuiSizeCallbackData]) {
    if data.resize_axis_mask == 2 {
        data.desired_size.x = data.desired_size.y
    }
    else {
        data.desired_size.y = data.desired_size.x
    }
}

window_size_with_nav_handles_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavResizeVars](ctx)
    imgui.set_next_window_allow_resize_flags(g, vars.mask)
    if vars.anchored {
        imgui.set_next_window_pos(g, main_viewport_pos(g) + f32.[800, 500], .Always, vars.pivot)
    }
    if vars.square {
        imgui.set_next_window_size_constraints(
            g,
            f32.[0, 0],
            f32.[imgui.FLT_MAX, imgui.FLT_MAX],
            window_size_with_nav_handles_callback,
            null
        )
    }
    _ = imgui.begin(
        g,
        "Test Window",
        flags = NO_SAVED | imgui.ImGuiWindowFlags_NoMove | imgui.ImGuiWindowFlags_NoScrollbar
    )
    imgui.dummy(g, f32.[40, 40])
    imgui.end(g)
    return .Ok
}

window_size_with_nav_handles_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavResizeVars](ctx)
    window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)
    // Set it to true to test every anchor/constraint combination.
    full_matrix :: false
    test_datas :: NavResizeTestData.[
        // Left: reversed X direction.
        NavResizeTestData.{mask = 0x01, axes = 1, corner = f32.[0, 1], anchor_mode = 0, square = 0},
        // Right: center anchor, square.
        NavResizeTestData.{mask = 0x02, axes = 1, corner = f32.[1, 1], anchor_mode = 1, square = 1},
        // Top: reversed Y direction, square.
        NavResizeTestData.{mask = 0x04, axes = 2, corner = f32.[1, 0], anchor_mode = 0, square = 1},
        // Bottom: center anchor.
        NavResizeTestData.{mask = 0x08, axes = 2, corner = f32.[1, 1], anchor_mode = 1, square = 0},
        // Top-left: center anchor, square.
        NavResizeTestData.{mask = 0x10, axes = 3, corner = f32.[0, 0], anchor_mode = 1, square = 1},
        // Top-right: opposite corner anchor, square.
        NavResizeTestData.{mask = 0x20, axes = 3, corner = f32.[1, 0], anchor_mode = 2, square = 1},
        // Bottom-left: square without explicit anchor.
        NavResizeTestData.{mask = 0x40, axes = 3, corner = f32.[0, 1], anchor_mode = 0, square = 1},
        // Bottom-right: unconstrained.
        NavResizeTestData.{mask = 0x80, axes = 3, corner = f32.[1, 1], anchor_mode = 0, square = 0},
        // Prefer right/bottom borders.
        NavResizeTestData.{mask = 0x0F, axes = 3, corner = f32.[1, 1], anchor_mode = 2, square = 1},
        // Prefer bottom-right grip.
        NavResizeTestData.{mask = 0xFF, axes = 3, corner = f32.[1, 1], anchor_mode = 2, square = 1},
        // No handles: neither axis resizes.
        NavResizeTestData.{mask = 0x00, axes = 0, corner = f32.[1, 1], anchor_mode = 0, square = 0}
    ]
    signs :: f32.[-1, 1]
    // Only test gamepad input: entering keyboard resize mode through Ctrl+Tab is awkward.
    set_input_mode(ctx, .Gamepad)
    window_focus_id(ctx, window.id)
    key_down(ctx, key(imgui.ImGuiKey_NavGamepadMenu))
    im_check(ctx, g.nav_windowing_target == window)?
    for test_data in test_datas {
        for anchor_mode in 0..<3 {
            for square in 0..<2 {
                for axis in 0..<2 {
                    for sign in signs {
                        if !full_matrix
                            && (cast[i32](anchor_mode) != test_data.anchor_mode
                                || cast[i32](square) != test_data.square) {
                            continue
                        }
                        log_debug(
                            ctx,
                            "## Mask 0x%{02X}, anchor %, square %, axis %, direction %",
                            test_data.mask,
                            anchor_mode,
                            square,
                            axis,
                            sign
                        )
                        vars.mask = test_data.mask
                        vars.anchored = anchor_mode != 0
                        vars.pivot = if anchor_mode == 1 { f32.[0.5, 0.5] } else { f32.[1, 1] - test_data.corner }
                        vars.square = square != 0
                        imgui.set_window_pos_window(g, window, main_viewport_pos(g) + f32.[300, 250], .None)
                        initial_size :: f32.[240, if square != 0 { 240.0 } else { 200.0 }]
                        imgui.set_window_size_window(g, window, initial_size, .None)
                        yield(ctx, 2)
                        expected_pivot := if vars.anchored { vars.pivot } else { f32.[1, 1] - test_data.corner }
                        if !vars.anchored && (vars.mask & 0xF0) == 0 {
                            expected_pivot[if axis == 0 { 1 } else { 0 }] = 0.0
                        }
                        expected_anchor :: window.pos + initial_size * expected_pivot
                        k :: if axis == 0 {
                            if sign < 0 {
                                imgui.ImGuiKey.GamepadDpadLeft
                            }
                            else {
                                imgui.ImGuiKey.GamepadDpadRight
                            }
                        }
                        else {
                            if sign < 0 {
                                imgui.ImGuiKey.GamepadDpadUp
                            }
                            else {
                                imgui.ImGuiKey.GamepadDpadDown
                            }
                        }
                        key_down(ctx, key(k))
                        // Resizing accumulates elapsed time, not frames.
                        sleep_no_skip(ctx, 1.0 / 60.0, 1.0 / 60.0)
                        enabled :: (test_data.axes & (1 << cast[u32](axis))) != 0
                        im_check_eq(ctx, imgui.is_window_resizing_manual(window), enabled)?
                        if enabled {
                            im_check_gt(
                                ctx,
                                (window.size[axis] - initial_size[axis])
                                    * sign
                                    * (if test_data.corner[axis] == 0 { -1.0 } else { 1.0 }),
                                0.0
                            )?
                            im_check_ge(ctx, window.resize_handle_held, cast[i8](0))?
                            im_check(ctx, (vars.mask & (1 << cast[u32](window.resize_handle_held))) != 0)?
                        }
                        else {
                            im_check_eq(ctx, window.size, initial_size)?
                        }
                        im_check_eq(
                            ctx,
                            window.pos,
                            imgui.im_trunc_vec2(expected_anchor - window.size * expected_pivot)
                        )?
                        im_check_eq(
                            ctx,
                            window.size[if axis == 0 { 1 } else { 0 }],
                            if square != 0 { window.size[axis] } else { initial_size[if axis == 0 { 1 } else { 0 }] }
                        )?
                        key_up(ctx, key(k))
                        released_size :: window.size
                        yield(ctx, 2)
                        im_check_eq(ctx, window.size, released_size)?
                        im_check(ctx, !imgui.is_window_resizing_manual(window))?
                    }
                }
            }
        }
    }
    // Left/top borders must remain reachable when shrinking a window extending beyond the viewport.
    vars.anchored = false
    vars.square = false
    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    for axis in 0..<2 {
        vars.mask = if axis == 0 { 1 << cast[u32](imgui.ImGuiDir.Left) } else { 1 << cast[u32](imgui.ImGuiDir.Up) }
        pos := viewport.work_pos + f32.[300, 250]
        pos[axis] = viewport.work_pos[axis] + viewport.work_size[axis] - 40.0
        imgui.set_window_pos_window(g, window, pos, .None)
        imgui.set_window_size_window(g, window, f32.[240, 200], .None)
        yield(ctx, 2)
        k :: if axis == 0 { imgui.ImGuiKey.GamepadDpadRight } else { imgui.ImGuiKey.GamepadDpadDown }
        key_down(ctx, key(k))
        sleep_no_skip(ctx, 0.5, 1.0 / 60.0)
        im_check_lt(ctx, window.pos[axis], viewport.work_pos[axis] + viewport.work_size[axis])?
        clamped_size :: window.size
        yield(ctx, 4)
        im_check_eq(ctx, window.size, clamped_size)?
        key_up(ctx, key(k))
    }
    key_up(ctx, key(imgui.ImGuiKey_NavGamepadMenu))
    return .Ok
}

// [SECTION] window_title_animation

/** Test animated window title. Use ImGuiWindowFlags_UnsavedDocument for dumb coverage purpose only. */
window_title_animation #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.IMGUI_NAVIGATION_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_title_animation",
            gui_func = window_title_animation_gui,
            test_func = window_title_animation_test,
        }
    )
}

window_title_animation_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    storage : u8[64]
    name := text_buffer.make(storage)
    text_buffer.append_format(&name, "Frame %###Test Window", imgui.get_frame_count(g))
    _ = imgui.begin(g, text_buffer.as_string(&name), flags = NO_SAVED | imgui.ImGuiWindowFlags_UnsavedDocument)
    imgui.text_unformatted(g, "Lorem ipsum dolor sit amet")
    imgui.end(g)
    return .Ok
}

window_title_animation_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window :: get_window_by_ref(ctx, "###Test Window") or_return im_check_silent(ctx, false)

    /*
     * Open window switcher (CTRL+TAB).
     * Hold CTRL down
     */
    key_down(ctx, g.config_nav_windowing_key_next & imgui.ImGuiMod_Mask_)
    key_press(ctx, g.config_nav_windowing_key_next & ~imgui.ImGuiMod_Mask_)
    sleep_no_skip(ctx, 0.3, 1.0 / 60.0)
    for i in 0..<2 {
        storage : u8[64]
        window_name := text_buffer.make(storage)
        text_buffer.append_format(&window_name, "Frame %###Test Window", g.frame_count)
        // Verify window->Name gets updated.
        im_check_eq_no_ret(ctx, imgui.window_name(window), text_buffer.as_string(&window_name))
        yield(ctx)
    }
    key_up(ctx, g.config_nav_windowing_key_next & imgui.ImGuiMod_Mask_)
    return .Ok
}

// [SECTION] window_appearing

/** window_appearing's states: what the GUI function shows. */
WindowAppearingState :: enum #backed_by(u32) {
    Hidden,
    ShowWindow,
    ShowWindowSetSize,
    ShowWindowAutoSize,
    ShowTooltip,
    ShowPopup,
    ShowMax_,
}

/** window_appearing's variables. */
WindowAppearingVars :: struct {
    state           : WindowAppearingState = .Hidden,
    show_frame      : i32                  = -1,
    appearing_frame : i32                  = -1,
    appearing_count : i32,
}

/** Test window appearing state. */
window_appearing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_TOOLTIPS_PORTED && imgui.IMGUI_POPUPS_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_appearing",
            gui_func = window_appearing_gui,
            test_func = window_appearing_test,
        },
        WindowAppearingVars.{}
    )
}

window_appearing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[WindowAppearingVars](ctx)
    if vars.state == .Hidden {
        return .Ok
    }

    if vars.state == .ShowWindow {
        _ = imgui.begin(g, "Appearing Window 1", null, NO_SAVED)
    }
    else if vars.state == .ShowWindowSetSize {
        imgui.set_next_window_size(g, f32.[100, 100])
        _ = imgui.begin(g, "Appearing Window 2", null, NO_SAVED)
    }
    else if vars.state == .ShowWindowAutoSize {
        _ = imgui.begin(g, "Appearing Window 3", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    }
    else if vars.state == .ShowTooltip {
        _ = imgui.begin_tooltip(g)
    }
    else if vars.state == .ShowPopup {
        if vars.show_frame == -1 {
            _ = imgui.open_popup(g, "##popup", imgui.ImGuiPopupFlags_None)
        }
        _ = imgui.begin_popup(g, "##popup", imgui.ImGuiWindowFlags_None)
    }
    else {
        assert(false, "a state window_appearing shows")
    }

    imgui.text(g, "Some text")
    if vars.show_frame == -1 {
        vars.show_frame = ctx.frame_count
    }
    if imgui.is_window_appearing(g) {
        vars.appearing_count += 1
        vars.appearing_frame = ctx.frame_count
    }

    if vars.state == .ShowWindow || vars.state == .ShowWindowSetSize || vars.state == .ShowWindowAutoSize {
        imgui.end(g)
    }
    else if vars.state == .ShowTooltip {
        imgui.end_tooltip(g)
    }
    else if vars.state == .ShowPopup {
        imgui.end_popup(g)
    }
    return .Ok
}

window_appearing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[WindowAppearingVars](ctx)

    // FIXME-TESTS: Test using a viewport window.
    variant_names :: string.["", "Window", "WindowSetSize", "WindowAutoSize", "Tooltip", "Popup"]
    for variant in cast[u32](WindowAppearingState.Hidden) + 1..<cast[u32](WindowAppearingState.ShowMax_) {
        log_debug(ctx, "Test variant: %", variant_names[variant])
        vars.state = cast[WindowAppearingState](variant)
        vars.show_frame = -1
        vars.appearing_frame = -1
        vars.appearing_count = 0
        // Verify that IsWindowAppearing() only triggers on very first frame.
        yield(ctx)
        im_check_eq(ctx, vars.appearing_count, 1)?
        im_check_ne(ctx, vars.show_frame, -1)?
        im_check_eq(ctx, vars.show_frame, vars.appearing_frame)?
        yield(ctx, 5)
        im_check_eq(ctx, vars.appearing_count, 1)?
        im_check_ne(ctx, vars.show_frame, -1)?
        im_check_eq(ctx, vars.show_frame, vars.appearing_frame)?
        vars.state = .Hidden
        yield(ctx)
    }
    return .Ok
}

// [SECTION] window_title_context_menu

/** Test context menus on window titlebar/docked window tab. */
window_title_context_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_NAVIGATION_PORTED
            && imgui.IMGUI_DOCKING_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_title_context_menu",
            gui_func = window_title_context_menu_gui,
            test_func = window_title_context_menu_test,
        }
    )
}

window_title_context_menu_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Window A", &vars.bool_array[0], NO_SAVED)
    if imgui.begin_popup_context_item(g, "Popup A", imgui.ImGuiPopupFlags_None) {
        imgui.text(g, "Context menu")
        imgui.end_popup(g)
    }
    imgui.text_unformatted(g, "Window A")
    imgui.end(g)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Window B", null, NO_SAVED)
    imgui.text_unformatted(g, "Window B")
    imgui.end(g)
    return .Ok
}

window_title_context_menu_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    popup_window_id :: popup_get_window_id(ctx, "//Window A/Popup A")
    window :: get_window_by_ref(ctx, "Window A") or_return im_check(ctx, false)
    set_ref(ctx, "Window A")
    dock_clear(ctx, "Window A", "Window B")
    window_focus(ctx, "//Window A")

    // Titlebar of undocked window
    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "//Window A"))
    mouse_click(ctx, .Right)
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?
    popup_close_all(ctx)

    // Close button of undocked window
    item_click_id(ctx, get_id(ctx, "#CLOSE"), .Right)
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?

    // Collapse button of undocked window
    item_click_id(ctx, get_id(ctx, "#COLLAPSE"), .Right)
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?

    // Context menu with Keyboard Shift+F10 (#8803)
    nav_move_to_id(ctx, get_id(ctx, "#CLOSE"))
    key_press(ctx, imgui.ImGuiMod_Shift | key(.F10))
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?

    nav_move_to_id(ctx, get_id(ctx, "#COLLAPSE"))
    key_press(ctx, imgui.ImGuiMod_Shift | key(.F10))
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?

    dock_into(ctx, "//Window B", "//Window A")

    // Tab of docked window
    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "//Window A"))
    mouse_click(ctx, .Right)
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?
    popup_close_all(ctx)

    // Collapse button of docked window tab
    item_click_id(ctx, get_id(ctx, "#CLOSE"), .Right)
    im_check(ctx, g.nav_window != null)?
    im_check_eq(ctx, nav_window_id(g), popup_window_id)?
    popup_close_all(ctx)

    // Close button of dock node
    dock_node :: window.dock_node or_return im_check(ctx, false)
    item_click_id(ctx, get_id_seed(ctx, "#CLOSE", dock_node.id), .Right)
    im_check(ctx, g.nav_window == window)?
    popup_close_all(ctx)

    // Collapse button of dock node
    item_click_id(ctx, get_id_seed(ctx, "#COLLAPSE", dock_node.id), .Right)
    im_check(ctx, g.nav_window == window)?
    return .Ok
}

// [SECTION] window_appearing_focus

/** Test focusing a window that is appearing. */
window_appearing_focus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_appearing_focus",
            gui_func = window_appearing_focus_gui,
            test_func = window_appearing_focus_test,
        }
    )
}

window_appearing_focus_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if vars.step != 2 {
        window_pos := main_viewport_pos(g)
        if !vars.use_viewports {
            // Inside main viewport
            window_pos += f32.[10, 10]
        }
        else {
            // Outside main viewport
            window_pos -= f32.[10, 10]
        }
        imgui.set_next_window_pos(g, window_pos, .Appearing)
        _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
        imgui.end(g)
    }
    return .Ok
}

window_appearing_focus_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    num_variants := 1
    // Perform same test with a viewport window.
    if (g.io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
        num_variants = 2
    }
    for variant in 0..<num_variants {
        /*
         * This sequence also creates a situation where g.ViewportToPlatformFocus is set to a window with no viewport
         * created and verifies that it is handled correctly.
         */
        vars.use_viewports = variant == 1
        // 1. Submit window.
        vars.step = 1
        yield(ctx)
        // 2. Stop submitting.
        vars.step = 2
        yield(ctx)
        // 3. Submit again.
        vars.step = 3
        yield(ctx)
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Test Window"))?
    }
    return .Ok
}

// [SECTION] window_settings

/** Test a few window settings functions. */
window_settings #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.IMGUI_SETTINGS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "window",
            name = "window_settings",
            flags = ImGuiTestFlags_NoGuiWarmUp,
            gui_func = window_settings_gui,
            test_func = window_settings_test,
        }
    )
}

window_settings_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_pos(g, main_viewport_pos(g) + f32.[101.0, 101.0], .FirstUseEver)
    _ = imgui.begin(g, "Test Window Settings", null, imgui.ImGuiWindowFlags_None)
    imgui.end(g)
    return .Ok
}

window_settings_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.clear_window_settings(g, "Test Window Settings")
    yield(ctx, 2)
    window :: get_window_by_ref(ctx, "//Test Window Settings") or_return im_check(ctx, false)
    im_check_eq(ctx, window.pos, main_viewport_pos(g) + f32.[101.0, 101.0])?
    yield(ctx, 2)

    /*
     * Alter settings and verify saving state
     * This may Yield() so do it after GuiFunc went through
     */
    set_ref(ctx, "//Test Window Settings")
    window_move(ctx, "", window.pos + f32.[10, 10])
    ini_size : usize = 0
    _ = imgui.save_ini_settings_to_memory(g, &ini_size)
    settings :: imgui.find_window_settings_by_window(g, window) or_return im_check(ctx, false)
    // Viewport relative
    im_check_eq(
        ctx,
        f32.[cast[f32](settings.pos[0]), cast[f32](settings.pos[1])],
        f32.[101.0, 101.0] + f32.[10.0, 10.0]
    )?

    // Test clearing settings
    imgui.clear_window_settings(g, "Test Window Settings")
    yield(ctx)
    im_check_eq(ctx, window.pos, main_viewport_pos(g) + f32.[101.0, 101.0])?

    // Verify we don't create additional garbage
    _ = imgui.save_ini_settings_to_memory(g, &ini_size)
    settings_2 :: imgui.find_window_settings_by_window(g, window) or_return im_check(ctx, false)
    im_check(ctx, settings == settings_2)?
    return .Ok
}

// [SECTION] layout_baseline_and_cursormax

/** Test matching LastItemRect.Max/CursorMaxPos. Test text baseline. */
layout_baseline_and_cursormax #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.IMGUI_DEBUG_TOOLS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "layout",
            name = "layout_baseline_and_cursormax",
            gui_func = layout_baseline_and_cursormax_gui,
        }
    )
}

layout_baseline_and_cursormax_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    y : f32 = 0.0

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    style :: imgui.get_style(g)
    window :: imgui.get_current_window(g)
    draw_list :: window.draw_list

    // ItemType_SmallButton, _Button, _Text, _BulletText, _TreeNode, _Selectable, _ImageButton
    item_type_names :: string.["SmallButton", "Button", "Text", "BulletText", "TreeNode", "Selectable", "ImageButton"]

    for item_type_name, item_type in item_type_names {
        for n in 0..<5 {
            log_debug(ctx, "Test '%' variant %", item_type_name, n)

            // Emit button with varying baseline
            y = window.dc.cursor_pos.y
            if n > 0 {
                if n >= 1 && n <= 2 {
                    _ = imgui.small_button(g, "Button")
                }
                else if n >= 3 && n <= 4 {
                    _ = imgui.button(g, "Button", f32.[0, 0])
                }
                imgui.same_line(g)
            }

            label_line_count : i32 = if n == 0 || n == 1 || n == 3 { 1 } else { 2 }

            storage : u8[64]
            label_buffer := text_buffer.make(storage)
            text_buffer.append(&label_buffer, item_type_name)
            text_buffer.append_format(&label_buffer, "%", n)
            if label_line_count != 1 {
                text_buffer.append(&label_buffer, "\nHello")
            }
            label :: text_buffer.as_string(&label_buffer)

            expected_padding : f32 = 0.0
            if item_type == 0 {
                // ItemType_SmallButton
                expected_padding = window.dc.curr_line_text_base_offset
                _ = imgui.small_button(g, label)
            }
            else if item_type == 1 {
                // ItemType_Button
                expected_padding = style.frame_padding.y * 2.0
                _ = imgui.button(g, label, f32.[0, 0])
            }
            else if item_type == 2 {
                // ItemType_Text
                expected_padding = window.dc.curr_line_text_base_offset
                imgui.text(g, "%", label)
            }
            else if item_type == 3 {
                // ItemType_BulletText
                expected_padding = if n <= 2 { 0.0 } else { style.frame_padding.y * 1.0 }
                imgui.bullet_text(g, "%", label)
            }
            else if item_type == 4 {
                // ItemType_TreeNode
                expected_padding = if n <= 2 { 0.0 } else { style.frame_padding.y * 2.0 }
                _ = imgui.tree_node_ex(g, label, imgui.ImGuiTreeNodeFlags_NoTreePushOnOpen)
            }
            else if item_type == 5 {
                // ItemType_Selectable
                /*
                 * FIXME-TESTS: We may want to aim the specificies of Selectable() and not clear ItemSpacing
                 * expected_padding = style.ItemSpacing.y * 0.5f;
                 */
                expected_padding = window.dc.curr_line_text_base_offset
                imgui.push_style_var(g, .ItemSpacing, f32.[0, 0])
                _ = imgui.selectable(g, label, false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
                imgui.pop_style_var(g, 1)
                imgui.spacing(g)
            }
            else if item_type == 6 {
                // ItemType_ImageButton
                expected_padding = style.frame_padding.y * 2.0
                tex_ref := imgui.ImTextureRef.{}
                match g.io.fonts {
                    case Some(atlas) => tex_ref = atlas.tex_ref
                    case None => {}
                }
                _ = imgui.image_button(
                    g,
                    "tex",
                    tex_ref,
                    f32.[100, imgui.get_text_line_height(g) * cast[f32](label_line_count)],
                    f32.[0, 0],
                    f32.[1, 1],
                    f32.[1.0, 0.6, 0.0, 1.0],
                    f32.[1, 1, 1, 1]
                )
            }

            imgui.debug_draw_item_rect(g, imgui.im_col32(255, 0, 0, 200))
            imgui.draw_list_add_line(
                draw_list,
                f32.[window.pos.x, window.dc.cursor_max_pos.y],
                f32.[window.pos.x + window.size.x, window.dc.cursor_max_pos.y],
                imgui.im_col32(255, 255, 0, 100)
            )
            if label_line_count > 1 {
                im_check_eq_no_ret(ctx, window.dc.cursor_max_pos.y, g.last_item_data.rect.max.y)
            }

            current_height :: g.last_item_data.rect.max.y - y
            expected_height :: g.font_size * cast[f32](label_line_count) + expected_padding
            im_check_eq_no_ret(ctx, current_height, expected_height)
        }

        imgui.spacing(g)
    }

    // FIXME-TESTS: Selectable()

    imgui.end(g)
    return .Ok
}

// [SECTION] layout_cursor_max

/** Test CursorMaxPos after SetCursorPos() and NewLine(). */
layout_cursor_max #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(t, ImGuiTest.{category = "layout", name = "layout_cursor_max", gui_func = layout_cursor_max_gui})
}

layout_cursor_max_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    window :: imgui.get_current_window(g)

    im_check_eq(ctx, window.dc.cursor_max_pos.x, window.dc.cursor_start_pos.x)?
    im_check_eq(ctx, window.dc.cursor_max_pos.y, window.dc.cursor_start_pos.y)?

    imgui.set_cursor_pos(g, f32.[200.0, 100.0])
    // See change #5548
    im_check_eq(ctx, window.dc.cursor_max_pos.x, window.dc.cursor_start_pos.x)?
    im_check_eq(ctx, window.dc.cursor_max_pos.y, window.dc.cursor_start_pos.y)?

    imgui.new_line(g)
    im_check_eq(ctx, window.dc.cursor_max_pos.x, window.pos.x + 200.0)?
    im_check_eq(ctx, window.dc.cursor_max_pos.y, window.pos.y + 100.0 + imgui.get_text_line_height(g))?

    imgui.end(g)
    return .Ok
}

// [SECTION] layout_menu_extents

/** layout_menu_extents' variables. */
LayoutMenuExtentsVars :: struct {
    main_out_button : bool,
    menu_avail_size : imgui.ImVec2,
}

/** Test how contents submitted in Menu Layer affect contents size. */
layout_menu_extents #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "layout",
            name = "layout_menu_extents",
            gui_func = layout_menu_extents_gui,
            test_func = layout_menu_extents_test,
        },
        LayoutMenuExtentsVars.{}
    )
}

layout_menu_extents_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[LayoutMenuExtentsVars](ctx)
    _ = imgui.begin(
        g,
        "Test Window",
        null,
        NO_SAVED | imgui.ImGuiWindowFlags_MenuBar | imgui.ImGuiWindowFlags_HorizontalScrollbar
    )

    if imgui.begin_menu_bar(g) {
        vars.menu_avail_size = imgui.get_content_region_avail(g)
        _ = imgui.button(g, "Menu Button", f32.[400.0, 0.0])
        imgui.end_menu_bar(g)
    }
    imgui.text(g, "Hi")
    if vars.main_out_button {
        _ = imgui.button(g, "Main button", f32.[500.0, 500.0])
    }
    imgui.end(g)
    return .Ok
}

layout_menu_extents_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[LayoutMenuExtentsVars](ctx)
    style :: imgui.get_style(ctx.ui_context)

    set_ref(ctx, "Test Window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    scroll_to_x(ctx, "", 0.0)

    // Auto-resize uses ContentSizeIdeal which is similar to ContentSize but doesn't affect scrolling range.
    vars.main_out_button = false
    window_resize(ctx, "", f32.[100.0, 100.0])
    // Auto-resize up
    window_resize(ctx, "", f32.[-1.0, -1.0])
    im_check_eq(ctx, window.size.x, 400.0 + style.window_padding.x * 2.0)?

    window_resize(ctx, "", f32.[600.0, 100.0])
    // Auto-resize down
    window_resize(ctx, "", f32.[-1.0, -1.0])
    im_check_eq(ctx, window.size.x, 400.0 + style.window_padding.x * 2.0)?
    im_check_eq(ctx, vars.menu_avail_size.x, 400.0)?

    vars.main_out_button = true
    yield(ctx, 2)
    im_check_eq(ctx, window.content_size.x, 500.0)?
    im_check_ge(ctx, window.content_size.y, 500.0)?
    im_check(ctx, window.scrollbar_x && window.scrollbar_y)?

    // Check that absolute position of menu contents doesn't interfere with main layer scrolling and contents size
    scroll_max_x :: window.scroll_max.x
    scroll_to_x(ctx, "", window.scroll_max.x)
    im_check_eq(ctx, window.content_size.x, 500.0)?
    im_check_eq(ctx, window.scroll_max.x, scroll_max_x)?

    // Auto-resize up
    window_resize(ctx, "", f32.[-1.0, -1.0])
    im_check_eq(ctx, window.size.x, 500.0 + style.window_padding.x * 2.0)?

    yield(ctx, 3)
    return .Ok
}

// [SECTION] layout_sameline_cursorpos

/** Test SameLine() + SetCursorPos() mixup. */
layout_sameline_cursorpos #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_COLOR_PORTED && imgui.WIDGETS_LAYOUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{category = "layout", name = "layout_sameline_cursorpos", gui_func = layout_sameline_cursorpos_gui}
    )
}

layout_sameline_cursorpos_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)
    {
        _ = imgui.begin(g, "Test Window 0", null, NO_SAVED)
        window :: imgui.get_current_window(g)

        imgui.text(g, "First line")
        y1 := window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        imgui.same_line(g)
        imgui.set_cursor_pos_y(g, imgui.get_cursor_pos_y(g) + 40.0)
        imgui.text(g, "Hello")
        y2 := window.dc.cursor_pos.y
        im_check_eq_no_ret(ctx, y2 - y1, 100.0 + style.item_spacing.y)
        imgui.text(g, "Again")

        imgui.separator(g)

        imgui.text(g, "First line")
        y1 = window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah2", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[20, 20])
        imgui.same_line(g)
        imgui.set_cursor_pos_y(g, imgui.get_cursor_pos_y(g) + 10.0)
        _ = imgui.color_button(g, "blah2", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        y2 = window.dc.cursor_pos.y
        im_check_eq_no_ret(ctx, y2 - y1, 110.0 + style.item_spacing.y)
        imgui.text(g, "Again")
        imgui.end(g)
    }

    {
        _ = imgui.begin(g, "Test Window 1", null, NO_SAVED)
        window :: imgui.get_current_window(g)

        imgui.text(g, "First line 1")
        y1 :: window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        imgui.same_line(g)
        imgui.set_cursor_pos_y(g, imgui.get_cursor_pos_y(g) + 20.0)
        _ = imgui.color_button(g, "blah2", f32.[1, 0.5, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[36, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 + 20.0)?
        imgui.same_line(g)
        _ = imgui.color_button(g, "blah3", f32.[1, 1, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[16, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1)?
        /*
         * ImGui::Text("Hello");
         * Test::s_Model.ShowPreviousLine();
         */
        imgui.separator(g)
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 + 100.0 + style.item_spacing.y)?
        imgui.text(g, "Another line 1")
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
        window :: imgui.get_current_window(g)

        imgui.text(g, "First line 2")
        y1 :: window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        imgui.same_line(g)
        imgui.set_cursor_pos_y(g, imgui.get_cursor_pos_y(g) - 20.0)
        _ = imgui.color_button(g, "blah2", f32.[1, 0.5, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[36, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 - 20.0)?
        imgui.same_line(g)
        _ = imgui.color_button(g, "blah3", f32.[1, 1, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[16, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1)?
        /*
         * ImGui::Text("Hello");
         * ImGui::s_Model.ShowPreviousLine();
         */
        imgui.separator(g)
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 + 100.0 + style.item_spacing.y)?
        imgui.text(g, "Another line 2")
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "Test Window 3", null, NO_SAVED)
        window :: imgui.get_current_window(g)

        imgui.text(g, "First line 3")
        y1 :: window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        imgui.set_cursor_screen_pos(
            g,
            f32.[imgui.get_item_rect_max(g).x + style.item_spacing.x, imgui.get_item_rect_min(g).y + 20.0]
        )
        _ = imgui.color_button(g, "blah2", f32.[1, 0.5, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[36, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 + 20.0)?
        imgui.same_line(g)
        _ = imgui.color_button(g, "blah3", f32.[1, 1, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[16, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 + 20.0)?
        /*
         * ImGui::Text("Hello");
         * ImGui::s_Model.ShowPreviousLine();
         */
        imgui.separator(g)
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 + 20.0 + 16.0 + style.item_spacing.y)?
        imgui.text(g, "Another line 3")
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "Test Window 4", null, NO_SAVED)
        window :: imgui.get_current_window(g)

        imgui.text(g, "First line 4")
        y1 :: window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        imgui.set_cursor_screen_pos(
            g,
            f32.[imgui.get_item_rect_max(g).x + style.item_spacing.x, imgui.get_item_rect_min(g).y - 20.0]
        )
        _ = imgui.color_button(g, "blah2", f32.[1, 0.5, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[36, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 - 20.0)?
        imgui.same_line(g)
        _ = imgui.color_button(g, "blah3", f32.[1, 1, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[16, 16])
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 - 20.0)?
        /*
         * ImGui::Text("Hello");
         * ImGui::s_Model.ShowPreviousLine();
         */
        imgui.separator(g)
        im_check_eq(ctx, imgui.get_item_rect_min(g).y, y1 - 20.0 + 16.0 + style.item_spacing.y)?
        imgui.text(g, "Another line 4")
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "Test Window 5", null, NO_SAVED)
        window :: imgui.get_current_window(g)

        y1 :: window.dc.cursor_pos.y
        _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
        imgui.same_line(g)
        imgui.set_cursor_pos_y(g, imgui.get_cursor_pos_y(g) + 50.0)
        imgui.begin_group(g)
        im_check_eq(ctx, imgui.get_cursor_screen_pos(g).y, y1 + 50.0)?
        imgui.text(g, "Text in Group")
        imgui.end_group(g)
        y2 :: window.dc.cursor_pos.y
        imgui.text(g, "Another line 5")
        im_check_eq(ctx, y2, y1 + 100.0 + style.item_spacing.y)?
        imgui.end(g)
    }
    return .Ok
}

// [SECTION] layout_align_to_frame_padding

/** Test AlignTextToFramePadding() function. */
layout_align_to_frame_padding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "layout",
            name = "layout_align_to_frame_padding",
            gui_func = layout_align_to_frame_padding_gui,
        }
    )
}

layout_align_to_frame_padding_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    window :: imgui.get_current_window(g)

    y1 := window.dc.cursor_pos.y
    imgui.text(g, "Hello 1")
    y2 := window.dc.cursor_pos.y
    im_check_eq_no_ret(ctx, y2 - y1, imgui.get_text_line_height_with_spacing(g))

    y1 = window.dc.cursor_pos.y
    imgui.align_text_to_frame_padding(g)
    imgui.text(g, "Hello 2")
    y2 = window.dc.cursor_pos.y
    im_check_eq_no_ret(ctx, y2 - y1, imgui.get_frame_height_with_spacing(g))

    y1 = window.dc.cursor_pos.y
    imgui.align_text_to_frame_padding(g)
    imgui.align_text_to_frame_padding(g)
    imgui.align_text_to_frame_padding(g)
    imgui.text(g, "Hello 3")
    y2 = window.dc.cursor_pos.y
    im_check_eq_no_ret(ctx, y2 - y1, imgui.get_frame_height_with_spacing(g))

    imgui.text(g, "Hello 4")
    imgui.end(g)
    return .Ok
}

// [SECTION] layout_newline

/** Test NewLine() function. */
layout_newline #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_COLOR_PORTED && imgui.WIDGETS_LAYOUT_PORTED
    )?
    return run_test(t, ImGuiTest.{category = "layout", name = "layout_newline", gui_func = layout_newline_gui})
}

layout_newline_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    style :: imgui.get_style(g)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    window :: imgui.get_current_window(g)

    imgui.text(g, "1")
    y1 := window.dc.cursor_pos.y
    // New line on empty line = use font size
    imgui.new_line(g)
    y2 := window.dc.cursor_pos.y
    im_check_eq(ctx, y2 - y1, imgui.get_text_line_height_with_spacing(g))?

    y1 = window.dc.cursor_pos.y
    _ = imgui.color_button(g, "blah", f32.[1, 0, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[100, 100])
    imgui.same_line(g)
    imgui.new_line(g)
    y2 = window.dc.cursor_pos.y
    im_check_eq(ctx, y2 - y1, 100.0 + style.item_spacing.y)?
    imgui.text(g, "3")

    y1 = window.dc.cursor_pos.y
    _ = imgui.color_button(g, "blah", f32.[0, 1, 0, 1], imgui.ImGuiColorEditFlags_None, f32.[5, 5])
    imgui.same_line(g)
    imgui.new_line(g)
    y2 = window.dc.cursor_pos.y
    im_check_eq(ctx, y2 - y1, 5.0 + style.item_spacing.y)?
    imgui.text(g, "4")

    imgui.end(g)
    return .Ok
}

// [SECTION] layout_group_status_query

/**
 * Test EndGroup() report/merging of item status (#9028 and many more?). FIXME-TESTS: need many more tests for groups.
 */
layout_group_status_query #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "layout",
            name = "layout_group_status_query",
            gui_func = layout_group_status_query_gui,
            test_func = layout_group_status_query_test,
        }
    )
}

layout_group_status_query_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    imgui.begin_group(g)
    _ = imgui.button(g, "Button", f32.[0, 0])
    _ = imgui.slider_int(g, "SliderInt", &vars.int_1, 0, 100, "%d", imgui.ImGuiSliderFlags_None)
    _ = imgui.checkbox(g, "Checkbox", &vars.bool_1)
    _ = imgui.selectable(g, "Selectable", false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
    imgui.end_group(g)
    test_generic_item_status_query_inc(g, &vars.status, false)
    imgui.end(g)
    return .Ok
}

layout_group_status_query_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    item_click(ctx, "Button")
    im_check_ge(ctx, vars.status.active, 1)?
    im_check_eq(ctx, vars.status.activated, 1)?
    im_check_eq(ctx, vars.status.deactivated, 1)?
    im_check_eq(ctx, vars.status.clicked, 1)?
    test_generic_item_status_clear(&vars.status)

    // Single character = single edit
    item_input_value(ctx, "SliderInt", 9)
    im_check_ge(ctx, vars.status.active, 1)?
    im_check_eq(ctx, vars.status.activated, 1)?
    im_check_eq(ctx, vars.status.deactivated, 1)?
    im_check_eq(ctx, vars.status.edited, 1)?
    test_generic_item_status_clear(&vars.status)

    item_click(ctx, "Checkbox")
    im_check_ge(ctx, vars.status.active, 1)?
    im_check_eq(ctx, vars.status.activated, 1)?
    im_check_eq(ctx, vars.status.deactivated, 1)?
    im_check_eq(ctx, vars.status.edited, 1)?
    test_generic_item_status_clear(&vars.status)

    item_click(ctx, "Selectable")
    im_check_ge(ctx, vars.status.active, 1)?
    im_check_eq(ctx, vars.status.activated, 1)?
    im_check_eq(ctx, vars.status.deactivated, 1)?
    im_check_eq(ctx, vars.status.edited, 1)?
    test_generic_item_status_clear(&vars.status)
    return .Ok
}

// [SECTION] layout_group_endtable

/*
 * Test EndGroup() function compensating for BeginTable(...,(0,0))...EndTable() and others undershooting with
 * CursorMaxPos report. (#7543)
 */
layout_group_endtable #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.TABLES_MAIN_PORTED
            && imgui.TABLES_COLUMN_CHANGES_PORTED
            && imgui.TABLES_COLUMN_WIDTHS_PORTED
            && imgui.TABLES_ROWS_PORTED
            && imgui.TABLES_DRAWING_PORTED
            && imgui.TABLES_SETTINGS_PORTED
            && imgui.IMGUI_DEBUG_TOOLS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{category = "layout", name = "layout_group_endtable", gui_func = layout_group_endtable_gui}
    )
}

layout_group_endtable_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    for step in 0..<2 {
        imgui.set_next_window_size(g, f32.[500, 500])
        storage : u8[32]
        name := text_buffer.make(storage)
        text_buffer.append_format(&name, "Test Window %", step)
        _ = imgui.begin(g, text_buffer.as_string(&name), null, NO_SAVED)
        avail :: imgui.get_content_region_avail(g)
        imgui.begin_group(g)

        // Y behavior for non-scrolling table is rightly different between < 0.0f and == 0.0f
        table_outer_size :: if step == 0 { f32.[-100, -100] } else { f32.[0.0, 0.0] }
        expected_size :: if step == 0 {
            f32.[avail.x - 100.0, avail.y - 100.0]
        }
        else {
            f32.[avail.x, imgui.get_text_line_height(g) + imgui.get_style(g).cell_padding.y * 2.0]
        }

        if imgui.begin_table(g, "table", 2, imgui.ImGuiTableFlags_Borders, table_outer_size, 0.0) {
            _ = imgui.table_next_column(g)
            imgui.text(g, "Hello")
            _ = imgui.table_next_column(g)
            imgui.text(g, "World")
            imgui.end_table(g)
            imgui.debug_draw_item_rect(g, imgui.im_col32(255, 0, 0, 255))
            im_check_eq(ctx, expected_size.x, imgui.get_item_rect_size(g).x)?
            im_check_eq(ctx, expected_size.y, imgui.get_item_rect_size(g).y)?
        }
        imgui.end_group(g)
        // Fixed by #7543
        im_check_eq(ctx, expected_size.x, imgui.get_item_rect_size(g).x)?
        im_check_eq(ctx, expected_size.y, imgui.get_item_rect_size(g).y)?
        imgui.end(g)
    }
    return .Ok
}

// [SECTION] Drawlist helpers

/** HelpersTextureId: fake texture IDs, which the tests take out of their draw lists again. */
HelpersTextureId :: struct {
    fake_tex_0 : imgui.ImTextureID = 100,
    fake_tex_1 : imgui.ImTextureID = 200,
}

/**
 * HelpersTextureId::RemoveFakeTexFromDrawList: replace the fake texture IDs with a known good ID in order to prevent
 * graphics API crashing application.
 */
helpers_texture_id_remove_fake_tex_from_draw_list :: fn(
    helper : ptr[HelpersTextureId],
    draw_list : ptr[mut imgui.ImDrawList],
    replacement_tex_id : imgui.ImTextureID
) {
    for i in 0..<draw_list.cmd_buffer.count {
        cmd :: &draw_list.cmd_buffer[i]
        // The ref's own ID, which GetTexID() gives once the atlas is uploaded: there's no renderer to upload it here
        tex_id :: imgui.texture_ref_get_tex_id(&cmd.tex_ref)
        if tex_id == helper.fake_tex_0 || tex_id == helper.fake_tex_1 {
            assert(cmd.tex_ref.tex_data == null, "a fake texture has no texture data")
            cmd.tex_ref.tex_id = replacement_tex_id
        }
    }
}

/** CmdBuffer.back(): a copy of the last command of a draw list, which always has one. */
draw_list_last_cmd :: fn(draw_list : ptr[mut imgui.ImDrawList]) -> imgui.ImDrawCmd {
    count :: draw_list.cmd_buffer.count
    if count > 0 {
        return draw_list.cmd_buffer[count - 1]
    }
    assert(false, "a draw list has a command")
    return imgui.ImDrawCmd.{}
}

// [SECTION] drawlist_callbacks

/** Test AddCallback(). */
drawlist_callbacks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.TABLES_LEGACY_COLUMNS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "drawlist",
            name = "drawlist_callbacks",
            gui_func = drawlist_callbacks_gui,
            test_func = drawlist_callbacks_test,
        }
    )
}

/** drawlist_callbacks' first callback: counts its calls in the context's int_1. */
drawlist_callbacks_cb1 :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    ctx :: cast[ptr[mut ImGuiTestContext]](cmd.user_callback_data)
    ctx.generic_vars.int_1 += 1
}

/** drawlist_callbacks' second callback: given no data. */
drawlist_callbacks_cb2 :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    ctx :: draw_callback_test_context(parent_list) or_return void
    im_check_no_ret(ctx, cmd.user_callback_data == null)
}

/** drawlist_callbacks' third callback: given a copy of "Hello world" with its terminating zero. */
drawlist_callbacks_cb3 :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {
    ctx :: draw_callback_test_context(parent_list) or_return void
    if im_check_eq(ctx, cmd.user_callback_data_size, cast[i32]("Hello world".count) + 1) is_error {
        return void
    }
    data :: cast[ptr[u8[12]]](cmd.user_callback_data)
    _ = im_check_eq(ctx, string_of_bytes(data^[0..<11]), "Hello world")
}

drawlist_callbacks_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if is_first_gui_frame(ctx) {
        dock_clear(ctx, "Test Window")
    }

    imgui.set_next_window_scroll(g, f32.[0.0, 0.0])
    imgui.set_next_window_size(g, f32.[100.0, 100.0])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    draw_list :: imgui.get_window_draw_list(g)
    im_check_eq(ctx, draw_list.cmd_buffer.count, 2)?
    im_check_eq(ctx, draw_list_last_cmd(draw_list).elem_count, 0)?
    _ = imgui.button(g, "Hello", f32.[0, 0])

    imgui.draw_list_add_callback(draw_list, drawlist_callbacks_cb1, ctx.heap_self, 0)
    im_check_eq(ctx, draw_list.cmd_buffer.count, 4)?

    imgui.draw_list_add_callback(draw_list, drawlist_callbacks_cb1, ctx.heap_self, 0)
    im_check_eq(ctx, draw_list.cmd_buffer.count, 5)?

    imgui.draw_list_add_callback(draw_list, drawlist_callbacks_cb2, null, 0)

    // Hemera: userdata is #escaping (kept when its size is 0), so the bytes are on the heap rather than the stack
    buf :: new(u8[32])
    hello :: string_bytes("Hello world")
    for c, i in hello {
        if i < buf.count {
            buf[i] = c
        }
    }
    imgui.draw_list_add_callback(draw_list, drawlist_callbacks_cb3, buf, hello.count + 1)
    // This is technically unnecessary but it is to convey that we are deep-copying data.
    for i in 0..<buf.count {
        buf[i] = 0
    }
    free(buf)

    // Test callbacks in columns
    imgui.columns(g, 3, "", true)
    imgui.columns(g, 1, "", true)

    imgui.end(g)
    return .Ok
}

drawlist_callbacks_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    ctx.generic_vars.int_1 = 0
    // Upstream's renderer runs the callbacks as the frame is drawn
    yield_with_draw_callbacks(ctx)
    im_check_eq(ctx, ctx.generic_vars.int_1, 2)?
    return .Ok
}

// [SECTION] drawlist_small_rounding

/** Test small rounding values (#5249, #5293). */
drawlist_small_rounding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "drawlist", name = "drawlist_small_rounding", gui_func = drawlist_small_rounding_gui}
    )
}

drawlist_small_rounding_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    draw_list :: imgui.get_foreground_draw_list(g, null) or_return im_check(ctx, false)

    vtx_count_0 :: cast[i32](draw_list.vtx_buffer.count)
    imgui.draw_list_add_rect_filled(draw_list, f32.[20, 20], f32.[100, 100], imgui.im_col32(255, 0, 0, 100), 0.1)
    vtx_count_1 :: cast[i32](draw_list.vtx_buffer.count)
    // Known edge case not worth fixing: has_rounding is false but fails is_truncated test.
    im_check_eq(ctx, vtx_count_1 - vtx_count_0, 8)?
    imgui.draw_list_add_rect(draw_list, f32.[20, 20], f32.[100, 100], imgui.im_col32(255, 0, 0, 100), 0.000001)
    vtx_count_2 :: cast[i32](draw_list.vtx_buffer.count)
    // FIXME
    im_check_eq(ctx, vtx_count_2 - vtx_count_1, 10)?
    return .Ok
}

// [SECTION] drawlist_splitter_texture_id

/** Test whether splitting/merging draw lists properly retains a texture id. */
drawlist_splitter_texture_id #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "drawlist",
            name = "drawlist_splitter_texture_id",
            gui_func = drawlist_splitter_texture_id_gui,
        }
    )
}

drawlist_splitter_texture_id_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    draw_list :: imgui.get_window_draw_list(g)
    prev_texture_id := imgui.ImTextureID_Invalid
    texture_count :: draw_list.texture_stack.count
    if texture_count > 0 {
        prev_texture_id = imgui.texture_ref_get_tex_id(&draw_list.texture_stack[texture_count - 1])
    }
    start_cmdbuffer_size :: draw_list.cmd_buffer.count
    im_check_eq(ctx, draw_list_last_cmd(draw_list).elem_count, 0)?

    p :: imgui.get_cursor_screen_pos(g)
    imgui.dummy(g, f32.[100 + 10 + 100, 100])

    fake_tex :: HelpersTextureId.{}

    imgui.draw_list_channels_split(draw_list, 2)
    imgui.draw_list_channels_set_current(draw_list, 0)
    imgui.draw_list_add_image(draw_list, imgui.ImTextureRef.{tex_id = fake_tex.fake_tex_0}, p, p + f32.[100, 100])
    imgui.draw_list_channels_set_current(draw_list, 1)
    imgui.draw_list_add_image(
        draw_list,
        imgui.ImTextureRef.{tex_id = fake_tex.fake_tex_1},
        p + f32.[110, 0],
        p + f32.[210, 100]
    )
    imgui.draw_list_channels_merge(draw_list)

    im_check_eq_no_ret(ctx, draw_list.cmd_buffer.count, start_cmdbuffer_size + 2)
    im_check_eq_no_ret(ctx, draw_list_last_cmd(draw_list).elem_count, 0)
    // The ref's own ID, as GetTexID() gives once the atlas is uploaded: there's no renderer to upload it here
    last_cmd :: draw_list_last_cmd(draw_list)
    im_check_no_ret(ctx, prev_texture_id == imgui.texture_ref_get_tex_id(&last_cmd.tex_ref))

    helpers_texture_id_remove_fake_tex_from_draw_list(&fake_tex, draw_list, prev_texture_id)

    imgui.end(g)
    return .Ok
}

// [SECTION] drawlist_font_scale_stress

/*
 * Stress text rendering at many font sizes. Upstream draws it in the suite's Roboto font (Apache 2.0, which the port
 * doesn't take): the default font stands in for it, pushed at the sizes upstream pushes Roboto at.
 */
drawlist_font_scale_stress #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "drawlist",
            name = "drawlist_font_scale_stress",
            gui_func = drawlist_font_scale_stress_gui,
            test_func = drawlist_font_scale_stress_test,
        }
    )
}

drawlist_font_scale_stress_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    imgui.set_next_window_size(g, f32.[600, 600])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    use_wrap :: (vars.step & 1) != 0
    use_cliprect :: (vars.step & 2) != 0
    use_direct_add_text :: (vars.step & 4) != 0
    use_idxoffset :: (vars.step & 8) != 0
    imgui.text(
        g,
        "Step: % (Wrap %, Clip %, Direct %, IdxOffset %",
        vars.step,
        count_of(use_wrap),
        count_of(use_cliprect),
        count_of(use_direct_add_text),
        count_of(use_idxoffset)
    )

    // Upstream: FindFontByPrefix(TEST_SUITE_ALT_FONT_NAME); null keeps the current (default) font
    imgui.push_font(g, null, vars.float_1)
    // ImGui::PushFontSize(vars.Float1);

    text :: "The quick brown fox jumps over the lazy dog\nThe quick brown fox jumps over the lazy dog\nThe quick brown fox jumps over the lazy dog\n"

    draw_list :: imgui.get_window_draw_list(g)

    p :: imgui.get_cursor_screen_pos(g)

    if use_cliprect {
        imgui.push_clip_rect(
            g,
            p + f32.[0.0, imgui.get_font_size(g) * 1.5],
            p + f32.[imgui.get_content_region_avail(g).x, imgui.get_font_size(g) * 2.5],
            true
        )
    }

    // Small amount
    im_check(ctx, draw_list.vtx_current_idx < 1000)?
    old_cmd_count :: draw_list.cmd_buffer.count
    if use_idxoffset {
        // Test with Text/AddText generating a new ImDrawCmd because we reached 64k vertices.
        unused_vtx :: 65535 - cast[i32](draw_list.vtx_current_idx) - 40
        imgui.draw_list_prim_reserve(draw_list, 0, unused_vtx)
        draw_list.vtx_write_ptr += cast[usize](unused_vtx)
        draw_list.vtx_current_idx += cast[u32](unused_vtx)
        im_check_eq(ctx, old_cmd_count, draw_list.cmd_buffer.count)?
    }

    if !use_direct_add_text {
        if !use_wrap {
            imgui.text(g, "%", text)
        }
        else {
            imgui.text_wrapped(g, "%", text)
        }
    }
    else {
        /*
         * Stress ImFont::RenderText() specific edge case path of retrying after detecting a CmdBuffer[] change due to
         * missing glyphs.
         */
        wrap_width :: if !use_wrap { 0.0 } else { imgui.get_content_region_avail(g).x }
        imgui.draw_list_add_text_font(draw_list, null, 0.0, p, imgui.get_color_u32(g, .Text), text, wrap_width, null)
    }

    new_cmd_count :: draw_list.cmd_buffer.count
    if use_idxoffset {
        /*
         * if (new_cmd_count == old_cmd_count)
         *    printf("");
         * IM_CHECK_GT(new_cmd_count, old_cmd_count);
         */
    }
    else {
        im_check_ge(ctx, new_cmd_count, old_cmd_count)?
    }

    if use_cliprect {
        imgui.pop_clip_rect(g)
    }

    imgui.pop_font(g)
    imgui.end(g)
    return .Ok
}

drawlist_font_scale_stress_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars

    for step in 0..<16 {
        vars.step = cast[i32](step)
        match ctx.ui_context.io.fonts {
            case Some(atlas) => imgui.font_atlas_compact_cache(atlas)
            case None => {}
        }
        yield(ctx, 2)
        t : f32 = 0.0
        loop {
            vars.float_1 = 3.0 + (math.sin(t) + 1.0) * 0.5 * 150.0
            yield(ctx, 1)
            // Explicit break to allow early aborting a long test
            if test_is_error(ctx) {
                break
            }
            t += 0.03
        }
        while t < imgui.IM_PI * 2
    }
    return .Ok
}

// [SECTION] drawlist_merge_cmd

/** Test merging of draw commands across columns. */
drawlist_merge_cmd #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.TABLES_LEGACY_COLUMNS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "drawlist", name = "drawlist_merge_cmd", gui_func = drawlist_merge_cmd_gui}
    )
}

drawlist_merge_cmd_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Make sure our columns aren't clipped
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    draw_list :: imgui.get_window_draw_list(g)
    im_check_eq(ctx, draw_list_last_cmd(draw_list).elem_count, 0)?

    start_cmdbuffer_size :: draw_list.cmd_buffer.count
    /*
     * ImGui::Text("Hello");
     * Empty command
     */
    imgui.draw_list_add_draw_cmd(draw_list)
    im_check_eq(ctx, draw_list.cmd_buffer.count, start_cmdbuffer_size + 1)?
    im_check_eq(ctx, draw_list_last_cmd(draw_list).elem_count, 0)?

    imgui.columns(g, 2, "", true)
    // In channel 1
    im_check_eq(ctx, draw_list.cmd_buffer.count, 1)?
    imgui.text(g, "One")
    // In channel 1
    im_check_eq(ctx, draw_list.cmd_buffer.count, 1)?

    imgui.next_column(g)
    // In channel 2
    im_check_eq(ctx, draw_list.cmd_buffer.count, 1)?
    imgui.text(g, "Two")
    // In channel 2
    im_check_eq(ctx, draw_list.cmd_buffer.count, 1)?

    // In channel 0
    imgui.push_columns_background(g)
    /*
     * 2020/06/13: we don't request of PushColumnsBackground() to merge the two same commands (one created by loose
     * AddDrawCmd())!
     * IM_CHECK_EQ(draw_list->CmdBuffer.Size, start_cmdbuffer_size);
     */
    imgui.pop_columns_background(g)

    // In channel 2
    im_check_eq(ctx, draw_list.cmd_buffer.count, 1)?

    // FIXME-TESTS: Make sure this is visible
    imgui.text(g, "Two Two")
    im_check_eq(ctx, imgui.is_item_visible(g), true)?

    imgui.columns(g, 1, "", true)

    // Empty command removed! (See #4857, #5937) + Channel 1 and 2 each other one Cmd
    im_check_eq(ctx, draw_list.cmd_buffer.count, start_cmdbuffer_size + 2)?

    imgui.end(g)
    return .Ok
}

// [SECTION] drawlist_text_wordwrap_1

/** A case of drawlist_text_wordwrap_1: a text, where it wraps, and the lengths of its lines, 0 after the last. */
DrawlistWordWrapCase :: struct {
    text : string,
    wrap_width : f32,
    /** Without ImDrawTextFlags_WrapKeepBlanks. */
    results_0 : i32[10],
    /** With ImDrawTextFlags_WrapKeepBlanks. */
    results_1 : i32[10],
}

/** Test word-wrapping: where lines break, with and without keeping blanks. */
drawlist_text_wordwrap_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && TABLES_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{category = "drawlist", name = "drawlist_text_wordwrap_1", gui_func = drawlist_text_wordwrap_1_gui}
    )
}

drawlist_text_wordwrap_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)

    text_width :: fn(g : ptr[mut imgui.ImGuiContext], s : string) -> f32 {
        return imgui.calc_text_size(g, s).x
    }
    test_cases :: DrawlistWordWrapCase.[
        // { "  .A",             TextWidth("  .A"),      { }, { } },
        DrawlistWordWrapCase.{
            text = "Hello World",
            wrap_width = text_width(g, "Hello"),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[5, 1, 5, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8990
        DrawlistWordWrapCase.{
            text = "Hello World",
            wrap_width = text_width(g, "Hello "),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello World",
            wrap_width = text_width(g, "Hello W"),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello  World",
            wrap_width = text_width(g, "Hello"),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[5, 2, 5, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello  World",
            wrap_width = text_width(g, "Hello "),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello  World",
            wrap_width = text_width(g, "Hello  "),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello  World",
            wrap_width = text_width(g, "Hello  W"),
            results_0 = i32.[5, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello World!",
            wrap_width = text_width(g, "Hello"),
            results_0 = i32.[5, 5, 1, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[5, 1, 5, 1, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello World!",
            wrap_width = text_width(g, "Hello "),
            results_0 = i32.[5, 6, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello World!",
            wrap_width = text_width(g, "Hello W"),
            results_0 = i32.[5, 6, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "HelloWorld!",
            wrap_width = text_width(g, "Hello"),
            results_0 = i32.[5, 5, 1, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[5, 5, 1, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "HelloWorld!",
            wrap_width = text_width(g, "HelloW"),
            results_0 = i32.[6, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "HelloWorld!",
            wrap_width = text_width(g, "HelloWo"),
            results_0 = i32.[7, 4, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 4, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello.World!",
            wrap_width = text_width(g, "Hello"),
            results_0 = i32.[5, 1, 5, 1, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[5, 1, 5, 1, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello.World!",
            wrap_width = text_width(g, "Hello."),
            results_0 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "Hello.World!",
            wrap_width = text_width(g, "Hello.W"),
            results_0 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "abcde!.",
            wrap_width = text_width(g, "abcde!."),
            results_0 = i32.[7, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8139, #8439
        DrawlistWordWrapCase.{
            text = "abcde!. That",
            wrap_width = text_width(g, "abcde!."),
            results_0 = i32.[7, 4, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8503
        DrawlistWordWrapCase.{
            text = "Hello 1.4023",
            wrap_width = text_width(g, "Hello 1.4"),
            results_0 = i32.[5, 6, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #9094
        DrawlistWordWrapCase.{
            text = "example... is",
            wrap_width = text_width(g, "example"),
            results_0 = i32.[7, 6, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 6, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #9094 (too long to fit)
        DrawlistWordWrapCase.{
            text = "example... is",
            wrap_width = text_width(g, "example."),
            results_0 = i32.[8, 5, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[8, 5, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #9094 (too long to fit)
        DrawlistWordWrapCase.{
            text = "example... is",
            wrap_width = text_width(g, "example.."),
            results_0 = i32.[9, 4, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[9, 4, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #9094
        DrawlistWordWrapCase.{
            text = "example... is",
            wrap_width = text_width(g, "example..."),
            results_0 = i32.[10, 2, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[10, 3, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #9094
        DrawlistWordWrapCase.{
            text = "example... is",
            wrap_width = text_width(g, "example... "),
            results_0 = i32.[10, 2, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[11, 2, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #9094
        DrawlistWordWrapCase.{
            text = "example...",
            wrap_width = text_width(g, "example... "),
            results_0 = i32.[10, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[10, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8990
        DrawlistWordWrapCase.{
            text = "a a a a a a a",
            wrap_width = text_width(g, "a a a"),
            results_0 = i32.[5, 5, 1, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[4, 4, 5, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8990
        DrawlistWordWrapCase.{
            text = "a a a a a a a",
            wrap_width = text_width(g, "a a a "),
            results_0 = i32.[5, 5, 1, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 6, 1, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8990 ???
        DrawlistWordWrapCase.{
            text = "aaaaa  bbb",
            wrap_width = text_width(g, "aaaaa "),
            results_0 = i32.[5, 3, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[6, 4, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8990
        DrawlistWordWrapCase.{
            text = "aaaaa  bbb",
            wrap_width = text_width(g, "aaaaa  "),
            results_0 = i32.[5, 3, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 3, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // #8990
        DrawlistWordWrapCase.{
            text = "aaaaa  bbb",
            wrap_width = text_width(g, "aaaaa  b"),
            results_0 = i32.[5, 3, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[7, 3, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        DrawlistWordWrapCase.{
            text = "aa   bb cc",
            wrap_width = text_width(g, "aa   bb c"),
            results_0 = i32.[7, 2, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[8, 2, 0, 0, 0, 0, 0, 0, 0, 0],
        },
        // FIXME: Would emitting the space be better? But inconsistent with wider version?
        DrawlistWordWrapCase.{
            text = "A fox",
            wrap_width = text_width(g, "T") * 0.3,
            results_0 = i32.[1, 1, 1, 1, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[1, 1, 1, 1, 1, 0, 0, 0, 0, 0],
        },
        // Getting this nicely compact requires scanning for span width
        DrawlistWordWrapCase.{
            text = "The quick brown fox",
            wrap_width = text_width(g, "The "),
            results_0 = i32.[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            results_1 = i32.[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        }
    ]

    draw_list :: imgui.get_window_draw_list(g)
    font :: imgui.get_font(g) or_return im_check(ctx, false)
    font_size :: imgui.get_font_size(g)
    text_col :: imgui.get_color_u32(g, .Text)

    vars :: &ctx.generic_vars
    if is_first_gui_frame(ctx) {
        vars.int_1 = -1
    }
    _ = imgui.input_int(g, "Breakpoint", &vars.int_1, 0, 100, imgui.ImGuiInputTextFlags_None)

    errors : i32 = 0

    if imgui.begin_table(
        g,
        "split",
        1 + 2 + 2,
        imgui.ImGuiTableFlags_Borders | imgui.ImGuiTableFlags_ScrollY,
        f32.[0, 0],
        0.0
    ) {
        imgui.table_setup_column(g, "#", imgui.ImGuiTableColumnFlags_None, 0.0, 0)
        imgui.table_setup_column(g, "_None", imgui.ImGuiTableColumnFlags_None, 0.0, 0)
        imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_None, 0.0, 0)
        imgui.table_setup_column(g, "_WrapKeepBlanks", imgui.ImGuiTableColumnFlags_None, 0.0, 0)
        imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_None, 0.0, 0)
        imgui.table_headers_row(g)

        for tc, test_n in test_cases {
            imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, 0.0)
            _ = imgui.table_set_column_index(g, 0)
            imgui.text_disabled(g, "%: '%'", test_n, tc.text)
            if imgui.is_item_clicked(g, .Left) {
                vars.int_1 = cast[i32](test_n)
            }

            // Upstream's results_buf[2][10], a step's 10 after the other's
            results_buf : i32[20]

            for step in 0..<2 {
                // This step's results in results_buf
                base : usize = cast[usize](step) * 10
                _ = imgui.table_set_column_index(g, 1 + cast[i32](step) * 2)

                p :: imgui.get_cursor_screen_pos(g)
                text :: tc.text
                text_flags := imgui.ImDrawTextFlags_None
                if step == 1 {
                    text_flags |= imgui.ImDrawTextFlags_WrapKeepBlanks
                }
                wrap_width :: tc.wrap_width

                // Calculate whole text size (use internals so we can pass flags)
                p_out_remaining : usize = 0
                p_out_offset := f32.[0, 0]
                sz :: imgui.im_font_calc_text_size_ex(
                    font,
                    font_size,
                    imgui.FLT_MAX,
                    wrap_width,
                    text,
                    text.count,
                    &p_out_remaining,
                    &p_out_offset,
                    text_flags
                )
                assert(p_out_remaining == text.count, "the whole text is measured")

                imgui.draw_list_add_rect(draw_list, p, p + sz, imgui.im_col32(255, 0, 255, 120), 0.0, 1.0, 0)
                // Wrap limit
                imgui.draw_list_add_line(
                    draw_list,
                    p + f32.[wrap_width, 0.0],
                    p + f32.[wrap_width, sz.y],
                    imgui.im_col32(255, 255, 0, 200),
                    1.0,
                    0
                )
                // End offset
                imgui.draw_list_add_circle_filled(draw_list, p + p_out_offset, 2.0, imgui.im_col32(255, 0, 255, 255), 0)

                // Render text (use internals so we can pass flags)
                clip_rect := f32.[0, 0, 0, 0]
                if draw_list.clip_rect_stack.count > 0 {
                    clip_rect = draw_list.clip_rect_stack[draw_list.clip_rect_stack.count - 1]
                }
                imgui.font_render_text(font, draw_list, font_size, p, text_col, clip_rect, text, wrap_width, text_flags)

                if wrap_width < imgui.FLT_MAX {
                    imgui.dummy(g, f32.[max(sz.x, wrap_width), sz.y])
                }
                else {
                    imgui.dummy(g, sz)
                }

                /*
                 * Store each individual wrapped line lengths.
                 * (it's easier to compare/reasons in term of length than offset)
                 */
                s := tc.text
                _ = imgui.table_next_column(g)
                imgui.push_style_var_y(g, .ItemSpacing, 0.0)
                line_idx : usize = 0
                loop {
                    line_len :: imgui.im_font_calc_word_wrap_position_ex(font, font_size, s, wrap_width, text_flags)
                    if line_idx >= 10 {
                        break
                    }
                    if base + line_idx < results_buf.count {
                        results_buf[base + line_idx] = cast[i32](line_len)
                    }
                    imgui.text(g, "%{>3}: '%'", line_len, strings.slice(s, 0, line_len))
                    // Wrapping skips upcoming blanks
                    s = imgui.im_text_calc_word_wrap_next_line_start(strings.slice(s, line_len, s.count), text_flags)
                    line_idx += 1
                }
                while s.count > 0

                result_expected :: if step == 0 { tc.results_0 } else { tc.results_1 }
                if result_expected[0] != 0 {
                    match_len : usize = 0
                    loop {
                        if base + match_len >= results_buf.count
                            || result_expected[match_len] != results_buf[base + match_len] {
                            break
                        }
                        match_len += 1
                    }
                    while match_len < 10 && result_expected[match_len] != 0
                    is_success := match_len >= 10
                    if match_len < 10 && base + match_len < results_buf.count {
                        is_success = result_expected[match_len] == 0 && results_buf[base + match_len] == 0
                    }
                    if !is_success {
                        errors += 1
                    }
                    imgui.table_set_bg_color(
                        g,
                        .CellBg,
                        if is_success { imgui.im_col32(0, 255, 0, 30) } else { imgui.im_col32(255, 0, 0, 30) },
                        -1
                    )
                }

                imgui.pop_style_var(g, 1)
            }
        }
        imgui.end_table(g)
    }
    imgui.end(g)
    if errors > 0 {
        im_check_eq(ctx, errors, 0)?
    }
    return .Ok
}

// [SECTION] drawlist_vtxoffset_basic

/** The draw list's last command, which is never missing between Begin and End. */
drawlist_cmd_back :: fn(draw_list : ptr[mut imgui.ImDrawList]) -> imgui.ImDrawCmd {
    count :: draw_list.cmd_buffer.count
    if count == 0 {
        return imgui.ImDrawCmd.{}
    }
    return draw_list.cmd_buffer[count - 1]
}

/** Test VtxOffset. */
drawlist_vtxoffset_basic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "drawlist", name = "drawlist_vtxoffset_basic", gui_func = drawlist_vtxoffset_basic_gui}
    )
}

drawlist_vtxoffset_basic_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    if can_test_vtx_offset(ctx) == false {
        return .Ok
    }
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    draw_list :: imgui.get_window_draw_list(g)
    im_check_eq(ctx, drawlist_cmd_back(draw_list).elem_count, 0)?
    im_check_eq(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)?

    start_vtxbuffer_size :: cast[i32](draw_list.vtx_buffer.count)
    start_cmdbuffer_size :: cast[i32](draw_list.cmd_buffer.count)
    log_debug(ctx, "VtxBuffer.Size = %, CmdBuffer.Size = %", start_vtxbuffer_size, start_cmdbuffer_size)

    // fill up vertex buffer with rectangles
    rect_count :: (65536 - start_vtxbuffer_size - 1) / 4
    expected_threshold :: rect_count * 4 + start_vtxbuffer_size
    log_debug(ctx, "rect_count = %", rect_count)
    log_debug(ctx, "expected_threshold = %", expected_threshold)

    p_min :: imgui.get_cursor_screen_pos(g)
    p_max :: p_min + f32.[50, 50]
    imgui.dummy(g, p_max - p_min)
    for n in 0..<rect_count {
        imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, imgui.im_col32(255, 0, 0, 255), 0.0, 0)
    }

    // we are just before reaching 64k vertex count, so far everything should land single command buffer
    im_check_eq_no_ret(ctx, cast[i32](draw_list.vtx_buffer.count), expected_threshold)
    im_check_eq_no_ret(ctx, cast[i32](draw_list.cmd_buffer.count), start_cmdbuffer_size)
    im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)
    im_check_eq_no_ret(ctx, draw_list.cmd_header.vtx_offset, 0)

    // Test #3232
    imgui.draw_list_prim_reserve(draw_list, 6, 4)
    imgui.draw_list_prim_unreserve(draw_list, 6, 4)
    clip_rect := f32.[0, 0, 0, 0]
    if draw_list.clip_rect_stack.count > 0 {
        clip_rect = draw_list.clip_rect_stack[draw_list.clip_rect_stack.count - 1]
    }
    // Use same cliprect so pop will easily
    imgui.draw_list_push_clip_rect(draw_list, f32.[clip_rect.x, clip_rect.y], f32.[clip_rect.z, clip_rect.w], false)
    imgui.draw_list_pop_clip_rect(draw_list)
    im_check_eq(ctx, draw_list.cmd_header.vtx_offset, drawlist_cmd_back(draw_list).vtx_offset)?

    // Next rect should pass 64k threshold and emit new command
    imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, imgui.im_col32(0, 255, 0, 255), 0.0, 0)
    im_check_ge_no_ret(ctx, cast[i32](draw_list.vtx_buffer.count), 65536)
    im_check_eq_no_ret(ctx, cast[i32](draw_list.cmd_buffer.count), start_cmdbuffer_size + 1)
    im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, cast[u32](expected_threshold))
    im_check_eq_no_ret(ctx, draw_list.cmd_header.vtx_offset, cast[u32](expected_threshold))

    imgui.end(g)
    return .Ok
}

// [SECTION] drawlist_vtxoffset_splitter

/** Test VtxOffset with Splitter, which should generate identical draw call pattern as test without one. */
drawlist_vtxoffset_splitter #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "drawlist",
            name = "drawlist_vtxoffset_splitter",
            gui_func = drawlist_vtxoffset_splitter_gui,
        }
    )
}

drawlist_vtxoffset_splitter_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    if can_test_vtx_offset(ctx) == false {
        return .Ok
    }
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    draw_list :: imgui.get_window_draw_list(g)
    im_check_eq(ctx, drawlist_cmd_back(draw_list).elem_count, 0)?
    im_check_eq(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)?

    start_vtxbuffer_size :: cast[i32](draw_list.vtx_buffer.count)
    start_cmdbuffer_size :: cast[i32](draw_list.cmd_buffer.count)
    log_debug(ctx, "VtxBuffer.Size = %, CmdBuffer.Size = %", start_vtxbuffer_size, start_cmdbuffer_size)

    // Fill up vertex buffer with rectangles
    rect_count :: (65536 - start_vtxbuffer_size - 1) / 4
    expected_threshold :: rect_count * 4 + start_vtxbuffer_size
    log_debug(ctx, "rect_count = %", rect_count)
    log_debug(ctx, "expected_threshold = %", expected_threshold)

    p_min :: imgui.get_cursor_screen_pos(g)
    p_max :: p_min + f32.[50, 50]
    color :: imgui.im_col32(255, 255, 255, 255)
    imgui.dummy(g, p_max - p_min)
    imgui.draw_list_channels_split(draw_list, rect_count)
    for n in 0..<rect_count {
        imgui.draw_list_channels_set_current(draw_list, cast[i32](n))
        imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, color, 0.0, 0)
    }
    imgui.draw_list_channels_merge(draw_list)

    // We are just before reaching 64k vertex count, so far everything should land in single draw command
    im_check_eq_no_ret(ctx, cast[i32](draw_list.vtx_buffer.count), expected_threshold)
    im_check_eq_no_ret(ctx, cast[i32](draw_list.cmd_buffer.count), start_cmdbuffer_size)
    im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)

    // Next rect should pass 64k threshold and emit new command
    imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, color, 0.0, 0)
    im_check_ge_no_ret(ctx, cast[i32](draw_list.vtx_buffer.count), 65536)
    im_check_eq_no_ret(ctx, cast[i32](draw_list.cmd_buffer.count), start_cmdbuffer_size + 1)
    im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, cast[u32](expected_threshold))

    imgui.end(g)
    return .Ok
}

// [SECTION] drawlist_vtxoffset_splitter_2

/** Test starting Splitter when VtxOffset != 0. */
drawlist_vtxoffset_splitter_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.TABLES_LEGACY_COLUMNS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "drawlist",
            name = "drawlist_vtxoffset_splitter_2",
            gui_func = drawlist_vtxoffset_splitter_2_gui,
        }
    )
}

drawlist_vtxoffset_splitter_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    if can_test_vtx_offset(ctx) == false {
        return .Ok
    }
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    draw_list :: imgui.get_window_draw_list(g)

    // fill up vertex buffer with rectangles
    start_vtxbuffer_size :: cast[i32](draw_list.vtx_buffer.count)
    rect_count :: (65536 - start_vtxbuffer_size - 1) / 4

    p_min :: imgui.get_cursor_screen_pos(g)
    p_max :: p_min + f32.[50, 50]
    imgui.dummy(g, p_max - p_min)
    im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)
    for n in 0..<rect_count + 1 {
        imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, imgui.im_col32(255, 0, 0, 255), 0.0, 0)
    }
    vtx_offset :: drawlist_cmd_back(draw_list).vtx_offset
    im_check_gt_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)

    imgui.columns(g, 3, "", true)
    imgui.text(g, "AAA")
    imgui.next_column(g)
    imgui.text(g, "BBB")
    imgui.next_column(g)
    imgui.text(g, "CCC")
    imgui.next_column(g)

    imgui.text(g, "AAA 2")
    imgui.next_column(g)
    imgui.text(g, "BBB 2")
    imgui.next_column(g)
    imgui.text(g, "CCC 2")
    imgui.next_column(g)
    imgui.columns(g, 1, "", true)

    imgui.draw_list_channels_split(draw_list, 3)
    for n in 1..<3 {
        imgui.draw_list_channels_set_current(draw_list, cast[i32](n))
        im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, vtx_offset)
        imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, imgui.im_col32(0, 255, 0, 255), 0.0, 0)
    }
    imgui.draw_list_channels_merge(draw_list)

    imgui.end(g)
    return .Ok
}

// [SECTION] drawlist_vtxoffset_splitter_draw_call_explosion

/*
 * Test VtxOffset with Splitter with worst case scenario. Draw calls are interleaved, one with VtxOffset == 0, next with
 * VtxOffset != 0.
 */
drawlist_vtxoffset_splitter_draw_call_explosion #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "drawlist",
            name = "drawlist_vtxoffset_splitter_draw_call_explosion",
            gui_func = drawlist_vtxoffset_splitter_draw_call_explosion_gui,
        }
    )
}

drawlist_vtxoffset_splitter_draw_call_explosion_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    if can_test_vtx_offset(ctx) == false {
        return .Ok
    }
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = NO_SAVED)
    draw_list :: imgui.get_window_draw_list(g)
    im_check_eq(ctx, drawlist_cmd_back(draw_list).elem_count, 0)?
    im_check_eq(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)?

    start_vtxbuffer_size :: cast[i32](draw_list.vtx_buffer.count)
    start_cmdbuffer_size :: cast[i32](draw_list.cmd_buffer.count)
    log_debug(ctx, "VtxBuffer.Size = %, CmdBuffer.Size = %", start_vtxbuffer_size, start_cmdbuffer_size)

    // Fill up vertex buffer with rectangles
    rect_count :: (65536 - start_vtxbuffer_size - 1) / 4
    log_debug(ctx, "rect_count = %", rect_count)

    /*
     * Expected number of draw calls after interleaving channels with VtxOffset == 0 and != 0
     * minus one, because last channel became active one
     */
    expected_draw_command_count :: start_cmdbuffer_size + rect_count * 2 - 1

    p_min :: imgui.get_cursor_screen_pos(g)
    p_max :: p_min + f32.[50, 50]
    color :: imgui.im_col32(255, 255, 255, 255)
    imgui.dummy(g, p_max - p_min)

    // Make split and draw rect to every even channel
    imgui.draw_list_channels_split(draw_list, rect_count * 2)

    for n in 0..<rect_count {
        imgui.draw_list_channels_set_current(draw_list, cast[i32](n) * 2)
        imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, color, 0.0, 0)
        // Reduce check/log spam
        if n == 0 || n == rect_count - 1 {
            im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)
            im_check_eq_no_ret(ctx, draw_list.cmd_header.vtx_offset, 0)
        }
    }

    /*
     * From this point all new rects will pass 64k vertex count, and draw calls will have VtxOffset != 0
     * Draw rect to every odd channel
     */
    for n in 0..<rect_count {
        imgui.draw_list_channels_set_current(draw_list, cast[i32](n) * 2 + 1)
        // Reduce check/log spam
        if n == 0 || n == rect_count - 1 {
            im_check_eq_no_ret(ctx, draw_list.cmd_buffer.count, 1)
        }
        if n == 0 {
            im_check_eq_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)
        }
        imgui.draw_list_add_rect_filled(draw_list, p_min, p_max, color, 0.0, 0)
        // Reduce check/log spam
        if n == 0 || n == rect_count - 1 {
            // Confirm that VtxOffset change didn't grow CmdBuffer (at n==0, empty command gets recycled)
            im_check_eq_no_ret(ctx, draw_list.cmd_buffer.count, 1)
            im_check_gt_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)
            im_check_gt_no_ret(ctx, draw_list.cmd_header.vtx_offset, 0)
        }
    }

    imgui.draw_list_channels_set_current(draw_list, 0)
    im_check_gt_no_ret(ctx, drawlist_cmd_back(draw_list).vtx_offset, 0)

    imgui.draw_list_channels_merge(draw_list)
    im_check_eq(ctx, cast[i32](draw_list.cmd_buffer.count), expected_draw_command_count)?

    imgui.end(g)
    return .Ok
}

// [SECTION] font_atlas_clear

/*
 * Test ImFontAtlas clearing of input data (#4455, #3487). Upstream registers it only with textures unsupported or the
 * obsolete functions in (it calls ImFontAtlas::Build()); the port has textures and leaves the obsolete functions out.
 */
font_atlas_clear #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return testing.skip(t, "upstream registers it only with the obsolete functions (ImFontAtlas::Build), not ported")
}

// [SECTION] font_atlas_build_glyph_overlap

/** font_atlas_build_glyph_overlap's ranges: Basic Latin + Latin Supplement, then Latin Supplement again. */
FONT_ATLAS_OVERLAP_RANGES :: u32.[0x0020, 0x00FF, 0x0080, 0x00FF, 0]

/** Test ImFontAtlas building with overlapping glyph ranges (#2353, #2233). */
font_atlas_build_glyph_overlap #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, imgui.DRAW_FONT_ATLAS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "font",
            name = "font_atlas_build_glyph_overlap",
            test_func = font_atlas_build_glyph_overlap_test,
        }
    )
}

font_atlas_build_glyph_overlap_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    atlas :: new(imgui.ImFontAtlas)
    atlas^ = imgui.make_font_atlas()
    font_config := imgui.ImFontConfig.{}
    font_config.glyph_ranges = FONT_ATLAS_OVERLAP_RANGES[0..<FONT_ATLAS_OVERLAP_RANGES.count]
    _ = imgui.font_atlas_add_font_default(atlas, &font_config)
    // atlas.Build();
    imgui.free_font_atlas(atlas)
    free(atlas)
    return .Ok
}

// [SECTION] font_atlas_ranges_builder

font_atlas_ranges_builder #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, imgui.DRAW_GLYPH_RANGES_BUILDER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "font", name = "font_atlas_ranges_builder", test_func = font_atlas_ranges_builder_test}
    )
}

font_atlas_ranges_builder_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    builder := imgui.make_font_glyph_ranges_builder()
    defer imgui.free_font_glyph_ranges_builder(&builder)
    imgui.font_glyph_ranges_builder_add_char(&builder, 31)
    imgui.font_glyph_ranges_builder_add_char(&builder, 0x10000 - 1)
    out_ranges : u32[..]
    defer runtime.array_free(&out_ranges)
    imgui.font_glyph_ranges_builder_build_ranges(&builder, &out_ranges)
    imgui.font_glyph_ranges_builder_clear(&builder)
    im_check_eq(ctx, out_ranges.count, 2 * 2 + 1)?
    // "Ni-hon-go"
    imgui.font_glyph_ranges_builder_add_text(&builder, "\u{65E5}\u{672C}\u{8A9E}")
    runtime.array_reset(&out_ranges)
    imgui.font_glyph_ranges_builder_build_ranges(&builder, &out_ranges)
    im_check_eq(ctx, out_ranges.count, 3 * 2 + 1)?
    return .Ok
}

// [SECTION] font_atlas_add_invalid_font

/**
 * Bytes that aren't a TTF, where upstream passes the atlas's own: more than the 100 bytes AddFontFromMemoryTTF
 * takes as a size that can't be a mistake.
 */
FONT_ATLAS_INVALID_FONT_DATA :: u8.[
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36,
    0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30, 0x31, 0x32, 0x33, 0x34, 0x35, 0x36
]

/** Basic coverage path of adding a font that doesn't load/parse. */
font_atlas_add_invalid_font #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // The user error it makes on purpose is reported in a tooltip, a popup window with text in it
    needs(
        t,
        imgui.DRAW_FONT_ATLAS_PORTED
            && imgui.DRAW_FONT_LOADER_PORTED
            && imgui.IMGUI_TOOLTIPS_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_TEXT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "font",
            name = "font_atlas_add_invalid_font",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            test_func = font_atlas_add_invalid_font_test,
        }
    )
}

font_atlas_add_invalid_font_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    shared_data :: new(imgui.ImDrawListSharedData)
    shared_data^ = imgui.make_draw_list_shared_data()
    atlas :: new(imgui.ImFontAtlas)
    atlas^ = imgui.make_font_atlas()
    imgui.im_font_atlas_add_draw_list_shared_data(atlas, shared_data)
    /*
     * Upstream's IM_ASSERT_USER_ERROR reports to the current context, the test's, which doesn't assert on the user
     * error this test makes on purpose; the port's atlas reports to its owner, so the test's context is made it.
     */
    atlas.owner_context = ctx.ui_context
    ctx.ui_context.io.config_error_recovery_enable_assert = false
    // char invalid_font_data[] = "1234567890"; // Not a TTF!
    font_cfg := imgui.ImFontConfig.{}
    font_cfg.font_data_owned_by_atlas = false
    // Not a TTF!!!
    font :: imgui.font_atlas_add_font_from_memory_ttf(
        atlas,
        FONT_ATLAS_INVALID_FONT_DATA[0..<FONT_ATLAS_INVALID_FONT_DATA.count],
        20.0,
        &font_cfg
    )
    im_check_no_ret(ctx, font == null)
    im_check_eq_no_ret(ctx, atlas.fonts.count, 0)
    im_check_eq_no_ret(ctx, atlas.sources.count, 0)
    imgui.im_font_atlas_remove_draw_list_shared_data(atlas, shared_data)
    imgui.free_draw_list_shared_data(shared_data)
    free(shared_data)
    imgui.free_font_atlas(atlas)
    free(atlas)
    return .Ok
}

// [SECTION] font_atlas_custom_rect

/** Basic most test for custom rects. */
font_atlas_custom_rect #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, imgui.DRAW_FONT_ATLAS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "font", name = "font_atlas_custom_rect", test_func = font_atlas_custom_rect_test}
    )
}

font_atlas_custom_rect_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    atlas :: new(imgui.ImFontAtlas)
    atlas^ = imgui.make_font_atlas()
    defer free(atlas)
    defer imgui.free_font_atlas(atlas)
    n :: imgui.font_atlas_add_custom_rect(atlas, 100, 100, null)
    im_check(ctx, n != imgui.ImFontAtlasRectId_Invalid)?
    _ = imgui.font_atlas_add_font_default(atlas, null)
    r := imgui.ImFontAtlasRect.{}
    ret := imgui.font_atlas_get_custom_rect(atlas, n, &r)
    im_check(ctx, ret == true)?
    imgui.font_atlas_clear(atlas)
    ret = imgui.font_atlas_get_custom_rect(atlas, n, &r)
    im_check(ctx, ret == false)?
    return .Ok
}

// [SECTION] font_atlas_shared

/** Basic exercising of sharing an atlas between multiple contexts. */
font_atlas_shared #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, imgui.DRAW_FONT_ATLAS_PORTED && imgui.IMGUI_INITIALIZATION_PORTED)?
    return run_test(t, ImGuiTest.{category = "font", name = "font_atlas_shared", test_func = font_atlas_shared_test})
}

font_atlas_shared_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    ui_ctx_0 :: imgui.create_context()
    ui_ctx_1 :: imgui.create_context(ui_ctx_0.io.fonts)
    ui_ctx_2 :: imgui.create_context(ui_ctx_0.io.fonts)
    // The port has no current context to set: each call takes its context
    start :: fn(c : ptr[mut imgui.ImGuiContext]) {
        // FIXME-TESTS: Would be nice to standardize the Null Backend
        c.io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures
        c.io.display_size = f32.[900, 900]
        // The port's: no imgui.ini written beside the tests, as make_ui_context has it
        c.io.ini_filename = ""
        imgui.new_frame(c)
    }
    start(ui_ctx_0)
    start(ui_ctx_1)
    start(ui_ctx_2)
    imgui.destroy_context(ui_ctx_2)
    imgui.destroy_context(ui_ctx_1)
    imgui.destroy_context(ui_ctx_0)
    return .Ok
}

// [SECTION] misc_multi_context

/*
 * Test creating multiple-context (#5135). Upstream checks the current context (GetCurrentContext,
 * SetCurrentContext(NULL)) as contexts are created and destroyed; the port has none, every function taking its
 * context, so what's left is creating and destroying contexts beside the test's.
 */
misc_multi_context #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, imgui.IMGUI_INITIALIZATION_PORTED)?
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_multi_context", test_func = misc_multi_context_test})
}

misc_multi_context_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    c1 :: ctx.ui_context
    c2 :: imgui.create_context()
    c3 :: imgui.create_context()
    im_check(ctx, c3 != c2 && c3 != c1)?
    imgui.destroy_context(c3)
    imgui.destroy_context(c2)
    return .Ok
}

// [SECTION] misc_recover_1

/** What the error recovery tests need: error checking, and the main section's fallback window recovery relies on. */
RECOVER_TESTS_PORTED :: WINDOW_TESTS_PORTED && imgui.IMGUI_ERROR_CHECKING_PORTED && imgui.IMGUI_MAIN_PORTED

/*
 * A GUI function that makes user errors on purpose has them reported, not asserted, and recovered from when its frame
 * ends.
 */
misc_recover_expect_errors :: fn(g : ptr[mut imgui.ImGuiContext]) {
    g.io.config_error_recovery = true
    g.io.config_error_recovery_enable_assert = false
}

/** Test error handling and state recovery logic e.g. ErrorRecoveryTryToRecoverState(). */
misc_recover_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, RECOVER_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_recover_1",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            gui_func = misc_recover_1_gui,
        }
    )
}

misc_recover_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    misc_recover_expect_errors(g)
    _ = imgui.begin(g, "Test window", flags = NO_SAVED)
    imgui.pop_id(g)
    // ImGui::PopClipRect();
    imgui.pop_focus_scope(g)
    imgui.pop_font(g)
    imgui.pop_item_flag(g)
    imgui.pop_item_width(g)
    imgui.pop_style_color(g, 1)
    imgui.pop_style_var(g, 1)
    imgui.pop_text_wrap_pos(g)
    return .Ok
}

misc_recover_1_nested #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, RECOVER_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_recover_1_nested",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            gui_func = misc_recover_1_nested_gui,
        }
    )
}

misc_recover_1_nested_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    misc_recover_expect_errors(g)
    _ = imgui.begin(g, "Parent Window", flags = NO_SAVED)

    _ = imgui.begin(g, "Test window", flags = NO_SAVED)
    imgui.pop_id(g)
    // ImGui::PopClipRect();
    imgui.pop_focus_scope(g)
    imgui.pop_font(g)
    imgui.pop_item_flag(g)
    imgui.pop_item_width(g)
    imgui.pop_style_color(g, 1)
    imgui.pop_style_var(g, 1)
    imgui.pop_text_wrap_pos(g)
    return .Ok
}

misc_recover_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, RECOVER_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_recover_2",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            gui_func = misc_recover_2_gui,
        }
    )
}

misc_recover_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    misc_recover_expect_errors(g)
    imgui.end(g)
    return .Ok
}

// [SECTION] misc_recover_3

misc_recover_3 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        RECOVER_TESTS_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
            && imgui.WIDGETS_TAB_BAR_PORTED
            && imgui.WIDGETS_MULTI_SELECT_PORTED
            && TABLES_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_recover_3",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            gui_func = misc_recover_3_gui,
        }
    )
}

misc_recover_3_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    misc_recover_expect_errors(g)
    imgui.begin_disabled(g, true)
    _ = imgui.begin(g, "Test window", flags = NO_SAVED)
    _ = imgui.begin_child(g, "Child", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    imgui.push_focus_scope(g, imgui.get_id(g, "focusscope1"))
    imgui.push_style_var(g, .ItemSpacing, f32.[0, 0])
    imgui.push_style_color(g, .Text, f32.[0, 0, 0, 0])
    imgui.push_id(g, "hello")
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_ButtonRepeat, true)
    imgui.push_font(g, null, 0.0)
    imgui.begin_group(g)
    _ = imgui.begin_multi_select(g, imgui.ImGuiMultiSelectFlags_None, -1, -1)
    imgui.begin_disabled(g, true)
    imgui.set_next_item_open(g, true, .None)
    _ = imgui.tree_node(g, "node")
    _ = imgui.begin_tab_bar(g, "tabbar", imgui.ImGuiTabBarFlags_None)

    _ = imgui.begin_child(g, "child", f32.[200, 200], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    _ = imgui.begin_table(g, "table", 4, imgui.ImGuiTableFlags_None, f32.[0, 0], 0.0)
    // Ensure we run two frames.
    return .Ok
}

// [SECTION] misc_recover_4_table

/** Table with scrolling are child windows. */
misc_recover_4_table #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, RECOVER_TESTS_PORTED && TABLES_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_recover_4_table",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            gui_func = misc_recover_4_table_gui,
        }
    )
}

misc_recover_4_table_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    misc_recover_expect_errors(g)
    _ = imgui.begin(g, "Test window", flags = NO_SAVED)
    _ = imgui.begin_table(g, "table", 4, imgui.ImGuiTableFlags_ScrollY, f32.[0, 0], 0.0)
    return .Ok
}

// [SECTION] misc_recover_5_midway

/** Basic way for manual state record/recover. */
misc_recover_5_midway #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, RECOVER_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_recover_5_midway",
            flags = ImGuiTestFlags_NoRecoveryWarnings,
            gui_func = misc_recover_5_midway_gui,
        }
    )
}

misc_recover_5_midway_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    misc_recover_expect_errors(g)
    _ = imgui.begin(g, "Test window", flags = NO_SAVED)
    imgui.push_id(g, "Hello")
    _ = imgui.begin_child(g, "Child", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    imgui.push_id(g, "Hello2")
    imgui.push_style_color(g, .Text, f32.[0, 0, 0, 0])

    state := imgui.ImGuiErrorRecoveryState.{}
    imgui.error_recovery_store_state(g, &state)
    im_check_eq(ctx, g.current_window_stack.count, 3)?
    im_check_eq(ctx, imgui.get_current_window(g).id_stack.count, 2)?
    style_stack_size :: g.color_stack.count

    imgui.push_id(g, "World2")
    _ = imgui.begin_child(g, "Child2", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    imgui.push_style_color(g, .Text, f32.[1, 0, 1, 1])
    imgui.error_recovery_try_to_recover_state(g, &state)

    im_check_eq(ctx, g.current_window_stack.count, 3)?
    im_check_eq(ctx, imgui.get_current_window(g).id_stack.count, 2)?
    im_check_eq(ctx, g.color_stack.count, style_stack_size)?
    return .Ok
}

// [SECTION] misc_gc

/** Test window data garbage collection. */
misc_gc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "misc", name = "misc_gc", gui_func = misc_gc_gui, test_func = misc_gc_test}
    )
}

/** "GC Test n", in storage. */
misc_gc_window_name :: fn(storage : mut u8[], n : i32) -> string {
    name := text_buffer.make(storage)
    text_buffer.append_format(&name, "GC Test %", n)
    return text_buffer.as_string(&name)
}

misc_gc_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Pretend window is no longer active once we start testing.
    if ctx.frame_count < 2 {
        for i in 0..<5 {
            storage : u8[16]
            name :: misc_gc_window_name(storage, cast[i32](i))
            _ = imgui.begin(g, name, flags = NO_SAVED)
            imgui.text_unformatted(g, name)
            imgui.end(g)
        }
    }
    return .Ok
}

misc_gc_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    log_debug(ctx, "Check normal state")
    for i in 0..<3 {
        storage : u8[16]
        window :: get_window_by_ref(ctx, misc_gc_window_name(storage, cast[i32](i))) or_return im_check(ctx, false)
        im_check(ctx, !window.memory_compacted)?
        im_check(ctx, window.draw_list.cmd_buffer.count != 0)?
    }

    ctx.ui_context.io.config_memory_compact_timer = 0.0
    // Give time to perform GC
    yield(ctx, 3)
    log_debug(ctx, "Check GC-ed state")
    for i in 0..<3 {
        storage : u8[16]
        window :: get_window_by_ref(ctx, misc_gc_window_name(storage, cast[i32](i))) or_return im_check(ctx, false)
        im_check(ctx, window.memory_compacted)?
        im_check(ctx, window.id_stack.count == 0)?
        im_check(ctx, window.draw_list.cmd_buffer.count == 0)?
    }

    // Perform an additional fuller GC
    g :: ctx.ui_context
    g.gc_compact_all = true
    yield(ctx)
    return .Ok
}

// [SECTION] misc_vector_001

/*
 * Test ImVector functions. The port's ImVector is Hemera's dynamic array with base's functions: push_back is
 * array_add, find_erase and find_index array_find (and array_remove), resize(0) array_reset, clear array_free.
 * max_size() and erase() of a range have no counterpart, and aren't checked.
 */
misc_vector_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_vector_001", test_func = misc_vector_001_test})
}

/** ImVector::find_erase: remove value's first copy, if there's one, and whether there was. */
misc_vector_find_erase :: fn(v : ptr[mut i32[..]], value : i32) -> bool {
    match runtime.array_find(v^, value) {
        case Some(at) => {
            runtime.array_remove(v, at)
            return true
        }
        case None => return false
    }
}

/** ImVector::find_index: where value first is, -1 if nowhere. */
misc_vector_find_index :: fn(v : ptr[i32[..]], value : i32) -> i32 {
    match runtime.array_find(v^, value) {
        case Some(at) => return cast[i32](at)
        case None => return -1
    }
}

misc_vector_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    v : i32[..]
    defer runtime.array_free(&v)
    im_check(ctx, v.capacity == 0)?
    runtime.array_add(&v, 0)
    runtime.array_add(&v, 1)
    im_check(ctx, v.capacity != 0 && v.count == 2)?
    runtime.array_add(&v, 2)
    r := misc_vector_find_erase(&v, 1)
    im_check(ctx, r == true)?
    im_check(ctx, v.capacity != 0 && v.count == 2)?
    r = misc_vector_find_erase(&v, 1)
    im_check(ctx, r == false)?
    im_check(ctx, runtime.array_find(v, 0) != null)?
    im_check(ctx, runtime.array_find(v, 2) != null)?
    runtime.array_reset(&v)
    im_check(ctx, v.capacity >= 3)?
    runtime.array_free(&v)
    im_check(ctx, v.capacity == 0)?

    // find_index()
    im_check(ctx, misc_vector_find_index(&v, 42) == -1)?
    runtime.array_add(&v, 3)
    im_check(ctx, misc_vector_find_index(&v, 42) == -1)?
    im_check(ctx, misc_vector_find_index(&v, 3) == 0)?
    runtime.array_add(&v, 4)
    im_check(ctx, misc_vector_find_index(&v, 3) == 0)?
    im_check(ctx, misc_vector_find_index(&v, 4) == 1)?
    return .Ok
}

// [SECTION] misc_stable_vector

/** Test ImStableVector<> functions. */
misc_stable_vector #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_stable_vector", test_func = misc_stable_vector_test})
}

misc_stable_vector_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    v : imgui.ImStableVector[imgui.ImRect, 128]
    defer imgui.free_stable_vector(&v)
    im_check_eq(ctx, v.size, 0)?
    im_check_eq(ctx, v.capacity, 0)?
    r0 :: imgui.ImRect.{min = f32.[0.0, 0.0], max = f32.[0.0, 0.0]}
    _ = imgui.stable_vector_push_back(&v, &r0)
    im_check_eq(ctx, v.size, 1)?
    im_check_eq(ctx, v.capacity, 128)?
    r1 :: imgui.ImRect.{min = f32.[1.0, 0.0], max = f32.[0.0, 0.0]}
    _ = imgui.stable_vector_push_back(&v, &r1)
    im_check_eq(ctx, v.size, 2)?
    im_check_eq(ctx, v.capacity, 128)?
    p :: cast[usize](imgui.stable_vector_at(&v, 1))
    r2 :: imgui.ImRect.{min = f32.[2.0, 0.0], max = f32.[0.0, 0.0]}
    for sz in 2..<200 {
        _ = imgui.stable_vector_push_back(&v, &r2)
    }
    im_check_eq(ctx, p, cast[usize](imgui.stable_vector_at(&v, 1)))?
    im_check_eq(ctx, v.size, 200)?
    im_check_eq(ctx, v.capacity, 128 * 2)?
    return .Ok
}

// [SECTION] misc_bitarray

/** Test ImBitArray functions. */
misc_bitarray #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_bitarray", test_func = misc_bitarray_test})
}

misc_bitarray_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    v128 : imgui.ImBitArray[128, 0]
    im_check_eq(ctx, cast[i32](size_of(imgui.ImBitArray[128, 0])), 16)?
    imgui.bit_array_clear_all_bits(&v128)
    imgui.bit_array_set_bit_range(&v128, 1, 2)
    im_check(ctx, v128.data[0] == 0x00000002 && v128.data[1] == 0x00000000 && v128.data[2] == 0x00000000)?
    imgui.bit_array_clear_all_bits(&v128)
    imgui.bit_array_set_bit_range(&v128, 1, 32)
    im_check(ctx, v128.data[0] == 0xFFFFFFFE && v128.data[1] == 0x00000000 && v128.data[2] == 0x00000000)?
    imgui.bit_array_clear_all_bits(&v128)
    imgui.bit_array_set_bit_range(&v128, 1, 33)
    im_check(ctx, v128.data[0] == 0xFFFFFFFE && v128.data[1] == 0x00000001 && v128.data[2] == 0x00000000)?
    imgui.bit_array_clear_all_bits(&v128)
    imgui.bit_array_set_bit_range(&v128, 2, 33)
    im_check(ctx, v128.data[0] == 0xFFFFFFFC && v128.data[1] == 0x00000001 && v128.data[2] == 0x00000000)?
    imgui.bit_array_clear_all_bits(&v128)
    imgui.bit_array_set_bit_range(&v128, 0, 65)
    im_check(ctx, v128.data[0] == 0xFFFFFFFF && v128.data[1] == 0xFFFFFFFF && v128.data[2] == 0x00000001)?

    v129 : imgui.ImBitArray[129, 0]
    imgui.bit_array_clear_all_bits(&v129)
    im_check_eq(ctx, cast[i32](size_of(imgui.ImBitArray[129, 0])), 20)?
    imgui.bit_array_set_bit(&v129, 128)
    im_check(ctx, imgui.bit_array_test_bit(&v129, 128) == true)?
    return .Ok
}

// [SECTION] misc_pool_001

/** Test ImPool functions. */
misc_pool_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_pool_001", test_func = misc_pool_001_test})
}

misc_pool_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    pool : imgui.ImPool[imgui.ImGuiTabBar]
    defer imgui.pool_clear(g, &pool)
    _ = imgui.pool_get_or_add_by_key(&pool, 0x11)
    // May invalidate first point
    _ = imgui.pool_get_or_add_by_key(&pool, 0x22)
    t1 :: imgui.pool_get_by_key(&pool, 0x11) or_return im_check(ctx, false)
    t2 :: imgui.pool_get_by_key(&pool, 0x22) or_return im_check(ctx, false)
    // Upstream's t1 + 1, t2 + 1: the next item's address
    item_size :: size_of(imgui.ImGuiTabBar)
    im_check(ctx, cast[usize](t1) + item_size == cast[usize](t2))?
    im_check(ctx, imgui.pool_get_index(&pool, t1) == 0)?
    im_check(ctx, imgui.pool_get_index(&pool, t2) == 1)?
    im_check(ctx, imgui.pool_contains(&pool, t1) && imgui.pool_contains(&pool, t2))?
    im_check(ctx, imgui.pool_contains(&pool, cast[ptr[imgui.ImGuiTabBar]](cast[usize](t2) + item_size)) == false)?
    im_check(ctx, imgui.pool_get_by_index(&pool, imgui.pool_get_index(&pool, t1)) == t1)?
    im_check(ctx, imgui.pool_get_by_index(&pool, imgui.pool_get_index(&pool, t2)) == t2)?
    t3 :: imgui.pool_get_or_add_by_key(&pool, 0x33)
    im_check(ctx, imgui.pool_get_index(&pool, t3) == 2)?
    im_check(ctx, imgui.pool_get_map_size(&pool) == 3)?
    removed :: imgui.pool_get_by_key(&pool, 0x22) or_return im_check(ctx, false)
    imgui.pool_remove(&pool, 0x22, removed)
    im_check(ctx, imgui.pool_get_by_key(&pool, 0x22) == null)?
    im_check(ctx, imgui.pool_get_map_size(&pool) == 3)?
    t4 :: imgui.pool_get_or_add_by_key(&pool, 0x40)
    im_check(ctx, imgui.pool_get_index(&pool, t4) == 1)?
    im_check(ctx, imgui.pool_get_buf_size(&pool) == 3)?
    im_check(ctx, imgui.pool_get_map_size(&pool) == 4)?
    imgui.pool_clear(g, &pool)
    im_check(ctx, imgui.pool_get_map_size(&pool) == 0)?
    return .Ok
}

// [SECTION] misc_format_parse

/*
 * Test behavior of ImParseFormatTrimDecorations. The port's formats are Hemera's: upstream's "%.3f" is "%{.3}", "%f"
 * and "%d" are "%", and a width ("%03d") is an option ("%{03}"). Hemera's formats have no length modifiers like
 * "%I64d": the kind of value ("%{x}") is what sanitizing has to keep in their place.
 */
misc_format_parse #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, imgui.IMGUI_HELPERS_STRING_PORTED)?
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_format_parse", test_func = misc_format_parse_test})
}

/** Whether a string starts at a given offset into another's bytes, as upstream's pointer comparisons check. */
misc_format_parse_starts_at :: fn(out : string, base : string, offset : usize) -> bool {
    return cast[usize](out.data) == cast[usize](base.data) + offset
}

misc_format_parse_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * fmt = "blah blah"  -> return "" (previously was fmt)
     * fmt = "%.3f"       -> return fmt
     * fmt = "hello %.3f" -> return fmt + 6
     * fmt = "%.3f hello" -> return buf, "%.3f"
     */
    buf : u8[32]

    fmt := "blah blah"
    out := imgui.im_parse_format_trim_decorations(fmt, buf)
    im_check(ctx, out == "")?

    fmt = "%{.3}"
    out = imgui.im_parse_format_trim_decorations(fmt, buf)
    im_check(ctx, misc_format_parse_starts_at(out, fmt, 0) && out == fmt)?

    fmt = "hello %{.3}"
    out = imgui.im_parse_format_trim_decorations(fmt, buf)
    im_check(ctx, misc_format_parse_starts_at(out, fmt, 6))?
    im_check(ctx, out == "%{.3}")?

    fmt = "%%hi%{.3}"
    out = imgui.im_parse_format_trim_decorations(fmt, buf)
    im_check(ctx, misc_format_parse_starts_at(out, fmt, 4))?
    im_check(ctx, out == "%{.3}")?

    fmt = "hello %{.3} ms"
    out = imgui.im_parse_format_trim_decorations(fmt, buf)
    im_check(ctx, cast[usize](out.data) == cast[usize](&buf[0]))?
    im_check(ctx, out == "%{.3}")?

    fmt = "hello % blah"
    out = imgui.im_parse_format_trim_decorations(fmt, buf)
    im_check(ctx, cast[usize](out.data) == cast[usize](&buf[0]))?
    im_check(ctx, out == "%")?

    // Test ImParseFormatSanitizeForScanning()
    fmt = "%"
    im_check_eq(ctx, imgui.im_parse_format_sanitize_for_scanning(fmt, buf), fmt)?

    fmt = ""
    im_check_eq(ctx, imgui.im_parse_format_sanitize_for_scanning(fmt, buf), fmt)?

    fmt = "%{03}"
    im_check_eq(ctx, imgui.im_parse_format_sanitize_for_scanning(fmt, buf), "%")?

    fmt = "%{03.7}"
    im_check_eq(ctx, imgui.im_parse_format_sanitize_for_scanning(fmt, buf), "%")?

    // Check we don't accidentally strip those (upstream's "%I64d": here, the kind of value)
    fmt = "%{x}"
    im_check_eq(ctx, imgui.im_parse_format_sanitize_for_scanning(fmt, buf), fmt)?

    fmt = "%{07x}"
    im_check_eq(ctx, imgui.im_parse_format_sanitize_for_scanning(fmt, buf), "%{x}")?
    return .Ok
}

// [SECTION] misc_clipper

/** The clipper tests' variables. */
ClipperTestVars :: struct {
    /** Upstream's WindowOut, the window the clipper ran in, by its ID: the variables hold no pointers. */
    window_out_id          : imgui.ImGuiID,
    window_height_in_items : f32 = 10.0,
    items_in               : i32 = 100,
    items_out              : i32,
    force_display_start    : i32,
    force_display_end      : i32,
    offset_y1              : f32,
    offset_y2              : f32,
    /**
     * Upstream's ImBitVector ItemsOutMask, as its words in place, so the variables hold no pointers: room for the 200
     * items the config allows, and more.
     */
    items_out_mask              : u32[8],
    clipper_manual_item_height  : bool = true,
    clipper_unknown_items_count : bool,
    table_enable                : bool,
    table_freeze_rows           : i32,
}

/** How many items ClipperTestVars' mask has room for. */
CLIPPER_TEST_MASK_BITS : i32 : 8 * 32

/** ItemsOutMask.TestBit(): whether item n was output; false past the mask. */
clipper_test_bit :: fn(vars : ptr[ClipperTestVars], n : i32) -> bool {
    if n < 0 || n >= CLIPPER_TEST_MASK_BITS {
        return false
    }
    return imgui.im_bit_array_test_bit(vars.items_out_mask, n)
}

/** What the clipper tests that may draw a table reach. */
CLIPPER_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && imgui.IMGUI_LIST_CLIPPER_PORTED
    && imgui.WIDGETS_TEXT_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && TABLES_PORTED

/** Test ImGuiListClipper basic behavior. Test ImGuiListClipper with table frozen rows. */
misc_clipper #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, CLIPPER_TESTS_PORTED && DRIVER_INPUT_PORTED && imgui.IMGUI_NAVIGATION_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_clipper",
            gui_func = misc_clipper_gui,
            test_func = misc_clipper_test,
        },
        ClipperTestVars.{}
    )
}

misc_clipper_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ClipperTestVars](ctx)
    style :: imgui.get_style(g)

    expected_item_height :: imgui.get_text_line_height(g)
        + (if vars.table_enable { style.cell_padding.y * 2.0 } else { style.item_spacing.y })

    // Simpler to use remove padding and decoration
    imgui.push_style_var(g, .WindowPadding, f32.[0, 0])
    imgui.set_next_window_size(g, f32.[300, expected_item_height * vars.window_height_in_items])
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_NoTitleBar | NO_SAVED)

    open := true
    if vars.table_enable {
        // ImGui::SetCursorPosY(ImGui::GetCursorPosY() - ImGui::GetStyle().CellPadding.y); // Undo table offset
        open = imgui.begin_table(g, "table", 2, imgui.ImGuiTableFlags_ScrollY, f32.[0, 0], 0.0)
        if open {
            imgui.table_setup_scroll_freeze(g, 0, vars.table_freeze_rows)
        }
    }
    if open {
        vars.window_out_id = imgui.get_current_window(g).id
        vars.items_out = 0
        imgui.im_bit_array_clear_all_bits(vars.items_out_mask, CLIPPER_TEST_MASK_BITS)

        start_y :: imgui.get_cursor_screen_pos(g).y
        vars.offset_y1 = imgui.get_cursor_screen_pos(g).y - start_y

        items_count_passed_to_clipper := vars.items_in
        if vars.clipper_unknown_items_count {
            items_count_passed_to_clipper = 0x7FFFFFFF
        }
        clipper := imgui.ImGuiListClipper.{}
        if vars.clipper_manual_item_height {
            imgui.list_clipper_begin(g, &clipper, items_count_passed_to_clipper, expected_item_height)
        }
        else {
            imgui.list_clipper_begin(g, &clipper, items_count_passed_to_clipper, -1.0)
        }
        if vars.force_display_start != vars.force_display_end {
            imgui.list_clipper_include_items_by_index(&clipper, vars.force_display_start, vars.force_display_end)
        }
        loop {
            for n in clipper.display_start..<clipper.display_end {
                if vars.table_enable {
                    imgui.table_next_row(g, imgui.ImGuiTableRowFlags_None, 0.0)
                    _ = imgui.table_next_column(g)
                }
                imgui.text(g, "Item %{04}", n)
                /*
                 * ImGui::GetForegroundDrawList()->AddRect(ImGui::GetItemRectMin(), ImGui::GetItemRectMax(),
                 * IM_COL32(255, 255, 0, 255));
                 */
                vars.items_out += 1
                if n < CLIPPER_TEST_MASK_BITS {
                    imgui.im_bit_array_set_bit(vars.items_out_mask, n)
                }
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        vars.offset_y2 = imgui.get_cursor_screen_pos(g).y - start_y

        // Extraneous call
        imgui.list_clipper_end(g, &clipper)
        if vars.clipper_unknown_items_count {
            imgui.list_clipper_seek_cursor_for_item(g, &clipper, vars.items_in)
        }

        if vars.table_enable {
            imgui.end_table(g)
        }
    }
    imgui.end(g)
    imgui.pop_style_var(g, 1)

    if is_gui_func_only(ctx) {
        _ = imgui.begin(g, "Config", flags = NO_SAVED)
        _ = imgui.slider_int(g, "ItemsIn", &vars.items_in, 0, 200, "%", imgui.ImGuiSliderFlags_None)
        imgui.text(g, "ItemHeight = %", expected_item_height)
        _ = imgui.checkbox(g, "TableEnable", &vars.table_enable)
        _ = imgui.slider_int(g, "TableFreezeRows", &vars.table_freeze_rows, 0, 3, "%", imgui.ImGuiSliderFlags_None)
        _ = imgui.checkbox(g, "ClipperManualItemHeight", &vars.clipper_manual_item_height)
        _ = imgui.checkbox(g, "ClipperUnknownItemsCount", &vars.clipper_unknown_items_count)
        _ = imgui.drag_float(
            g,
            "WindowHeightInItems",
            &vars.window_height_in_items,
            1.0,
            1.0,
            100.0,
            "%{.1}",
            imgui.ImGuiSliderFlags_None
        )

        imgui.separator_text(g, "Output")
        imgui.text(g, "OffsetY1/Y2 = % -> %", vars.offset_y1, vars.offset_y2)

        imgui.end(g)
    }
    return .Ok
}

misc_clipper_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ClipperTestVars](ctx)
    // float item_height = ImGui::GetTextLineHeightWithSpacing(); // EXPECTED item height

    contents_step_count :: 5
    for clipper_step in 0..<3 {
        for contents_step in 0..<contents_step_count {
            vars.clipper_manual_item_height = clipper_step == 1
            vars.clipper_unknown_items_count = clipper_step == 3

            vars.table_enable = contents_step > 1
            vars.table_freeze_rows = if contents_step == 3 { 1 } else if contents_step == 4 { 2 } else { 0 }
            vars.force_display_start = 0
            vars.force_display_end = 0
            vars.items_in = 100
            extra_forced_items : i32 = 0
            if contents_step == 1 {
                extra_forced_items = 2
                vars.force_display_start = 15
                vars.force_display_end = 15 + extra_forced_items
            }
            log_info(
                ctx,
                "STEP %-%, Table=%, TableFreezeRows=%, ClipperManualItemHeight=% UnknownItemsCount=%",
                clipper_step,
                contents_step,
                vars.table_enable,
                vars.table_freeze_rows,
                vars.clipper_manual_item_height,
                vars.clipper_unknown_items_count
            )
            style :: imgui.get_style(g)
            item_height :: imgui.get_text_line_height(g)
                + (if vars.table_enable { style.cell_padding.y * 2.0 } else { style.item_spacing.y })

            yield(ctx)
            yield(ctx)
            window_out :: get_window_by_ref_id(ctx, vars.window_out_id) or_return im_check(ctx, false)
            set_ref_window(ctx, window_out)
            window_focus(ctx, "")

            // Test only rendering items 0->9
            vars.window_height_in_items = 10.0
            vars.items_in = 100
            scroll_to_top(ctx, "")
            yield(ctx)
            im_check_eq(ctx, vars.offset_y2, cast[f32](vars.items_in) * item_height)?
            im_check_eq(ctx, vars.items_out, 10 + extra_forced_items)?
            if extra_forced_items > 0 {
                im_check(ctx, clipper_test_bit(vars, vars.force_display_start) == true)?
                im_check(ctx, clipper_test_bit(vars, vars.force_display_start - 1) == false)?
                im_check(ctx, clipper_test_bit(vars, vars.force_display_end) == false)?
            }
            // Test only rendering items 0->10 (window slightly taller)
            vars.window_height_in_items = 10.5
            vars.items_in = 100
            yield(ctx)
            im_check_eq(ctx, vars.offset_y2, cast[f32](vars.items_in) * item_height)?
            im_check_eq(ctx, vars.items_out, 11 + extra_forced_items)?

            /*
             * Test rendering 0 + trailing items (window scrolled one page down)
             * The forced item 15,16 are on page 2 so on this page here
             */
            vars.window_height_in_items = 10.0
            vars.items_in = 100
            yield(ctx)
            key_press(ctx, key(.PageDown))
            yield(ctx)
            im_check_eq(ctx, vars.offset_y2, cast[f32](vars.items_in) * item_height)?
            if vars.clipper_manual_item_height {
                im_check_eq(ctx, vars.items_out, 10)?
            }
            else {
                im_check_eq(ctx, vars.items_out, 1 + 10)?
            }
            if vars.clipper_manual_item_height && vars.table_freeze_rows == 0 {
                im_check(ctx, clipper_test_bit(vars, 0) == false)?
            }
            else {
                im_check(ctx, clipper_test_bit(vars, 0) == true)?
            }

            // Scroll to bottom
            scroll_to_bottom(ctx, "")
            im_check_eq(ctx, vars.offset_y2, cast[f32](vars.items_in) * item_height)?
            // Slight artifact of our size/alignment, item 89 is flagged as visible
            extra_at_top_of_visibility_line : i32 = if vars.table_enable { 0 } else { 1 }
            if vars.clipper_manual_item_height {
                im_check_eq(ctx, vars.items_out, extra_at_top_of_visibility_line + 10 + extra_forced_items)?
            }
            else {
                im_check_eq(ctx, vars.items_out, 1 + extra_at_top_of_visibility_line + 10 + extra_forced_items)?
            }
            if vars.clipper_manual_item_height && vars.table_freeze_rows == 0 {
                im_check(ctx, clipper_test_bit(vars, 0) == false)?
            }
            else {
                im_check(ctx, clipper_test_bit(vars, 0) == true)?
            }
            // IM_CHECK(vars.ItemsOutMask.TestBit(0 + vars.TableFreezeRows) == true);
            im_check(ctx, clipper_test_bit(vars, 1 + vars.table_freeze_rows) == false)?

            // IM_CHECK(vars.ItemsOutMask.TestBit(89 + vars.TableFreezeRows) == false);
            im_check(ctx, clipper_test_bit(vars, 90 + vars.table_freeze_rows) == true)?
            im_check(ctx, clipper_test_bit(vars, 99) == true)?
            if extra_forced_items > 0 {
                im_check(ctx, clipper_test_bit(vars, vars.force_display_start) == true)?
                im_check(ctx, clipper_test_bit(vars, vars.force_display_start - 1) == false)?
                im_check(ctx, clipper_test_bit(vars, vars.force_display_end) == false)?
            }

            // Test some edges cases
            vars.items_in = 1
            yield(ctx)
            yield(ctx)
            im_check_eq(ctx, vars.offset_y2, cast[f32](vars.items_in) * item_height)?
            im_check_eq(ctx, vars.items_out, 1)?
            im_check_eq(ctx, clipper_test_bit(vars, 0), true)?

            // Test some edges cases
            vars.items_in = 0
            yield(ctx)
            im_check_eq(ctx, vars.offset_y2, cast[f32](vars.items_in) * item_height)?
            im_check_eq(ctx, vars.items_out, 0)?
        }
    }
    return .Ok
}

// [SECTION] misc_clipper_dupe_ranges

/** Test user submitting duplicate ranges. */
misc_clipper_dupe_ranges #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, CLIPPER_TESTS_PORTED && DRIVER_INPUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_clipper_dupe_ranges",
            gui_func = misc_clipper_gui,
            test_func = misc_clipper_dupe_ranges_test,
        },
        ClipperTestVars.{}
    )
}

misc_clipper_dupe_ranges_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[ClipperTestVars](ctx)

    vars.clipper_manual_item_height = false
    vars.force_display_start = 0
    vars.force_display_end = 1
    window_out :: get_window_by_ref_id(ctx, vars.window_out_id) or_return im_check(ctx, false)
    set_ref_window(ctx, window_out)
    vars.window_height_in_items = 10.0
    vars.items_in = 100
    scroll_to_top(ctx, "")
    yield(ctx, 2)
    im_check_eq(ctx, vars.items_out, 10)?

    vars.force_display_start = 0
    vars.force_display_end = 0
    scroll_to_bottom(ctx, "")
    yield(ctx, 2)
    im_check_eq(ctx, vars.items_out, 1 + 11)?

    vars.force_display_start = 0
    vars.force_display_end = 1
    yield(ctx, 2)
    im_check_eq(ctx, vars.items_out, 1 + 11)?
    return .Ok
}

// [SECTION] misc_clipper_layout

/** Test that ImGuiListClippr effect on layout is correct. */
misc_clipper_layout #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_clipper_layout", gui_func = misc_clipper_layout_gui})
}

misc_clipper_layout_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window 1", flags = NO_SAVED)
    w0c :: imgui.get_current_window(g).content_size
    imgui.text(g, "ContentHeight %", w0c.y)

    for n in 0..<99 {
        imgui.text(g, "%", n)
    }
    w0a :: imgui.get_cursor_pos(g)
    imgui.same_line(g, 0.0, -1.0)
    w0b :: imgui.get_cursor_pos(g)
    imgui.end(g)

    _ = imgui.begin(g, "Test Window 2", flags = NO_SAVED)
    w1c :: imgui.get_current_window(g).content_size
    imgui.text(g, "ContentHeight %", w1c.y)

    clipper := imgui.ImGuiListClipper.{}
    imgui.list_clipper_begin(g, &clipper, 99, -1.0)
    loop {
        for n in clipper.display_start..<clipper.display_end {
            imgui.text(g, "%", n)
        }
    }
    while imgui.list_clipper_step(g, &clipper)
    w1a :: imgui.get_cursor_pos(g)
    imgui.same_line(g, 0.0, -1.0)
    w1b :: imgui.get_cursor_pos(g)
    imgui.end(g)

    im_check_eq(ctx, w0a, w1a)?
    im_check_eq(ctx, w0b.y, w1b.y)?
    if !is_first_gui_frame(ctx) {
        im_check_eq(ctx, w0c.y, w1c.y)?
    }
    return .Ok
}

// [SECTION] misc_clipper_single

/** Test edge cases with single item or zero items clipper. */
misc_clipper_single #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.IMGUI_LIST_CLIPPER_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{category = "misc", name = "misc_clipper_single", gui_func = misc_clipper_single_gui},
        ClipperTestVars.{}
    )
}

misc_clipper_single_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[ClipperTestVars](ctx)

    vars.window_out_id = imgui.get_current_window(g).id
    vars.items_out = 0
    imgui.im_bit_array_clear_all_bits(vars.items_out_mask, CLIPPER_TEST_MASK_BITS)

    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_NoTitleBar | NO_SAVED)
    section :: i32.[5, 1, 5, 0, 2]
    for item_count, section_n in section {
        log_debug(ctx, "item_count = %", item_count)
        imgui.text(g, "Begin")

        start_y :: imgui.get_cursor_screen_pos(g).y
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, item_count, -1.0)
        loop {
            for item_n in clipper.display_start..<clipper.display_end {
                storage : u8[64]
                label := text_buffer.make(storage)
                text_buffer.append_format(&label, "Section % Button %", section_n, item_n)
                _ = imgui.button(g, text_buffer.as_string(&label), f32.[-imgui.FLT_MIN, 0.0])
            }
        }
        while imgui.list_clipper_step(g, &clipper)

        vars.offset_y2 = imgui.get_cursor_screen_pos(g).y - start_y
        im_check_eq(ctx, vars.offset_y2, imgui.get_frame_height_with_spacing(g) * cast[f32](item_count))?

        imgui.text(g, "End")
        imgui.separator(g)
    }
    imgui.end(g)
    return .Ok
}

// [SECTION] misc_clipper_log

/** Test Log function bypassing clipper. */
misc_clipper_log #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.IMGUI_LIST_CLIPPER_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.IMGUI_LOGGING_PORTED
    )?
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_clipper_log", gui_func = misc_clipper_log_gui})
}

misc_clipper_log_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_NoTitleBar | NO_SAVED)
    imgui.log_to_clipboard(g, -1)
    clipper := imgui.ImGuiListClipper.{}
    imgui.list_clipper_begin(g, &clipper, 100, -1.0)
    loop {
        for n in clipper.display_start..<clipper.display_end {
            imgui.text(g, "%", n)
        }
    }
    while imgui.list_clipper_step(g, &clipper)
    imgui.log_finish(g)
    clipboard :: imgui.get_clipboard_text(g)
    count_lines : i32 = 0
    for c in string_bytes(clipboard) {
        if c == 0x0A {
            count_lines += 1
        }
    }
    im_check_eq(ctx, count_lines, 100)?
    imgui.end(g)
    return .Ok
}

// [SECTION] misc_clipper_floating_point_precision

/*
 * Test clipper with high number of entries (we have mitigation code to reduce floating point issues) (#3609, #3962)
 * Note that some other features will likely fail to work nicely with those ranges.
 */
misc_clipper_floating_point_precision #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.WIDGETS_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_clipper_floating_point_precision",
            gui_func = misc_clipper_floating_point_precision_gui,
            test_func = misc_clipper_floating_point_precision_test,
        }
    )
}

misc_clipper_floating_point_precision_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", flags = imgui.ImGuiWindowFlags_NoTitleBar | NO_SAVED)
    {
        count : i32 = if vars.step == 0 {
            100000
        }
        else if vars.step == 1 {
            10000000
        }
        else if vars.step == 2 {
            100000000
        }
        else {
            0
        }

        y1 :: imgui.get_cursor_screen_pos(g).y
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, count, -1.0)
        loop {
            for n in clipper.display_start..<clipper.display_end {
                imgui.text(g, "%", n)
            }
        }
        while imgui.list_clipper_step(g, &clipper)
        y2 :: imgui.get_cursor_screen_pos(g).y
        im_check_eq(ctx, y2 - y1, cast[f32](count) * imgui.get_text_line_height_with_spacing(g))?
    }
    imgui.end(g)
    return .Ok
}

misc_clipper_floating_point_precision_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    for step in 0..<4 {
        log_info(ctx, "STEP %", step)
        vars.step = cast[i32](step)
        yield(ctx)
        scroll_to_top(ctx, "")
        yield(ctx, 2)
        scroll_to_bottom(ctx, "")
        yield(ctx, 2)
    }
    return .Ok
}

// [SECTION] misc_clipboard

/** Test basic clipboard, test that clipboard is empty on start. */
misc_clipboard #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_clipboard", test_func = misc_clipboard_test})
}

misc_clipboard_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // By specs, the testing system should provide an empty clipboard (we don't want user clipboard leaking into tests!)
    clipboard_text := imgui.get_clipboard_text(g)
    im_check_str_eq(ctx, clipboard_text, "")?

    // Regular clipboard test
    message :: "Clippy is alive."
    imgui.set_clipboard_text(g, message)
    clipboard_text = imgui.get_clipboard_text(g)
    im_check_str_eq(ctx, message, clipboard_text)?
    return .Ok
}

// [SECTION] misc_utf8

/*
 * Test UTF-8 encoding and decoding.
 * Note that this is ONLY testing encoding/decoding, we are not attempting to display those characters not trying to be
 * i18n compliant
 */
misc_utf8 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_utf8", test_func = misc_utf8_test})
}

/**
 * Whether ImTextStrFromUtf8 decodes a text to the code points std:unicode does, and ImTextStrToUtf8 encodes them back
 * to the same bytes: upstream's check_utf8, its expected code points from the compiler's U"" literal.
 */
misc_utf8_check :: fn(utf8 : string) -> bool {
    bytes :: string_bytes(utf8)
    unicode_points : u32[1024]
    unicode_count : usize = 0
    at : usize = 0
    loop {
        point, length :: unicode.decode(bytes, at)
        if length == 0 {
            return false
        }
        if unicode_count >= unicode_points.count {
            return false
        }
        unicode_points[unicode_count] = point
        unicode_count += 1
        at += length
    }
    while at < bytes.count
    utf8_len :: bytes.count
    max_chars :: utf8_len * 4 + 1

    converted_storage : u32[4096]
    reconverted_storage : u8[4096]
    if max_chars > converted_storage.count || max_chars > reconverted_storage.count {
        return false
    }
    converted :: converted_storage[0..<max_chars]
    reconverted :: reconverted_storage[0..<max_chars]

    // Convert UTF-8 text to unicode codepoints and check against expected value.
    result_bytes := imgui.im_text_str_from_utf8(converted, utf8)
    success := cast[usize](result_bytes) == unicode_count
    if success {
        for c, n in converted {
            if n < unicode_count && n < unicode_points.count && c != unicode_points[n] {
                success = false
            }
        }
    }

    // Convert resulting unicode codepoints back to UTF-8 and check them against initial UTF-8 input value.
    if success {
        result_bytes = imgui.im_text_str_to_utf8(reconverted, converted[0..<min(unicode_count, converted.count)])
        success = success && utf8_len == cast[usize](result_bytes)
        if success {
            for c, n in bytes {
                if n < reconverted.count && reconverted[n] != c {
                    success = false
                }
            }
        }
    }
    return success
}

/**
 * IM_FIRST_CODEPOINT_OP: decode the first code point of a zero-terminated byte sequence both with its end given and
 * without (read up to its 0), check both took the same bytes and none past its end, and compare the code point with
 * expect: equal if equal is true, different otherwise.
 */
misc_utf8_first_codepoint_op :: fn(
    ctx : ptr[mut ImGuiTestContext],
    str : u8[],
    expect : u32,
    equal : bool,
    location := #caller_location
) {
    len : usize = 0
    for c in str {
        if c == 0 {
            break
        }
        len += 1
    }
    codepoint1 : u32 = 0
    codepoint2 : u32 = 0
    // The bytes up to the 0 (upstream's end), then all of them with the 0 (upstream's NULL end)
    consumed1 :: imgui.im_text_char_from_utf8(&codepoint1, string_of_bytes(str[0..<min(len, str.count)]))
    consumed2 :: imgui.im_text_char_from_utf8(&codepoint2, string_of_bytes(str))
    im_check_eq_no_ret(ctx, consumed1, consumed2, location)
    im_check_le_no_ret(ctx, cast[usize](consumed1), len, location)
    im_check_le_no_ret(ctx, cast[usize](consumed2), len, location)
    if equal {
        im_check_eq_no_ret(ctx, codepoint1, expect, location)
    }
    else {
        im_check_ne_no_ret(ctx, codepoint1, expect, location)
    }
}

/** A range of valid UTF-8 sequences: each byte's least and most, two by two, 0 past the sequence's length. */
MiscUtf8Range :: alias u8[8]

misc_utf8_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // ImWchar is 32 bits in the port (IMGUI_USE_WCHAR32): test whether 32bit codepoints are correctly decoded.
    misc_utf8_first_codepoint_op(ctx, string_bytes("\u{1F60D}"), 0x0001F60D, true)

    /*
     * Test data taken from https://bitbucket.org/knight666/utf8rewind/src/default/testdata/big-list-of-naughty-strings-master/blns.txt
     */

    /*
     * Special Characters
     * Strings which contain common special ASCII characters (may need to be escaped)
     */
    im_check_no_ret(ctx, misc_utf8_check(",./;'[]\\-="))
    im_check_no_ret(ctx, misc_utf8_check("<>?:\"{}|_+"))
    im_check_no_ret(ctx, misc_utf8_check("!@#$%^&*()`~"))

    /*
     * Unicode Symbols
     * Strings which contain common unicode symbols (e.g. smart quotes)
     */
    im_check_no_ret(ctx, misc_utf8_check("\u{3A9}\u{2248}\u{E7}\u{221A}\u{222B}\u{2DC}\u{B5}\u{2264}\u{2265}\u{F7}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{E5}\u{DF}\u{2202}\u{192}\u{A9}\u{2D9}\u{2206}\u{2DA}\u{AC}\u{2026}\u{E6}"))
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{153}\u{2211}\u{B4}\u{AE}\u{2020}\u{A5}\u{A8}\u{2C6}\u{F8}\u{3C0}\u{201C}\u{2018}")
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{A1}\u{2122}\u{A3}\u{A2}\u{221E}\u{A7}\u{B6}\u{2022}\u{AA}\u{BA}\u{2013}\u{2260}")
    )
    im_check_no_ret(ctx, misc_utf8_check("\u{B8}\u{2DB}\u{C7}\u{25CA}\u{131}\u{2DC}\u{C2}\u{AF}\u{2D8}\u{BF}"))
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{C5}\u{CD}\u{CE}\u{CF}\u{2DD}\u{D3}\u{D4}\u{F8FF}\u{D2}\u{DA}\u{C6}\u{2603}")
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{152}\u{201E}\u{B4}\u{2030}\u{2C7}\u{C1}\u{A8}\u{2C6}\u{D8}\u{220F}\u{201D}\u{2019}")
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check("`\u{2044}\u{20AC}\u{2039}\u{203A}\u{FB01}\u{FB02}\u{2021}\u{B0}\u{B7}\u{201A}\u{2014}\u{B1}")
    )
    im_check_no_ret(ctx, misc_utf8_check("\u{215B}\u{215C}\u{215D}\u{215E}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{660}\u{661}\u{662}\u{663}\u{664}\u{665}\u{666}\u{667}\u{668}\u{669}"))

    /*
     * Unicode Subscript/Superscript
     * Strings which contain unicode subscripts/superscripts; can cause rendering issues
     */
    im_check_no_ret(ctx, misc_utf8_check("\u{2070}\u{2074}\u{2075}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{2080}\u{2081}\u{2082}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{2070}\u{2074}\u{2075}\u{2080}\u{2081}\u{2082}"))

    /*
     * Two-Byte Characters
     * Strings which contain two-byte characters: can cause rendering issues or character-length issues
     */
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{7530}\u{4E2D}\u{3055}\u{3093}\u{306B}\u{3042}\u{3052}\u{3066}\u{4E0B}\u{3055}\u{3044}")
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{30D1}\u{30FC}\u{30C6}\u{30A3}\u{30FC}\u{3078}\u{884C}\u{304B}\u{306A}\u{3044}\u{304B}")
    )
    im_check_no_ret(ctx, misc_utf8_check("\u{548C}\u{88FD}\u{6F22}\u{8A9E}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{90E8}\u{843D}\u{683C}"))
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{C0AC}\u{D68C}\u{ACFC}\u{D559}\u{C6D0} \u{C5B4}\u{D559}\u{C5F0}\u{AD6C}\u{C18C}")
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{CC26}\u{CC28}\u{B97C} \u{D0C0}\u{ACE0} \u{C628} \u{D3B2}\u{C2DC}\u{B9E8}\u{ACFC} \u{C45B}\u{B2E4}\u{B9AC} \u{B620}\u{BC29}\u{AC01}\u{D558}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{793E}\u{6703}\u{79D1}\u{5B78}\u{9662}\u{8A9E}\u{5B78}\u{7814}\u{7A76}\u{6240}")
    )
    im_check_no_ret(ctx, misc_utf8_check("\u{C6B8}\u{B780}\u{BC14}\u{D1A0}\u{B974}"))
    // im_check_no_ret(ctx, misc_utf8_check("\u{2070E}\u{20731}\u{20779}\u{20C53}\u{20C78}\u{20C96}\u{20CCF}"))

    /*
     * Emoji
     * Strings which contain Emoji; should be the same behavior as two-byte characters, but not always
     */
    im_check_no_ret(ctx, misc_utf8_check("\u{1F60D}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{1F469}\u{1F3FD}"))
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{1F47E} \u{1F647} \u{1F481} \u{1F645} \u{1F646} \u{1F64B} \u{1F64E} \u{1F64D}")
    )
    im_check_no_ret(ctx, misc_utf8_check("\u{1F435} \u{1F648} \u{1F649} \u{1F64A}"))
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{2764}\u{FE0F} \u{1F494} \u{1F48C} \u{1F495} \u{1F49E} \u{1F493} \u{1F497} \u{1F496} \u{1F498} \u{1F49D} \u{1F49F} \u{1F49C} \u{1F49B} \u{1F49A} \u{1F499}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{270B}\u{1F3FF} \u{1F4AA}\u{1F3FF} \u{1F450}\u{1F3FF} \u{1F64C}\u{1F3FF} \u{1F44F}\u{1F3FF} \u{1F64F}\u{1F3FF}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check("\u{1F6BE} \u{1F192} \u{1F193} \u{1F195} \u{1F196} \u{1F197} \u{1F199} \u{1F3E7}")
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "0\u{FE0F}\u{20E3} 1\u{FE0F}\u{20E3} 2\u{FE0F}\u{20E3} 3\u{FE0F}\u{20E3} 4\u{FE0F}\u{20E3} 5\u{FE0F}\u{20E3} 6\u{FE0F}\u{20E3} 7\u{FE0F}\u{20E3} 8\u{FE0F}\u{20E3} 9\u{FE0F}\u{20E3} \u{1F51F}"
        )
    )
    /*
     * Unicode Numbers
     * Strings which contain unicode numbers; if the code is localized, it should see the input as numeric
     */
    im_check_no_ret(ctx, misc_utf8_check("\u{FF11}\u{FF12}\u{FF13}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{661}\u{662}\u{663}"))

    /*
     * Unicode Spaces
     * Strings which contain unicode space characters with special properties (c.f. https://www.cs.tut.fi/~jkorpela/chars/spaces.html)
     */
    im_check_no_ret(ctx, misc_utf8_check("\u{200B}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{180E}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{FEFF}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{2423}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{2422}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{2421}"))

    /*
     * Trick Unicode
     * Strings which contain unicode with unusual properties (e.g. Right-to-left override) (c.f. http://www.unicode.org/charts/PDF/U2000.pdf)
     */
    im_check_no_ret(ctx, misc_utf8_check("\u{202A}\u{202A}test\u{202A}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{202B}test\u{202B}"))
    im_check_no_ret(ctx, misc_utf8_check("test"))
    im_check_no_ret(ctx, misc_utf8_check("test\u{2060}test\u{202B}"))
    im_check_no_ret(ctx, misc_utf8_check("\u{2066}test\u{2067}"))

    /*
     * Unicode font
     * Strings which contain bold/italic/etc. versions of normal characters
     */
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{FF34}\u{FF48}\u{FF45} \u{FF51}\u{FF55}\u{FF49}\u{FF43}\u{FF4B} \u{FF42}\u{FF52}\u{FF4F}\u{FF57}\u{FF4E} \u{FF46}\u{FF4F}\u{FF58} \u{FF4A}\u{FF55}\u{FF4D}\u{FF50}\u{FF53} \u{FF4F}\u{FF56}\u{FF45}\u{FF52} \u{FF54}\u{FF48}\u{FF45} \u{FF4C}\u{FF41}\u{FF5A}\u{FF59} \u{FF44}\u{FF4F}\u{FF47}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{1D413}\u{1D421}\u{1D41E} \u{1D42A}\u{1D42E}\u{1D422}\u{1D41C}\u{1D424} \u{1D41B}\u{1D42B}\u{1D428}\u{1D430}\u{1D427} \u{1D41F}\u{1D428}\u{1D431} \u{1D423}\u{1D42E}\u{1D426}\u{1D429}\u{1D42C} \u{1D428}\u{1D42F}\u{1D41E}\u{1D42B} \u{1D42D}\u{1D421}\u{1D41E} \u{1D425}\u{1D41A}\u{1D433}\u{1D432} \u{1D41D}\u{1D428}\u{1D420}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{1D57F}\u{1D58D}\u{1D58A} \u{1D596}\u{1D59A}\u{1D58E}\u{1D588}\u{1D590} \u{1D587}\u{1D597}\u{1D594}\u{1D59C}\u{1D593} \u{1D58B}\u{1D594}\u{1D59D} \u{1D58F}\u{1D59A}\u{1D592}\u{1D595}\u{1D598} \u{1D594}\u{1D59B}\u{1D58A}\u{1D597} \u{1D599}\u{1D58D}\u{1D58A} \u{1D591}\u{1D586}\u{1D59F}\u{1D59E} \u{1D589}\u{1D594}\u{1D58C}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{1D47B}\u{1D489}\u{1D486} \u{1D492}\u{1D496}\u{1D48A}\u{1D484}\u{1D48C} \u{1D483}\u{1D493}\u{1D490}\u{1D498}\u{1D48F} \u{1D487}\u{1D490}\u{1D499} \u{1D48B}\u{1D496}\u{1D48E}\u{1D491}\u{1D494} \u{1D490}\u{1D497}\u{1D486}\u{1D493} \u{1D495}\u{1D489}\u{1D486} \u{1D48D}\u{1D482}\u{1D49B}\u{1D49A} \u{1D485}\u{1D490}\u{1D488}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{1D4E3}\u{1D4F1}\u{1D4EE} \u{1D4FA}\u{1D4FE}\u{1D4F2}\u{1D4EC}\u{1D4F4} \u{1D4EB}\u{1D4FB}\u{1D4F8}\u{1D500}\u{1D4F7} \u{1D4EF}\u{1D4F8}\u{1D501} \u{1D4F3}\u{1D4FE}\u{1D4F6}\u{1D4F9}\u{1D4FC} \u{1D4F8}\u{1D4FF}\u{1D4EE}\u{1D4FB} \u{1D4FD}\u{1D4F1}\u{1D4EE} \u{1D4F5}\u{1D4EA}\u{1D503}\u{1D502} \u{1D4ED}\u{1D4F8}\u{1D4F0}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{1D54B}\u{1D559}\u{1D556} \u{1D562}\u{1D566}\u{1D55A}\u{1D554}\u{1D55C} \u{1D553}\u{1D563}\u{1D560}\u{1D568}\u{1D55F} \u{1D557}\u{1D560}\u{1D569} \u{1D55B}\u{1D566}\u{1D55E}\u{1D561}\u{1D564} \u{1D560}\u{1D567}\u{1D556}\u{1D563} \u{1D565}\u{1D559}\u{1D556} \u{1D55D}\u{1D552}\u{1D56B}\u{1D56A} \u{1D555}\u{1D560}\u{1D558}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{1D683}\u{1D691}\u{1D68E} \u{1D69A}\u{1D69E}\u{1D692}\u{1D68C}\u{1D694} \u{1D68B}\u{1D69B}\u{1D698}\u{1D6A0}\u{1D697} \u{1D68F}\u{1D698}\u{1D6A1} \u{1D693}\u{1D69E}\u{1D696}\u{1D699}\u{1D69C} \u{1D698}\u{1D69F}\u{1D68E}\u{1D69B} \u{1D69D}\u{1D691}\u{1D68E} \u{1D695}\u{1D68A}\u{1D6A3}\u{1D6A2} \u{1D68D}\u{1D698}\u{1D690}"
        )
    )
    im_check_no_ret(
        ctx,
        misc_utf8_check(
            "\u{24AF}\u{24A3}\u{24A0} \u{24AC}\u{24B0}\u{24A4}\u{249E}\u{24A6} \u{249D}\u{24AD}\u{24AA}\u{24B2}\u{24A9} \u{24A1}\u{24AA}\u{24B3} \u{24A5}\u{24B0}\u{24A8}\u{24AB}\u{24AE} \u{24AA}\u{24B1}\u{24A0}\u{24AD} \u{24AF}\u{24A3}\u{24A0} \u{24A7}\u{249C}\u{24B5}\u{24B4} \u{249F}\u{24AA}\u{24A2}"
        )
    )

    // Invalid inputs
    /*
     * FIXME-MISC: ImTextCharFromUtf8() returns 0 codepoint when first byte is not valid utf-8. If first byte is valid
     * utf-8 but codepoint is still invalid - IM_UNICODE_CODEPOINT_INVALID is returned.
     */
    // U+0000 - U+007F   00-7F
    misc_utf8_first_codepoint_op(ctx, u8.[0x80, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)
    misc_utf8_first_codepoint_op(ctx, u8.[0xFF, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)
    valid_ranges :: MiscUtf8Range.[
        // U+0080   - U+07FF   C2-DF  80-BF
        u8.[0xC2, 0xDF, 0x80, 0xBF, 0, 0, 0, 0],
        // U+0800   - U+0FFF   E0     A0-BF  80-BF
        u8.[0xE0, 0xE0, 0xA0, 0xBF, 0x80, 0xBF, 0, 0],
        // U+1000   - U+CFFF   E1-EC  80-BF  80-BF
        u8.[0xE1, 0xEC, 0x80, 0xBF, 0x80, 0xBF, 0, 0],
        // U+D000   - U+D7FF   ED     80-9F  80-BF
        u8.[0xED, 0xED, 0x80, 0x9F, 0x80, 0xBF, 0, 0],
        // U+E000   - U+FFFF   EE-EF  80-BF  80-BF
        u8.[0xEE, 0xEF, 0x80, 0xBF, 0x80, 0xBF, 0, 0],
        // U+10000  - U+3FFFF  F0     90-BF  80-BF  80-BF
        u8.[0xF0, 0xF0, 0x90, 0xBF, 0x80, 0xBF, 0x80, 0xBF],
        // U+40000  - U+FFFFF  F1-F3  80-BF  80-BF  80-BF
        u8.[0xF1, 0xF3, 0x80, 0xBF, 0x80, 0xBF, 0x80, 0xBF],
        // U+100000 - U+10FFFF F4     80-8F  80-BF  80-BF
        u8.[0xF4, 0xF4, 0x80, 0x8F, 0x80, 0xBF, 0x80, 0xBF]
    ]
    for range in valid_ranges {
        // The sequence and its terminating 0
        seq : u8[5]

        // 6 bit mask, 2 bits for each of 1-3 bytes in tested sequence.
        for mask in 0..<(1 << cast[u32](3 * 2)) {
            /*
             * First byte follows a sequence between valid ranges. Use always-valid byte, couple out of range cases are
             * tested manually.
             */
            seq[0] = if (mask % 2) == 0 { range[0] } else { range[1] }

            // 1-3 bytes will be tested as follows: in range, below valid range, above valid range.
            for n in 1..<4 {
                /*
                 * Bit 0 - 0: test out of range, 1: test in range.
                 * Bit 1 - 0: test end of range, 1: test start of range.
                 */
                shift :: cast[u32]((n - 1) * 2)
                b :: (mask & (3 << shift)) >> shift
                byte_n :: n * 2
                if range[byte_n + 0] != 0 {
                    seq[n] = if (b & 2) != 0 { range[byte_n + 0] } else { range[byte_n + 1] }
                    if (b & 1) == 0 {
                        // Move byte out of valid range
                        if (b & 2) != 0 {
                            seq[n] -= 1
                        }
                        else {
                            seq[n] += 1
                        }
                    }
                }
                else {
                    seq[n] = 0
                }
            }

            in_range_mask :: (if seq[1] != 0 { 1 } else { 0 })
                | (if seq[2] != 0 { 4 } else { 0 })
                | (if seq[3] != 0 { 16 } else { 0 })
            // All bytes were in a valid range.
            if (mask & in_range_mask) == in_range_mask {
                misc_utf8_first_codepoint_op(ctx, seq, imgui.IM_UNICODE_CODEPOINT_INVALID, false)
            }
            else {
                misc_utf8_first_codepoint_op(ctx, seq, imgui.IM_UNICODE_CODEPOINT_INVALID, true)
            }
        }
    }
    // Two byte sequence, first byte before valid range.
    misc_utf8_first_codepoint_op(ctx, u8.[0xC1, 0x80, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)
    // Four byte sequence, first byte after valid range.
    misc_utf8_first_codepoint_op(ctx, u8.[0xF5, 0x80, 0x80, 0x80, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)

    // Incomplete inputs
    misc_utf8_first_codepoint_op(ctx, u8.[0xE0, 0xA0, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)
    misc_utf8_first_codepoint_op(ctx, u8.[0xF0, 0x90, 0x80, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)
    misc_utf8_first_codepoint_op(ctx, u8.[0xED, 0xA0, 0x80, 0], imgui.IM_UNICODE_CODEPOINT_INVALID, true)
    return .Ok
}

// [SECTION] misc_utf8_backward

/**
 * Test going backward in a UTF-8 stream. FIXME-TESTS: Could probably more thoroughly validate cases of invalid UTF-8.
 */
misc_utf8_backward #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_utf8_backward", test_func = misc_utf8_backward_test})
}

/** The offset into text of a rest of it, as an upstream pointer is its distance from the text's start. */
misc_utf8_backward_offset :: fn(text : string, rest : string) -> usize {
    return text.count - rest.count
}

misc_utf8_backward_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    str1 :: "hello"
    im_check(ctx, misc_utf8_backward_offset(str1, imgui.im_text_find_previous_utf8_codepoint(str1, str1)) == 0)?
    im_check(ctx, misc_utf8_backward_offset(str1, imgui.im_text_find_previous_utf8_codepoint(str1, str1[1..])) == 0)?
    im_check(ctx, misc_utf8_backward_offset(str1, imgui.im_text_find_previous_utf8_codepoint(str1, str1[5..])) == 4)?

    // KAKIKUKEKO (5 codepoints)
    str2 :: "\u{304B}\u{304D}\u{304F}\u{3051}\u{3053}"
    im_check(ctx, misc_utf8_backward_offset(str2, imgui.im_text_find_previous_utf8_codepoint(str2, str2)) == 0)?
    im_check(ctx, misc_utf8_backward_offset(str2, imgui.im_text_find_previous_utf8_codepoint(str2, str2[1..])) == 0)?
    im_check(ctx, misc_utf8_backward_offset(str2, imgui.im_text_find_previous_utf8_codepoint(str2, str2[2..])) == 0)?
    im_check(ctx, misc_utf8_backward_offset(str2, imgui.im_text_find_previous_utf8_codepoint(str2, str2[3..])) == 0)?
    im_check(ctx, misc_utf8_backward_offset(str2, imgui.im_text_find_previous_utf8_codepoint(str2, str2[4..])) == 3)?
    im_check(
        ctx,
        misc_utf8_backward_offset(str2, imgui.im_text_find_previous_utf8_codepoint(str2, str2[5 * 3..])) == 4 * 3
    )?
    return .Ok
}

// [SECTION] misc_utf16_surrogate

/** UTF-16 surrogate pairs, decoded into one 32-bit character (ImWchar is 32 bits in the port). */
misc_utf16_surrogate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(
        t,
        ImGuiTest.{category = "misc", name = "misc_utf16_surrogate", test_func = misc_utf16_surrogate_test}
    )
}

misc_utf16_surrogate_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * See: http://www.russellcottrell.com/greek/utilities/SurrogatePairCalculator.htm
     * 0x20628 = 0xD841 + 0xDE28
     */
    io :: &ctx.ui_context.io
    imgui.io_clear_input_keys(io)
    im_check_eq(ctx, io.input_queue_surrogate, 0)?
    imgui.io_add_input_character_utf16(io, 0xD841)
    im_check_eq(ctx, io.input_queue_characters.count, 0)?
    im_check_eq(ctx, io.input_queue_surrogate, 0xD841)?
    imgui.io_add_input_character_utf16(io, 0xDE28)
    /*
     * Upstream checks InputQueueCharacters here, without a frame: since the input event queue (1.87) a character only
     * reaches it when the next frame processes the queue, upstream's own too, so it would fail there as well (upstream
     * builds this test only with IMGUI_USE_WCHAR32, which its suite doesn't set). A frame lets it get there.
     */
    yield(ctx)
    im_check_eq(ctx, io.input_queue_characters.count, 1)?
    for c in io.input_queue_characters {
        im_check_eq(ctx, c, 0x20628)?
    }
    return .Ok
}

// [SECTION] misc_str

/**
 * Various tests for Str helper class. Str is the test engine's own string class (its thirdparty/Str), not Dear
 * ImGui's: the driver has no counterpart, and Hemera's strings need none.
 */
misc_str #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return testing.skip(t, "tests the test engine's Str class, which the driver doesn't have")
}

// [SECTION] misc_str_replace

/**
 * Test ImStrReplace() and ImStrXmlEscape(). They're the test engine's own utilities (imgui_te_utils), on its Str
 * class, not Dear ImGui's: the driver has no counterpart.
 */
misc_str_replace #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return testing.skip(t, "tests the test engine's ImStrReplace and ImStrXmlEscape, which the driver doesn't have")
}

// [SECTION] misc_text_funcs

/** ImTextCountLines. */
misc_text_funcs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_text_funcs", test_func = misc_text_funcs_test})
}

misc_text_funcs_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    im_check_eq(ctx, imgui.im_text_count_lines("Hello"), 1)?
    im_check_eq(ctx, imgui.im_text_count_lines("Hello\n"), 1)?
    im_check_eq(ctx, imgui.im_text_count_lines("Hello\nWorld"), 2)?
    im_check_eq(ctx, imgui.im_text_count_lines("Hello\nWorld\n"), 2)?
    im_check_eq(ctx, imgui.im_text_count_lines("Hello\nWorld\nA"), 3)?
    return .Ok
}

// [SECTION] misc_text_index

/** Test ImGuiTextLineIndex. */
misc_text_index #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_text_index", test_func = misc_text_index_test})
}

/** misc_text_index's f_append: append text to the buffer and index what it added. */
misc_text_index_append :: fn(
    buf : ptr[mut imgui.ImGuiTextBuffer],
    index : ptr[mut imgui.ImGuiTextIndex],
    text : string
) {
    old_size :: imgui.text_buffer_size(buf)
    imgui.text_buffer_append(buf, text)
    new_size :: imgui.text_buffer_size(buf)
    imgui.text_index_append(index, imgui.text_buffer_c_str(buf), old_size, new_size)
}

misc_text_index_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    buf := imgui.ImGuiTextBuffer.{}
    index := imgui.ImGuiTextIndex.{}
    defer imgui.text_buffer_clear(g, &buf)
    defer imgui.text_index_clear(g, &index)
    // Check no allocation
    im_check(ctx, index.offsets.capacity == 0)?
    im_check_eq(ctx, imgui.text_index_size(&index), 0)?
    misc_text_index_append(&buf, &index, "")
    // Check no allocation
    im_check(ctx, index.offsets.capacity == 0)?
    im_check_eq(ctx, imgui.text_index_size(&index), 0)?

    // A line's begin and end, as offsets into the buffer: upstream compares them as pointers into it
    misc_text_index_append(&buf, &index, "hel")
    im_check_eq(ctx, imgui.text_index_size(&index), 1)?
    text := imgui.text_buffer_c_str(&buf)
    im_check_eq(ctx, text.count - imgui.text_index_get_line_begin(&index, text, 0).count, 0)?
    im_check_eq(ctx, text.count - imgui.text_index_get_line_end(&index, text, 0).count, 3)?
    misc_text_index_append(&buf, &index, "lo")
    im_check_eq(ctx, imgui.text_index_size(&index), 1)?
    text = imgui.text_buffer_c_str(&buf)
    im_check_eq(ctx, text.count - imgui.text_index_get_line_begin(&index, text, 0).count, 0)?
    im_check_eq(ctx, text.count - imgui.text_index_get_line_end(&index, text, 0).count, 5)?
    misc_text_index_append(&buf, &index, "world\nhi")
    im_check_eq(ctx, imgui.text_index_size(&index), 2)?

    imgui.text_buffer_clear(g, &buf)
    imgui.text_index_clear(g, &index)
    misc_text_index_append(&buf, &index, "hello\n")
    im_check_eq(ctx, imgui.text_index_size(&index), 1)?
    misc_text_index_append(&buf, &index, "world")
    im_check_eq(ctx, imgui.text_index_size(&index), 2)?
    misc_text_index_append(&buf, &index, "\n")
    im_check_eq(ctx, imgui.text_index_size(&index), 2)?
    misc_text_index_append(&buf, &index, "\n\n")
    im_check_eq(ctx, imgui.text_index_size(&index), 4)?
    misc_text_index_append(&buf, &index, "")
    misc_text_index_append(&buf, &index, "")
    im_check_eq(ctx, imgui.text_index_size(&index), 4)?
    misc_text_index_append(&buf, &index, "\n\n")
    im_check_eq(ctx, imgui.text_index_size(&index), 6)?
    misc_text_index_append(&buf, &index, "aaa")
    im_check_eq(ctx, imgui.text_index_size(&index), 7)?
    return .Ok
}

// [SECTION] misc_text_filter

/**
 * misc_text_filter's variables: upstream's static filter's text, which the GUI function draws. The filter itself is
 * made from it each frame, as variables can't hold its items' heap memory.
 */
MiscTextFilterVars :: struct {
    input_buf : u8[256],
}

/** Test ImGuiTextFilter. */
misc_text_filter #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_text_filter",
            gui_func = misc_text_filter_gui,
            test_func = misc_text_filter_test,
        },
        MiscTextFilterVars.{}
    )
}

misc_text_filter_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MiscTextFilterVars](ctx)
    _ = imgui.begin(g, "Text filter", null, NO_SAVED)
    filter := imgui.make_text_filter("")
    filter.input_buf = vars.input_buf
    imgui.text_filter_build(&filter)
    // Test input filter drawing
    _ = imgui.text_filter_draw(g, &filter, "Filter")
    vars.input_buf = filter.input_buf
    runtime.array_free(&filter.items)
    imgui.end(g)
    return .Ok
}

/** misc_text_filter's SetFilter: a filter's text, parsed (SetFilter() is after the port's version). */
misc_text_filter_set :: fn(ctx : ptr[mut ImGuiTestContext], filter : ptr[mut imgui.ImGuiTextFilter], value : string) {
    log_info(ctx, "filter = %\n", value)
    imgui.im_strncpy(filter.input_buf, value, filter.input_buf.count)
    imgui.text_filter_build(filter)
}

misc_text_filter_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Test ImGuiTextFilter::Draw()
    set_ref(ctx, "Text filter")
    item_input(ctx, "Filter")
    // Trigger filter rebuild
    key_chars_append(ctx, "Big,Cat,, ,  ,Bird")

    // Basic
    filter := imgui.ImGuiTextFilter.{}
    defer runtime.array_free(&filter.items)

    // Or
    misc_text_filter_set(ctx, &filter, "bar,car")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "cartender") == true)?

    misc_text_filter_set(ctx, &filter, "bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "cartender") == false)?

    // Exclude
    misc_text_filter_set(ctx, &filter, "-bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "cartender") == true)?
    misc_text_filter_set(ctx, &filter, "   -bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "cartender") == true)?

    // Blank trimming
    misc_text_filter_set(ctx, &filter, " bar , foo")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "cartender") == false)?

    // Blank trimming
    misc_text_filter_set(ctx, &filter, " ")
    im_check(ctx, !imgui.text_filter_is_active(&filter))?

    // Blank trimming
    misc_text_filter_set(ctx, &filter, "  ,  ,- ")
    im_check(ctx, !imgui.text_filter_is_active(&filter))?

    // Space is AND operator
    misc_text_filter_set(ctx, &filter, "foo bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "barfoo") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartenderfoo") == true)?

    // Blank trimming
    misc_text_filter_set(ctx, &filter, " bar   foo")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "barfoo") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartenderfoo") == true)?

    // Isolated '-' is an empty word
    misc_text_filter_set(ctx, &filter, "- bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "cartender") == false)?

    // Unordered excludes (fixed 1.93.0)
    misc_text_filter_set(ctx, &filter, "bar -foo")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == false)?
    misc_text_filter_set(ctx, &filter, "-foo bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == false)?

    // Multiple excludes
    misc_text_filter_set(ctx, &filter, "-foo -bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bar") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == false)?

    misc_text_filter_set(ctx, &filter, "bar,-foo")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == false)?
    misc_text_filter_set(ctx, &filter, "-foo,bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == false)?

    // Quotes
    misc_text_filter_set(ctx, &filter, "\"foo bar\"")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo bar") == true)?

    misc_text_filter_set(ctx, &filter, "-\"foo bar\"")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foobar") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo bar") == false)?

    misc_text_filter_set(ctx, &filter, "-tender")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "tender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "-tender") == false)?

    misc_text_filter_set(ctx, &filter, "-\"tender\"")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "tender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "-tender") == false)?

    misc_text_filter_set(ctx, &filter, "\"-tender\"")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "tender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "-tender") == true)?

    misc_text_filter_set(ctx, &filter, "-\" tender\"")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "tender") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, " tender") == false)?

    misc_text_filter_set(ctx, &filter, "\"foo bar\",-tender")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "hello") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo bar") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo bar tender") == false)?

    // More AND mode tests
    misc_text_filter_set(ctx, &filter, "foo bar")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "footender") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bar foo") == true)?

    misc_text_filter_set(ctx, &filter, "\"foo bar\",hello world")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "hello") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "world") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "world hello") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bar foo") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo bar") == true)?

    misc_text_filter_set(ctx, &filter, "foo bar -tender")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bar") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foo") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bar foo") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "bartender foo") == false)?

    misc_text_filter_set(ctx, &filter, "hello world,food truck")
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "hello world") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "truck of food") == true)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "hello truck") == false)?
    im_check(ctx, imgui.text_filter_pass_filter(&filter, "foodie world") == false)?
    return .Ok
}

// [SECTION] misc_bezier_closest_point

/** misc_bezier_closest_point's variables: upstream's static points and segment count. */
MiscBezierClosestPointVars :: struct {
    // FIXME-TESTS: Store normalized?
    points : imgui.ImVec2[4] = imgui.ImVec2.[f32.[30, 75], f32.[185, 355], f32.[400, 60], f32.[590, 370]],
    num_segments : i32,
}

/** Visual ImBezierClosestPoint test. */
misc_bezier_closest_point #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_DRAG_PORTED && imgui.WIDGETS_DATA_TYPE_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{category = "misc", name = "misc_bezier_closest_point", gui_func = misc_bezier_closest_point_gui},
        MiscBezierClosestPointVars.{}
    )
}

misc_bezier_closest_point_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MiscBezierClosestPointVars](ctx)
    style :: &g.style

    imgui.set_next_window_size(g, f32.[600, 400], .Appearing)
    _ = imgui.begin(g, "Bezier", null, NO_SAVED)
    _ = imgui.drag_int(g, "Segments", &vars.num_segments, 0.05, 0, 20, "%", imgui.ImGuiSliderFlags_None)

    draw_list :: imgui.get_window_draw_list(g)
    mouse_pos :: imgui.get_mouse_pos(g)
    wp :: imgui.get_window_pos(g)

    // Draw modifiable control points
    for n in 0..<vars.points.count {
        pt :: &vars.points[n]
        half_circle : f32 : 2.0
        full_circle : f32 : half_circle * 2.0
        r := imgui.ImRect.{
            min = wp + pt^ - f32.[half_circle, half_circle],
            max = wp + pt^ + f32.[half_circle, half_circle],
        }
        id :: imgui.get_id_ptr(g, cast[rawptr](n))

        _ = imgui.item_add(g, r, id, null, imgui.ImGuiItemFlags_None)
        is_hovered :: imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)
        is_active :: imgui.is_item_active(g)
        if is_hovered || is_active {
            imgui.draw_list_add_circle_filled(
                draw_list,
                imgui.rect_get_center(&r),
                full_circle,
                imgui.im_col32(0, 255, 0, 255),
                0
            )
        }
        else {
            imgui.draw_list_add_circle(
                draw_list,
                imgui.rect_get_center(&r),
                full_circle,
                imgui.im_col32(0, 255, 0, 255),
                0,
                1.0,
                imgui.ImDrawFlags_None
            )
        }

        if is_active {
            if imgui.is_mouse_down(g, .Left) {
                pt^ = mouse_pos - wp
            }
            else {
                imgui.clear_active_id(g)
            }
        }
        else if imgui.is_mouse_down(g, .Left) && is_hovered {
            imgui.set_active_id(g, id, imgui.get_current_window(g))
        }
    }
    imgui.draw_list_add_line(
        draw_list,
        wp + vars.points[0],
        wp + vars.points[1],
        imgui.im_col32(0, 255, 0, 100),
        1.0,
        imgui.ImDrawFlags_None
    )
    imgui.draw_list_add_line(
        draw_list,
        wp + vars.points[2],
        wp + vars.points[3],
        imgui.im_col32(0, 255, 0, 100),
        1.0,
        imgui.ImDrawFlags_None
    )

    // Draw curve itself
    imgui.draw_list_add_bezier_cubic(
        draw_list,
        wp + vars.points[0],
        wp + vars.points[1],
        wp + vars.points[2],
        wp + vars.points[3],
        imgui.IM_COL32_WHITE,
        2.0,
        vars.num_segments,
        imgui.ImDrawFlags_None
    )

    // Draw point closest to the mouse cursor
    point :: if vars.num_segments == 0 {
        imgui.im_bezier_cubic_closest_point_casteljau(
            wp + vars.points[0],
            wp + vars.points[1],
            wp + vars.points[2],
            wp + vars.points[3],
            mouse_pos,
            style.curve_tessellation_max_error
        )
    }
    else {
        imgui.im_bezier_cubic_closest_point(
            wp + vars.points[0],
            wp + vars.points[1],
            wp + vars.points[2],
            wp + vars.points[3],
            mouse_pos,
            vars.num_segments
        )
    }
    imgui.draw_list_add_circle_filled(draw_list, point, 4.0, imgui.im_col32(255, 0, 0, 255), 0)

    imgui.end(g)
    return .Ok
}

// [SECTION] misc_log_functions

/*
 * Ensure Logging as Text output correctly formatted widget
 * FIXME-TESTS: Test/document edge of popping out of initial tree depth.
 * FIXME-TESTS: Add more thorough tests that logging output is not affected by clipping.
 */
misc_log_functions #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.IMGUI_LOGGING_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_LAYOUT_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
    )?
    return run_test(t, ImGuiTest.{category = "misc", name = "misc_log_functions", gui_func = misc_log_functions_gui})
}

/** Check the clipboard holds what's expected: upstream's IM_CHECK_STR_EQ on the clipboard. */
misc_log_functions_check :: fn(
    ctx : ptr[mut ImGuiTestContext],
    expected : string,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_eq(&ctx.t, imgui.get_clipboard_text(ctx.ui_context), expected, "IM_CHECK_STR_EQ", location)
}

misc_log_functions_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    // Button
    imgui.log_to_clipboard(g, -1)
    _ = imgui.button(g, "Button", f32.[0, 0])
    imgui.log_finish(g)
    misc_log_functions_check(ctx, "[ Button ]" + imgui.IM_NEWLINE)?

    // Checkbox
    {
        b := false
        imgui.log_to_clipboard(g, -1)
        _ = imgui.checkbox(g, "Checkbox", &b)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "[ ] Checkbox" + imgui.IM_NEWLINE)?

        b = true
        imgui.log_to_clipboard(g, -1)
        _ = imgui.checkbox(g, "Checkbox", &b)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "[x] Checkbox" + imgui.IM_NEWLINE)?

        i : i32 = 1
        imgui.log_to_clipboard(g, -1)
        _ = imgui.checkbox_flags(g, "Checkbox Flags", &i, 3)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "[~] Checkbox Flags" + imgui.IM_NEWLINE)?
    }

    // RadioButton
    {
        imgui.log_to_clipboard(g, -1)
        _ = imgui.radio_button_bool(g, "Radio", false)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "( ) Radio" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        _ = imgui.radio_button_bool(g, "Radio", true)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "(x) Radio" + imgui.IM_NEWLINE)?
    }

    // Sliders/Drags
    {
        f : f32 = 42.42
        imgui.log_to_clipboard(g, -1)
        _ = imgui.slider_float(g, "Slider Float", &f, 0.0, 100.0, "%{.3}", imgui.ImGuiSliderFlags_None)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "{ 42.420 } Slider Float" + imgui.IM_NEWLINE)?

        i : i32 = 64
        imgui.log_to_clipboard(g, -1)
        // Upstream's DragInt("Drag Int", &i, 0, 100): a speed of 0 and a minimum of 100
        _ = imgui.drag_int(g, "Drag Int", &i, 0, 100, 0, "%", imgui.ImGuiSliderFlags_None)
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "{ 64 } Drag Int" + imgui.IM_NEWLINE)?
    }

    // Separator
    {
        imgui.log_to_clipboard(g, -1)
        imgui.separator(g)
        imgui.text(g, "Hello World")
        imgui.log_finish(g)
        misc_log_functions_check(
            ctx,
            "--------------------------------" + imgui.IM_NEWLINE + "Hello World" + imgui.IM_NEWLINE
        )?
    }

    // CollapsingHeader
    {
        imgui.log_to_clipboard(g, -1)
        imgui.set_next_item_open(g, false, .None)
        if imgui.collapsing_header(g, "Collapsing Header", imgui.ImGuiTreeNodeFlags_NoAutoOpenOnLog) {
            imgui.text(g, "Closed Header Content")
        }
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "### Collapsing Header ###" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.set_next_item_open(g, true, .None)
        if imgui.collapsing_header(g, "Collapsing Header", imgui.ImGuiTreeNodeFlags_None) {
            imgui.text(g, "Open Header Content")
        }
        imgui.log_finish(g)
        misc_log_functions_check(
            ctx,
            "### Collapsing Header ###" + imgui.IM_NEWLINE + "Open Header Content" + imgui.IM_NEWLINE
        )?
    }

    // TreeNode
    {
        imgui.log_to_clipboard(g, -1)
        imgui.set_next_item_open(g, false, .None)
        if imgui.tree_node_ex(g, "TreeNode", imgui.ImGuiTreeNodeFlags_NoAutoOpenOnLog) {
            imgui.text(g, "Closed TreeNode Content")
            imgui.tree_pop(g)
        }
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "> TreeNode" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.set_next_item_open(g, true, .None)
        if imgui.tree_node(g, "TreeNode") {
            imgui.text(g, "Open TreeNode Content")
            imgui.tree_pop(g)
        }
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "> TreeNode" + imgui.IM_NEWLINE + "    Open TreeNode Content" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.set_next_item_open(g, true, .None)
        open :: imgui.tree_node(g, "TreeNode2")
        imgui.same_line(g, 0.0, -1.0)
        _ = imgui.small_button(g, "Button")
        if open {
            imgui.text(g, "Open TreeNode Content")
            imgui.tree_pop(g)
        }
        imgui.log_finish(g)
        misc_log_functions_check(
            ctx,
            "> TreeNode2 [ Button ]" + imgui.IM_NEWLINE + "    Open TreeNode Content" + imgui.IM_NEWLINE
        )?
    }

    // Advanced / new line behaviors
    {
        p0 := f32.[100, 100]
        p1 := f32.[100, 200]
        /*
         * Upstream passes NULL for ref_pos in the calls marked (NULL) below; the stub's parameter isn't optional yet,
         * so they pass p0, which logs the same as each check expects. Pass null once it is.
         */

        // (1)
        imgui.log_to_clipboard(g, -1)
        // (NULL)
        imgui.log_rendered_text(g, &p0, "Hello\nWorld")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello" + imgui.IM_NEWLINE + "World" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.log_rendered_text(g, &p0, "Hello\nWorld")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello" + imgui.IM_NEWLINE + "World" + imgui.IM_NEWLINE)?

        // (2)
        imgui.log_to_clipboard(g, -1)
        // (NULL)
        imgui.log_rendered_text(g, &p0, "Hello")
        // (NULL)
        imgui.log_rendered_text(g, &p0, "World")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello World" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.log_rendered_text(g, &p0, "Hello")
        imgui.log_rendered_text(g, &p0, "World")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello World" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.log_rendered_text(g, &p0, "Hello")
        imgui.log_rendered_text(g, &p1, "World")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello" + imgui.IM_NEWLINE + "World" + imgui.IM_NEWLINE)?

        // (3) Trailing \n in strings
        imgui.log_to_clipboard(g, -1)
        imgui.log_rendered_text(g, &p0, "Hello\n")
        imgui.log_rendered_text(g, &p0, "World")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello" + imgui.IM_NEWLINE + "World" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        imgui.log_rendered_text(g, &p0, "Hello\n")
        imgui.log_rendered_text(g, &p1, "World")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello" + imgui.IM_NEWLINE + "" + imgui.IM_NEWLINE + "World" + imgui.IM_NEWLINE)?

        imgui.log_to_clipboard(g, -1)
        // (NULL)
        imgui.log_rendered_text(g, &p0, "Hello\n")
        // (NULL)
        imgui.log_rendered_text(g, &p0, "World")
        imgui.log_finish(g)
        misc_log_functions_check(ctx, "Hello" + imgui.IM_NEWLINE + "World" + imgui.IM_NEWLINE)?
    }

    imgui.end(g)
    return .Ok
}

// [SECTION] misc_mouse_clicks

/** misc_mouse_clicks' variables: the most each button's click count and down duration reached. */
MouseClicksVars :: struct {
    mouse_clicked_count : u16[imgui.ImGuiMouseButton_COUNT],
    mouse_down_duration : f32[imgui.ImGuiMouseButton_COUNT],
}

/** Test multiple click tracking. */
misc_mouse_clicks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "misc",
            name = "misc_mouse_clicks",
            gui_func = misc_mouse_clicks_gui,
            test_func = misc_mouse_clicks_test,
        },
        MouseClicksVars.{}
    )
}

misc_mouse_clicks_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MouseClicksVars](ctx)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    _ = imgui.button(g, "Button", f32.[0, 0])
    for btn in 0..<imgui.ImGuiMouseButton_COUNT {
        vars.mouse_clicked_count[btn] = max(vars.mouse_clicked_count[btn], g.io.mouse_clicked_count[btn])
        vars.mouse_down_duration[btn] = max(vars.mouse_down_duration[btn], g.io.mouse_down_duration[btn])
    }
    if imgui.button(g, "Popup", f32.[0, 0]) {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup", imgui.ImGuiWindowFlags_None) {
        imgui.text_unformatted(g, "...")
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

/** A mouse button by its index, 0 to 2. */
mouse_button_of :: fn(n : usize) -> imgui.ImGuiMouseButton {
    return cast[imgui.ImGuiMouseButton](cast[u32](n))
}

misc_mouse_clicks_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[MouseClicksVars](ctx)
    set_ref(ctx, "Test Window")
    middle :: cast[usize](imgui.ImGuiMouseButton.Middle)

    // MouseDownOwned, MouseDownOwnedUnlessPopupClose
    for btn in 0..=middle {
        mouse_click_on_void(ctx, mouse_button_of(btn))
        im_check_eq(ctx, g.io.mouse_down_owned[btn], false)?
        im_check_eq(ctx, g.io.mouse_down_owned_unless_popup_close[btn], false)?
        item_click(ctx, "Button", mouse_button_of(btn))
        im_check_eq(ctx, g.io.mouse_down_owned[btn], true)?
        im_check_eq(ctx, g.io.mouse_down_owned_unless_popup_close[btn], true)?
        item_click(ctx, "Popup")
        mouse_click_on_void(ctx, mouse_button_of(btn))
        im_check_eq(ctx, g.io.mouse_down_owned[btn], true)?
        im_check_eq(ctx, g.io.mouse_down_owned_unless_popup_close[btn], false)?
    }
    // Close popup
    mouse_click_on_void(ctx, .Left)

    // MouseDragMaxDistanceAbs, MouseDragMaxDistanceSqr
    for btn in 0..=middle {
        mouse_move(ctx, "Button")
        mouse_down(ctx, mouse_button_of(btn))
        mouse_move_to_pos(ctx, g.io.mouse_pos + f32.[10.0, 10.0])
        mouse_up(ctx, mouse_button_of(btn))
        im_check_eq(ctx, g.io.mouse_drag_max_distance_sqr[btn], 10.0 * 10.0 + 10.0 * 10.0)?
    }

    // Multi-click tracking
    mouse_move(ctx, "Button")
    for clicks in 1..<6 {
        for btn in 0..=middle {
            vars.mouse_clicked_count[btn] = 0
            mouse_click_multi(ctx, mouse_button_of(btn), cast[i32](clicks))
            im_check_eq(ctx, cast[i32](vars.mouse_clicked_count[btn]), cast[i32](clicks))?
            im_check_eq(ctx, cast[i32](g.io.mouse_clicked_count[btn]), 0)?
            im_check_eq(ctx, cast[i32](g.io.mouse_clicked_last_count[btn]), cast[i32](clicks))?
        }
    }

    // Mouse-down time tracking
    mouse_move(ctx, "Button")
    for delay in 1..<3 {
        for btn in 0..=middle {
            seconds :: cast[f32](delay) * 0.1
            vars.mouse_down_duration[btn] = 0
            mouse_down(ctx, mouse_button_of(btn))
            sleep_no_skip(ctx, seconds, 1.0 / 60.0)
            mouse_up(ctx, mouse_button_of(btn))
            im_check_le(ctx, vars.mouse_down_duration[btn] - seconds, 0.02)?
            im_check_le(ctx, g.io.mouse_down_duration[btn], 0.0)?
            // Actual delay is a bit longer than delay * 0.1 due to execution of other code.
            im_check_le(ctx, g.io.mouse_down_duration_prev[btn] - seconds, 0.02)?
        }
    }
    return .Ok
}

// [SECTION] demo_misc_001

demo_misc_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DEMO_PORTED && DRIVER_INPUT_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_misc_001",
            test_func = demo_misc_001_test,
        }
    )
}

demo_misc_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Widgets")
    item_open(ctx, "Basic")
    item_click(ctx, "Basic/Button")
    item_click(ctx, "Basic/radio a")
    item_click(ctx, "Basic/radio b")
    item_click(ctx, "Basic/radio c")
    item_click(ctx, "Basic/combo")
    item_click(ctx, "Basic/combo")
    item_click(ctx, "Basic/color 2/##ColorButton")
    /*
     * id chain
     * item_click(ctx, "##Combo/BBBB")
     */
    sleep_standard(ctx)
    popup_close_all(ctx)

    /*
     * FIXME: close popup
     * item_click(ctx, "Layout & Scrolling")
     */
    item_open(ctx, "Layout & Scrolling")
    // item_open(ctx, "Scrolling")
    item_hold(ctx, "Scrolling/>>", 1.0)
    sleep_standard(ctx)
    return .Ok
}

// [SECTION] demo_cov_auto_open

/*
 * Coverage: open everything in demo window
 * Extra: test for inconsistent ScrollMax.y across whole demo window
 * Extra: run Log/Capture api on whole demo window
 */
demo_cov_auto_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        DEMO_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_LOGGING_PORTED
            && imgui.IMGUI_DEBUG_LOG_PORTED
            && imgui.WIDGETS_MENU_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_auto_open",
            test_func = demo_cov_auto_open_test,
        }
    )
}

demo_cov_auto_open_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")
    g.debug_log_flags &= ~imgui.ImGuiDebugLogFlags_OutputToTTY

    menu_check(ctx, "Tools/Debug Log")
    item_check(ctx, "//Dear ImGui Debug Log/All")
    item_click(ctx, "//Dear ImGui Debug Log/Clear")
    item_uncheck(ctx, "//Dear ImGui Debug Log/Clipper")

    item_open_all(ctx, "")

    // Additional tests we bundled here because we are benefiting from the "opened all" state
    scroll_verify_scroll_max(ctx, "")

    // Test the Log/Capture api
    clipboard := imgui.get_clipboard_text(g)
    im_check(ctx, clipboard.count == 0)?
    item_click(ctx, "Capture\\/Logging/LogButtons/Log To Clipboard")
    clipboard = imgui.get_clipboard_text(g)
    clipboard_len := cast[i32](clipboard.count)
    // This is going to vary (as of 2019-11-18 on Master this 22766)
    im_check_gt(ctx, clipboard_len, 15000)?

    set_ref(ctx, "Dear ImGui Debug Log")
    imgui.set_clipboard_text(g, "")
    item_click(ctx, "Copy")
    clipboard = imgui.get_clipboard_text(g)
    clipboard_len = cast[i32](clipboard.count)
    im_check_gt(ctx, clipboard_len, 1500)?
    item_click(ctx, "Clear")
    item_uncheck(ctx, "All")
    window_close(ctx, "")
    return .Ok
}

// [SECTION] demo_cov_auto_close

/** Coverage: closes everything in demo window. */
demo_cov_auto_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DEMO_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_auto_close",
            test_func = demo_cov_auto_close_test,
        }
    )
}

demo_cov_auto_close_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    item_close_all(ctx, "")
    return .Ok
}

// [SECTION] demo_cov_001

demo_cov_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // "Tables & Columns" is the demo's DemoWindowTables
    needs(t, DEMO_PORTED && DRIVER_INPUT_PORTED && imgui_demo.DEMO_WINDOW_TABLES_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_001",
            test_func = demo_cov_001_test,
        }
    )
}

demo_cov_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Help")
    item_open(ctx, "Configuration")
    item_open(ctx, "Window options")
    item_open(ctx, "Widgets")
    item_open(ctx, "Layout & Scrolling")
    item_open(ctx, "Popups & Modal windows")
    item_open(ctx, "Tables & Columns")
    item_open(ctx, "Inputs & Focus")
    return .Ok
}

// [SECTION] demo_cov_002

/** Open misc elements which are beneficial to coverage and not covered with ItemOpenAll. */
demo_cov_002 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // The demo sections are those of the windows it opens from the demo's menus
    needs(
        t,
        DEMO_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui_demo.DEMO_ABOUT_WINDOW_PORTED
            && imgui_demo.DEMO_STYLE_EDITOR_PORTED
            && imgui_demo.DEMO_EXAMPLE_APP_PROPERTY_EDITOR_PORTED
            && imgui_demo.DEMO_EXAMPLE_APP_CUSTOM_RENDERING_PORTED
            && imgui_demo.DEMO_EXAMPLE_APP_CONSOLE_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_002",
            test_func = demo_cov_002_test,
        }
    )
}

demo_cov_002_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Layout & Scrolling")
    item_check(ctx, "Scrolling/Show Horizontal contents size demo window")
    filter := ImGuiTestActionFilter.{}
    filter.max_depth = 1
    filter.max_passes = 1
    filter.require_all_status_flags = imgui.ImGuiItemStatusFlags_Checkable
    // Toggle
    _ = item_action_all(ctx, .Click, "//Horizontal contents size demo window", &filter)
    // Toggle
    _ = item_action_all(ctx, .Click, "//Horizontal contents size demo window", &filter)
    item_uncheck(ctx, "Scrolling/Show Horizontal contents size demo window")

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Tools/About Dear ImGui")
    set_ref(ctx, "About Dear ImGui")
    item_check(ctx, "Config\\/Build Information")
    set_ref(ctx, "Dear ImGui Demo")

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Tools/Style Editor")
    set_ref(ctx, "Dear ImGui Style Editor")
    item_click(ctx, "##tabs/Sizes")
    item_click(ctx, "##tabs/Colors")
    item_click(ctx, "##tabs/Fonts")
    item_open_all(ctx, "##tabs/Fonts", 2)
    item_close_all(ctx, "##tabs/Fonts")
    item_click(ctx, "##tabs/Rendering")

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Property editor")
    set_ref(ctx, "Example: Property editor")
    item_check(ctx, "**/Use Clipper")
    item_uncheck(ctx, "**/Use Clipper")

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Custom rendering")
    set_ref(ctx, "Example: Custom rendering")
    item_click(ctx, "##TabBar/Primitives")
    item_click(ctx, "##TabBar/Canvas")
    item_click(ctx, "##TabBar/BG\\/FG draw lists")
    item_click(ctx, "##TabBar/Draw Channels")
    item_click(ctx, "##TabBar/Primitives")

    // FIXME-TESTS: May be reworked into e.g. ItemReadValue() (need the right name for this)
    {
        item_input(ctx, "##TabBar/Primitives/Size")
        im_check_eq(ctx, g.active_id, get_id(ctx, "##TabBar/Primitives/Size"))?
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.A))
        key_press(ctx, imgui.ImGuiMod_Ctrl | key(.C))
        key_press(ctx, key(.Enter))
        // Upstream reads the size back with ImAtof to type it in later: the text is kept and typed back as it is
        backup_storage : u8[64]
        backup := text_buffer.make(backup_storage)
        text_buffer.append(&backup, imgui.get_clipboard_text(g))

        // Very basic flex of non-AA paths
        for size_step in 0..<3 {
            // Basic flex of sizing paths
            size : f32 = if size_step == 0 { 1.5 } else if size_step == 1 { 20.0 } else { 200.0 }
            item_input_value_float(ctx, "##TabBar/Primitives/Size", size)
            for aa_step in 0..<2 {
                yield(ctx, 2)
                g.style.anti_aliased_lines = !g.style.anti_aliased_lines
                yield(ctx, 2)
                g.style.anti_aliased_fill = !g.style.anti_aliased_fill
                yield(ctx, 2)
            }
        }
        item_input_value_str(ctx, "##TabBar/Primitives/Size", text_buffer.as_string(&backup))
    }

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Console")
    set_ref(ctx, "Example: Console")
    item_click(ctx, "Input")
    key_chars_append(ctx, "h")
    key_press(ctx, key(.Tab))
    key_chars_replace(ctx, "cl")
    key_press(ctx, key(.Tab))
    key_chars_replace(ctx, "cla")
    key_press(ctx, key(.Tab))
    key_chars_replace(ctx, "zzZZzz")
    key_press(ctx, key(.Tab))
    key_chars_replace_enter(ctx, "HELP")
    key_chars_replace_enter(ctx, "HISTORY")
    key_chars_replace_enter(ctx, "CLEAR")

    set_ref(ctx, "Dear ImGui Demo")
    menu_uncheck_all(ctx, "Examples")
    menu_uncheck_all(ctx, "Tools")

    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Widgets")
    item_open(ctx, "Color\\/Picker Widgets")
    item_click(ctx, "Color\\/Picker Widgets/Palette")
    item_close(ctx, "Widgets")

    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Popups & Modal windows")
    item_open(ctx, "Modals")
    item_click(ctx, "Modals/Delete..")
    set_ref(ctx, "")
    item_click(ctx, "Delete?/OK")
    set_ref(ctx, "Dear ImGui Demo")
    item_close(ctx, "Modals")
    item_close(ctx, "Popups & Modal windows")

    // TODO: We could add more in-depth tests instead of just click-coverage
    item_open(ctx, "Widgets")
    item_open(ctx, "Text Input/Completion, History, Edit Callbacks")
    set_ref(ctx, "Dear ImGui Demo/Text Input/Completion, History, Edit Callbacks")
    item_click(ctx, "Completion")
    item_click(ctx, "History")
    item_click(ctx, "Edit")

    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Text Input/Resize Callback")
    set_ref(ctx, "Dear ImGui Demo/Text Input/Resize Callback")
    item_click(ctx, "##MyStr")

    // Ensure X scrolling is working in TestContext
    window :: get_window_by_ref(ctx, "//Dear ImGui Demo") or_return im_check(ctx, false)
    backup_size :: window.size
    set_ref(ctx, "Dear ImGui Demo")
    window_resize(ctx, "", f32.[100, backup_size.y])
    item_open(ctx, "Widgets")
    item_click(ctx, "Basic/radio c")
    window_resize(ctx, "", backup_size)

    /*
     * Flex the popup showing in "Circle Tessellation Max Error" (note that style modifications are restored at end of
     * test)
     */
    menu_check(ctx, "//Dear ImGui Demo/Tools/Style Editor")
    set_ref(ctx, "Dear ImGui Style Editor")
    /*
     * item_open(ctx, "Configuration")
     * item_open(ctx, "Style")
     */
    item_click(ctx, "**/Rendering")
    item_input_value_float(ctx, "**/Circle Tessellation Max Error", 1.5)
    item_input_value_float(ctx, "**/Circle Tessellation Max Error", 1.25)
    return .Ok
}

// [SECTION] demo_cov_apps

demo_cov_apps #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // "Menu/Open Recent" is the demo's ShowExampleMenuFile, in Example: Main Menu Bar's section
    needs(
        t,
        DEMO_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui_demo.DEMO_EXAMPLE_APP_MAIN_MENU_BAR_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_apps",
            test_func = demo_cov_apps_test,
        }
    )
}

demo_cov_apps_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    menu_click(ctx, "Menu/Open Recent/More..")
    menu_check_all(ctx, "Examples")
    menu_uncheck_all(ctx, "Examples")
    // ItemPicker is forcefully disabled by TestEngine so this is safe.
    menu_check_all(ctx, "Tools")
    menu_uncheck_all(ctx, "Tools")
    return .Ok
}

// [SECTION] demo_cov_examples

demo_cov_examples #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        DEMO_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_TAB_BAR_PORTED
            && imgui_demo.DEMO_EXAMPLE_APP_DOCUMENTS_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_examples",
            test_func = demo_cov_examples_test,
        }
    )
}

demo_cov_examples_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Documents")

    set_ref(ctx, "Example: Documents")
    item_check(ctx, "**/Lettuce")
    item_click(ctx, "##tabs/Lettuce###doc0")
    item_click(ctx, "##tabs/Lettuce###doc0/**/Modify")
    menu_click(ctx, "File")
    item_click(ctx, "//$FOCUSED/Close All Documents")
    item_click(ctx, "//Save?/Yes")

    // Reopen the Lettuce document in case we re-run the test
    set_ref(ctx, "Example: Documents")
    menu_click(ctx, "File/Open/Lettuce")
    return .Ok
}

// [SECTION] demo_cov_styles

/** Coverage: select all styles via the Style Editor. */
demo_cov_styles #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        DEMO_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui_demo.DEMO_STYLE_EDITOR_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_styles",
            test_func = demo_cov_styles_test,
        }
    )
}

demo_cov_styles_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Tools/Style Editor")

    ref_window :: "Dear ImGui Style Editor"
    set_ref(ctx, ref_window)
    combo_click_all(ctx, "Fonts##Selector")

    set_ref(ctx, ref_window)
    combo_click_all(ctx, "Colors##Selector")
    return .Ok
}

// [SECTION] demo_cov_color_picker

/** Coverage: exercice some actions in ColorEditOptionsPopup() and ColorPickerOptionsPopup(. */
demo_cov_color_picker #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DEMO_PORTED && DRIVER_INPUT_PORTED && imgui.WIDGETS_COLOR_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_color_picker",
            test_func = demo_cov_color_picker_test,
        }
    )
}

demo_cov_color_picker_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    item_open(ctx, "Widgets")
    item_open(ctx, "Basic")

    mouse_move(ctx, "Basic/color 2/##ColorButton")
    // Open picker settings popup
    mouse_click(ctx, .Right)
    yield(ctx)

    set_ref(ctx, "//$FOCUSED")
    item_click(ctx, "RGB")
    item_click(ctx, "HSV")
    item_click(ctx, "Hex")
    item_click(ctx, "RGB")
    item_click(ctx, "0..255")
    item_click(ctx, "0.00..1.00")
    item_click(ctx, "0..255")

    item_click(ctx, "Copy as..")
    // Close popup
    key_press(ctx, key(.Escape))

    for picker_type in 0..<2 {
        set_ref(ctx, "Dear ImGui Demo")
        mouse_move(ctx, "Basic/color 2/##ColorButton")
        // Open color picker
        mouse_click(ctx, .Left)
        yield(ctx)

        // Open color picker style chooser
        set_ref(ctx, "//$FOCUSED")
        window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
        rect :: imgui.window_rect(window)
        mouse_move_to_pos(ctx, imgui.rect_get_center(&rect))
        mouse_click(ctx, .Right)
        yield(ctx)

        // Select picker type
        set_ref(ctx, "//$FOCUSED")
        storage : u8[32]
        selectable := text_buffer.make(storage)
        text_buffer.append_format(&selectable, "$$%/##selectable", picker_type)
        mouse_move_id(ctx, get_id(ctx, text_buffer.as_string(&selectable)))
        mouse_click(ctx, .Left)

        // Interact with picker
        set_ref(ctx, "//$FOCUSED")
        if picker_type == 0 {
            mouse_move(ctx, "##picker/sv", ImGuiTestOpFlags_MoveToEdgeU | ImGuiTestOpFlags_MoveToEdgeL)
            mouse_down(ctx, .Left)
            mouse_move(ctx, "##picker/sv", ImGuiTestOpFlags_MoveToEdgeD | ImGuiTestOpFlags_MoveToEdgeR)
            mouse_move(ctx, "##picker/sv")
            mouse_up(ctx, .Left)

            mouse_move(ctx, "##picker/hue", ImGuiTestOpFlags_MoveToEdgeU)
            mouse_down(ctx, .Left)
            mouse_move(ctx, "##picker/hue", ImGuiTestOpFlags_MoveToEdgeD)
            mouse_move(ctx, "##picker/hue", ImGuiTestOpFlags_MoveToEdgeU)
            mouse_up(ctx, .Left)
        }
        if picker_type == 1 {
            mouse_move(ctx, "##picker/hsv")
            mouse_click(ctx, .Left)
        }

        popup_close_all(ctx)
    }
    return .Ok
}

// [SECTION] demo_cov_metrics

/** demo_cov_metrics' most items acted on at each depth: when opening each item's own. */
DEMO_COV_METRICS_COUNTS_OPEN :: i32.[3, 3, 1, 0]
/** When opening and closing the windows' items. */
DEMO_COV_METRICS_COUNTS_WINDOWS :: i32.[1, 1, 0]
/** When opening and hovering the draw lists' items. */
DEMO_COV_METRICS_COUNTS_DRAW_LISTS :: i32.[3, 3, 0]

/** Coverage: open everything in metrics window. */
demo_cov_metrics #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        DEMO_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.IMGUI_METRICS_PORTED
            && imgui.IMGUI_DEBUG_TOOLS_PORTED
            && imgui.IMGUI_DEBUG_LOG_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.TABLES_MAIN_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "demo",
            name = "demo_cov_metrics",
            test_func = demo_cov_metrics_test,
        }
    )
}

demo_cov_metrics_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Ensure Metrics windows is closed when beginning the test
    set_ref(ctx, "//Dear ImGui Demo")
    menu_check(ctx, "Tools/Metrics\\/Debugger")

    // Make tables visible to exercice more of metrics paths
    item_open(ctx, "Tables & Columns")
    item_open(ctx, "Tables/Advanced")

    set_ref(ctx, "//Dear ImGui Metrics\\/Debugger")
    item_close_all(ctx, "")

    // FIXME-TESTS: Maybe add status flags filter to GatherItems() ?
    items : ImGuiTestItemInfo[..]
    defer runtime.array_free(&items)
    gather_items(ctx, &items, "", 1)
    for item in items {
        if (item.status_flags & imgui.ImGuiItemStatusFlags_Openable) == 0 {
            continue
        }
        /*
         * [DEBUG]
         * if item.id != get_id(ctx, "Settings") { continue }
         */

        item_open_id(ctx, item.id)

        /*
         * FIXME-TESTS: Anything and "DrawLists" DrawCmd sub-items are updated when hovering items,
         * they make the tests fail because some "MouseOver" can't find gathered items and make the whole test stop.
         * Maybe make it easier to perform some filtering, aka OpenAll except "XXX"
         * Maybe could add support for ImGuiTestOpFlags_NoError in the ItemOpenAll() path?
         */
        {
            filter := ImGuiTestActionFilter.{}
            filter.max_depth = 3
            filter.max_item_count_per_depth = DEMO_COV_METRICS_COUNTS_OPEN[0..<DEMO_COV_METRICS_COUNTS_OPEN.count]
            filter.require_all_status_flags = imgui.ImGuiItemStatusFlags_Openable
            if item.id == get_id(ctx, "Windows")
                || item.id == get_id(ctx, "Viewport")
                || item.id == get_id(ctx, "Viewports") {
                filter.max_depth = 1
            }
            else if item.id == get_id(ctx, "DrawLists") {
                filter.max_depth = 1
            }
            _ = item_action_all_id(ctx, .Open, item.id, &filter)
        }

        if item.id == get_id(ctx, "Windows") {
            filter := ImGuiTestActionFilter.{}
            filter.require_all_status_flags = imgui.ImGuiItemStatusFlags_Openable
            filter.max_depth = 2
            filter.max_passes = 1
            filter.max_item_count_per_depth = DEMO_COV_METRICS_COUNTS_WINDOWS[0..<DEMO_COV_METRICS_COUNTS_WINDOWS.count]
            _ = item_action_all(ctx, .Open, "Windows", &filter)
            _ = item_action_all(ctx, .Close, "Windows", &filter)
        }

        // Toggle all tools (to enable/disable them, then restore their initial state)
        if item.id == get_id(ctx, "Tools") {
            for n in 0..<2 {
                // To exercise "Show Tables Rects" among others
                window_focus(ctx, "//Dear ImGui Demo")
                item_click(ctx, "Tools/Show Item Picker")
                if item_is_checked(ctx, "Tools/Show Item Picker") {
                    key_press(ctx, key(.Escape))
                }
                item_click(ctx, "Tools/Show Debug Log")
                item_click(ctx, "Tools/Show ID Stack Tool")
                item_click(ctx, "Tools/Show windows begin order")
                item_click(ctx, "Tools/Show windows rectangles")
                item_click(ctx, "Tools/Show tables rectangles")
            }

            item_check(ctx, "Tools/UTF-8 Encoding viewer")
            item_click(ctx, "Tools/##DebugTextEncodingBuf")
            key_chars_replace(ctx, "The quick ")
            // "brown fox" in japanese, encoded to utf-8.
            key_chars_append(ctx, "\u{8336}\u{8272}\u{306E}\u{30AD}\u{30C4}\u{30CD}")

            /*
             * From https://www.php.net/manual/en/reference.pcre.pattern.modifiers.php#54805
             * Hemera's strings are UTF-8, so the invalid sequences are typed from bytes.
             */
            invalid_utf8 :: u8.[
                // Valid 2 octet sequence
                0xC3, 0xB1, 0x20,
                // Invalid 2 octet sequence
                0xC3, 0x28, 0x20,
                // Invalid sequence identifier
                0xA0, 0xA1, 0x20,
                // Valid 3 octet sequence
                0xE2, 0x82, 0xA1, 0x20,
                // Invalid 3 octet sequence (in 2nd octet)
                0xE2, 0x28, 0xA1, 0x20,
                // Invalid 3 octet sequence (in 3rd octet)
                0xE2, 0x82, 0x28, 0x20,
                // Valid 4 octet sequence
                0xF0, 0x90, 0x8C, 0xBC, 0x20,
                // Invalid 4 octet sequence (in 2nd octet)
                0xF0, 0x28, 0x8C, 0xBC, 0x20,
                // Invalid 4 octet sequence (in 3rd octet)
                0xF0, 0x90, 0x28, 0xBC, 0x20,
                // Invalid 4 octet sequence (in 4th octet)
                0xF0, 0x28, 0x8C, 0x28, 0x20,
                // Valid 5 octet sequence (but not unicode!)
                0xF8, 0xA1, 0xA1, 0xA1, 0xA1, 0x20,
                // Valid 6 octet sequence (but not unicode!)
                0xFC, 0xA1, 0xA1, 0xA1, 0xA1, 0xA1
            ]
            key_chars_append(ctx, string_of_bytes(invalid_utf8[0..<invalid_utf8.count]))

            key_chars_replace(ctx, "")
        }

        // Open fonts/glyphs
        if item.id == get_id(ctx, "Fonts") {
            filter := ImGuiTestActionFilter.{}
            filter.require_all_status_flags = imgui.ImGuiItemStatusFlags_Openable
            filter.max_depth = 4
            filter.max_passes = 4
            _ = item_action_all(ctx, .Open, "Fonts", &filter)
            _ = item_action_all(ctx, .Close, "Fonts", &filter)
        }

        // FIXME-TESTS: in docking branch this is under Viewports
        if item.id == get_id(ctx, "DrawLists") {
            filter := ImGuiTestActionFilter.{}
            filter.max_depth = 2
            filter.max_item_count_per_depth = DEMO_COV_METRICS_COUNTS_DRAW_LISTS[0..<DEMO_COV_METRICS_COUNTS_DRAW_LISTS.count]
            _ = item_action_all_id(ctx, .Open, item.id, &filter)
            _ = item_action_all_id(ctx, .Hover, item.id, &filter)
        }

        // Close
        item_close_all_id(ctx, item.id)
        item_close_id(ctx, item.id)
    }

    window_close(ctx, "")

    set_ref(ctx, "//Dear ImGui Demo")
    item_close(ctx, "Tables/Advanced")
    item_close(ctx, "Tables & Columns")
    return .Ok
}

// [SECTION] testengine_watchdog

/*
 * Upstream's testengine_watchdog (a test that never ends, for io.ConfigWatchXXXX) is under #if 0: it isn't registered,
 * so it isn't ported.
 */

// [SECTION] testengine_noerror

/** Test ImGuiTestOpFlags_NoError. */
testengine_noerror #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_noerror",
            gui_func = testengine_noerror_gui,
            test_func = testengine_noerror_test,
        }
    )
}

testengine_noerror_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test window", null, NO_SAVED)
    if imgui.button(g, "Button1", f32.[0, 0]) {
        vars.int_1 += 1
    }
    imgui.end(g)
    return .Ok
}

testengine_noerror_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test window")
    vars :: &ctx.generic_vars
    item_click(ctx, "Button2", .Left, ImGuiTestOpFlags_NoError)
    im_check(ctx, vars.int_1 == 0)?
    item_click(ctx, "Button1")
    im_check(ctx, vars.int_1 == 1)?
    _ = window_info(ctx, "Non existing window 123456789", ImGuiTestOpFlags_NoError)
    _ = window_info_id(ctx, get_id(ctx, "Non existing window ABC"), ImGuiTestOpFlags_NoError)
    return .Ok
}

// [SECTION] testengine_checks

/*
 * Test that our IM_CHECK_xxx macros don't expand parameters more than once, which would cause problem when parameters
 * side-effects.
 */
testengine_checks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(
        t,
        ImGuiTest.{category = "testengine", name = "testengine_checks", test_func = testengine_checks_test}
    )
}

/** n++: n's value, then n one more. */
testengine_checks_post_increment :: fn(n : ptr[mut i32]) -> i32 {
    value :: n^
    n^ += 1
    return value
}

testengine_checks_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    n : i32 = 0
    im_check(ctx, testengine_checks_post_increment(&n) == 0)?
    im_check(ctx, n == 1)?
    im_check_eq(ctx, n, 1)?
    im_check_eq(ctx, testengine_checks_post_increment(&n), 1)?
    im_check_eq(ctx, n, 2)?
    im_check_lt(ctx, testengine_checks_post_increment(&n), 3)?
    return .Ok
}

// [SECTION] testengine_childtests_1

/** The testengine_childtests_ tests' variables. */
TestEngineChildTestVars :: struct {
    count : i32,
}

/*
 * Test using RunChildTest(). It runs other registered tests (testengine_childtests_1a and _1b) by name, in this test's
 * context or a context of their own, sharing its variables or not: the driver has no registry of tests to run one by
 * name from, and no way yet to run a test's functions nested in another's, so the test function isn't ported.
 */
testengine_childtests_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED && DEMO_PORTED)?
    return testing.skip(t, "needs RunChildTest, running other tests by name, which the driver doesn't have")
}

testengine_childtests_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Button", f32.[0, 0]) {}
    imgui.end(g)
    return .Ok
}

// [SECTION] testengine_childtests_1a

testengine_childtests_1a #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED && DEMO_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "testengine",
            name = "testengine_childtests_1a",
            test_func = testengine_childtests_1a_test,
        },
        TestEngineChildTestVars.{}
    )
}

testengine_childtests_1a_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars1 :: &ctx.generic_vars
    vars2 :: get_vars[TestEngineChildTestVars](ctx)
    vars1.count += 1
    vars2.count += 1
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Tools/About Dear ImGui")
    return .Ok
}

// [SECTION] testengine_childtests_1b

testengine_childtests_1b #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED && DEMO_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "testengine",
            name = "testengine_childtests_1b",
            test_func = testengine_childtests_1b_test,
        },
        TestEngineChildTestVars.{}
    )
}

testengine_childtests_1b_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars1 :: &ctx.generic_vars
    vars2 :: get_vars[TestEngineChildTestVars](ctx)
    vars1.count += 1
    vars2.count += 1
    set_ref(ctx, "Dear ImGui Demo")
    menu_uncheck(ctx, "Tools/About Dear ImGui")
    return .Ok
}

// [SECTION] testengine_ref_window

/** Test using Item functions on windows. */
testengine_ref_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_window",
            gui_func = testengine_ref_window_gui,
            test_func = testengine_ref_window_test,
        }
    )
}

testengine_ref_window_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 300])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    _ = imgui.button(g, "Button in parent", f32.[0, 0])
    _ = imgui.begin_child(g, "Child1", f32.[200, 200], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    _ = imgui.button(g, "Button in child", f32.[0, 0])
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

/** The name of the root window of the window hovered, "" if none is. */
testengine_ref_window_hovered_root_name :: fn(g : ptr[mut imgui.ImGuiContext]) -> string {
    window :: g.hovered_window or_return ""
    return imgui.window_name(root_window_of(window))
}

testengine_ref_window_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    mouse_move(ctx, "Test Window")
    im_check(ctx, g.hovered_window != null)?
    im_check(ctx, strings.equal(testengine_ref_window_hovered_root_name(g), "Test Window"))?
    mouse_move_to_void(ctx)

    mouse_move(ctx, "**/Test Window")
    im_check(ctx, g.hovered_window != null)?
    im_check(ctx, strings.equal(testengine_ref_window_hovered_root_name(g), "Test Window"))?

    // FIMXE: Would be good to support wildcard to grab child (upstream's IMGUI_BROKEN_TESTS part, left out)

    // Test using SetRef() on an item
    set_ref(ctx, "Test Window/Button in parent")
    item_click(ctx, "")

    /*
     * Child by path
     * set_ref(ctx, "Test Window/Child 1")
     * item_click(ctx, "Button in child")
     */
    return .Ok
}

// [SECTION] testengine_ref_from_guifunc

/** Test basic permitted uses of SetRef()/GetID() in GuiFunc. */
testengine_ref_from_guifunc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_from_guifunc",
            gui_func = testengine_ref_from_guifunc_gui,
        }
    )
}

testengine_ref_from_guifunc_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    set_ref(ctx, "Test Window")
    _ = imgui.button(g, "Hello", f32.[0, 0])
    im_check_eq(ctx, imgui.get_item_id(g), get_id(ctx, "Hello"))?
    set_ref(ctx, "Test Window/Wor")
    _ = imgui.button(g, "World", f32.[0, 0])
    im_check_eq(ctx, imgui.get_item_id(g), get_id(ctx, "ld"))?
    imgui.end(g)
    return .Ok
}

// [SECTION] testengine_ref_wildcard

/** Test **\/ handling. */
testengine_ref_wildcard #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_wildcard",
            gui_func = testengine_ref_wildcard_gui,
            test_func = testengine_ref_wildcard_test,
        }
    )
}

testengine_ref_wildcard_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    // Upstream's IMGUI_BROKEN_TESTS variant (a 20x20 window) is left out
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.checkbox(g, "Test1", &vars.bool_1)
    imgui.push_id(g, "node")
    _ = imgui.checkbox(g, "Test1b", &vars.bool_1)
    imgui.pop_id(g)

    // Label containing a slash
    _ = imgui.checkbox(g, "Hello/World", &vars.bool_array[0])
    // Pushed ID string containing a slash
    imgui.push_id(g, "node2/sub")
    _ = imgui.checkbox(g, "Test1c", &vars.bool_array[1])
    imgui.pop_id(g)

    _ = imgui.begin_child(g, "Child", f32.[0, 200], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    _ = imgui.checkbox(g, "Test2", &vars.bool_2)
    _ = imgui.input_int(g, "Int1", &vars.int_1, 1, 1, imgui.ImGuiInputTextFlags_None)
    _ = imgui.input_int(g, "AA###Int2", &vars.int_1, 0, 0, imgui.ImGuiInputTextFlags_None)
    imgui.end_child(g)

    _ = imgui.checkbox(g, "Dear###Test3", &vars.bool_1)

    if imgui.begin_menu(g, "TestMenu", true) {
        _ = imgui.menu_item(g, "Nothing", "", false, true)
        imgui.end_menu(g)
    }

    imgui.end(g)
    return .Ok
}

testengine_ref_wildcard_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars

    // Test Window/Test1
    set_ref(ctx, "Test Window")
    item_click(ctx, "**/Test1")
    item_click(ctx, "**/node/Test1b")

    set_ref(ctx, "")
    item_click(ctx, "**/Test1")
    item_click(ctx, "**/node/Test1b")

    /*
     * Test Window/Hello\/World, Test Window/node2\/sub/Test1c
     * Labels containing a slash: "\/" inhibits the path separator.
     */
    set_ref(ctx, "Test Window")
    im_check_eq(ctx, item_info(ctx, "**/Hello\\/World").id, get_id(ctx, "Hello\\/World"))?
    item_click(ctx, "**/Hello\\/World")
    item_click(ctx, "**/node2\\/sub/Test1c")

    set_ref(ctx, "")
    item_click(ctx, "**/Hello\\/World")
    item_click(ctx, "**/node2\\/sub/Test1c")

    // Test Window/Child_XXXXX/Test2
    set_ref(ctx, "")
    item_click(ctx, "**/Test2")

    set_ref(ctx, "Test Window")
    item_click(ctx, "**/Test2")

    // BeginMenu() - Items using PushID(id); SubItem(""); PopID() idioms
    im_check(ctx, item_info(ctx, "**/TestMenu/").id != 0)?
    im_check(ctx, item_info(ctx, "**/TestMenu").id != 0)?
    item_click(ctx, "**/TestMenu")

    // InputScalar() - Items using PushID(id); SubItem(""); PopID() idioms
    vars.int_1 = 0
    // Natural aiming at "parent" widget
    item_input_value(ctx, "**/Int1", 10)
    im_check_eq(ctx, vars.int_1, 10)?

    // ### operator
    item_click(ctx, "**/Hello###Test3")

    /*
     * ### operator inside a child
     * With ### in label, no steps
     */
    item_input_value(ctx, "**/BB###Int2", 20)
    im_check_eq(ctx, vars.int_1, 20)?
    return .Ok
}

// [SECTION] testengine_ref_windowinfo

/** Test ctx->WindowInfo(). */
testengine_ref_windowinfo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_windowinfo",
            gui_func = testengine_ref_windowinfo_gui,
            test_func = testengine_ref_windowinfo_test,
        }
    )
}

testengine_ref_windowinfo_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    // Record window id for our test
    vars.id_array[0] = imgui.get_id(g, "")

    _ = imgui.button(g, "Item", f32.[0, 0])
    {
        _ = imgui.begin_child(g, "Child1", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
        vars.id_array[1] = imgui.get_id(g, "")
        _ = imgui.button(g, "Child1_Item", f32.[0, 0])

        {
            _ = imgui.begin_child(g, "SubChild", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
            vars.id_array[2] = imgui.get_id(g, "")
            imgui.end_child(g)

            _ = imgui.begin_child_id(
                g,
                imgui.get_id(g, "SubChildUsingID"),
                f32.[0, 0],
                imgui.ImGuiChildFlags_None,
                imgui.ImGuiWindowFlags_None
            )
            vars.id_array[3] = imgui.get_id(g, "")
            imgui.end_child(g)
        }
        imgui.end_child(g)
    }
    {
        // Using ###
        _ = imgui.begin_child(
            g,
            "Child2###Child2Name",
            f32.[0, 0],
            imgui.ImGuiChildFlags_None,
            imgui.ImGuiWindowFlags_None
        )
        {
            _ = imgui.begin_child(
                g,
                "Child3###Child3Name",
                f32.[0, 0],
                imgui.ImGuiChildFlags_None,
                imgui.ImGuiWindowFlags_None
            )
            imgui.end_child(g)
        }
        imgui.end_child(g)
    }
    {
        // Inside a sub-id
        imgui.push_id(g, "Folder")
        _ = imgui.begin_child(g, "Child3", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
        imgui.end_child(g)
        imgui.pop_id(g)
    }

    imgui.end(g)
    return .Ok
}

/** A window info found, its window's ID the info's, and expected_id. */
testengine_ref_windowinfo_check_found :: fn(
    ctx : ptr[mut ImGuiTestContext],
    window_info : ImGuiTestItemInfo,
    expected_id : imgui.ImGuiID,
    location := #caller_location
) -> testing.Outcome {
    window :: window_info.window or_return im_check(ctx, false, location)
    im_check(ctx, window_info.id != 0, location)?
    im_check_eq(ctx, window.id, window_info.id, location)?
    im_check_eq(ctx, window.id, expected_id, location)?
    return .Ok
}

/** A window info not found: no ID, no window. */
testengine_ref_windowinfo_check_missing :: fn(
    ctx : ptr[mut ImGuiTestContext],
    window_info : ImGuiTestItemInfo,
    location := #caller_location
) -> testing.Outcome {
    return im_check(ctx, window_info.id == 0 && window_info.window == null, location)
}

testengine_ref_windowinfo_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars

    info := ImGuiTestItemInfo.{}

    // Query by ID (not very useful but supported)
    log_info(ctx, "## Test querying by ID")
    info = window_info_id(ctx, get_id(ctx, "//Test Window/"))
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[0])?

    info = window_info_id(ctx, vars.id_array[1])
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[1])?

    // Ensure that non-windows and non-existing windows are not found
    info = window_info_id(ctx, get_id(ctx, "//Test Window/Item"), ImGuiTestOpFlags_NoError)
    testengine_ref_windowinfo_check_missing(ctx, info)?

    info = window_info_id(ctx, get_id(ctx, "//Non Existing Window/"), ImGuiTestOpFlags_NoError)
    testengine_ref_windowinfo_check_missing(ctx, info)?

    // Query by path
    log_info(ctx, "## Test querying by Path")
    info = window_info(ctx, "//Test Window")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[0])?

    info = window_info(ctx, "//Test Window/")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[0])?

    info = window_info(ctx, "//Test Window/Child1")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[1])?

    // Query by path with a ref
    set_ref(ctx, "//Test Window")
    info = window_info(ctx, "")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[0])?

    info = window_info(ctx, "Child1")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[1])?

    set_ref_id(ctx, info.id)
    item_click(ctx, "Child1_Item")

    set_ref(ctx, "//$FOCUSED")
    info = window_info(ctx, "SubChild")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[2])?

    set_ref(ctx, "")
    info = window_info(ctx, "//$FOCUSED/SubChild")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[2])?

    // Test sub-child + verify that wrong seed doesn't matter if our ref uses "//"
    set_ref(ctx, "//DummyNonExistingSeed")
    info = window_info(ctx, "//Test Window/Child1/SubChild")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[2])?

    // Test sub-child which have been created with the ImGuiID version of BeginChild()
    info = window_info(ctx, "//Test Window/Child1/SubChildUsingID")
    testengine_ref_windowinfo_check_found(ctx, info, vars.id_array[3])?

    // Test for missing/non-found window
    info = window_info(ctx, "//Test Window/Item", ImGuiTestOpFlags_NoError)
    testengine_ref_windowinfo_check_missing(ctx, info)?
    info = window_info(ctx, "//Test Window/NotExisting", ImGuiTestOpFlags_NoError)
    testengine_ref_windowinfo_check_missing(ctx, info)?

    // Test with ### in names
    set_ref(ctx, "//Test Window")
    info = window_info(ctx, "Child2###Child2Name/Child3###Child3Name")
    im_check(ctx, info.id != 0 && info.window != null)?
    info = window_info(ctx, "###Child2Name/###Child3Name")
    im_check(ctx, info.id != 0 && info.window != null)?

    // Test when child is not in root of parent window (used ID stack)
    set_ref(ctx, "//Test Window")
    info = window_info(ctx, "Folder/Child3")
    im_check(ctx, info.id != 0 && info.window != null)?
    info = window_info(ctx, "//Test Window/Folder/Child3")
    im_check(ctx, info.id != 0 && info.window != null)?
    info = window_info(ctx, "//Test Window/Folder/NotExisting", ImGuiTestOpFlags_NoError)
    testengine_ref_windowinfo_check_missing(ctx, info)?

    // FIXME: Missing tests for wildcards.
    return .Ok
}

// [SECTION] testengine_ref_tables

/** Test referencing tables (imgui_test_engine/#53). */
testengine_ref_tables #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.TABLES_MAIN_PORTED
            && imgui.TABLES_ROWS_PORTED
            && imgui.TABLES_COLUMN_CHANGES_PORTED
            && imgui.TABLES_COLUMN_WIDTHS_PORTED
            && imgui.TABLES_DRAWING_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_tables",
            gui_func = testengine_ref_tables_gui,
            test_func = testengine_ref_tables_test,
        }
    )
}

testengine_ref_tables_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, imgui.ImGuiWindowFlags_AlwaysAutoResize)
    if imgui.begin_table(
        g,
        "Table1",
        2,
        imgui.ImGuiTableFlags_NoSavedSettings | imgui.ImGuiTableFlags_Borders,
        f32.[0, 0],
        0.0
    ) {
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "Button1", f32.[0, 0])
        imgui.end_table(g)
    }
    if imgui.begin_table(
        g,
        "Table2",
        2,
        imgui.ImGuiTableFlags_NoSavedSettings
            | imgui.ImGuiTableFlags_Borders
            | imgui.ImGuiTableFlags_ScrollX
            | imgui.ImGuiTableFlags_ScrollY,
        f32.[0.0, 100.0],
        0.0
    ) {
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "Button2", f32.[0, 0])
        imgui.end_table(g)
    }
    imgui.end(g)
    return .Ok
}

testengine_ref_tables_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    item_click(ctx, "Table1/Button1")
    item_click(ctx, "Table2/Button2")

    set_ref(ctx, "Test Window/Table1")
    item_click(ctx, "Button1")
    set_ref(ctx, "Test Window/Table2")
    item_click(ctx, "Button2")

    set_ref(ctx, "")
    set_ref(ctx, "//Test Window/Table1/Button1")
    set_ref(ctx, "//Test Window/Table2/Button2")
    return .Ok
}

// [SECTION] testengine_ref_auto_open

/** Test auto-opening intermediary openable items automatically. */
testengine_ref_auto_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TREE_NODE_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_auto_open",
            gui_func = testengine_ref_auto_open_gui,
            test_func = testengine_ref_auto_open_test,
        }
    )
}

testengine_ref_auto_open_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 150], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    imgui.push_id(g, "Lv0")
    imgui.push_id(g, "Lv1")
    if imgui.tree_node(g, "Node2") {
        if imgui.tree_node(g, "Node3") {
            imgui.push_id(g, "Lv4")
            _ = imgui.button(g, "Button", f32.[0, 0])
            test_generic_item_status_query_inc(g, &ctx.generic_vars.status, false)
            imgui.pop_id(g)
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }
    // Lv1
    imgui.pop_id(g)
    // Lv0
    imgui.pop_id(g)
    imgui.end(g)
    return .Ok
}

testengine_ref_auto_open_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    status :: &ctx.generic_vars.status
    set_ref(ctx, "Test Window")
    item_close_all(ctx, "")
    item_click(ctx, "Lv0/Lv1/Node2/Node3/Lv4/Button")
    im_check_eq(ctx, status.clicked, 1)?

    item_close_all(ctx, "")
    item_click(ctx, "**/Lv1/Node2/Node3/Lv4/Button")
    im_check_eq(ctx, status.clicked, 2)?

    item_close_all(ctx, "")
    item_click(ctx, "Lv0/**/Node2/Node3/Lv4/Button")
    im_check_eq(ctx, status.clicked, 3)?

    item_close_all(ctx, "")
    item_click(ctx, "**/Node2/Node3/Lv4/Button")
    im_check_eq(ctx, status.clicked, 4)?

    item_close_all(ctx, "")
    item_click(ctx, "Lv0/Lv1/Node2/Node3/**/Button")
    im_check_eq(ctx, status.clicked, 5)?

    /*
     * Can't work (would need to brute-force open everything?): item_close_all, then clicking Lv0/Lv1 and a wildcard
     * to Button, and Clicked still 5.
     */
    return .Ok
}

// [SECTION] testengine_ref_auto_open_docked

/** Test auto-selection intermediary docked window. */
testengine_ref_auto_open_docked #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.IMGUI_DOCKING_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_auto_open_docked",
            gui_func = testengine_ref_auto_open_docked_gui,
            test_func = testengine_ref_auto_open_docked_test,
        }
    )
}

testengine_ref_auto_open_docked_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED)
    _ = imgui.button(g, "Button 1", f32.[0, 0])
    imgui.end(g)
    _ = imgui.begin(g, "Window 2", null, NO_SAVED)
    _ = imgui.button(g, "Button 2", f32.[0, 0])
    imgui.end(g)
    _ = imgui.begin(g, "Window 3", null, NO_SAVED)
    _ = imgui.button(g, "Button 3", f32.[0, 0])
    imgui.end(g)
    return .Ok
}

testengine_ref_auto_open_docked_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    dock_clear(ctx, "Window 1", "Window 2", "Window 3")
    dock_into(ctx, "Window 2", "Window 1")
    dock_into(ctx, "Window 3", "Window 1")

    item_click(ctx, "//Window 1/Button 1")
    item_click(ctx, "//Window 2/Button 2")
    item_click(ctx, "//Window 3/Button 3")
    item_click(ctx, "//Window 1/Button 1")
    return .Ok
}

// [SECTION] testengine_ref_focused_latch

/** Test some high-level functions latching the value for //$FOCUSED (imgui_test_engine issue #5). */
testengine_ref_focused_latch #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.IMGUI_DRAG_AND_DROP_PORTED && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_ref_focused_latch",
            gui_func = testengine_ref_focused_latch_gui,
            test_func = testengine_ref_focused_latch_test,
        }
    )
}

testengine_ref_focused_latch_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 150], .Appearing)
    _ = imgui.begin(g, "Test Window A", null, NO_SAVED)
    _ = imgui.button(g, "A", f32.[0, 0])
    imgui.end(g)
    _ = imgui.begin(g, "Test Window B", null, NO_SAVED)
    _ = imgui.button(g, "B", f32.[0, 0])
    imgui.end(g)
    return .Ok
}

testengine_ref_focused_latch_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    item_click(ctx, "//Test Window A/A")
    item_drag_and_drop(ctx, "//$FOCUSED/A", "//Test Window B/B")
    return .Ok
}

// [SECTION] testengine_teardown_func

/*
 * Test basic usage of TestTeardownFunc. FIXME-TESTS: This is not actually validating that the function is running. The
 * driver's tests have no teardown function: the test function calls it last.
 */
testengine_teardown_func #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && DRIVER_INPUT_PORTED && DEMO_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "testengine",
            name = "testengine_teardown_func",
            test_func = testengine_teardown_func_test,
        }
    )
}

testengine_teardown_func_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Documents")
    testengine_teardown_func_teardown(ctx)
    return .Ok
}

testengine_teardown_func_teardown :: fn(ctx : ptr[mut ImGuiTestContext]) {
    set_ref(ctx, "Dear ImGui Demo")
    menu_uncheck(ctx, "Examples/Documents")
}

// [SECTION] testengine_hover_covered_window_no_bring_to_front

/*
 * Test aiming at covered item in a window with NoBringToFrontOnFocus (which requires moving windows out of the way).
 */
testengine_hover_covered_window_no_bring_to_front #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_MENU_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_hover_covered_window_no_bring_to_front",
            gui_func = testengine_hover_covered_window_no_bring_to_front_gui,
            test_func = testengine_hover_covered_window_no_bring_to_front_test,
        }
    )
}

testengine_hover_covered_window_no_bring_to_front_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    imgui.set_next_window_pos(g, viewport.work_pos, .None, f32.[0, 0])
    imgui.set_next_window_size(g, viewport.work_size, .None)
    if imgui.begin(
        g,
        "Main Window",
        null,
        NO_SAVED
            | imgui.ImGuiWindowFlags_MenuBar
            | imgui.ImGuiWindowFlags_NoBringToFrontOnFocus
            | imgui.ImGuiWindowFlags_NoDecoration
    ) {
        if imgui.begin_menu_bar(g) {
            _ = imgui.button(g, "Hello", f32.[0, 0])
            imgui.end_menu_bar(g)
        }
    }
    imgui.end(g)

    // Window is initially in the way
    imgui.set_next_window_pos(g, viewport.work_pos, .Appearing, f32.[0, 0])
    imgui.set_next_window_size(g, viewport.work_size, .Appearing)
    _ = imgui.begin(g, "Window 2", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

testengine_hover_covered_window_no_bring_to_front_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Main Window")
    item_click(ctx, "**/Hello")
    return .Ok
}

// [SECTION] testengine_hover_hidden_menu

/** Test accessing items in non-scrolling menu layer when clipped. */
testengine_hover_hidden_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_hover_hidden_menu",
            gui_func = testengine_hover_hidden_menu_gui,
            test_func = testengine_hover_hidden_menu_test,
        }
    )
}

testengine_hover_hidden_menu_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "FIRST_MENU_WITH_LONG_NAME", true) {
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "SECOND_MENU", true) {
            _ = imgui.menu_item(g, "Item", "", false, true)
            imgui.end_menu(g)
        }
        _ = imgui.button(g, "Button", f32.[0, 0])
        imgui.end_menu_bar(g)
    }
    imgui.end(g)
    return .Ok
}

testengine_hover_hidden_menu_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    window_resize(ctx, "", f32.[50, 200])
    menu_click(ctx, "Button")
    window_resize(ctx, "", f32.[50, 200])
    menu_click(ctx, "SECOND_MENU/Item")
    return .Ok
}

// [SECTION] testengine_hover_zero_size_main_layer

/** Test accessing items when main scrolling layer is too small for scrolling. */
testengine_hover_zero_size_main_layer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_hover_zero_size_main_layer",
            gui_func = testengine_hover_zero_size_main_layer_gui,
            test_func = testengine_hover_zero_size_main_layer_test,
        }
    )
}

testengine_hover_zero_size_main_layer_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File", true) {
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    _ = imgui.button(g, "Button", f32.[0, 0])
    imgui.end(g)
    return .Ok
}

testengine_hover_zero_size_main_layer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    window_resize(ctx, "", f32.[50, imgui.get_text_line_height_with_spacing(ctx.ui_context)])

    before := item_info(ctx, "Button")
    im_check(ctx, imgui.rect_get_area(&before.rect_clipped) == 0.0)?
    im_check(ctx, (item_info(ctx, "Button").status_flags & imgui.ImGuiItemStatusFlags_Visible) == 0)?

    item_click(ctx, "Button")

    after := item_info(ctx, "Button")
    im_check(ctx, imgui.rect_get_area(&after.rect_clipped) > 0.0)?
    im_check(ctx, (item_info(ctx, "Button").status_flags & imgui.ImGuiItemStatusFlags_Visible) != 0)?
    return .Ok
}

/*
 * Upstream's testengine_hover_hidden_child (accessing items in a child window which is not visible) is under
 * IMGUI_BROKEN_TESTS: it isn't registered, so it isn't ported.
 */

// [SECTION] testengine_read_values

/** Test basic use of ItemReadAsInt(), ItemReadAsFloat(), ItemReadAsString() etc. (#26, #66) */
testengine_read_values #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_read_values",
            gui_func = testengine_read_values_gui,
            test_func = testengine_read_values_test,
        }
    )
}

testengine_read_values_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    v_int : i32 = 123
    v_float : f32 = 0.456
    v_text : u8[16]
    hello :: string_bytes("Hello World")
    for c, i in hello {
        if i < v_text.count {
            v_text[i] = c
        }
    }
    _ = imgui.slider_int(g, "int", &v_int, 0, 200, "%", imgui.ImGuiSliderFlags_None)
    _ = imgui.drag_float(g, "float", &v_float, 0.01, 0.0, 1.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    _ = imgui.input_text(g, "text", v_text[0..<v_text.count], imgui.ImGuiInputTextFlags_None, null, null)
    imgui.end(g)
    return .Ok
}

/** A string in a buffer, up to its terminating 0. */
testengine_read_values_c_string :: fn(buffer : u8[]) -> string {
    for c, i in buffer {
        if c == 0 {
            return string_of_bytes(buffer[0..<i])
        }
    }
    return string_of_bytes(buffer)
}

testengine_read_values_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    v_int :: item_read_as_int(ctx, "int")
    v_float :: item_read_as_float(ctx, "float")
    im_check_eq(ctx, v_int, 123)?
    im_check_eq(ctx, v_float, 0.456)?

    storage : u8[64]
    ret_str := item_read_as_string(ctx, "text", storage[0..<storage.count]) or_else ""
    im_check(ctx, strings.equal(ret_str, "Hello World"))?
    ret_str = item_read_as_string(ctx, "int", storage[0..<storage.count]) or_else ""
    im_check(ctx, strings.equal(ret_str, "123"))?
    ret_str = item_read_as_string(ctx, "float", storage[0..<storage.count]) or_else ""
    im_check(ctx, strings.equal(ret_str, "0.456"))?

    buf_small : u8[3]
    buf_large : u8[30]
    empty : u8[0]
    ret0 :: item_read_as_string_buf(ctx, "text", empty[0..<0])
    im_check_eq(ctx, ret0, 12)?
    ret1 :: item_read_as_string_buf(ctx, "text", buf_small[0..<buf_small.count])
    im_check_eq(ctx, ret1, 12)?
    im_check(ctx, strings.equal(testengine_read_values_c_string(buf_small[0..<buf_small.count]), "He"))?
    ret2 :: item_read_as_string_buf(ctx, "text", buf_large[0..<buf_large.count])
    im_check_eq(ctx, ret2, 12)?
    im_check(ctx, strings.equal(testengine_read_values_c_string(buf_large[0..<buf_large.count]), "Hello World"))?
    return .Ok
}

// [SECTION] testengine_hash_001

/** An int's four bytes, little-endian, as ImHashData(&v, sizeof(int)) hashes them. */
testengine_hash_bytes_of_i32 :: fn(v : i32) -> u8[4] {
    bits :: bit_cast[u32](v)
    return u8.[
        cast[u8](bits & 0xFF),
        cast[u8]((bits >> 8) & 0xFF),
        cast[u8]((bits >> 16) & 0xFF),
        cast[u8]((bits >> 24) & 0xFF)
    ]
}

/** Test hash functions and ##/### operators. */
testengine_hash_001 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(
        t,
        ImGuiTest.{category = "testengine", name = "testengine_hash_001", test_func = testengine_hash_001_test}
    )
}

testengine_hash_001_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * Test hash function for the property we need
     * String concatenation
     */
    im_check_eq(ctx, imgui.im_hash_str("helloworld", 0), imgui.im_hash_str("world", imgui.im_hash_str("hello", 0)))?
    // ### operator reset back to the seed
    im_check_eq(ctx, imgui.im_hash_str("hello###world", 0), imgui.im_hash_str("###world", 0))?
    // ### operator reset back to the seed
    im_check_eq(ctx, imgui.im_hash_str("hello###world", 1234), imgui.im_hash_str("###world", 1234))?
    // String size is honored
    im_check_eq(ctx, imgui.im_hash_str(strings.slice("helloxxx", 0, 5), 0), imgui.im_hash_str("hello", 0))?
    // Empty string doesn't alter hash
    im_check_eq(ctx, imgui.im_hash_str("", 0), 0)?
    // Empty string doesn't alter hash
    im_check_eq(ctx, imgui.im_hash_str("", 1234), 1234)?
    // Do we need to guarantee this?
    im_check_eq(ctx, imgui.im_hash_str("hello", 0), imgui.im_hash_data(string_bytes("hello"), 0))?

    data_0 :: testengine_hash_bytes_of_i32(42)
    data_1 :: testengine_hash_bytes_of_i32(50)
    data :: u8.[data_0[0], data_0[1], data_0[2], data_0[3], data_1[0], data_1[1], data_1[2], data_1[3]]
    im_check_eq(
        ctx,
        imgui.im_hash_data(data[0..<8], 0),
        imgui.im_hash_data(data_1[0..<4], imgui.im_hash_data(data_0[0..<4], 0))
    )?
    // Empty data doesn't alter hash
    im_check_eq(ctx, imgui.im_hash_data(data[0..<0], 1234), 1234)?

    /*
     * Verify that Test Engine high-level hash wrapper works
     * Slashes are ignored
     */
    im_check_eq(ctx, im_hash_decorated_path("Hello/world", 0), imgui.im_hash_str("Helloworld", 0))?
    // Slashes can be inhibited
    im_check_eq(ctx, im_hash_decorated_path("Hello\\/world", 0), imgui.im_hash_str("Hello/world", 0))?
    // Leading / clears seed
    im_check_eq(ctx, im_hash_decorated_path("//Hello", 42), im_hash_decorated_path("Hello", 0))?

    // Verify that ### reset to the last slash
    im_check_eq(
        ctx,
        im_hash_decorated_path("Hello/world###Blah", 0),
        imgui.im_hash_str("###Blah", imgui.im_hash_str("Hello", 0))
    )?

    // Verify that ### is not accounted in identifier (whereas ## is)
    im_check_eq(ctx, im_hash_decorated_path("###Blah", 0), im_hash_decorated_path("Blah", 0))?
    im_check_eq(ctx, imgui.im_hash_str("###Blah", 0), imgui.im_hash_str("Blah", 0))?
    im_check_eq(ctx, im_hash_decorated_path("###Blah", 0), imgui.im_hash_str("###Blah", 0))?
    return .Ok
}

// [SECTION] testengine_hash_002_paths

/*
 * Test GetID() + SetRef() behaviors. Test "//$FOCUSED" function. It aims at the suite app's own "Hello, world!" window
 * (with its "float" slider), ImGuiTestFlags_ShowAppUi.
 */
testengine_hash_002_paths #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_hash_002_paths",
            flags = ImGuiTestFlags_ShowAppUi,
            gui_func = testengine_hash_002_paths_gui,
            test_func = testengine_hash_002_paths_test,
        }
    )
}

testengine_hash_002_paths_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    _ = imgui.begin_child(g, "Child", f32.[0, 0], imgui.ImGuiChildFlags_None, imgui.ImGuiWindowFlags_None)
    imgui.end_child(g)
    _ = imgui.button(g, "Button", f32.[0, 0])
    if is_first_gui_frame(ctx) {
        // Test "/" prefix in GuiFunc mode
        button_id :: imgui.get_item_id(g)
        im_check_eq(ctx, get_id(ctx, "/Button"), button_id)?
        im_check_eq(ctx, get_id(ctx, "//Test Window/Button"), button_id)?
        im_check_ne(ctx, get_id(ctx, "Button"), button_id)?
    }
    imgui.end(g)
    return .Ok
}

testengine_hash_002_paths_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    // Avoid possible frame skips.
    window_collapse(ctx, "Hello, world!", false)
    hello_window :: get_window_by_ref(ctx, "Hello, world!") or_return im_check(ctx, false)
    mouse_set_viewport(ctx, hello_window)

    // $FOCUSED meta-variable refers to current focused window.
    window_focus(ctx, "Hello, world!")
    im_check_eq(ctx, get_id(ctx, "//$FOCUSED"), im_hash_decorated_path("Hello, world!", 0))?
    im_check_eq(ctx, get_id(ctx, "//$FOCUSED/Foo"), im_hash_decorated_path("Hello, world!/Foo", 0))?

    // Test that SetRef() locks the window
    set_ref(ctx, "//$FOCUSED")
    im_check_eq(ctx, get_id(ctx, ""), im_hash_decorated_path("Hello, world!", 0))?
    window_focus(ctx, "//Test Window")
    im_check_eq(ctx, get_id(ctx, ""), im_hash_decorated_path("Hello, world!", 0))?

    // Test tracking of current ref id window.
    frame_number := g.frame_count
    set_ref(ctx, "//Hello, world!")
    im_check_eq(ctx, ctx.ref_id, im_hash_decorated_path("Hello, world!", 0))?
    im_check_eq(ctx, ctx.ref_window_id, im_hash_decorated_path("Hello, world!", 0))?
    im_check_eq(ctx, frame_number, g.frame_count)?

    // Existing item. Window is inferred from ref string.
    frame_number = g.frame_count
    set_ref(ctx, "//Hello, world!/float")
    im_check_eq(ctx, ctx.ref_id, im_hash_decorated_path("Hello, world!/float", 0))?
    im_check_eq(ctx, ctx.ref_window_id, im_hash_decorated_path("Hello, world!", 0))?
    im_check_eq(ctx, frame_number, g.frame_count)?

    // Missing item. Window is inferred from ref string as well.
    frame_number = g.frame_count
    set_ref(ctx, "//Hello, world!/not-float")
    im_check_eq(ctx, ctx.ref_id, im_hash_decorated_path("Hello, world!/not-float", 0))?
    im_check_eq(ctx, ctx.ref_window_id, im_hash_decorated_path("Hello, world!", 0))?
    im_check_eq(ctx, frame_number, g.frame_count)?

    // Existing item, set by ID. Item lookup is performed.
    frame_number = g.frame_count
    set_ref_id(ctx, im_hash_decorated_path("Hello, world!/float", 0))
    im_check_eq(ctx, ctx.ref_id, im_hash_decorated_path("Hello, world!/float", 0))?
    im_check_eq(ctx, ctx.ref_window_id, im_hash_decorated_path("Hello, world!", 0))?
    im_check_lt(ctx, frame_number, g.frame_count)?

    // Missing item, set by ID. Window can not be found.
    frame_number = g.frame_count
    set_ref_id(ctx, im_hash_decorated_path("Hello, world!/not-float", 0))
    im_check_eq(ctx, ctx.ref_id, im_hash_decorated_path("Hello, world!/not-float", 0))?
    im_check_eq(ctx, ctx.ref_window_id, 0)?
    im_check_lt(ctx, frame_number, g.frame_count)?

    // "//" and "/" prefixes.
    set_ref(ctx, "//Hello, world!/float")
    // "//" resets seed id.
    im_check_eq(ctx, get_id(ctx, "//Foo"), im_hash_decorated_path("Foo", 0))?
    // "/" uses current window as a seed.
    im_check_eq(ctx, get_id(ctx, "/Foo"), im_hash_decorated_path("Hello, world!/Foo", 0))?

    // SetRef() with child windows.
    child_window :: window_info(ctx, "//Test Window/Child").window or_return im_check(ctx, false)
    // Upstream: ImStrReplace(&ref, "/", "\\/") over the child window's name, then "/float" appended
    escaped : u8[256]
    escaped_count : usize = 0
    for c in string_bytes(imgui.window_name(child_window)) {
        if c == 0x2F && escaped_count + 1 < escaped.count {
            escaped[escaped_count] = 0x5C
            escaped_count += 1
        }
        if escaped_count < escaped.count {
            escaped[escaped_count] = c
            escaped_count += 1
        }
    }
    storage : u8[256]
    ref := text_buffer.make(storage)
    text_buffer.append(&ref, string_of_bytes(escaped[0..<escaped_count]))
    text_buffer.append(&ref, "/float")
    mouse_set_viewport(ctx, child_window)
    frame_number = g.frame_count
    // Easier to reset RefID than to prepend child window with "//".
    set_ref_id(ctx, 0)
    set_ref(ctx, text_buffer.as_string(&ref))
    im_check_eq(ctx, ctx.ref_id, im_hash_decorated_path("float", child_window.id))?
    im_check_eq(ctx, ctx.ref_window_id, child_window.id)?
    im_check_eq(ctx, frame_number, g.frame_count)?
    return .Ok
}

// [SECTION] testengine_hash_003_scalar_literals

/** Test "$$xxxx" literals encoders. */
testengine_hash_003_scalar_literals #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_hash_003_scalar_literals",
            test_func = testengine_hash_003_scalar_literals_test,
        }
    )
}

testengine_hash_003_scalar_literals_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    v_42 :: testengine_hash_bytes_of_i32(42)
    v_n1 :: testengine_hash_bytes_of_i32(-1)
    im_check_eq(ctx, im_hash_decorated_path("$$42", 0), imgui.im_hash_data(v_42[0..<4], 0))?
    im_check_eq(ctx, im_hash_decorated_path("$$-1", 0), imgui.im_hash_data(v_n1[0..<4], 0))?

    // Test escaping
    im_check_eq(ctx, im_hash_decorated_path("\\$$42", 0), imgui.im_hash_str("$$42", 0))?
    // Test escaping
    im_check_eq(ctx, im_hash_decorated_path("$\\$42", 0), imgui.im_hash_str("$$42", 0))?

    hello :: imgui.im_hash_str("hello", 0)
    im_check_eq(ctx, im_hash_decorated_path("hello/$$42", 0), imgui.im_hash_data(v_42[0..<4], hello))?
    im_check_eq(ctx, im_hash_decorated_path("hello/$$-1", 0), imgui.im_hash_data(v_n1[0..<4], hello))?

    im_check_eq(
        ctx,
        im_hash_decorated_path("$$42/hello", 0),
        imgui.im_hash_str("hello", imgui.im_hash_data(v_42[0..<4], 0))
    )?
    im_check_eq(
        ctx,
        im_hash_decorated_path("$$-1/hello", 0),
        imgui.im_hash_str("hello", imgui.im_hash_data(v_n1[0..<4], 0))
    )?

    im_check_eq(
        ctx,
        im_hash_decorated_path("hello/$$42/world", 0),
        imgui.im_hash_str("world", imgui.im_hash_data(v_42[0..<4], hello))
    )?
    im_check_eq(
        ctx,
        im_hash_decorated_path("hello/$$-1/world", 0),
        imgui.im_hash_str("world", imgui.im_hash_data(v_n1[0..<4], hello))
    )?

    // A pointer's eight bytes, little-endian, as ImHashData(&p, sizeof(void*)) hashes them on a 64-bit target
    p_123fff :: u8.[0xFF, 0x3F, 0x12, 0, 0, 0, 0, 0]
    im_check_eq(ctx, im_hash_decorated_path("$$(ptr)0x123FFF", 0), imgui.im_hash_data(p_123fff[0..<8], 0))?
    im_check_eq(ctx, im_hash_decorated_path("hello/$$(ptr)0x123FFF", 0), imgui.im_hash_data(p_123fff[0..<8], hello))?
    im_check_eq(
        ctx,
        im_hash_decorated_path("$$(ptr)0x123FFF/hello", 0),
        imgui.im_hash_str("hello", imgui.im_hash_data(p_123fff[0..<8], 0))
    )?
    im_check_eq(
        ctx,
        im_hash_decorated_path("hello/$$(ptr)0x123FFF/world", 0),
        imgui.im_hash_str("world", imgui.im_hash_data(p_123fff[0..<8], hello))
    )?
    return .Ok
}

// [SECTION] testengine_hash_004_window_names

/** Test ID/hash of window names. */
testengine_hash_004_window_names #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_hash_004_window_names",
            gui_func = testengine_hash_004_window_names_gui,
        }
    )
}

testengine_hash_004_window_names_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    im_check_eq(ctx, imgui.get_current_window(g).id, im_hash_decorated_path("Test Window", 0))?
    imgui.end(g)

    _ = imgui.begin(g, "Test Window###WithHashes", null, NO_SAVED)
    im_check_eq(ctx, imgui.get_current_window(g).id, im_hash_decorated_path("Test Window###WithHashes", 0))?
    im_check_eq(ctx, imgui.get_current_window(g).id, im_hash_decorated_path("###WithHashes", 0))?
    imgui.end(g)

    _ = imgui.begin(g, "Test Window/WithSlash", null, NO_SAVED)
    im_check_eq(ctx, imgui.get_current_window(g).id, im_hash_decorated_path("Test Window\\/WithSlash", 0))?
    imgui.end(g)

    _ = imgui.begin(g, "Test Window/WithSlash###AndHashes", null, NO_SAVED)
    im_check_eq(ctx, imgui.get_current_window(g).id, im_hash_decorated_path("Test Window\\/WithSlash###AndHashes", 0))?
    imgui.end(g)

    // Finish on first frame
    finish(ctx)
    return .Ok
}

// [SECTION] testengine_gather_in_childs

/** Test that GatherItems() finds items in child windows. */
testengine_gather_in_childs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_gather_in_childs",
            gui_func = testengine_gather_in_childs_gui,
            test_func = testengine_gather_in_childs_test,
        }
    )
}

testengine_gather_in_childs_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    _ = imgui.button(g, "Button1", f32.[0, 0])
    _ = imgui.begin_child(g, "Child", f32.[100, 100], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
    _ = imgui.button(g, "Button2", f32.[0, 0])
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

/** Whether a list has an item whose widget reported the label. */
testengine_gather_in_childs_has_label :: fn(items : ptr[ImGuiTestItemInfo[..]], label : string) -> bool {
    for item in items^ {
        info := item
        if strings.equal(test_item_info_debug_label(&info), label) {
            return true
        }
    }
    return false
}

testengine_gather_in_childs_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Ok
    im_check_ne(ctx, item_info_open_full_path(ctx, "//Test Window").id, 0)?
    // Ok
    im_check_ne(ctx, item_info_open_full_path(ctx, "//Test Window/**/Button2").id, 0)?

    {
        items : ImGuiTestItemInfo[..]
        defer runtime.array_free(&items)
        gather_items(ctx, &items, "//Test Window", 1)
        log_item_list(ctx, &items)
        has_button_2 :: testengine_gather_in_childs_has_label(&items, "Button2")
        im_check(ctx, has_button_2 == false)?
    }
    {
        items : ImGuiTestItemInfo[..]
        defer runtime.array_free(&items)
        gather_items(ctx, &items, "//Test Window", 2)
        log_item_list(ctx, &items)
        has_button_2 :: testengine_gather_in_childs_has_label(&items, "Button2")
        im_check(ctx, has_button_2 == true)?
        im_check_gt(ctx, items.count, 2)?
    }
    return .Ok
}

// [SECTION] testengine_combo

/** Test for combo functions. */
testengine_combo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && imgui.WIDGETS_COMBO_PORTED
            && imgui.WIDGETS_SELECTABLE_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && DRIVER_INPUT_PORTED
    )?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_combo",
            gui_func = testengine_combo_gui,
            test_func = testengine_combo_test,
        }
    )
}

testengine_combo_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    storage : u8[30]
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.begin_combo(g, "Combo", "", imgui.ImGuiComboFlags_HeightSmall) {
        // Large enough to have a scrollbar
        for n in 0..<10 {
            label := text_buffer.make(storage)
            text_buffer.append_format(&label, "Item %", n)
            _ = imgui.selectable(g, text_buffer.as_string(&label), false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
        }
        imgui.end_combo(g)
    }
    if imgui.begin_combo(g, "Combo2", "", imgui.ImGuiComboFlags_HeightSmall) {
        // Large enough to have a scrollbar
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_AutoClosePopups, false)
        for n in 0..<10 {
            label := text_buffer.make(storage)
            text_buffer.append_format(&label, "Item %", n)
            _ = imgui.selectable(g, text_buffer.as_string(&label), false, imgui.ImGuiSelectableFlags_None, f32.[0, 0])
        }
        imgui.pop_item_flag(g)
        imgui.end_combo(g)
    }
    imgui.end(g)
    return .Ok
}

testengine_combo_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    combo_click_all(ctx, "Combo")
    // without auto-close
    combo_click_all(ctx, "Combo2")
    return .Ok
}

// [SECTION] testengine_avoid_focus

/** Test not focusing window if unnecessary (github: imgui_test_engine#24). */
testengine_avoid_focus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED && imgui.WIDGETS_MAIN_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_INPUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "testengine",
            name = "testengine_avoid_focus",
            gui_func = testengine_avoid_focus_gui,
            test_func = testengine_avoid_focus_test,
        }
    )
}

testengine_avoid_focus_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    // Upstream: static float& time_to_end_overlay = vars.Float1
    time_to_end_overlay :: &vars.float_1

    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)

    // Drawing
    if vars.show_window_1 {
        imgui.set_next_window_bg_alpha(g, 0.35)
        imgui.set_next_window_pos(
            g,
            f32.[viewport.work_pos.x + viewport.work_size.x - 10.0, viewport.work_pos.y + 30.0],
            .Always,
            f32.[1.0, 0.0]
        )
        if imgui.begin(
            g,
            "Overlay",
            &vars.show_window_1,
            imgui.ImGuiWindowFlags_NoDecoration
                | imgui.ImGuiWindowFlags_NoMove
                | imgui.ImGuiWindowFlags_AlwaysAutoResize
                | NO_SAVED
                | imgui.ImGuiWindowFlags_NoFocusOnAppearing
                | imgui.ImGuiWindowFlags_NoNav
        ) {
            current_time :: cast[f32](imgui.get_time(g))
            if imgui.is_window_focused(g, imgui.ImGuiFocusedFlags_None) || time_to_end_overlay^ < current_time {
                vars.show_window_1 = false
            }
            imgui.text_colored(g, f32.[1.0, 0.0, 0.0, 1.0], "%{.6}", time_to_end_overlay^ - current_time)
        }
        imgui.end(g)
    }

    imgui.set_next_window_pos(g, viewport.pos, .None, f32.[0, 0])
    imgui.set_next_window_size(g, viewport.size, .None)
    imgui.set_next_window_bg_alpha(g, 0.35)
    if imgui.begin(
        g,
        "Test Window",
        null,
        NO_SAVED
            | imgui.ImGuiWindowFlags_NoTitleBar
            | imgui.ImGuiWindowFlags_NoResize
            | imgui.ImGuiWindowFlags_NoCollapse
            | imgui.ImGuiWindowFlags_NoMove
            | imgui.ImGuiWindowFlags_NoBringToFrontOnFocus
    ) {
        if imgui.button(g, "Launch", f32.[0, 0]) {
            vars.show_window_1 = true
            time_to_end_overlay^ = cast[f32](imgui.get_time(g)) + 5.0
        }
    }
    imgui.end(g)
    return .Ok
}

testengine_avoid_focus_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    item_click(ctx, "//Test Window/Launch")
    /*
     * FIXME: 2026-05-15: This test is rather fragile because of both checks inside the Overlay window. e.g. Currently
     * fails if run after "nav_focus_api"
     */
    mouse_move(ctx, "//Overlay")
    mouse_click(ctx, .Left)
    return .Ok
}

// [SECTION] Captures

/*
 * Upstream's capture tests (IMGUI_TEST_ENGINE_ENABLE_CAPTURE) take screenshots and videos with the test engine's
 * capture tool, which the driver doesn't have: each is ported up to its captures, which are left as comments, and
 * skipped. capture_implot_demo (IMGUI_TEST_ENGINE_ENABLE_IMPLOT) runs ImPlot's demo, which isn't used: it isn't ported.
 */

/** The reason the capture tests are skipped. */
CAPTURE_SKIP_REASON :: "needs the test engine's capture tool (screenshots, videos), which the driver doesn't have"

// [SECTION] capture_demo_documents

capture_demo_documents #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && DEMO_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_TAB_BAR_PORTED
            && imgui.WIDGETS_TAB_ITEM_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

capture_demo_documents_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Documents")

    set_ref(ctx, "Example: Documents")
    // Ensure no items are clipped, because then they cant be found by item search
    window_resize(ctx, "", f32.[600, 300])
    item_check(ctx, "**/Tomato")
    item_check(ctx, "**/Eggplant")
    item_check(ctx, "**/A Rather Long Title")
    item_click(ctx, "##tabs/Eggplant###doc1")
    set_ref_id(ctx, get_id(ctx, "##tabs/Eggplant###doc1"))
    mouse_move(ctx, "**/Modify")
    sleep(ctx, 1.0)
    return .Ok
}

// [SECTION] capture_readme_misc

/*
 * TODO: Better position of windows.
 * TODO: Draw in custom rendering canvas
 * TODO: Select color picker mode
 * TODO: Flags document as "Modified"
 * TODO: InputText selection
 */
capture_readme_misc #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && DEMO_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

capture_readme_misc_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")
    item_close_all(ctx, "")
    menu_check(ctx, "Examples/Simple overlay")
    set_ref(ctx, "Example: Simple overlay")
    window_overlay :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    // FIXME-TESTS: Find last newly opened window? -> cannot rely on NavWindow as menu item maybe was already checked..

    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    viewport_pos :: viewport.pos
    viewport_size :: viewport.size
    fh :: imgui.get_font_size(g)
    pad :: fh

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Custom rendering")
    set_ref(ctx, "Example: Custom rendering")
    window_resize(ctx, "", f32.[fh * 30, fh * 30])
    overlay_rect :: imgui.window_rect(window_overlay)
    window_move(ctx, "", f32.[overlay_rect.min.x, overlay_rect.max.y] + f32.[0.0, pad])
    window_custom_rendering :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Simple layout")
    set_ref(ctx, "Example: Simple layout")
    window_resize(ctx, "", f32.[fh * 50, fh * 15])
    window_move(ctx, "", viewport_pos + f32.[pad, viewport_size.y - pad], f32.[0.0, 1.0])

    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Documents")
    set_ref(ctx, "Example: Documents")
    window_resize(ctx, "", f32.[fh * 20, fh * 27])
    window_move(
        ctx,
        "",
        f32.[window_custom_rendering.pos.x + window_custom_rendering.size.x + pad, window_custom_rendering.pos.y + pad]
    )

    log_debug(ctx, "Setup Console window...")
    set_ref(ctx, "Dear ImGui Demo")
    menu_check(ctx, "Examples/Console")
    set_ref(ctx, "Example: Console")
    window_resize(ctx, "", f32.[fh * 40, fh * (34 - 7)])
    window_move(ctx, "", window_custom_rendering.pos + window_custom_rendering.size * f32.[0.30, 0.60])
    item_click(ctx, "Clear")
    item_click(ctx, "Add Debug Text")
    item_click(ctx, "Add Debug Error")
    item_click(ctx, "Input")
    key_chars(ctx, "H")
    key_press(ctx, key(.Tab))
    key_chars_append_enter(ctx, "ELP")
    key_chars_append_enter(ctx, "hello, imgui world!")

    log_debug(ctx, "Setup Demo window...")
    set_ref(ctx, "Dear ImGui Demo")
    window_resize(ctx, "", f32.[fh * 35, viewport_size.y - pad * 2.0])
    window_move(ctx, "", viewport_pos + f32.[viewport_size.x - pad, pad], f32.[1.0, 0.0])
    item_open(ctx, "Widgets")
    item_open(ctx, "Color\\/Picker Widgets")
    item_open(ctx, "Layout & Scrolling")
    item_open(ctx, "Groups")
    scroll_to_item_y(ctx, "Layout & Scrolling")

    log_debug(ctx, "Capture screenshot...")
    set_ref(ctx, "")

    /*
     * Upstream captures here: CaptureAddWindow() of "Dear ImGui Demo", "Example: Simple overlay", "Example: Custom
     * rendering", "Example: Simple layout", "Example: Documents" and "Example: Console", then CaptureScreenshot().
     */

    // Close everything
    set_ref(ctx, "Dear ImGui Demo")
    item_close_all(ctx, "")
    menu_uncheck_all(ctx, "Examples")
    menu_uncheck_all(ctx, "Tools")
    return .Ok
}

// [SECTION] capture_readme_styles

/** Capture a screenshot displaying different supported styles. */
capture_readme_styles #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

capture_readme_styles_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    io :: imgui.get_io(g)
    style :: imgui.get_style(g)

    /*
     * Setup style
     * FIXME-TESTS: Ideally we'd want to be able to manipulate fonts
     * Upstream: ImGui::FindFontByPrefix(TEST_SUITE_ALT_FONT_NAME), commented out
     */
    if is_first_gui_frame(ctx) {
        imgui.style_scale_all_sizes(style, 14.0 / style.font_size_base)
    }

    imgui.push_font(g, null, 13.0)
    style.window_rounding = 8.0
    style.frame_border_size = 0
    style.child_border_size = 0
    io.config_input_text_cursor_blink = false

    // Show two windows
    for n in 0..<2 {
        open := true
        imgui.set_next_window_size(
            g,
            f32.[imgui.get_font_size(g) * 16.2, imgui.get_frame_height_with_spacing(g) * 5.6],
            .Appearing
        )
        if n == 0 {
            imgui.style_colors_dark(style)
            _ = imgui.begin(g, "Debug##Dark", &open, NO_SAVED)
        }
        else {
            imgui.style_colors_light(style)
            _ = imgui.begin(g, "Debug##Light", &open, NO_SAVED)
        }
        float_value : f32 = 0.6
        imgui.text(g, "Hello, world 123")
        _ = imgui.button(g, "Save", f32.[0, 0])
        imgui.set_next_item_width(g, imgui.get_font_size(g) * 10)
        str_1 :: &ctx.generic_vars.str_1
        _ = imgui.input_text(g, "string", str_1[0..<str_1.count], imgui.ImGuiInputTextFlags_None, null, null)
        imgui.set_next_item_width(g, imgui.get_font_size(g) * 10)
        _ = imgui.slider_float(g, "float", &float_value, 0.0, 1.0, "%{.3}", imgui.ImGuiSliderFlags_None)
        imgui.end(g)
    }
    imgui.pop_font(g)
    return .Ok
}

capture_readme_styles_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // Capture both windows in separate captures
    for n in 0..<2 {
        window :: get_window_by_ref(ctx, if n == 0 { "//Debug##Dark" } else { "//Debug##Light" })
            or_return im_check_silent(ctx, false)
        set_ref_window(ctx, window)

        item_click(ctx, "string")
        key_chars_replace(ctx, "quick brown fox")
        r :: item_info(ctx, "string").rect_full
        mouse_move_to_pos(ctx, r.min + (r.max - r.min) * f32.[1.40, 0.40])
        // Upstream: CaptureScreenshotWindow("", ImGuiCaptureFlags_HideMouseCursor)
    }
    return .Ok
}

// [SECTION] capture_readme_gif

capture_readme_gif #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MAIN_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
            && imgui.WIDGETS_SLIDER_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

/** capture_readme_gif's variables: upstream's GUI function's static ones. */
CaptureReadmeGifVars :: struct {
    string_buffer : u8[64],
    float_value : f32 = 0.6,
}

capture_readme_gif_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[CaptureReadmeGifVars](ctx)
    sc :: imgui.get_font_size(g)
    imgui.set_next_window_size(g, f32.[sc * 23.0, sc * 11.0], .Appearing)
    _ = imgui.begin(g, "CaptureGif", null, NO_SAVED)
    imgui.text(g, "Hello, world 123")
    _ = imgui.button(g, "Save", f32.[0, 0])
    imgui.set_next_item_width(g, sc * 15.0)
    _ = imgui.input_text(
        g,
        "string",
        vars.string_buffer[0..<vars.string_buffer.count],
        imgui.ImGuiInputTextFlags_None,
        null,
        null
    )
    imgui.set_next_item_width(g, sc * 15.0)
    _ = imgui.slider_float(g, "float", &vars.float_value, 0.0, 4.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    imgui.end(g)
    return .Ok
}

capture_readme_gif_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "CaptureGif")
    // Upstream: CaptureSetExtension(".gif"), CaptureAddWindow(""), CaptureBeginVideo()
    item_input(ctx, "string")
    key_chars_replace(ctx, "Dear ImGui: Now with gif animations \\o/")
    sleep_standard(ctx)
    item_input_value_float(ctx, "float", 3.14)
    sleep_standard(ctx)
    item_click(ctx, "Save")
    sleep_standard(ctx)
    // Upstream: CaptureEndVideo()
    return .Ok
}

// [SECTION] capture_readme_my_first_tool

capture_readme_my_first_tool #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_TEXT_PORTED
            && imgui.WIDGETS_MENU_PORTED
            && imgui.WIDGETS_COLOR_PORTED
            && imgui.WIDGETS_PLOT_PORTED
            && imgui.IMGUI_POPUPS_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

/** capture_readme_my_first_tool's variables: upstream's GUI function's static ones. */
CaptureReadmeMyFirstToolVars :: struct {
    my_tool_active : bool = true,
    my_color : f32[4] = f32.[0.8, 0.0, 0.0, 1.0],
}

capture_readme_my_first_tool_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[CaptureReadmeMyFirstToolVars](ctx)
    imgui.push_font(g, null, 14.0)
    sc :: imgui.get_font_size(g)
    imgui.set_next_window_size(g, f32.[30 * sc, 20 * sc], .Appearing)
    // Upstream pushes TEST_SUITE_ALT_FONT_NAME here, commented out

    // State: vars.my_tool_active, vars.my_color

    if vars.my_tool_active {
        // Create a window called "My First Tool", with a menu bar.
        _ = imgui.begin(g, "My First Tool", &vars.my_tool_active, imgui.ImGuiWindowFlags_MenuBar)
        if imgui.begin_menu_bar(g) {
            if imgui.begin_menu(g, "File", true) {
                // Do stuff
                if imgui.menu_item(g, "Open..", "Ctrl+O", false, true) {}
                // Do stuff
                if imgui.menu_item(g, "Save", "Ctrl+S", false, true) {}
                if imgui.menu_item(g, "Close", "Ctrl+W", false, true) {
                    vars.my_tool_active = false
                }
                imgui.end_menu(g)
            }
            imgui.end_menu_bar(g)
        }

        // Edit a color (stored as ~4 floats)
        _ = imgui.color_edit4(g, "Color", &vars.my_color, imgui.ImGuiColorEditFlags_None)

        // Plot some values
        samples : f32[100]
        for n in 0..<100 {
            samples[n] = math.sin(cast[f32](n) * 0.2 + cast[f32](imgui.get_time(g)) * 1.5)
        }
        imgui.plot_lines(g, "Samples", &samples[0], 100, 0, "", imgui.FLT_MAX, imgui.FLT_MAX, f32.[0, 0], 4)

        // Display contents in a scrolling region
        imgui.text_colored(g, f32.[1, 1, 0, 1], "Important Stuff")
        _ = imgui.begin_child(g, "Scrolling", f32.[0, 0], imgui.ImGuiChildFlags_Borders, imgui.ImGuiWindowFlags_None)
        for n in 0..<50 {
            imgui.text(g, "%{04}: Some text", n)
        }
        imgui.end_child(g)
        imgui.end(g)
    }

    imgui.pop_font(g)
    return .Ok
}

capture_readme_my_first_tool_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * FIXME-TODO: try to match https://raw.githubusercontent.com/wiki/ocornut/imgui/web/v180/code_sample_04_color.gif
     * - maybe we could control timing scale when gif recording
     * - need scroll via scrollbar
     */
    set_ref(ctx, "My First Tool")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    mouse_move_to_pos(ctx, window.pos + window.size + f32.[50, 50])

    sleep(ctx, 0.5)
    menu_click(ctx, "File/Save")
    sleep(ctx, 0.5)
    mouse_move(ctx, "Color##X")
    sleep(ctx, 0.5)
    mouse_move(ctx, "Color##Y")
    sleep(ctx, 0.5)
    mouse_move(ctx, "Color##Z")
    sleep(ctx, 0.5)
    mouse_move(ctx, "Color##Y")
    item_input_value(ctx, "Color##Y", 200)

    sleep(ctx, 1.0)
    item_click(ctx, "Color##ColorButton")

    sleep(ctx, 2.0)
    popup_close_all(ctx)
    return .Ok
}

// [SECTION] capture_faq_idstack_gif

/** For FAQ entry. */
capture_faq_idstack_gif #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && imgui.WIDGETS_DRAG_PORTED
            && imgui.WIDGETS_DATA_TYPE_PORTED
            && imgui.WIDGETS_INPUT_TEXT_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

capture_faq_idstack_gif_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    // Upstream's three Objects, each an ImVec2 pos, are at float_array[0], [2] and [4]
    object_0 :: capture_faq_idstack_gif_object(vars, 0)
    object_1 :: capture_faq_idstack_gif_object(vars, 1)
    object_2 :: capture_faq_idstack_gif_object(vars, 2)

    _ = imgui.begin(g, "Incorrect!", null, imgui.ImGuiWindowFlags_None)
    _ = imgui.drag_float2(g, "My value", object_0, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    _ = imgui.drag_float2(g, "My value", object_1, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    _ = imgui.drag_float2(g, "My value", object_2, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    imgui.end(g)

    _ = imgui.begin(g, "Correct!", null, imgui.ImGuiWindowFlags_None)
    _ = imgui.drag_float2(g, "My value", object_0, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    _ = imgui.drag_float2(g, "My value##2", object_1, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    _ = imgui.drag_float2(g, "My value##3", object_2, 1.0, 0.0, 0.0, "%{.3}", imgui.ImGuiSliderFlags_None)
    imgui.end(g)

    _ = imgui.begin(g, "Also Correct!", null, imgui.ImGuiWindowFlags_None)
    for row in 0..<3 {
        imgui.push_id_int(g, cast[i32](row))
        _ = imgui.drag_float2(
            g,
            "My value",
            capture_faq_idstack_gif_object(vars, cast[usize](row)),
            1.0,
            0.0,
            0.0,
            "%{.3}",
            imgui.ImGuiSliderFlags_None
        )
        imgui.pop_id(g)
    }
    imgui.end(g)
    return .Ok
}

/** One of capture_faq_idstack_gif's objects: an ImVec2, two of float_array's floats from 2 * index. */
capture_faq_idstack_gif_object :: fn(vars : ptr[mut ImGuiTestGenericVars], index : usize) -> ptr[mut f32[2]] {
    at :: index * 2
    if at < vars.float_array.count {
        return cast[ptr[mut f32[2]]](&vars.float_array[at])
    }
    return cast[ptr[mut f32[2]]](&vars.float_array[0])
}

capture_faq_idstack_gif_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    windows :: string.["Incorrect!", "Correct!", "Also Correct!"]
    vars :: &ctx.generic_vars

    // Hidden setup
    sc :: imgui.get_font_size(g)
    window_size :: f32.[sc * 21, imgui.get_frame_height_with_spacing(g) * 5]
    window_offset :: f32.[0, window_size.y + imgui.get_style(g).item_spacing.y * 2]
    for step in 0..<3 {
        window_resize(ctx, windows[step], window_size)
    }
    for step in 1..<3 {
        previous :: window_info(ctx, windows[step - 1]).window or_return im_check(ctx, false)
        window_move(ctx, windows[step], previous.pos + window_offset)
    }

    /*
     * Capture
     * Upstream: CaptureSetExtension(".gif"), CaptureAddWindow() of each window, CaptureBeginVideo()
     */

    field_offset :: f32.[0, imgui.get_frame_height_with_spacing(g)]
    for step in 0..<3 {
        set_ref(ctx, windows[step])
        // Reset all to 0
        vars^ = ImGuiTestGenericVars.{}
        // Make more visible
        window_focus(ctx, "")

        /*
         * This is tricky: because the test engine relies on ID we can't naturally aim at fields easily. So we query
         * position and use position as a base to derive others.
         */
        info := item_info(ctx, if step == 2 { "$$0/My value/$$0" } else { "My value/$$0" })
        p := imgui.rect_get_center(&info.rect_full)
        if step == 0 {
            // IN THE CASE OF DUPLICATE ID, OUR QUERY WILL GET THE LAST ONE WITH SAME ID.
            p -= field_offset * 2
        }
        mouse_move_to_pos(ctx, p)
        mouse_click(ctx, .Left)
        mouse_move_to_pos(ctx, p + field_offset * 1)
        mouse_click(ctx, .Left)
        mouse_move_to_pos(ctx, p + field_offset * 2)
        mouse_click(ctx, .Left)
        // Normally we'd use ItemInputvalue() but because of the IDconflict this is simplier
        mouse_double_click(ctx, .Left)
        key_chars_replace_enter(ctx, "1234")
    }
    // Upstream: CaptureEndVideo()
    return .Ok
}

// [SECTION] capture_table_demo

/** Capture all tables demo. */
capture_table_demo #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        WINDOW_TESTS_PORTED
            && DRIVER_INPUT_PORTED
            && DEMO_PORTED
            && imgui.TABLES_MAIN_PORTED
            && imgui.WIDGETS_TREE_NODE_PORTED
            && imgui.WIDGETS_INPUT_SCALAR_PORTED
    )?
    return testing.skip(t, CAPTURE_SKIP_REASON)
}

capture_table_demo_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Dear ImGui Demo")
    window_resize(ctx, "", f32.[34 * imgui.get_font_size(ctx.ui_context), 0.0])

    item_open(ctx, "Tables & Columns")
    item_click(ctx, "Tables/Expand all")
    // Upstream passes 1 as ItemOpen's flags, taken here as ImGuiTestOpFlags_NoError
    item_open(ctx, "Tables/Synced instances", ImGuiTestOpFlags_NoError)
    item_open_all(ctx, "Tables/Advanced/Options", 1)
    item_open(ctx, "Tables/Tree view/**/Root with Long Name")
    // Fancy
    item_input_value(ctx, "Tables/Advanced/Options/Other:/items_count", 50000)

    // Upstream: CaptureScreenshotWindow("", ImGuiCaptureFlags_StitchAll | ImGuiCaptureFlags_HideMouseCursor)

    item_click(ctx, "Tables/Collapse all")
    return .Ok
}
