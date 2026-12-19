package imgui_test_suite

import testing from "std:testing"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_viewports.cpp: Copyright (c) 2018-2026 Omar
 * Cornut, MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. Upstream registers these
 * only when its app runs with -viewport (ImGuiConfigFlags_ViewportsEnable, and a backend with
 * ImGuiBackendFlags_PlatformHasViewports and ImGuiBackendFlags_RendererHasViewports): here each has
 * ImGuiTestFlags_RequireViewports, which skips it until multiple viewports are ported, and its context needs the mock
 * viewports of driver_viewports.hsc installed. A test first skips itself, with needs, until the sections of the port
 * it uses are ported; the version checks upstream has (IMGUI_VERSION_NUM) keep the branch for the version the port is
 * of.
 *
 * Ideas/Specs for future tests, from upstream:
 * TODO: Run test suite with negative coordinates viewports, as it is a frequent code for issues!
 * TODO: Tests: Viewport: host A, viewport B over A, make new Modal appears where geometry overlap A -> SHOULD APPEAR
 *   OVER B
 * TODO: Tests: Viewport: host A, viewport B over A, window C with TopMost, move over host A (may be merged) then drag
 *   over B -> SHOULD APPEAR OVER B AKA NOT MERGE IN A, OR, UNMERGE FROM A. Actually same test is meaningful even
 *   without TopMost flag, since clicking C supposedly should bring it to front, C merged in A and dragging around B
 *   should appear over B
 */

// [SECTION] Helpers

/** What every viewport test needs: the window tests' sections, the IO queue, and multiple viewports. */
VIEWPORT_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && DRIVER_INPUT_PORTED
    && DRIVER_MOCK_VIEWPORTS
    && imgui.WIDGETS_MAIN_PORTED

/** A viewport test, ImGuiTestFlags_RequireViewports set. */
viewport_test :: fn(name : string, gui_func : ImGuiTestFunc, test_func : ImGuiTestFunc) -> ImGuiTest {
    return ImGuiTest.{
        flags = ImGuiTestFlags_RequireViewports,
        category = "viewport",
        name = name,
        gui_func = gui_func,
        test_func = test_func,
    }
}

/** The main viewport, as windows hold their viewport (ImGuiViewportP). */
main_viewport_of :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut imgui.ImGuiViewportP] {
    return imgui.main_viewport_p(g)
}

/** A window's viewport's ID, 0 for none. */
window_viewport_id :: fn(window : ptr[imgui.ImGuiWindow]) -> imgui.ImGuiID {
    match window.viewport {
        case Some(viewport) => return viewport.id
        case None => return 0
    }
}

/** A window's viewport's owning window (Viewport->Window), null for none or no viewport. */
window_viewport_window :: fn(window : ptr[imgui.ImGuiWindow]) -> ptr[mut imgui.ImGuiWindow]? {
    match window.viewport {
        case Some(viewport) => return viewport.window
        case None => return null
    }
}

// [SECTION] viewport_basic_1

/** Basic viewport test */
viewport_basic_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_MOUSE_FRAMES_AS_ENGINE)?
    // t->Flags |= ImGuiTestFlags_RequireViewports;
    return run_test(t, viewport_test("viewport_basic_1", viewport_basic_1_gui, viewport_basic_1_test))
}

viewport_basic_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    main_viewport :: main_viewport_of(g)

    if vars.step == 0 {
        imgui.set_next_window_size(g, f32.[200, 200])
        imgui.set_next_window_pos(g, main_viewport.work_pos + f32.[20, 20])
    }

    if vars.step == 2 {
        window :: imgui.find_window_by_name(g, "Test Window")
        if window != null && ctx.ui_context.moving_window == window {
            vars.count += 1
        }
        if vars.count >= 1 {
            return .Ok
        }
    }

    // _NoBringToFrontOnFocus to avoid stray in-between viewport preventing merge. FIXME-TESTS: should test both
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_NoBringToFrontOnFocus)
    imgui.text(g, "hello!")
    imgui.end(g)
    return .Ok
}

viewport_basic_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")

    // Inside main viewport
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)
    main_viewport :: main_viewport_of(g)
    vars :: &ctx.generic_vars
    vars.step = 0
    yield(ctx)
    im_check(ctx, window.viewport == main_viewport)?

    // Outside, create its own viewport
    vars.step = 1
    window_move(ctx, "", main_viewport.pos - f32.[20.0, 20.0])
    im_check(ctx, window.viewport != main_viewport)?
    im_check(ctx, window.viewport_owned)?
    im_check(ctx, window_viewport_window(window) == window)?

    // Back inside
    window_move(ctx, "", main_viewport.work_pos + f32.[20.0, 20.0])
    im_check(ctx, window.viewport == main_viewport)?
    im_check(ctx, window_viewport_window(window) == null)?
    im_check_eq(ctx, window.pos, main_viewport.work_pos + f32.[20.0, 20.0])?

    // Test viewport disappearing while moving
    window_move(ctx, "", main_viewport.pos - f32.[20.0, 20.0])
    vars.step = 2
    vars.count = 0
    window_move(ctx, "", main_viewport.work_pos + f32.[100.0, 100.0])
    im_check_ne(ctx, window.pos, main_viewport.work_pos + f32.[100.0, 100.0])?
    return .Ok
}

// [SECTION] viewport_merge_into_parent

/**
 * Test auto merge (#9568). Upstream's TeardownFunc resets the window's class, which SetNextWindowClass() never does
 * ("FIXME: SetNextWindowClass() is never reset :( What is the desirable design?"): each test has a context of its
 * own here, so there's nothing to reset for the tests after it.
 */
viewport_merge_into_parent #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        VIEWPORT_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_TEXT_PORTED && imgui.IMGUI_SETTINGS_PORTED
    )?
    return run_test(
        t,
        viewport_test("viewport_merge_into_parent", viewport_merge_into_parent_gui, viewport_merge_into_parent_test)
    )
}

viewport_merge_into_parent_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window_class := imgui.ImGuiWindowClass.{}
    window_class.viewport_flags_override_set = imgui.ImGuiViewportFlags_NoAutoMerge
    imgui.set_next_window_class(g, &window_class)

    imgui.set_next_window_size(g, f32.[500, 300])
    _ = imgui.begin(g, "Test Window 1")
    if imgui.button(g, "Open Modal") {
        _ = imgui.open_popup(g, "Test Modal #9568")
    }

    // Center the modal to the parent using a pivot
    parent_pos :: imgui.get_window_pos(g)
    parent_size :: imgui.get_window_size(g)
    parent_center :: parent_pos + parent_size * 0.5

    imgui.set_next_window_pos(g, parent_center, .Always, f32.[0.5, 0.5])
    imgui.set_next_window_size(g, parent_size * 0.80)
    if imgui.begin_popup_modal(g, "Test Modal #9568", null, imgui.ImGuiWindowFlags_AlwaysAutoResize) {
        imgui.text(g, "This modal creates a 1-frame rogue OS window glitch on its first frame.")
        if imgui.button(g, "Close") {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

viewport_merge_into_parent_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    imgui.clear_window_settings(g, "Test Modal #9568")

    yield(ctx, 2)
    main_viewport :: main_viewport_of(g)
    window_move(ctx, "//Test Window 1", main_viewport.pos + f32.[main_viewport.size.x, 50])
    yield(ctx)

    count_a1 :: g.viewport_created_count
    count_b1 :: g.platform_windows_created_count
    item_click(ctx, "//Test Window 1/Open Modal")

    count_a2 :: g.viewport_created_count
    count_b2 :: g.platform_windows_created_count
    im_check_eq(ctx, count_a1, count_a2)?
    im_check_eq(ctx, count_b1, count_b2)?
    item_click(ctx, "//$FOCUSED/Close")

    item_click(ctx, "//Test Window 1/Open Modal")
    count_a3 :: g.viewport_created_count
    count_b3 :: g.platform_windows_created_count
    im_check_eq(ctx, count_a1, count_a3)?
    im_check_eq(ctx, count_b1, count_b3)?
    item_click(ctx, "//$FOCUSED/Close")
    return .Ok
}

// [SECTION] viewport_translate

/**
 * Test translating cases when hosted by main viewport (or any viewport with ImGuiViewportFlags_CanHostOtherWindows)
 * (#7985)
 */
viewport_translate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED)?
    return run_test(t, viewport_test("viewport_translate", viewport_translate_gui, viewport_translate_test))
}

viewport_translate_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    main_viewport :: main_viewport_of(g)
    _ = imgui.begin(g, "Test Window 1", null, NO_SAVED)
    imgui.end(g)

    imgui.set_next_window_viewport(g, main_viewport.id)
    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

viewport_translate_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    main_viewport :: main_viewport_of(ctx.ui_context)
    // Restore is not guaranteed (if test is aborted/fails)
    main_viewport_backup_pos :: main_viewport.pos

    for step in 0..<4 {
        // Fully contained or overlapping edge
        fully_contained :: (step & 1) == 0
        // Automatic viewport or locked to main viewport
        locked_to_main_viewport :: (step & 2) != 0
        window_ref :: if locked_to_main_viewport { "//Test Window 2" } else { "//Test Window 1" }
        window :: get_window_by_ref(ctx, window_ref) or_return im_check(ctx, false)
        set_ref_window(ctx, window)
        window_resize(ctx, "", f32.[200, 200])
        inset : f32 = if fully_contained { 250.0 } else { 150.0 }
        pos1 :: f32.[main_viewport.pos.x + main_viewport.size.x - inset, main_viewport.pos.y + 20]
        window_move(ctx, "", pos1)
        if fully_contained || locked_to_main_viewport {
            im_check(ctx, window.viewport == main_viewport)?
        }
        else {
            im_check(ctx, window.viewport != main_viewport)?
        }
        im_check_eq(ctx, window.pos, pos1)?
        viewport_platform_set_window_pos(ctx, main_viewport, main_viewport.pos - f32.[30.0, 0.0])
        pos2 :: f32.[main_viewport.pos.x + main_viewport.size.x - inset, main_viewport.pos.y + 20]
        if fully_contained || locked_to_main_viewport {
            im_check(ctx, window.viewport == main_viewport)?
            im_check_eq(ctx, window.pos, pos2)?
        }
        else {
            im_check(ctx, window.viewport != main_viewport)?
            im_check_eq(ctx, window.pos, pos1)?
        }
        viewport_platform_set_window_pos(ctx, main_viewport, main_viewport_backup_pos)
    }
    return .Ok
}

// [SECTION] viewport_parent_id

/** viewport_parent_id's variables. */
DefaultParentIdVars :: struct {
    window_class : imgui.ImGuiWindowClass,
    set_window_class : bool,
}

/** Test value of ParentViewportID (include bug #4756) */
viewport_parent_id #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        viewport_test("viewport_parent_id", viewport_parent_id_gui, viewport_parent_id_test),
        DefaultParentIdVars.{}
    )
}

viewport_parent_id_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultParentIdVars](ctx)
    if vars.set_window_class {
        imgui.set_next_window_class(g, &vars.window_class)
    }
    imgui.set_next_window_size(g, f32.[50, 50])
    _ = imgui.begin(g, "Test Window with Class", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

viewport_parent_id_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultParentIdVars](ctx)
    set_ref(ctx, "Test Window with Class")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    // Reset class at it currently persist if not set
    vars.window_class = imgui.ImGuiWindowClass.{}
    vars.set_window_class = true
    yield(ctx)

    // Default value.
    window_move(ctx, "", main_viewport_of(g).pos + f32.[100, 100])
    im_check_eq(ctx, window.viewport_owned, false)?
    // Default value
    im_check_eq(ctx, window.window_class.parent_viewport_id, cast[imgui.ImGuiID](-1))?

    // Unset. Result depends on ConfigViewportsNoDefaultParent value.
    vars.window_class.viewport_flags_override_set = imgui.ImGuiViewportFlags_NoAutoMerge
    vars.set_window_class = true

    g.io.config_viewports_no_default_parent = true
    yield(ctx)
    viewport := window.viewport or_return im_check(ctx, false)
    im_check_eq(ctx, viewport.parent_viewport_id, cast[imgui.ImGuiID](0))?

    g.io.config_viewports_no_default_parent = false
    yield(ctx)
    imgui_viewport_default_id :: main_viewport_of(g).id
    viewport = window.viewport or_return im_check(ctx, false)
    im_check_eq(ctx, viewport.parent_viewport_id, imgui_viewport_default_id)?

    // Explicitly set parent viewport id. 0 may or may not be a special value. Currently it isn't.
    vars.window_class.parent_viewport_id = 0
    yield(ctx)
    viewport = window.viewport or_return im_check(ctx, false)
    im_check_eq(ctx, viewport.parent_viewport_id, cast[imgui.ImGuiID](0))?

    // This is definitely a non-special value.
    vars.window_class.parent_viewport_id = 0x12345678
    yield(ctx)
    viewport = window.viewport or_return im_check(ctx, false)
    im_check_eq(ctx, viewport.parent_viewport_id, cast[imgui.ImGuiID](0x12345678))?
    return .Ok
}

// [SECTION] viewport_platform_focus

/** Test Platform Focus leading to Dear ImGui focus (#6299) */
viewport_platform_focus #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED && DRIVER_CLICK_FOCUSES_PLATFORM_WINDOW)?
    return run_test(
        t,
        viewport_test("viewport_platform_focus", viewport_platform_focus_gui, viewport_platform_focus_test)
    )
}

viewport_platform_focus_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    main_viewport :: main_viewport_of(g)
    imgui.set_next_window_pos(g, main_viewport.pos + f32.[10, 10])
    // Assume fitting in host viewport
    imgui.set_next_window_size(g, f32.[200, 200])
    _ = imgui.begin(g, "Window A", null, NO_SAVED)
    _ = imgui.button(g, "Button A")
    _ = imgui.begin_child(g, "Child A", f32.[100, 100], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button Child A")
    imgui.end_child(g)
    imgui.end(g)

    imgui.set_next_window_pos(g, main_viewport.pos + f32.[main_viewport.size.x, 10])
    _ = imgui.begin(g, "Window B", null, NO_SAVED)
    _ = imgui.button(g, "Button B")
    _ = imgui.begin_child(g, "Child B", f32.[100, 100], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button Child B")
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

viewport_platform_focus_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window_a_found :: window_info(ctx, "//Window A").window
    window_b_found :: window_info(ctx, "//Window B").window
    window_child_a_found :: window_info(ctx, "//Window A/Child A").window
    window_child_b_found :: window_info(ctx, "//Window B/Child B").window
    im_check_silent(
        ctx,
        window_a_found != null && window_b_found != null && window_child_a_found != null && window_child_b_found != null
    )?
    window_a :: window_a_found or_return im_check(ctx, false)
    window_b :: window_b_found or_return im_check(ctx, false)
    window_child_a :: window_child_a_found or_return im_check(ctx, false)
    window_child_b :: window_child_b_found or_return im_check(ctx, false)
    yield(ctx)

    im_check(ctx, window_a.viewport != null)?
    im_check(ctx, window_a.viewport_id == main_viewport_of(g).id)?
    im_check(ctx, window_b.viewport != null)?
    im_check(ctx, window_b.viewport_id != main_viewport_of(g).id)?
    viewport_a :: window_a.viewport or_return im_check(ctx, false)
    viewport_b :: window_b.viewport or_return im_check(ctx, false)

    item_click(ctx, "//Window A/Button A")
    im_check(ctx, g.nav_window == window_a)?
    // No-op
    viewport_platform_set_window_focus(ctx, viewport_a)
    im_check(ctx, g.nav_window == window_a)?

    viewport_platform_set_window_focus(ctx, viewport_b)
    im_check(ctx, g.nav_window == window_b)?

    viewport_platform_set_window_focus(ctx, viewport_a)
    im_check(ctx, g.nav_window == window_a)?
    set_ref_window(ctx, window_child_a)
    item_click(ctx, "Button Child A")
    im_check(ctx, g.nav_window == window_child_a)?
    viewport_platform_set_window_focus(ctx, viewport_b)
    im_check(ctx, g.nav_window == window_b)?
    viewport_platform_set_window_focus(ctx, viewport_a)
    im_check(ctx, g.nav_window == window_child_a)?

    viewport_platform_set_window_focus(ctx, viewport_b)
    set_ref_window(ctx, window_child_b)
    item_click(ctx, "Button Child B")
    im_check(ctx, g.nav_window == window_child_b)?
    viewport_platform_set_window_focus(ctx, viewport_a)
    im_check(ctx, g.nav_window == window_child_a)?
    viewport_platform_set_window_focus(ctx, viewport_b)
    im_check(ctx, g.nav_window == window_child_b)?

    mouse_click_on_void_viewport(ctx, .Left, viewport_a)
    im_check(ctx, g.nav_window == null)?

    // Verify that TestEngine mouse actions are propagated to focus.
    im_check(ctx, (viewport_a.flags & imgui.ImGuiViewportFlags_IsFocused) != 0)?
    im_check(ctx, (viewport_b.flags & imgui.ImGuiViewportFlags_IsFocused) == 0)?
    im_check_gt(ctx, viewport_a.last_focused_stamp_count, viewport_b.last_focused_stamp_count)?

    // Verify that NULL focus is preserved after refocusing Viewport A which didn't have focus.
    set_ref(ctx, "")
    item_click(ctx, "//Window B/Button B")
    im_check(ctx, (viewport_b.flags & imgui.ImGuiViewportFlags_IsFocused) != 0)?
    im_check(ctx, g.nav_window == window_b)?
    viewport_platform_set_window_focus(ctx, viewport_a)
    im_check(ctx, g.nav_window == null)?
    return .Ok
}

// [SECTION] viewport_platform_focus_2

/** More tests Platform Focus leading to Dear ImGui focus (#6299) */
viewport_platform_focus_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED)?
    return run_test(
        t,
        viewport_test("viewport_platform_focus_2", viewport_platform_focus_2_gui, viewport_platform_focus_2_test)
    )
}

viewport_platform_focus_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window A", null, NO_SAVED)
    _ = imgui.button(g, "Button A")
    imgui.end(g)

    _ = imgui.begin(g, "Window B", null, NO_SAVED)
    _ = imgui.button(g, "Button B")
    imgui.end(g)
    return .Ok
}

viewport_platform_focus_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    main_viewport :: main_viewport_of(g)
    window_a :: window_info(ctx, "//Window A").window or_return im_check(ctx, false)
    window_b :: window_info(ctx, "//Window B").window or_return im_check(ctx, false)

    /*
     * Move all other windows which could be occluding to main viewport
     * FIXME-TESTS: Could add dedicated/shared helpers?
     */
    for window in g.windows_focus_order {
        if window != window_a && window != window_b && window.viewport != main_viewport && window.was_active {
            window_resize_id(ctx, window.id, f32.[100, 100])
            window_move_id(ctx, window.id, main_viewport.pos + f32.[10, 10])
            im_check(ctx, window.viewport == main_viewport)?
        }
    }

    window_resize(ctx, "//Window A", f32.[100, 100])
    window_move(ctx, "//Window A", main_viewport.pos + f32.[10, 10])
    im_check(ctx, window_a.viewport == main_viewport)?

    window_resize(ctx, "//Window B", f32.[100, 100])
    window_move(ctx, "//Window B", main_viewport.pos + f32.[30, 30])
    im_check(ctx, window_b.viewport == main_viewport)?

    window_move(ctx, "//Window B", main_viewport.pos + f32.[main_viewport.size.x, 0.0])
    im_check(ctx, window_b.viewport != main_viewport)?
    im_check(ctx, g.nav_window == window_b)?

    window_move(ctx, "//Window B", main_viewport.pos + f32.[30, 30])
    im_check(ctx, window_b.viewport == main_viewport)?
    im_check(ctx, g.nav_window == window_b)?
    return .Ok
}

// [SECTION] viewport_platform_focus_3

/*
 * More tests Platform Focus leading to Dear ImGui focus (#6462)
 * Test closing a popup in viewport and opening another one also in viewport, temporary focus of parent viewport
 * should not interfere.
 */
viewport_platform_focus_3 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(
        t,
        VIEWPORT_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_TEXT_PORTED && DRIVER_MOUSE_FRAMES_AS_ENGINE
    )?
    return run_test(
        t,
        viewport_test("viewport_platform_focus_3", viewport_platform_focus_3_gui, viewport_platform_focus_3_test)
    )
}

viewport_platform_focus_3_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // will make small
    if imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize) {
        if imgui.begin_popup(g, "second") {
            imgui.text(g, "success message!")
            imgui.end_popup(g)
        }

        open_second_popup := false
        if imgui.begin_popup(g, "first") {
            if imgui.button(g, "open second popup") {
                open_second_popup = true
            }
            imgui.end_popup(g)
        }
        if open_second_popup {
            _ = imgui.open_popup(g, "second")
        }

        if imgui.button(g, "open first popup") {
            _ = imgui.open_popup(g, "first")
        }
    }
    imgui.end(g)
    return .Ok
}

viewport_platform_focus_3_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    main_viewport :: main_viewport_of(ctx.ui_context)
    window_found :: window_info(ctx, "//Test Window").window
    im_check(ctx, window_found != null)?
    window :: window_found or_return im_check(ctx, false)
    window_move_id(ctx, window.id, main_viewport.pos + f32.[main_viewport.size.x - window.size.x - 2.0, 10.0])
    im_check(ctx, window.viewport == main_viewport)?

    item_click(ctx, "//Test Window/open first popup")
    popup_1_found :: window_info(ctx, "//$FOCUSED").window
    im_check(ctx, popup_1_found != null)?
    popup_1 :: popup_1_found or_return im_check(ctx, false)
    im_check(ctx, (popup_1.flags & imgui.ImGuiWindowFlags_Popup) != 0)?
    im_check(ctx, popup_1.viewport != main_viewport)?

    /*
     * Important: as per https://github.com/ocornut/imgui/issues/6462, prior to our fix this depends on backend
     * handling the ImGuiViewportFlags_NoFocusOnClick flag or not. Behavior may be different depending on backend (e.g.
     * mock viewport support vs interactive win32/glfw backend).
     */
    item_click(ctx, "//$FOCUSED/open second popup")
    popup_2_found :: window_info(ctx, "//$FOCUSED").window
    im_check(ctx, popup_2_found != null)?
    popup_2 :: popup_2_found or_return im_check(ctx, false)
    im_check(ctx, (popup_2.flags & imgui.ImGuiWindowFlags_Popup) != 0)?
    im_check(ctx, popup_2 != popup_1)?
    im_check(ctx, popup_2.viewport != main_viewport)?
    return .Ok
}

// [SECTION] viewport_platform_focus_4

/*
 * More tests Platform Focus leading to Dear ImGui focus (#6462)
 * Test a docking-related edge case that used to crash.
 * - Dock node created by NewFrame are not in same hierarchy as implicit DebugWindow (no ParentInBeginStack link)
 * - Made FindBlockingModal() crash it won't find any match exploring ParentInBeginStack chain.
 */
viewport_platform_focus_4 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED && DRIVER_DOCKING_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        viewport_test("viewport_platform_focus_4", viewport_platform_focus_4_gui, viewport_platform_focus_4_test)
    )
}

viewport_platform_focus_4_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin(g, "Test Window 1", null, NO_SAVED) {
        if imgui.button(g, "Open modal") {
            _ = imgui.open_popup(g, "Modal")
        }

        if imgui.begin_popup_modal(g, "Modal") {
            if imgui.button(g, "Close") {
                imgui.close_current_popup(g)
            }
            imgui.end_popup(g)
        }
    }
    imgui.end(g)
    _ = imgui.begin(g, "Sibling", null, NO_SAVED)
    imgui.end(g)

    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

viewport_platform_focus_4_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    main_viewport :: main_viewport_of(ctx.ui_context)

    // Dock and move to ensure the dock node has its own viewport
    dock_clear(ctx, "Test Window 1", "Sibling", "Test Window 2")
    window_1_found :: window_info(ctx, "//Test Window 1").window
    im_check(ctx, window_1_found != null)?
    window_1 :: window_1_found or_return im_check(ctx, false)
    window_move_id(ctx, window_1.id, main_viewport.pos + f32.[main_viewport.size.x, 0.0])
    im_check(ctx, window_1.viewport != main_viewport)?
    dock_into(ctx, "Sibling", "Test Window 1")

    window_2_found :: window_info(ctx, "//Test Window 2").window
    im_check(ctx, window_2_found != null)?
    window_2 :: window_2_found or_return im_check(ctx, false)
    window_move_id(ctx, window_2.id, window_rect_bl(window_1) + f32.[0.0, 10.0])
    im_check(ctx, window_2.viewport != main_viewport)?
    im_check(ctx, window_2.viewport != window_1.viewport)?

    // ctx->WindowFocus("//Test Window 1");
    item_click(ctx, "//Test Window 1/Open modal")

    window_modal_found :: window_info(ctx, "//$FOCUSED").window
    im_check(ctx, window_modal_found != null)?
    window_modal :: window_modal_found or_return im_check(ctx, false)
    window_move_id(ctx, window_modal.id, window_rect_bl(window_2) + f32.[0.0, 10.0])

    // Used to crash in FindBlockingModal()
    viewport_2 :: window_2.viewport or_return im_check(ctx, false)
    viewport_platform_set_window_focus(ctx, viewport_2)
    return .Ok
}

/** A window's rect's bottom left corner, in screen coordinates. */
window_rect_bl :: fn(window : ptr[imgui.ImGuiWindow]) -> imgui.ImVec2 {
    rect :: imgui.window_rect(window)
    return imgui.rect_get_bl(&rect)
}

// [SECTION] viewport_platform_close

/** GenericGuiFuncTwoWindows: "Window 1" and "Window 2", each closable, shown as the generic variables say. */
generic_gui_func_two_windows :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if is_first_gui_frame(ctx) {
        vars.show_window_1 = true
        vars.show_window_2 = true
    }
    if is_gui_func_only(ctx) {
        _ = imgui.begin(g, "Gui Func Configuration")
        _ = imgui.checkbox(g, "ShowWindow1", &vars.show_window_1)
        _ = imgui.checkbox(g, "ShowWindow2", &vars.show_window_2)
        imgui.end(g)
    }

    if vars.show_window_1 {
        _ = imgui.begin(g, "Window 1", &vars.show_window_1, NO_SAVED)
        _ = imgui.color_button(
            g,
            "dummy",
            f32.[1.0, 0.5, 0.5, 1.0],
            imgui.ImGuiColorEditFlags_NoTooltip,
            f32.[250, 250]
        )
        imgui.end(g)
    }
    if vars.show_window_2 {
        _ = imgui.begin(g, "Window 2", &vars.show_window_2, NO_SAVED)
        _ = imgui.color_button(
            g,
            "dummy",
            f32.[1.0, 0.5, 0.5, 1.0],
            imgui.ImGuiColorEditFlags_NoTooltip,
            f32.[250, 250]
        )
        imgui.end(g)
    }
    return .Ok
}

/** What a test of generic_gui_func_two_windows needs: its color buttons, and docking. */
TWO_WINDOWS_TESTS_PORTED :: VIEWPORT_TESTS_PORTED && DRIVER_DOCKING_PORTED && imgui.WIDGETS_COLOR_PORTED

/** Test Platform Close behaviors */
viewport_platform_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TWO_WINDOWS_TESTS_PORTED)?
    return run_test(
        t,
        viewport_test("viewport_platform_close", generic_gui_func_two_windows, viewport_platform_close_test)
    )
}

viewport_platform_close_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * ImGuiContext& g = *ctx->UiContext;
     * g.IO.ConfigViewportsNoDecoration = false; // Not even necessary since Closure can happens without decorations.
     * ctx->Yield(3);
     */

    vars :: &ctx.generic_vars
    main_viewport :: main_viewport_of(ctx.ui_context)

    dock_clear(ctx, "Window 1", "Window 2")
    window_move(ctx, "Window 1", main_viewport.pos + f32.[main_viewport.size.x, 0.0])
    dock_into(ctx, "Window 2", "Window 1")
    im_check_eq(ctx, vars.show_window_1, true)?
    im_check_eq(ctx, vars.show_window_2, true)?

    window_1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
    window_focus(ctx, "Window 1")
    viewport_1 :: window_1.viewport or_return im_check(ctx, false)
    viewport_platform_close_window(ctx, viewport_1)
    // ctx->Yield(2);

    im_check_eq(ctx, vars.show_window_1, false)?
    im_check_eq(ctx, vars.show_window_2, false)?
    return .Ok
}

// [SECTION] viewport_platform_close_2

/** viewport_platform_close_2's variables. */
PlatformCloseVars :: struct {
    parent_is_open : bool = true,
    childs_is_open : bool[3] = bool.[true, true, true],
}

/** Test Platform Close behavior on nested windows/dockspaces (#8887) */
viewport_platform_close_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, VIEWPORT_TESTS_PORTED && DRIVER_DOCKING_PORTED && DRIVER_MOUSE_IN_PLATFORM_WINDOWS)?
    return run_test_with_vars(
        t,
        viewport_test("viewport_platform_close_2", viewport_platform_close_2_gui, viewport_platform_close_2_test),
        PlatformCloseVars.{}
    )
}

viewport_platform_close_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[PlatformCloseVars](ctx)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Reopen Parent") {
        vars.parent_is_open = true
    }
    if imgui.button(g, "Reopen All") {
        vars.parent_is_open = true
        vars.childs_is_open[0] = true
        vars.childs_is_open[1] = true
        vars.childs_is_open[2] = true
    }
    imgui.end(g)

    imgui.set_next_window_size(g, f32.[800.0, 1000.0], .FirstUseEver)
    if vars.parent_is_open {
        _ = imgui.begin(g, "Parent Window", &vars.parent_is_open, NO_SAVED)
        dockspace_id :: imgui.get_id(g, "dockspace")
        _ = imgui.dock_space(g, dockspace_id, f32.[500, 500])
        for i in 0..<vars.childs_is_open.count {
            if vars.childs_is_open[i] {
                imgui.set_next_window_dock_id(g, dockspace_id, .Always)
                storage : u8[32]
                _ = imgui.begin(g, format_into(storage, "Docked Window %", i), &vars.childs_is_open[i], NO_SAVED)
                imgui.end(g)
            }
        }
        imgui.end(g)
    }
    return .Ok
}

viewport_platform_close_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[PlatformCloseVars](ctx)
    main_viewport :: main_viewport_of(ctx.ui_context)
    item_click(ctx, "//Test Window//Reopen All")
    im_check(ctx, vars.parent_is_open && vars.childs_is_open[0] && vars.childs_is_open[1] && vars.childs_is_open[2])?

    /*
     * Ensure in a standalone viewport
     * FIXME: A helper would be nice for this.
     */
    dock_clear(ctx, "Parent Window")
    window_move(ctx, "Parent Window", main_viewport.pos + f32.[main_viewport.size.x, 0.0])
    window :: get_window_by_ref(ctx, "Parent Window") or_return im_check(ctx, false)
    im_check(ctx, window.viewport != main_viewport)?

    // Close using Platform decoration
    viewport :: window.viewport or_return im_check(ctx, false)
    viewport_platform_close_window(ctx, viewport)
    im_check_eq(ctx, vars.parent_is_open, false)?
    im_check_eq(ctx, vars.childs_is_open[0], true)?
    im_check_eq(ctx, vars.childs_is_open[1], true)?
    im_check_eq(ctx, vars.childs_is_open[2], true)?

    item_click(ctx, "//Test Window//Reopen All")
    window_close(ctx, "Parent Window")
    im_check_eq(ctx, vars.parent_is_open, false)?
    im_check_eq(ctx, vars.childs_is_open[0], true)?
    im_check_eq(ctx, vars.childs_is_open[1], true)?
    im_check_eq(ctx, vars.childs_is_open[2], true)?
    return .Ok
}

// [SECTION] viewport_owner_change_1

/*
 * Test transfer/reuse of viewport when changing owner window, generally due to docking changes, e.g. "Window 1" add
 * itself to a docking TabBar. With some backends + without OS decoration, viewport destroy/recreate can be so seamless
 * they are not always noticeable. Usually once OS decoration are visible it gets obvious when that happens.
 * Case 1:
 * - Config: [X] NoAutoMerge
 * - Floating Window 1 in own viewport.
 * - Toggle AlwaysTabBar -> ensure no viewport recreation or flickering.
 */
viewport_owner_change_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TWO_WINDOWS_TESTS_PORTED)?
    return run_test(
        t,
        viewport_test("viewport_owner_change_1", generic_gui_func_two_windows, viewport_owner_change_1_test)
    )
}

/** A window's RootWindowDockTree's ViewportOwned. */
dock_tree_viewport_owned :: fn(window : ptr[imgui.ImGuiWindow]) -> bool {
    match window.root_window_dock_tree {
        case Some(root) => return root.viewport_owned
        case None => return false
    }
}

viewport_owner_change_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    main_viewport :: main_viewport_of(g)
    vars.show_window_2 = false
    dock_clear(ctx, "Window 1")
    g.io.config_viewports_no_auto_merge = false
    g.io.config_docking_always_tab_bar = false
    yield(ctx, 2)

    for variant in 0..<2 {
        g.io.config_viewports_no_auto_merge = (variant == 1)
        log_info(ctx, "VARIANT %", variant)
        log_info(ctx, "- io.ConfigViewportsNoAutoMerge = %", g.io.config_viewports_no_auto_merge)
        log_info(ctx, "- io.ConfigDockingAlwaysTabBar = %", g.io.config_docking_always_tab_bar)

        window_1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
        dock_clear(ctx, "Window 1")
        window_move(ctx, "Window 1", main_viewport.pos + f32.[main_viewport.size.x, 0.0])
        im_check(ctx, dock_tree_viewport_owned(window_1))?

        {
            prev_viewport_created_count :: g.viewport_created_count
            g.io.config_docking_always_tab_bar = true
            yield(ctx, 3)
            im_check_eq(ctx, prev_viewport_created_count, g.viewport_created_count)?
        }
        {
            prev_viewport_created_count :: g.viewport_created_count
            g.io.config_docking_always_tab_bar = false
            yield(ctx, 3)
            im_check_eq(ctx, prev_viewport_created_count, g.viewport_created_count)?
        }
    }
    return .Ok
}

// [SECTION] viewport_owner_change_2

/*
 * Test transfer/reuse of viewport when changing owner window, generally due to docking changes, e.g. "Window 1" add
 * itself to a docking TabBar
 * Case 2:
 * - Window 1 and Window 2 docked together, floating in their own viewport.
 * - Toggling visibility of Window 2.
 */
viewport_owner_change_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TWO_WINDOWS_TESTS_PORTED && DRIVER_MOUSE_IN_PLATFORM_WINDOWS)?
    return run_test(
        t,
        viewport_test("viewport_owner_change_2", generic_gui_func_two_windows, viewport_owner_change_2_test)
    )
}

viewport_owner_change_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    main_viewport :: main_viewport_of(g)
    g.io.config_viewports_no_auto_merge = false
    g.io.config_docking_always_tab_bar = false
    yield(ctx, 2)
    dock_clear(ctx, "Window 1", "Window 2")

    for variant in 0..<8 {
        g.io.config_docking_always_tab_bar = (variant & 1) != 0
        g.io.config_viewports_no_auto_merge = (variant & 2) != 0
        close_window_1 :: (variant & 4) != 0
        log_info(ctx, "VARIANT %", variant)
        log_info(ctx, "- io.ConfigDockingAlwaysTabBar = %", g.io.config_docking_always_tab_bar)
        log_info(ctx, "- io.ConfigViewportsNoAutoMerge = %", g.io.config_viewports_no_auto_merge)
        log_info(ctx, "- close %", if close_window_1 { "'Window 1'" } else { "'Window 2'" })

        window_1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
        // ImGuiWindow* window_2 = ctx->GetWindowByRef("Window 1");
        window_move(ctx, "Window 1", main_viewport.pos + f32.[main_viewport.size.x, 0.0])

        window_resize(ctx, "Window 1", f32.[255, 255])
        window_resize(ctx, "Window 2", f32.[255, 255])

        dock_into(ctx, "Window 2", "Window 1")
        im_check(ctx, dock_tree_viewport_owned(window_1))?

        // Variant flag 4: try both order

        /*
         * FIXME-TESTS: Ideally we'd compare g.ViewportsCreatedCount and not g.PlatformWindowsCreatedCount
         * But we still have some spots where a viewports gets created then removed.
         */

        // Close window
        {
            prev_count :: g.platform_windows_created_count
            if (variant & 4) == 0 {
                window_close(ctx, "Window 2")
            }
            else {
                window_close(ctx, "Window 1")
            }
            yield(ctx, 3)
            im_check_eq(ctx, prev_count, g.platform_windows_created_count)?
        }

        // Reappear
        {
            prev_count :: g.platform_windows_created_count
            if (variant & 4) == 0 {
                vars.show_window_2 = true
            }
            else {
                vars.show_window_1 = true
            }
            yield(ctx, 3)
            im_check_eq(ctx, prev_count, g.platform_windows_created_count)?
        }

        // Dock
        {
            prev_count :: g.platform_windows_created_count
            if (variant & 4) == 0 {
                dock_into(ctx, "Window 2", "Window 1", .Down)
            }
            else {
                dock_into(ctx, "Window 1", "Window 2", .Down)
            }
            yield(ctx, 3)
            im_check_eq(ctx, prev_count + 1, g.platform_windows_created_count)?
        }
    }
    return .Ok
}

// [SECTION] viewport_owner_change_3

/** Repro for #9631 */
viewport_owner_change_3 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, TWO_WINDOWS_TESTS_PORTED)?
    return run_test(
        t,
        viewport_test("viewport_owner_change_3", generic_gui_func_two_windows, viewport_owner_change_3_test)
    )
}

viewport_owner_change_3_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    vars.show_window_1 = true
    vars.show_window_2 = true
    dock_clear(ctx, "Window 1", "Window 2")
    window_resize(ctx, "Window 1", f32.[800, 400])
    window_resize(ctx, "Window 2", f32.[800, 400])
    dock_into(ctx, "Window 2", "Window 1", .Right)
    window_1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
    window_2 :: get_window_by_ref(ctx, "Window 2") or_return im_check(ctx, false)
    im_check(ctx, window_1.dock_node != null)?
    main_viewport :: main_viewport_of(ctx.ui_context)
    /*
     * FIXME-TESTS: Unclear way to move a root split dock node. (Upstream's "#if 0" branch, WindowMove() of the dock
     * node's host window, is left out.)
     */
    mouse_set_viewport(ctx, window_1)
    mouse_move_to_pos(ctx, window_rect_tr(window_1) + f32.[-30, 30])
    mouse_down(ctx)
    mouse_move_to_pos(ctx, main_viewport.pos + f32.[main_viewport.size.x - 50, 50.0])
    mouse_up(ctx)
    im_check(ctx, window_1.viewport != main_viewport)?
    im_check(ctx, window_2.viewport != main_viewport)?
    main_rect :: imgui.viewport_p_get_main_rect(main_viewport)
    im_check(ctx, imgui.rect_contains_rect(&main_rect, imgui.window_rect(window_1)) == true)?
    im_check(ctx, imgui.rect_contains_rect(&main_rect, imgui.window_rect(window_2)) == false)?
    yield(ctx, 2)
    // somehow vars.ShowWindow1 doesn't repro the same way (viewport focus related?)
    window_close(ctx, "Window 1")
    yield(ctx, 2)
    // "
    window_close(ctx, "Window 2")
    yield(ctx, 2)
    vars.show_window_1 = true
    yield(ctx, 2)
    // Inherit full size
    im_check(ctx, window_1.viewport != main_viewport)?
    return .Ok
}
