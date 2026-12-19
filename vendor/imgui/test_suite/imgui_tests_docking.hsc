package imgui_test_suite

import testing from "std:testing"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_docking.cpp: Copyright (c) 2018-2026 Omar Cornut,
 * MIT license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of, and what's under IMGUI_BROKEN_TESTS is left out
 * (docking_basic_initial_node_size, whole, and some checks, each said where). Upstream registers these with
 * IMGUI_HAS_DOCK, which the port has, and its suite app enables ImGuiConfigFlags_DockingEnable for every test, as the
 * driver's contexts do.
 *
 * Test comment conventions:
 *   AAA, BBB               two windows docked in same node (same tab bar)
 *   AAA | BBB              two windows in a split dock node (vertical or horizontal).
 *   AAA + BBB              two separate floating windows.
 * [ AAA | BBB ]            two windows in a split dock node in a dockspace
 *   AAA, BBB | CCC + DDD   four windows, AAA and BBB are docked together the left side, CCC window on the right side of
 *                          the split. DDD is independent floating window.
 *
 * Ideas/Specs for future tests, from upstream:
 * TODO: Tests: Docking: clicking on a tab sets NavWindow to the tab window
 * TODO: Tests: Docking: clicking on a node title bar (outside of tab) sets NavWindow to the selected tab window
 * TODO: Tests: Docking: dragging collapse menu sets NavWindow to selected tab window + allow to move
 */

// [SECTION] Helpers

/**
 * What every docking test needs: the window tests' sections (imgui_tests_core.hsc), the IO queue the driver acts
 * through, docking itself, the drag and drop a dragged window docks through, the tab bars and tab items of a dock node,
 * and the text and buttons the windows show.
 */
DOCKING_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && DRIVER_INPUT_PORTED
    && DRIVER_DOCKING_PORTED
    && imgui.IMGUI_DRAG_AND_DROP_PORTED
    && imgui.WIDGETS_TAB_BAR_PORTED
    && imgui.WIDGETS_TAB_ITEM_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && imgui.WIDGETS_TEXT_PORTED

/** What a test that opens a dock node's window menu, or another popup, needs too. */
DOCKING_POPUP_TESTS_PORTED :: DOCKING_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && imgui.WIDGETS_MENU_PORTED

/** DockingTestsGenericVars: what docking_tests_generic_gui_func shows, and how. */
DockingTestsGenericVars :: struct {
    step           : i32,
    dock_space_id  : imgui.ImGuiID,
    nodes_id       : imgui.ImGuiID[10],
    show_dockspace : bool = true,
    show_window    : bool[10],
    /** One per 5 windows */
    show_window_groups : bool[2] = bool.[true, true],
    appearing_count : i32[10],
}

/** DockingTestsGenericVars::SetShowWindows(): show or hide the first count windows. */
docking_tests_generic_vars_set_show_windows :: fn(vars : ptr[mut DockingTestsGenericVars], count : usize, show : bool) {
    assert(count < vars.show_window.count, "SetShowWindows: at most 9 windows")
    for i in 0..<count {
        // Bounds: the assert above isn't kept across the loop
        if i < vars.show_window.count {
            vars.show_window[i] = show
        }
    }
}

/** The generic variables, the first count windows shown: what upstream's SetVarsDataType initializers set. */
docking_tests_vars_showing :: fn(count : usize) -> DockingTestsGenericVars {
    vars := DockingTestsGenericVars.{}
    docking_tests_generic_vars_set_show_windows(&vars, count, true)
    return vars
}

/** The windows' names, "AAA" to "ZZZ". */
DOCKING_TESTS_WINDOW_NAMES :: string.[
    "AAA", "BBB", "CCC", "DDD", "EEE", "FFF", "GGG", "HHH", "III", "JJJ", "KKK", "LLL", "MMM",
    "NNN", "OOO", "PPP", "QQQ", "RRR", "SSS", "TTT", "UUU", "VVV", "WWW", "XXX", "YYY", "ZZZ"
]

/** Return "AAA", "BBB", "CCC", ..., "ZZZ" */
docking_tests_get_window_name :: fn(n : usize) -> string {
    assert(n < DOCKING_TESTS_WINDOW_NAMES.count, "DockingTestsGetWindowName: 26 names")
    return DOCKING_TESTS_WINDOW_NAMES[min(n, DOCKING_TESTS_WINDOW_NAMES.count - 1)]
}

/** DockingTestsGenericGuiFunc: "Test Window" with a dockspace, and the windows "AAA" to "JJJ" the variables show. */
docking_tests_generic_gui_func :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingTestsGenericVars](ctx)
    imgui.set_next_window_size(g, f32.[200, 200], .Appearing)

    if is_first_gui_frame(ctx) {
        // Fix SetNextWindowSize() on next test run. // FIXME-TESTS
        dock_clear(ctx, "AAA", "BBB", "CCC")
    }

    if is_gui_func_only(ctx) {
        _ = imgui.begin(g, "Test Config")
        _ = imgui.checkbox(g, "Show Dockspace", &vars.show_dockspace)
        for n in 0..<vars.show_window.count {
            if (n % 5) == 0 {
                // Toggling group UI to toggle visibility of multiple windows simultaneously
                group_n :: min(n / 5, vars.show_window_groups.count - 1)
                storage : u8[16]
                _ = imgui.checkbox(g, format_into(storage, "Group %", group_n), &vars.show_window_groups[group_n])
            }
            imgui.set_cursor_pos_x(g, imgui.get_cursor_pos_x(g) + 20)
            _ = imgui.checkbox(g, docking_tests_get_window_name(n), &vars.show_window[n])
        }
        imgui.end(g)
    }

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if vars.show_dockspace {
        vars.dock_space_id = imgui.get_id(g, "dockspace")
        _ = imgui.dock_space(g, vars.dock_space_id)
    }
    imgui.end(g)

    for n in 0..<vars.show_window.count {
        group_n :: min(n / 5, vars.show_window_groups.count - 1)
        if vars.show_window[n] && vars.show_window_groups[group_n] {
            imgui.set_next_window_size(g, f32.[300.0, 200.0], .Appearing)

            window_name :: docking_tests_get_window_name(n)
            _ = imgui.begin(g, window_name, null, NO_SAVED)
            if imgui.is_window_appearing(g) {
                vars.appearing_count[n] += 1
            }

            imgui.text(g, "This is '%'", window_name)
            imgui.text(g, "ID = %{08X}, DockID = %{08X}", imgui.get_current_window(g).id, imgui.get_window_dock_id(g))
            imgui.text(g, "AppearingCount = %", vars.appearing_count[n])
            _ = imgui.button(g, "Button 1")
            _ = imgui.button(g, "Button 2")
            imgui.end(g)
        }
    }
    return .Ok
}

/** A test's GUI function that's docking_tests_generic_gui_func. */
docking_tests_generic_test :: fn(name : string, test_func : ImGuiTestFunc) -> ImGuiTest {
    return ImGuiTest.{
        category = "docking",
        name = name,
        gui_func = docking_tests_generic_gui_func,
        test_func = test_func,
    }
}

/** The window a reference names; a failure is recorded if there's none. */
docking_window :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiWindow]? {
    return require_window(ctx, ref)
}

/** A window's rect's top right corner, in screen coordinates. */
window_rect_tr :: fn(window : ptr[imgui.ImGuiWindow]) -> imgui.ImVec2 {
    rect :: imgui.window_rect(window)
    return imgui.rect_get_tr(&rect)
}

/** A window's rect's center, in screen coordinates. */
window_rect_center :: fn(window : ptr[imgui.ImGuiWindow]) -> imgui.ImVec2 {
    rect :: imgui.window_rect(window)
    return imgui.rect_get_center(&rect)
}

/** GetMainViewport(), as the read-only pointer DockSpaceOverViewport takes. */
main_viewport_const :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[imgui.ImGuiViewport]? {
    match imgui.get_main_viewport(g) {
        case Some(viewport) => return viewport
        case None => return null
    }
}

/** A tab bar's n-th tab (tab_bar->Tabs[n]), null past its tabs. */
tab_bar_tab_at :: fn(tab_bar : ptr[mut imgui.ImGuiTabBar], n : usize) -> ptr[mut imgui.ImGuiTabItem]? {
    if n < tab_bar.tabs.count {
        return &tab_bar.tabs[n]
    }
    return null
}

/** A tab bar's n-th tab's ID, 0 past its tabs. */
tab_bar_tab_id_at :: fn(tab_bar : ptr[imgui.ImGuiTabBar], n : usize) -> imgui.ImGuiID {
    if n < tab_bar.tabs.count {
        return tab_bar.tabs[n].id
    }
    return 0
}

/** g.WindowsFocusOrder.back(): the front-most window in focus order, null when there's none. */
focus_order_last :: fn(g : ptr[imgui.ImGuiContext]) -> ptr[mut imgui.ImGuiWindow]? {
    count :: g.windows_focus_order.count
    if count == 0 {
        return null
    }
    return g.windows_focus_order[count - 1]
}

/** GetMainViewport()->Size. */
main_viewport_size :: fn(g : ptr[mut imgui.ImGuiContext]) -> imgui.ImVec2 {
    match imgui.get_main_viewport(g) {
        case Some(viewport) => return viewport.size
        case None => return g.io.display_size
    }
}

/** The ID of a dock node, 0 for none. */
dock_node_id_of :: fn(node : ptr[mut imgui.ImGuiDockNode]?) -> imgui.ImGuiID {
    match node {
        case Some(it) => return it.id
        case None => return 0
    }
}

/** A dock node's tab bar, null for no node. */
dock_node_tab_bar_of :: fn(node : ptr[mut imgui.ImGuiDockNode]?) -> ptr[mut imgui.ImGuiTabBar]? {
    match node {
        case Some(it) => return it.tab_bar
        case None => return null
    }
}

/** A dock node's parent node, null for no node. */
dock_node_parent_of :: fn(node : ptr[mut imgui.ImGuiDockNode]?) -> ptr[mut imgui.ImGuiDockNode]? {
    match node {
        case Some(it) => return it.parent_node
        case None => return null
    }
}

/** A dock node's host window, null for no node. */
dock_node_host_of :: fn(node : ptr[mut imgui.ImGuiDockNode]?) -> ptr[mut imgui.ImGuiWindow]? {
    match node {
        case Some(it) => return it.host_window
        case None => return null
    }
}

/** A dock node's child node (0 or 1), null for no node. */
dock_node_child_of :: fn(node : ptr[mut imgui.ImGuiDockNode]?, n : usize) -> ptr[mut imgui.ImGuiDockNode]? {
    match node {
        case Some(it) => return it.child_nodes[min(n, 1)]
        case None => return null
    }
}

/** The dock node's own focused flag, false for no node. */
dock_node_is_focused :: fn(node : ptr[mut imgui.ImGuiDockNode]?) -> bool {
    match node {
        case Some(it) => return it.is_focused
        case None => return false
    }
}

/** A window's dock node's IsFocused, false when it isn't docked. */
window_dock_node_is_focused :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    window :: get_window_by_ref(ctx, ref) or_return false
    return dock_node_is_focused(window.dock_node)
}

// [SECTION] docking_move_does_not_dock

/*
 * FIXME-TESTS
 * - Dock window A+B into Dockspace
 * - Drag/extract dock node (will create new node)
 * - Check that new dock pos/size are right
 */

/** Test that moving windows doesn't accidentally dock them */
docking_move_does_not_dock #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_move_does_not_dock",
            gui_func = docking_move_does_not_dock_gui,
            test_func = docking_move_does_not_dock_test,
        }
    )
}

docking_move_does_not_dock_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED)
    imgui.end(g)
    _ = imgui.begin(g, "Window 2", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

docking_move_does_not_dock_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    viewport_pos :: main_viewport_pos(g)
    window_resize(ctx, "Window 1", f32.[200, 200])
    window_resize(ctx, "Window 2", f32.[200, 200])
    window_move(ctx, "Window 1", viewport_pos + f32.[300, 300])
    window_move(ctx, "Window 2", viewport_pos + f32.[300, 300])
    window_move(ctx, "Window 1", viewport_pos + f32.[100, 100])
    window_move(ctx, "Window 2", viewport_pos + f32.[100, 100])
    window_1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
    window_2 :: get_window_by_ref(ctx, "Window 2") or_return im_check(ctx, false)
    im_check(ctx, window_is_undocked_or_standalone(window_1))?
    im_check(ctx, window_is_undocked_or_standalone(window_2))?
    return .Ok
}

// [SECTION] docking_basic_1

/** Test merging windows by dragging them. */
docking_basic_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && DRIVER_RESIZES_DOCKED_WINDOWS)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_basic_1", docking_basic_1_test),
        docking_tests_vars_showing(2)
    )
}

docking_basic_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    io :: &g.io
    for test_case_n in 0..<2 {
        /*
         * FIXME-TESTS: Tests doesn't work if already docked
         * FIXME-TESTS: DockSetMulti takes window_name not ref
         */
        io.config_docking_always_tab_bar = (test_case_n == 1)
        log_info(ctx, "TEST CASE %: with ConfigDockingAlwaysTabBar = %", test_case_n, io.config_docking_always_tab_bar)

        window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
        window_bbb :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)
        viewport_pos :: main_viewport_pos(g)

        // Init state
        dock_clear(ctx, "AAA", "BBB")
        if ctx.ui_context.io.config_docking_always_tab_bar {
            im_check(
                ctx,
                window_aaa.dock_id != 0 && window_bbb.dock_id != 0 && window_aaa.dock_id != window_bbb.dock_id
            )?
        }
        else {
            im_check(ctx, window_aaa.dock_id == 0 && window_bbb.dock_id == 0)?
        }
        window_resize(ctx, "//AAA", f32.[200, 200])
        window_move(ctx, "//AAA", viewport_pos + f32.[100, 100])
        window_resize(ctx, "//BBB", f32.[200, 200])
        window_move(ctx, "//BBB", viewport_pos + f32.[200, 200])

        // Dock Once
        dock_into(ctx, "AAA", "BBB")
        im_check(ctx, window_aaa.dock_node != null)?
        im_check(ctx, window_aaa.dock_node == window_bbb.dock_node)?
        node_aaa :: window_aaa.dock_node or_return im_check(ctx, false)
        im_check_eq(ctx, node_aaa.pos, viewport_pos + f32.[200, 200])?
        im_check_eq(ctx, window_aaa.pos, viewport_pos + f32.[200, 200])?
        im_check_eq(ctx, window_bbb.pos, viewport_pos + f32.[200, 200])?
        dock_id :: window_bbb.dock_id
        sleep(ctx, 0.5)

        {
            // Undock AAA, BBB should still refer/dock to node.
            dock_clear(ctx, "AAA")
            im_check(ctx, window_is_undocked_or_standalone(window_aaa))?
            im_check(ctx, window_bbb.dock_id == dock_id)?

            // Intentionally move both floating windows away
            window_move(ctx, "//AAA", viewport_pos + f32.[100, 100])
            window_resize(ctx, "//AAA", f32.[100, 100])
            window_move(ctx, "//BBB", viewport_pos + f32.[300, 300])
            // Should already the case
            window_resize(ctx, "//BBB", f32.[200, 200])

            // Dock again (BBB still refers to dock id, making this different from the first docking)
            dock_into(ctx, "//AAA", "//BBB", .None)
            im_check_eq(ctx, window_aaa.dock_id, dock_id)?
            im_check_eq(ctx, window_bbb.dock_id, dock_id)?
            im_check_eq(ctx, window_aaa.pos, viewport_pos + f32.[300, 300])?
            im_check_eq(ctx, window_bbb.pos, viewport_pos + f32.[300, 300])?
            im_check_eq(ctx, window_aaa.size, f32.[200, 200])?
            im_check_eq(ctx, window_bbb.size, f32.[200, 200])?
            node :: window_aaa.dock_node or_return im_check(ctx, false)
            im_check_eq(ctx, node.pos, viewport_pos + f32.[300, 300])?
            im_check_eq(ctx, node.size, f32.[200, 200])?
        }

        {
            // Undock AAA, BBB should still refer/dock to node.
            dock_clear(ctx, "AAA")
            im_check(ctx, window_is_undocked_or_standalone(window_aaa))?
            im_check_eq(ctx, window_bbb.dock_id, dock_id)?

            // Intentionally move both floating windows away
            window_move(ctx, "//AAA", viewport_pos + f32.[100, 100])
            window_move(ctx, "//BBB", viewport_pos + f32.[200, 200])

            // Dock on the side (BBBB still refers to dock id, making this different from the first docking)
            dock_into(ctx, "//AAA", "//BBB", .Left)
            im_check(ctx, window_aaa.dock_node != null)?
            im_check_eq(ctx, dock_node_id_of(dock_node_parent_of(window_aaa.dock_node)), dock_id)?
            im_check_eq(ctx, dock_node_id_of(dock_node_parent_of(window_bbb.dock_node)), dock_id)?
            parent :: dock_node_parent_of(window_aaa.dock_node) or_return im_check(ctx, false)
            im_check_eq(ctx, parent.pos, viewport_pos + f32.[200, 200])?
            im_check_eq(ctx, window_aaa.pos, viewport_pos + f32.[200, 200])?
            im_check_gt(ctx, window_bbb.pos.x, window_aaa.pos.x)?
            im_check_eq(ctx, window_bbb.pos.y, viewport_pos.y + 200)?
        }
    }
    return .Ok
}

// [SECTION] docking_api_builder_1

/** Test basic use of DockBuilder api */
docking_api_builder_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_api_builder_1",
            gui_func = docking_api_builder_1_gui,
            test_func = docking_api_builder_1_test,
        }
    )
}

docking_api_builder_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    ids : imgui.ImGuiID[3]
    _ = imgui.begin(g, "AAAA", null, NO_SAVED)
    ids[0] = imgui.get_window_dock_id(g)
    imgui.text(g, "This is AAAA")
    imgui.end(g)

    _ = imgui.begin(g, "BBBB", null, NO_SAVED)
    ids[1] = imgui.get_window_dock_id(g)
    imgui.text(g, "This is BBBB")
    imgui.end(g)

    _ = imgui.begin(g, "CCCC", null, NO_SAVED)
    ids[2] = imgui.get_window_dock_id(g)
    imgui.text(g, "This is CCCC (longer)")
    imgui.end(g)

    if ctx.frame_count == 1 {
        im_check(ctx, dock_id_is_undocked_or_standalone(ctx, ids[0]))?
        im_check(ctx, dock_id_is_undocked_or_standalone(ctx, ids[1]))?
        im_check(ctx, dock_id_is_undocked_or_standalone(ctx, ids[2]))?
    }
    if ctx.frame_count == 11 {
        im_check(ctx, vars.dock_id != 0)?
        im_check(ctx, ids[0] == vars.dock_id)?
        im_check(ctx, ids[0] == ids[1] && ids[0] == ids[2])?
    }
    return .Ok
}

docking_api_builder_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    dock_clear(ctx, "AAAA", "BBBB", "CCCC")
    yield_until_frame(ctx, 10)

    vars.dock_id = imgui.dock_builder_add_node(g, 0, imgui.ImGuiDockNodeFlags_None)
    imgui.dock_builder_set_node_pos(g, vars.dock_id, main_viewport_pos(g) + f32.[100, 100])
    imgui.dock_builder_set_node_size(g, vars.dock_id, f32.[200, 200])
    imgui.dock_builder_dock_window(g, "AAAA", vars.dock_id)
    imgui.dock_builder_dock_window(g, "BBBB", vars.dock_id)
    imgui.dock_builder_dock_window(g, "CCCC", vars.dock_id)
    yield_until_frame(ctx, 20)
    return .Ok
}

// [SECTION] docking_api_set_next

/** Test SetNextWindowDockID() api */
docking_api_set_next #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_NoAutoFinish,
            category = "docking",
            name = "docking_api_set_next",
            gui_func = docking_api_set_next_gui,
        }
    )
}

docking_api_set_next_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    if vars.id == 0 {
        vars.id = imgui.dock_context_gen_node_id(ctx.ui_context)
    }

    imgui.set_next_window_dock_id(g, vars.id, .Always)
    _ = imgui.begin(g, "AAAA", null, NO_SAVED)
    im_check_eq(ctx, vars.id, imgui.get_window_dock_id(g))?
    imgui.text(g, "This is AAAA")
    imgui.end(g)

    imgui.set_next_window_dock_id(g, vars.id, .Always)
    _ = imgui.begin(g, "BBBB", null, NO_SAVED)
    im_check_eq(ctx, vars.id, imgui.get_window_dock_id(g))?
    imgui.text(g, "This is BBBB")
    imgui.end(g)

    if ctx.frame_count == 3 {
        finish(ctx)
    }
    return .Ok
}

/*
 * docking_basic_initial_node_size: "Test that initial size of new dock node is based on visible/focused window" is
 * under IMGUI_BROKEN_TESTS upstream (FIXME-DOCK FIXME-WIP: This is not actually reliable yet (see stashes around
 * August 2019)), and isn't ported.
 */

// [SECTION] docking_into_parent_node

/** Test that docking into a parent node forwards docking into the central node or last focused node */
docking_into_parent_node #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_NoAutoFinish,
            category = "docking",
            name = "docking_into_parent_node",
            gui_func = docking_into_parent_node_gui,
        }
    )
}

docking_into_parent_node_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    dockspace_id :: imgui.im_hash_str("Dockspace", 0)

    if is_first_test_frame(ctx) {
        imgui.dock_builder_remove_node(g, dockspace_id)
        imgui.dock_builder_dock_window(g, "AAAA", 0)
        imgui.dock_builder_dock_window(g, "BBBB", 0)
    }
    if ctx.frame_count == 2 {
        _ = imgui.dock_builder_split_node(g, dockspace_id, .Left, 0.5, &vars.id_array[0], &vars.id_array[1])
        im_check(ctx, vars.id_array[0] != 0 && vars.id_array[1] != 0)?
        // Try docking BBBB into root dockspace
        imgui.dock_builder_dock_window(g, "BBBB", dockspace_id)
        window :: imgui.find_window_by_name(g, "BBBB") or_return im_check(ctx, false)
        // -> verify that we've been forwarded.
        im_check(ctx, window.dock_id != dockspace_id)?
        im_check(ctx, window.dock_id == vars.id_array[1])?
    }

    _ = imgui.begin(g, "AAAA", null, NO_SAVED)
    _ = imgui.dock_space(g, dockspace_id)
    imgui.end(g)

    _ = imgui.begin(g, "BBBB", null, NO_SAVED)
    imgui.end(g)

    if ctx.frame_count == 10 {
        finish(ctx)
    }
    return .Ok
}

// [SECTION] docking_auto_nodes_size

/** Test that ConfigDockingTabBarOnSingleWindows transitions doesn't break window size. */
docking_auto_nodes_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_auto_nodes_size",
            gui_func = docking_auto_nodes_size_gui,
            test_func = docking_auto_nodes_size_test,
        }
    )
}

docking_auto_nodes_size_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    expected_sz :: f32.[200, 200]
    if ctx.frame_count == 0 {
        imgui.set_next_window_dock_id(g, 0)
        imgui.set_next_window_size(g, expected_sz)
    }
    _ = imgui.begin(g, "AAAA", null, NO_SAVED)
    imgui.text(g, "This is AAAA")
    actual_sz :: imgui.get_window_size(g)
    if ctx.frame_count >= 0 {
        im_check_eq(ctx, actual_sz, expected_sz)?
    }
    imgui.end(g)
    return .Ok
}

docking_auto_nodes_size_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    log_debug(ctx, "ConfigDockingAlwaysTabBar = false")
    ctx.ui_context.io.config_docking_always_tab_bar = false
    yield(ctx, 4)
    log_debug(ctx, "ConfigDockingAlwaysTabBar = true")
    ctx.ui_context.io.config_docking_always_tab_bar = true
    yield(ctx, 4)
    log_debug(ctx, "ConfigDockingAlwaysTabBar = false")
    ctx.ui_context.io.config_docking_always_tab_bar = false
    yield(ctx, 4)
    return .Ok
}

// [SECTION] docking_focus_1

/*
 * Test setting focus on a docked window, and setting focus on a specific item inside. (#2453)
 * In particular, while the selected tab is locked down early (causing a frame delay in the tab selection),
 * the window that has requested focus should allow items to be submitted (SkipItems==false) during its hidden frame,
 * mimicking the behavior of any newly appearing window.
 */
docking_focus_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_NoAutoFinish,
            category = "docking",
            name = "docking_focus_1",
            gui_func = docking_focus_1_gui,
        }
    )
}

docking_focus_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    if ctx.frame_count == 0 {
        vars.dock_id = imgui.dock_builder_add_node(g, 0, imgui.ImGuiDockNodeFlags_None)
        imgui.dock_builder_set_node_pos(g, vars.dock_id, main_viewport_pos(g) + f32.[100, 100])
        imgui.dock_builder_set_node_size(g, vars.dock_id, f32.[200, 200])
        imgui.dock_builder_dock_window(g, "AAAA", vars.dock_id)
        imgui.dock_builder_dock_window(g, "BBBB", vars.dock_id)
        imgui.dock_builder_dock_window(g, "CCCC", vars.dock_id)
    }

    if ctx.frame_count == 10 {
        imgui.set_next_window_focus(g)
    }
    _ = imgui.begin(g, "AAAA", null, NO_SAVED)
    if ctx.frame_count == 10 {
        im_check(ctx, imgui.is_window_focused(g))?
    }
    if ctx.frame_count == 10 {
        imgui.set_keyboard_focus_here(g)
    }
    _ = imgui.input_text(g, "Input", vars.str_1[..])
    if ctx.frame_count == 10 {
        im_check(ctx, !imgui.is_item_active(g))?
    }
    if ctx.frame_count == 11 {
        im_check(ctx, imgui.is_item_active(g))?
    }
    imgui.end(g)

    if ctx.frame_count == 50 {
        imgui.set_next_window_focus(g)
    }
    _ = imgui.begin(g, "BBBB", null, NO_SAVED)
    if ctx.frame_count == 50 {
        im_check(ctx, imgui.is_window_focused(g))?
    }
    if ctx.frame_count == 50 {
        imgui.set_keyboard_focus_here(g)
    }
    _ = imgui.input_text(g, "Input", vars.str_2[..])
    if ctx.frame_count == 50 {
        im_check(ctx, !imgui.is_item_active(g))?
    }
    if ctx.frame_count == 51 {
        im_check(ctx, imgui.is_item_active(g))?
    }
    imgui.end(g)

    if ctx.frame_count == 60 {
        finish(ctx)
    }
    return .Ok
}

// [SECTION] docking_undock_tabs_and_nodes

/** Test window undocking. It docks into the demo window, so it runs over the suite app's windows. */
docking_undock_tabs_and_nodes #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "docking",
            name = "docking_undock_tabs_and_nodes",
            gui_func = docking_undock_tabs_and_nodes_gui,
            test_func = docking_undock_tabs_and_nodes_test,
        }
    )
}

docking_undock_tabs_and_nodes_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    for i in 0..<4 {
        imgui.set_next_window_size(g, f32.[400, 200])
        storage : u8[16]
        _ = imgui.begin(g, format_into(storage, "Window %", i + 1), null, NO_SAVED)
        imgui.text_unformatted(g, "lorem ipsum")
        imgui.end(g)
    }
    return .Ok
}

docking_undock_tabs_and_nodes_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    io :: &g.io
    viewport_pos :: main_viewport_pos(g)
    viewport_size :: main_viewport_size(g)
    window1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
    window2 :: get_window_by_ref(ctx, "Window 2") or_return im_check(ctx, false)
    window3 :: get_window_by_ref(ctx, "Window 3") or_return im_check(ctx, false)
    window4 :: get_window_by_ref(ctx, "Window 4") or_return im_check(ctx, false)
    demo_window :: get_window_by_ref(ctx, "Dear ImGui Demo") or_return im_check(ctx, false)

    dock_clear(ctx, "Window 1", "Window 2", "Dear ImGui Demo")
    window_move(ctx, "Dear ImGui Demo", viewport_pos + viewport_size * 0.5, f32.[0.5, 0.5])
    window_move(ctx, "Window 1", viewport_pos + viewport_size * 0.5, f32.[0.5, 0.5])
    window_move(ctx, "Window 2", viewport_pos + viewport_size * 0.5, f32.[0.5, 0.5])
    // IM_SUSPEND_TESTFUNC();

    // Test undocking from tab.
    dock_into(ctx, "Window 1", "Window 2")
    im_check(ctx, window1.dock_node != null)?
    im_check(ctx, window1.dock_node == window2.dock_node)?
    undock_window(ctx, "Window 1")
    im_check(ctx, window_is_undocked_or_standalone(window1))?
    im_check(ctx, window_is_undocked_or_standalone(window2))?

    // Test undocking from collapse button.
    directions :: imgui.ImGuiDir.[.Left, .Right, .Up, .Down]
    for direction in directions {
        // Test undocking with one and two windows.
        for n in 0..<2 {
            dock_clear(ctx, "Window 1", "Window 2", "Dear ImGui Demo")
            yield(ctx)
            dock_into(ctx, "Window 1", "Dear ImGui Demo", direction)
            if n != 0 {
                dock_into(ctx, "Window 2", "Window 1")
            }
            im_check(ctx, demo_window.dock_node != null)?
            im_check(ctx, dock_node_parent_of(demo_window.dock_node) != null)?
            im_check(ctx, window1.dock_node != null)?
            if n != 0 {
                im_check(ctx, window1.dock_node == window2.dock_node)?
                im_check(ctx, dock_node_parent_of(window1.dock_node) == dock_node_parent_of(window2.dock_node))?
            }
            im_check(ctx, dock_node_parent_of(window1.dock_node) == dock_node_parent_of(demo_window.dock_node))?
            undock_node(ctx, dock_node_id_of(window1.dock_node))
            im_check(ctx, window1.dock_node != null)?
            if n != 0 {
                im_check(ctx, window1.dock_node == window2.dock_node)?
                im_check(ctx, dock_node_parent_of(window2.dock_node) == null)?
            }
            im_check(ctx, dock_node_parent_of(window1.dock_node) == null)?
        }
    }

    h :: window1.title_bar_height
    pos : imgui.ImVec2

    for n in 0..<3 {
        dock_clear(ctx, "Window 1", "Window 2", "Window 3", "Window 4")
        dock_into(ctx, "Window 2", "Window 1")
        dock_into(ctx, "Window 3", "Window 2", .Right)
        dock_into(ctx, "Window 4", "Window 3")

        node1 :: window1.dock_node
        node2 :: window2.dock_node
        node3 :: window3.dock_node
        node4 :: window4.dock_node
        im_check(ctx, node1 != null)?
        im_check(ctx, node2 != null)?
        im_check(ctx, node3 != null)?
        im_check(ctx, node4 != null)?

        if n == 0 {
            log_debug(ctx, "Undocking one tab...")
            undock_window(ctx, "Window 4")
            // Dragged window got undocked
            im_check(ctx, window_is_undocked_or_standalone(window4))?
            // Dock nodes of other windows remain same
            im_check(ctx, window1.dock_node == node1)?
            im_check(ctx, window2.dock_node == node2)?
            im_check(ctx, window3.dock_node == node3)?
            im_check(ctx, dock_node_host_of(window2.dock_node) == dock_node_host_of(window1.dock_node))?
            im_check(ctx, dock_node_host_of(window3.dock_node) == dock_node_host_of(window1.dock_node))?
        }
        else if n == 1 {
            log_debug(ctx, "Undocking entire node...")
            node :: window4.dock_node or_return im_check(ctx, false)
            item_drag_with_delta_id(ctx, imgui.dock_node_get_window_menu_button_id(node), f32.[h, h] * -2)
            // Dock nodes may have changed, but no window was undocked
            im_check(ctx, window1.dock_node != null)?
            im_check(ctx, window2.dock_node != null)?
            im_check(ctx, window3.dock_node != null)?
            im_check(ctx, window4.dock_node != null)?
            // Window 0 and Window 1 are in one dock tree
            im_check(ctx, dock_node_host_of(window1.dock_node) == dock_node_host_of(window2.dock_node))?
            // Window 2 and Window 3 are in one dock tree
            im_check(ctx, dock_node_host_of(window3.dock_node) == dock_node_host_of(window4.dock_node))?
            // And both window groups belong to separate trees
            im_check(ctx, dock_node_host_of(window1.dock_node) != dock_node_host_of(window3.dock_node))?
        }
        else {
            /*
             * Dock state of all windows did not change
             * FIXME-DOCKING FIXME-TESTS: Poorly documented.
             */
            log_debug(ctx, "Moving both nodes by dragging empty space...")
            im_check(ctx, window1.dock_node == node1)?
            im_check(ctx, window2.dock_node == node2)?
            im_check(ctx, window3.dock_node == node3)?
            im_check(ctx, window4.dock_node == node4)?
            im_check(ctx, dock_node_host_of(window1.dock_node) == dock_node_host_of(window2.dock_node))?
            im_check(ctx, dock_node_host_of(window3.dock_node) == dock_node_host_of(window4.dock_node))?
            im_check(ctx, dock_node_host_of(window1.dock_node) == dock_node_host_of(window3.dock_node))?

            // FIXME-TESTS: Resize wide enough so we'll be able to find empty space WITHIN the dock node title bar
            min_w :: (imgui.calc_text_size(g, "Window 11").x + imgui.get_frame_height(g) * 3) * 4.0
            host1 :: dock_node_host_of(window1.dock_node) or_return im_check(ctx, false)
            window_resize_id(ctx, host1.id, f32.[min_w, 0.0])

            /*
             * ImVec2 empty_pos_on_dock_node_title_bar = ctx->GetDockNodeTitlebarPos(window4->DockNode);    // FIXME:
             * Implement a generic version... which would need resizing.
             */
            tab_bar4 :: dock_node_tab_bar_of(window4.dock_node) or_return im_check(ctx, false)
            empty_pos_on_dock_node_title_bar :: tab_bar4.bar_rect.max - f32.[1, h * 0.5]

            drag_offset :: f32.[io.mouse_drag_threshold, io.mouse_drag_threshold]
            /*
             * ctx->WindowTeleportToMakePosVisible(window4->DockNode->HostWindow->ID, pos + drag_offset);     // Make
             * space for next drag operation
             */
            host4 :: dock_node_host_of(window4.dock_node) or_return im_check(ctx, false)
            pos = host4.pos

            // Aim at empty space
            mouse_move_to_pos(ctx, empty_pos_on_dock_node_title_bar)
            if !io.config_docking_with_shift {
                // Disable docking
                key_down(ctx, imgui.ImGuiMod_Shift)
            }
            mouse_drag_with_delta(ctx, drag_offset)
            if !io.config_docking_with_shift {
                key_up(ctx, imgui.ImGuiMod_Shift)
            }
            // Entire dock tree was moved
            host4_after :: dock_node_host_of(window4.dock_node) or_return im_check(ctx, false)
            im_check_eq(ctx, host4_after.pos, pos + drag_offset)?
        }
    }
    return .Ok
}

// [SECTION] docking_hide_tabbar

/** Test hide/unhiding tab bar: "On a 2-way split, test using Hide Tab Bar on both node, then unhiding the tab bar." */
docking_hide_tabbar #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_POPUP_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_hide_tabbar", docking_hide_tabbar_test),
        docking_tests_vars_showing(2)
    )
}

docking_hide_tabbar_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    windows :: string.["//AAA", "//BBB"]

    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        dock_clear(ctx, "BBB", "AAA")
        dock_into(ctx, "BBB", "AAA", .Right)

        // Two way split. Ensure window is docked and tab bar is visible.
        im_check(ctx, window.dock_is_active)?
        node :: window.dock_node or_return im_check(ctx, false)
        im_check(ctx, !imgui.dock_node_is_hidden_tab_bar(node))?

        // Hide tab bar.
        dock_node_hide_tab_bar(ctx, node, true)

        // Unhide tab bar.
        dock_node_hide_tab_bar(ctx, node, false)
    }
    return .Ok
}

// [SECTION] docking_over_child, docking_over_dockspace

/**
 * test_docking_over_gui, as upstream's two tests share it, its variant (ctx->Test->ArgVariant) given: 0 a child window
 * covering the window, 1 a dockspace.
 */
test_docking_over_gui :: fn(ctx : ptr[mut ImGuiTestContext], variant : i32) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 200])
    imgui.push_style_var(g, .WindowPadding, f32.[0, 0])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if variant == 0 {
        _ = imgui.begin_child(g, "Child", f32.[300, 200 - imgui.get_current_window(g).title_bar_height])
        imgui.end_child(g)
    }
    else {
        ctx.generic_vars.dock_id = imgui.dock_space(g, imgui.get_id(g, "TestDockspace"))
    }

    imgui.end(g)
    imgui.pop_style_var(g)

    imgui.set_next_window_pos(g, main_viewport_pos(g) + f32.[100, 100], .Appearing)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Dock Window", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

/** test_docking_over_test, its variant given as test_docking_over_gui's is. */
test_docking_over_test :: fn(ctx : ptr[mut ImGuiTestContext], variant : i32) -> testing.Outcome {
    dock_window :: get_window_by_ref(ctx, "Dock Window") or_return im_check(ctx, false)
    test_window :: get_window_by_ref(ctx, "Test Window") or_return im_check(ctx, false)

    dock_clear(ctx, "Dock Window", "Test Window")
    if variant == 0 {
        dock_into(ctx, "Dock Window", "Test Window")
        im_check(ctx, dock_window.dock_node != null)?
        im_check(ctx, test_window.dock_node != null)?
        im_check(ctx, dock_node_host_of(test_window.dock_node) == dock_node_host_of(dock_window.dock_node))?
    }
    else {
        dock_id :: ctx.generic_vars.dock_id
        dock_node :: imgui.dock_builder_get_node(ctx.ui_context, dock_id) or_return im_check(ctx, false)
        dock_into_id(ctx, get_id(ctx, "Dock Window"), dock_node.id)
        im_check(ctx, dock_window.dock_node != null)?
        im_check(ctx, window_is_undocked_or_standalone(test_window))?
        im_check(ctx, !window_is_undocked_or_standalone(dock_window))?
        im_check(ctx, dock_node_id_of(dock_window.dock_node) == dock_id)?
    }
    return .Ok
}

/** Test docking into a window which is entirely covered by a child window. */
docking_over_child #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_over_child",
            gui_func = docking_over_child_gui,
            test_func = docking_over_child_test,
        }
    )
}

docking_over_child_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    return test_docking_over_gui(ctx, 0)
}

docking_over_child_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    return test_docking_over_test(ctx, 0)
}

/** Test docking into a floating dockspace. */
docking_over_dockspace #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_over_dockspace",
            gui_func = docking_over_dockspace_gui,
            test_func = docking_over_dockspace_test,
        }
    )
}

docking_over_dockspace_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    return test_docking_over_gui(ctx, 1)
}

docking_over_dockspace_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    return test_docking_over_test(ctx, 1)
}

// [SECTION] docking_tab_order

/** Test whether docked window tabs are in right order. */
docking_tab_order #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_tab_order", docking_tab_order_test),
        docking_tests_vars_showing(3)
    )
}

docking_tab_order_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingTestsGenericVars](ctx)

    for step in 0..<3 {
        vars.step = cast[i32](step)
        vars.show_dockspace = (vars.step == 1)

        dock_clear(ctx, "Test Window", "AAA", "BBB", "CCC")
        /*
         * FIXME-TESTS: Aiming at left-most tab fails with very small node because CollapseButton() hit test is too
         * large.
         */
        window_resize(ctx, "Test Window", f32.[300, 200])
        window_resize(ctx, "AAA", f32.[300, 200])
        log_info(ctx, "STEP %", step)

        // All into a dockspace
        if step == 1 {
            dock_into_id(ctx, get_id(ctx, "AAA"), vars.dock_space_id)
        }

        // All into a split node of Test Window
        if step == 2 {
            dock_into(ctx, "AAA", "Test Window", .Right)
        }

        dock_into(ctx, "BBB", "AAA")
        dock_into(ctx, "CCC", "AAA")

        window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
        window_bbb :: get_window_by_ref(ctx, "BBB")
        window_ccc :: get_window_by_ref(ctx, "CCC") or_return im_check(ctx, false)
        im_check(ctx, window_aaa.dock_node != null)?

        // Verify initial tab order.
        tab_bar := dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar, "AAA", "BBB", "CCC"))?

        // Verify that drag operation past edge of the tab, but not entering other tab does not trigger reorder.
        tab_0 := tab_bar_tab_at(tab_bar, 0) or_return im_check(ctx, false)
        item_drag_to_pos(
            ctx,
            "AAA/#TAB",
            imgui.tab_bar_get_tab_pos(tab_bar, tab_0) + f32.[g.style.item_inner_spacing.x * 0.5, 0.0]
        )
        tab_bar = dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar, "AAA", "BBB", "CCC"))?
        tab_0 = tab_bar_tab_at(tab_bar, 0) or_return im_check(ctx, false)
        item_drag_to_pos(ctx, "BBB/#TAB", imgui.tab_bar_get_tab_pos(tab_bar, tab_0) + f32.[tab_0.width + 1.0, 0.0])
        tab_bar = dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar, "AAA", "BBB", "CCC"))?
        im_check(ctx, tab_bar_tab_id_at(tab_bar, 2) == window_ccc.tab_id)?

        // Mix tabs, expected order becomes CCC, BBB, AAA. This also verifies drag operations way beyond tab bar rect.
        tab_2 :: tab_bar_tab_at(tab_bar, 2) or_return im_check(ctx, false)
        item_drag_with_delta(ctx, "AAA/#TAB", f32.[tab_2.offset + tab_2.width, 0.0])
        tab_1 :: tab_bar_tab_at(tab_bar, 1) or_return im_check(ctx, false)
        delta_ccc :: f32.[-tab_1.offset - tab_1.width, 0.0]
        item_drag_with_delta(ctx, "CCC/#TAB", delta_ccc)
        // Avoid crashes if tab gets undocked.
        im_check(ctx, window_aaa.dock_node != null)?
        tab_bar = dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar, "CCC", "BBB", "AAA"))?

        // Hide CCC and BBB and show them together on the same frame.
        vars.show_window[1] = false
        vars.show_window[2] = false
        yield(ctx, 2)
        vars.show_window[1] = true
        vars.show_window[2] = true
        yield(ctx, 2)

        /*
         * After reappearing windows that were hidden maintain same order relative to each other, and go to the end of
         * tab bar together.
         * FIXME-TESTS: This check would fail due to a bug.
         */
        tab_bar = dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar, "AAA", "CCC", "BBB"))?
        _ = window_bbb
    }
    return .Ok
}

// [SECTION] docking_tab_order_hidden_tabbar

/** Test tab order related to edge case with 1 window node which don't have a tab bar */
docking_tab_order_hidden_tabbar #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    vars := docking_tests_vars_showing(4)
    vars.show_dockspace = false
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_tab_order_hidden_tabbar", docking_tab_order_hidden_tabbar_test),
        vars
    )
}

docking_tab_order_hidden_tabbar_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DockingTestsGenericVars](ctx)
    dock_clear(ctx, "AAA", "BBB", "CCC", "DDD")
    dock_into(ctx, "BBB", "AAA")
    dock_into(ctx, "DDD", "CCC")
    vars.show_window[3] = false
    yield(ctx)

    window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    window_ccc :: get_window_by_ref(ctx, "CCC") or_return im_check(ctx, false)
    im_check(ctx, window_ccc.dock_id != 0)?
    im_check(ctx, window_ccc.dock_node != null)?
    im_check(ctx, window_ccc.dock_id != window_aaa.dock_id)?
    dock_into_id(ctx, dock_node_id_of(window_aaa.dock_node), window_ccc.id)
    im_check(ctx, window_aaa.dock_node == window_ccc.dock_node)?

    tab_bar :: dock_node_tab_bar_of(window_ccc.dock_node)
    im_check(ctx, tab_bar_compare_order(ctx, tab_bar, "CCC", "AAA", "BBB"))?
    return .Ok
}

// [SECTION] docking_tab_order_preserve

/** Test preserving of tab order when entire dock node is moved. */
docking_tab_order_preserve #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    vars := docking_tests_vars_showing(5)
    vars.show_dockspace = false
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_tab_order_preserve", docking_tab_order_preserve_test),
        vars
    )
}

docking_tab_order_preserve_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_bbb :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)
    window_ccc :: get_window_by_ref(ctx, "CCC") or_return im_check(ctx, false)
    dock_clear(ctx, "AAA", "BBB", "CCC", "DDD", "EEE")
    window_move(ctx, "EEE", window_rect_tr(window_bbb) + f32.[10.0, 0.0])
    dock_into(ctx, "AAA", "BBB")
    dock_into(ctx, "CCC", "EEE", .Right)
    dock_into(ctx, "DDD", "CCC")

    tab_bar :: dock_node_tab_bar_of(window_ccc.dock_node) or_return im_check(ctx, false)
    tab_1 :: tab_bar_tab_at(tab_bar, 1) or_return im_check(ctx, false)
    item_drag_with_delta(ctx, "CCC/#TAB", f32.[tab_1.offset + tab_1.width, 0.0])
    im_check(ctx, window_ccc.dock_node != null)?
    dock_into_id(ctx, dock_node_id_of(window_ccc.dock_node), get_id(ctx, "AAA"))
    im_check(ctx, tab_bar_compare_order(ctx, dock_node_tab_bar_of(window_bbb.dock_node), "BBB", "AAA", "DDD", "CCC"))?
    return .Ok
}

// [SECTION] docking_tab_focus_restore

/** Test focus order restore (#2304). It runs over the demo window, whose Examples menu it unchecks. */
docking_tab_focus_restore #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_POPUP_TESTS_PORTED && DEMO_PORTED)?
    test := docking_tests_generic_test("docking_tab_focus_restore", docking_tab_focus_restore_test)
    test.flags = ImGuiTestFlags_ShowAppUi
    return run_test_with_vars(t, test, docking_tests_vars_showing(5))
}

docking_tab_focus_restore_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingTestsGenericVars](ctx)
    // Conflict with ShowDockspace=true
    menu_uncheck(ctx, "//Dear ImGui Demo/Examples/Dockspace")

    for step in 0..<3 {
        vars.step = cast[i32](step)
        vars.show_dockspace = (vars.step == 1)

        dock_clear(ctx, "Test Window", "AAA", "BBB", "CCC", "DDD", "EEE")
        window_resize(ctx, "Test Window", f32.[300, 200])
        window_resize(ctx, "AAA", f32.[300, 200])
        log_info(ctx, "STEP %", step)

        // All into a dockspace
        if step == 1 {
            dock_into_id(ctx, get_id(ctx, "AAA"), vars.dock_space_id)
        }

        // All into a split node of Test Window
        if step == 2 {
            dock_into(ctx, "AAA", "Test Window", .Right)
        }

        dock_into(ctx, "BBB", "AAA")
        dock_into(ctx, "CCC", "AAA")

        // Dock DDD/EEE separately because Focus restore issues are different when node carry final focused node or not.
        dock_into(ctx, "DDD", "AAA", .Down)
        dock_into(ctx, "EEE", "DDD")

        window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
        window_bbb :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)
        window_ccc :: get_window_by_ref(ctx, "CCC") or_return im_check(ctx, false)
        window_ddd :: get_window_by_ref(ctx, "DDD") or_return im_check(ctx, false)
        window_eee :: get_window_by_ref(ctx, "EEE") or_return im_check(ctx, false)
        im_check(ctx, window_aaa.dock_node != null)?
        im_check(ctx, window_ddd.dock_node != null)?
        node1 :: window_aaa.dock_node or_return im_check(ctx, false)
        node2 :: window_ddd.dock_node or_return im_check(ctx, false)
        im_check(ctx, node1 != node2)?

        window_focus(ctx, "//DDD")
        im_check_eq(ctx, node2.selected_tab_id, window_ddd.tab_id)?

        window_focus(ctx, "//BBB")
        tabbar_1 := node1.tab_bar or_return im_check(ctx, false)
        im_check_eq(ctx, node1.selected_tab_id, window_bbb.tab_id)?
        im_check_eq(ctx, tabbar_1.selected_tab_id, window_bbb.tab_id)?
        im_check(ctx, g.nav_window == window_bbb)?

        // Node 1
        im_check(ctx, window_aaa.hidden == true)?
        im_check(ctx, window_bbb.hidden == false)?
        im_check(ctx, window_ccc.hidden == true)?
        // Node 2
        im_check(ctx, window_ddd.hidden == false)?
        im_check(ctx, window_eee.hidden == true)?
        w :: tabbar_1.width_all_tabs

        // Hide all tabs and show them together on the same frame.
        docking_tests_generic_vars_set_show_windows(vars, 5, false)
        yield(ctx)
        im_check(ctx, window_aaa.active == false)?
        im_check(ctx, window_bbb.active == false)?
        im_check(ctx, window_ccc.active == false)?
        im_check(ctx, window_ddd.active == false)?
        im_check(ctx, window_eee.active == false)?
        yield(ctx)

        // Show "DDD" and "EEE" first
        vars.show_window[3] = true
        vars.show_window[4] = true
        yield(ctx)
        im_check(ctx, window_ddd.active == true)?
        im_check(ctx, window_eee.active == true)?
        im_check(ctx, window_ddd.hidden == true)?
        im_check(ctx, window_eee.hidden == true)?
        // Then "AAA" "BBB" "CCC"
        docking_tests_generic_vars_set_show_windows(vars, 5, true)
        yield(ctx)
        im_check(ctx, window_aaa.active == true)?
        im_check(ctx, window_bbb.active == true)?
        im_check(ctx, window_ccc.active == true)?
        im_check(ctx, window_ddd.active == true)?
        im_check(ctx, window_eee.active == true)?
        im_check(ctx, window_aaa.hidden == true)?
        im_check(ctx, window_bbb.hidden == true)?
        im_check(ctx, window_ccc.hidden == true)?

        // BBB should have focus.
        yield(ctx)
        tabbar_1 = dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        im_check_eq(ctx, tabbar_1.width_all_tabs, w)?
        tabbar_2 :: dock_node_tab_bar_of(window_ddd.dock_node) or_return im_check(ctx, false)

        // Test focus restore (#2304)... for node with no final focus
        im_check(ctx, window_ddd.hidden == false)?
        im_check(ctx, window_eee.hidden == true)?
        im_check_eq(ctx, node2.selected_tab_id, window_ddd.tab_id)?
        im_check_eq(ctx, tabbar_2.selected_tab_id, window_ddd.tab_id)?

        /*
         * Test focus restore (#2304)... for node that has final focus
         * FIXME-TESTS: This check would fail due to a missing feature (#2304)
         */
        im_check_eq(ctx, node1.selected_tab_id, window_bbb.tab_id)?
        im_check_eq(ctx, tabbar_1.selected_tab_id, window_bbb.tab_id)?
        im_check(ctx, window_aaa.hidden == true)?
        im_check(ctx, window_bbb.hidden == false)?
        im_check(ctx, window_ccc.hidden == true)?
        // IMGUI_BROKEN_TESTS upstream, left out: g.NavWindow == BBB, then a frame and the checks above again.

        /*
         * FIXME-TESTS: Now close CCC and verify the focused windows (should be "AAA" or "BBB" depending on which we
         * last focused before "CCC": should test both cases!)
         */
    }
    return .Ok
}

// [SECTION] docking_tab_amend

/** Test appending to dock tab bar. */
docking_tab_amend #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_tab_amend",
            gui_func = docking_tab_amend_gui,
            test_func = docking_tab_amend_test,
        }
    )
}

docking_tab_amend_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    button_clicks :: &ctx.generic_vars.int_1
    imgui.set_next_window_size(g, f32.[200, 100], .Appearing)
    _ = imgui.begin(g, "AAA", null, NO_SAVED)
    imgui.text_unformatted(g, "Not empty.")
    window :: current_window_must_of(g)
    match window.dock_node {
        case Some(node) => {
            if imgui.dock_node_begin_amend_tab_bar(g, node) {
                if imgui.tab_item_button(g, "+", imgui.ImGuiTabItemFlags_Trailing) {
                    button_clicks^ += 1
                }
                imgui.dock_node_end_amend_tab_bar(g)
            }
        }
        case None => {}
    }
    imgui.end(g)

    imgui.set_next_window_size(g, f32.[200, 100], .Appearing)
    _ = imgui.begin(g, "BBB", null, NO_SAVED)
    imgui.text_unformatted(g, "Not empty.")
    imgui.end(g)
    return .Ok
}

docking_tab_amend_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    button_clicks :: &ctx.generic_vars.int_1
    window :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    dock_clear(ctx, "AAA", "BBB")
    dock_into(ctx, "BBB", "AAA")
    im_check_eq(ctx, button_clicks^, 0)?
    im_check(ctx, window.dock_id != 0)?
    item_click_id(ctx, get_id_seed(ctx, "+", window.dock_id))
    im_check_eq(ctx, button_clicks^, 1)?
    return .Ok
}

/** g.CurrentWindow, in a GUI function, after a Begin. */
current_window_must_of :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut imgui.ImGuiWindow] {
    return imgui.current_window_must(g)
}

// [SECTION] docking_tab_clipped_is_hovered

/** Test IsItemHovered() on tabs and clipped contents */
docking_tab_clipped_is_hovered #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_tab_clipped_is_hovered",
            gui_func = docking_tab_clipped_is_hovered_gui,
            test_func = docking_tab_clipped_is_hovered_test,
        }
    )
}

docking_tab_clipped_is_hovered_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    /*
     * if (ImGui::GetIO().KeyShift)
     *    printf("");
     */

    _ = imgui.begin(g, "AAA", null, NO_SAVED)
    vars.bool_array[0] = imgui.is_item_hovered(g)
    imgui.text(g, "IsItemHovered: %", vars.bool_array[0])
    _ = imgui.button(g, "Button")
    vars.bool_array[1] = imgui.is_item_hovered(g)
    imgui.text(g, "IsItemHovered: %", vars.bool_array[1])
    imgui.end(g)

    _ = imgui.begin(g, "BBB", null, NO_SAVED)
    vars.bool_array[2] = imgui.is_item_hovered(g)
    imgui.text(g, "IsItemHovered: %", vars.bool_array[2])
    _ = imgui.button(g, "Button")
    vars.bool_array[3] = imgui.is_item_hovered(g)
    imgui.text(g, "IsItemHovered: %", vars.bool_array[3])
    imgui.end(g)
    return .Ok
}

docking_tab_clipped_is_hovered_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars

    dock_clear(ctx, "AAA", "BBB")
    dock_into(ctx, "BBB", "AAA")

    item_click(ctx, "AAA/#TAB")
    im_check(ctx, vars.bool_array[0] == true)?
    // Button not reporting as hovered
    im_check(ctx, vars.bool_array[1] == false)?
    im_check(ctx, vars.bool_array[2] == false)?
    // Button not reporting as hovered
    im_check(ctx, vars.bool_array[3] == false)?
    mouse_down(ctx, .Left)
    yield(ctx)
    yield(ctx)
    im_check(ctx, vars.bool_array[0] == true)?
    // Button not reporting as hovered
    im_check(ctx, vars.bool_array[1] == false)?
    im_check(ctx, vars.bool_array[2] == false)?
    // Button not reporting as hovered
    im_check(ctx, vars.bool_array[3] == false)?
    mouse_up(ctx, .Left)

    item_click(ctx, "BBB/#TAB")
    im_check(ctx, vars.bool_array[0] == false)?
    // Button not reporting as hovered
    im_check(ctx, vars.bool_array[1] == false)?
    im_check(ctx, vars.bool_array[2] == true)?
    // Button not reporting as hovered
    im_check(ctx, vars.bool_array[3] == false)?
    return .Ok
}

// [SECTION] docking_dockspace_item_query

/** Test basic Item function on DockSpace() which is based but not using BeginChild()/EndChild() (#6217) */
docking_dockspace_item_query #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_dockspace_item_query",
            gui_func = docking_dockspace_item_query_gui,
        }
    )
}

docking_dockspace_item_query_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    id :: imgui.get_id(g, "foo")
    _ = imgui.dock_space(g, id, f32.[200, 300])
    sz :: imgui.get_item_rect_size(g)
    id2 :: imgui.get_item_id(g)
    im_check(ctx, sz.x == 200.0 && sz.y == 300.0)?
    im_check(ctx, id == id2)?
    imgui.end(g)
    return .Ok
}

// [SECTION] docking_dockspace_keep_alive

/** docking_dockspace_keep_alive's variables. */
DockspaceKeepAliveVars :: struct {
    flags : imgui.ImGuiDockNodeFlags,
    show_dockspace : bool = true,
    show_main_menu_bar : bool = true,
}

/** Test _KeepAlive dockspace flag. */
docking_dockspace_keep_alive #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && imgui.WIDGETS_MENU_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_dockspace_keep_alive",
            gui_func = docking_dockspace_keep_alive_gui,
            test_func = docking_dockspace_keep_alive_test,
        },
        DockspaceKeepAliveVars.{}
    )
}

docking_dockspace_keep_alive_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockspaceKeepAliveVars](ctx)
    imgui.set_next_window_size(g, f32.[300, 200], .Always)

    if vars.show_main_menu_bar {
        _ = imgui.begin_main_menu_bar(g)
        imgui.end_main_menu_bar(g)
    }

    imgui.set_next_window_size(g, f32.[200, 100], .Appearing)
    _ = imgui.begin(g, "Window A", null, NO_SAVED)
    if vars.show_dockspace {
        _ = imgui.dock_space(g, imgui.get_id(g, "A2"), f32.[0, 0], vars.flags)
    }
    imgui.end(g)

    imgui.set_next_window_size(g, f32.[150, 100], .Always)
    _ = imgui.begin(g, "Window B", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

docking_dockspace_keep_alive_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DockspaceKeepAliveVars](ctx)
    window1 :: get_window_by_ref(ctx, "Window A") or_return im_check(ctx, false)
    window2 :: get_window_by_ref(ctx, "Window B") or_return im_check(ctx, false)
    dock_id :: get_id(ctx, "Window A/A2")

    if ctx.ui_context.io.config_docking_always_tab_bar {
        log_info(ctx, "Cannot run test with io.ConfigDockingAlwaysTabBar == true")
        return .Ok
    }

    // "Window A" has dockspace "A2". Dock "window B" into "A2".
    ctx.op_flags |= ImGuiTestOpFlags_NoAutoUncollapse
    dock_clear(ctx, "Window B", "Window A")
    window_collapse(ctx, "Window A", false)
    window_collapse(ctx, "Window B", false)
    dock_into_id(ctx, get_id(ctx, "Window B"), dock_id)
    // "Window A" is not docked
    im_check(ctx, window_is_undocked_or_standalone(window1))?
    // "Window B" was docked into a dockspace
    im_check_eq(ctx, window2.dock_id, dock_id)?

    /*
     * "Window A" code calls DockSpace with _KeepAlive. Verify that "Window B" is still docked into "A2" (and verify
     * that both are HIDDEN at this point).
     */
    vars.flags = imgui.ImGuiDockNodeFlags_KeepAliveOnly
    yield(ctx)
    // "Window A" remains undocked
    im_check_eq(ctx, window1.dock_is_active, false)?
    im_check(ctx, window_is_undocked_or_standalone(window1))?
    // "Window B" was not collapsed
    im_check_eq(ctx, window2.collapsed, false)?
    // Dockspace is being kept alive
    im_check_eq(ctx, window2.dock_is_active, true)?
    // window remains docked
    im_check_eq(ctx, window2.dock_id, dock_id)?
    im_check(ctx, window2.dock_node != null)?
    // but invisible
    im_check_eq(ctx, window2.hidden, true)?

    // "Window A" is collapsed, and regular call to DockSpace() without KeepAlive (KeepAlive becomes automatic).
    vars.flags = 0
    window_collapse(ctx, "Window A", true)
    // "Window A" got collapsed
    im_check_eq(ctx, window1.collapsed, true)?
    // and remains undocked
    im_check_eq(ctx, window1.dock_is_active, false)?
    // "Window B" was not collapsed
    im_check_eq(ctx, window2.collapsed, false)?
    // Dockspace is being kept alive
    im_check_eq(ctx, window2.dock_is_active, true)?
    // window remains docked
    im_check_eq(ctx, window2.dock_id, dock_id)?
    im_check(ctx, window2.dock_node != null)?
    // but invisible
    im_check_eq(ctx, window2.hidden, true)?

    // A window submitted before "Window A" is hidden (#4757).
    vars.show_main_menu_bar = false
    yield(ctx)
    // "Window A" is still collapsed
    im_check_eq(ctx, window1.collapsed, true)?
    // and remains undocked
    im_check_eq(ctx, window1.dock_is_active, false)?
    // "Window B" was not collapsed
    im_check_eq(ctx, window2.collapsed, false)?
    // Dockspace is being kept alive
    im_check_eq(ctx, window2.dock_is_active, true)?
    // window remains docked
    im_check_eq(ctx, window2.dock_id, dock_id)?
    im_check(ctx, window2.dock_node != null)?
    // but invisible
    im_check_eq(ctx, window2.hidden, true)?

    // "Window A" stops submitting the DockSpace() "A2". verify that "window B" is now undocked.
    vars.show_dockspace = false
    yield(ctx)
    // "Window A" got collapsed
    im_check_eq(ctx, window1.collapsed, true)?
    // and remains undocked
    im_check_eq(ctx, window1.dock_is_active, false)?
    im_check(ctx, window_is_undocked_or_standalone(window1))?
    // "Window B" was not collapsed
    im_check_eq(ctx, window2.collapsed, false)?
    // Dockspace is no longer kept alive
    im_check_eq(ctx, window2.dock_is_active, false)?
    // and window gets undocked
    im_check(ctx, window_is_undocked_or_standalone(window2))?
    // "Window B" shows up
    im_check_eq(ctx, window2.hidden, false)?
    return .Ok
}

// [SECTION] docking_dockspace_passthru_hover

/** Test passthrough docking node. */
docking_dockspace_passthru_hover #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_dockspace_passthru_hover",
            gui_func = docking_dockspace_passthru_hover_gui,
            test_func = docking_dockspace_passthru_hover_test,
        }
    )
}

docking_dockspace_passthru_hover_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_pos(g, f32.[100, 100], .Appearing)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    // Not technically necessary but helps understand the purpose of this test
    imgui.set_next_window_bg_alpha(g, 0.1)
    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_NoDocking)
    _ = imgui.dock_space(g, imgui.get_id(g, "DockSpace"), f32.[0, 0], imgui.ImGuiDockNodeFlags_PassthruCentralNode)
    imgui.end(g)

    imgui.set_next_window_pos(g, f32.[100, 100], .Appearing)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Window 2", null, NO_SAVED | imgui.ImGuiWindowFlags_NoDocking)
    imgui.end(g)
    return .Ok
}

docking_dockspace_passthru_hover_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window1 :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
    window2 :: get_window_by_ref(ctx, "Window 2") or_return im_check(ctx, false)
    // Auto
    mouse_set_viewport_id(ctx, 0)
    window_focus(ctx, "Window 1")
    mouse_move_to_pos(ctx, window_rect_center(window1))
    im_check(ctx, g.nav_window == window1)?
    im_check(ctx, g.hovered_window == window2)?
    im_check(ctx, g.debug_hovered_dock_node == null)?
    mouse_click(ctx)
    im_check(ctx, g.nav_window == window2)?
    return .Ok
}

// [SECTION] docking_dockspace_passthru_padding

/** Test dockspace padding. (#3733) */
docking_dockspace_passthru_padding #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_dockspace_passthru_padding",
            gui_func = docking_dockspace_passthru_padding_gui,
            test_func = docking_dockspace_passthru_padding_test,
        }
    )
}

docking_dockspace_passthru_padding_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    vars.dock_id = imgui.dock_space_over_viewport(
        g,
        0,
        main_viewport_const(g),
        imgui.ImGuiDockNodeFlags_PassthruCentralNode
    )
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Left", null, NO_SAVED)
    imgui.end(g)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Right", null, NO_SAVED)
    imgui.end(g)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Up", null, NO_SAVED)
    imgui.end(g)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Down", null, NO_SAVED)
    imgui.end(g)
    return .Ok
}

docking_dockspace_passthru_padding_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    storage : u8[32]
    window :: get_window_by_ref(ctx, format_into(storage, "WindowOverViewport_%{08X}", viewport.id))
    dock_clear(ctx, "Left", "Up", "Right", "Down")

    // Empty dockspace has no padding.
    im_check(ctx, window != null)?
    host :: window or_return im_check(ctx, false)
    im_check_eq(ctx, cast[f32](host.hit_test_hole_offset[0]), 0)?
    im_check_eq(ctx, cast[f32](host.hit_test_hole_offset[1]), 0)?
    im_check_eq(ctx, cast[f32](host.hit_test_hole_size[0]), viewport.size.x)?
    im_check_eq(ctx, cast[f32](host.hit_test_hole_size[1]), viewport.size.y)?

    dock_into_id(ctx, get_id(ctx, "Left"), vars.dock_id, .Left, true)
    dock_into_id(ctx, get_id(ctx, "Up"), vars.dock_id, .Up, true)
    dock_into_id(ctx, get_id(ctx, "Right"), vars.dock_id, .Right, true)
    dock_into_id(ctx, get_id(ctx, "Down"), vars.dock_id, .Down, true)
    yield(ctx)

    // Dockspace with windows docked around it reduces central hole by their size + some padding.
    left_window :: get_window_by_ref(ctx, "Left") or_return im_check(ctx, false)
    up_window :: get_window_by_ref(ctx, "Up") or_return im_check(ctx, false)
    right_window :: get_window_by_ref(ctx, "Right") or_return im_check(ctx, false)
    down_window :: get_window_by_ref(ctx, "Down") or_return im_check(ctx, false)
    hole_offset :: f32.[cast[f32](host.hit_test_hole_offset[0]), cast[f32](host.hit_test_hole_offset[1])]
    hole_size :: f32.[cast[f32](host.hit_test_hole_size[0]), cast[f32](host.hit_test_hole_size[1])]
    im_check_gt(ctx, viewport.pos.x + hole_offset.x, left_window.pos.x + left_window.size.x)?
    im_check_gt(ctx, viewport.pos.y + hole_offset.y, up_window.pos.y + up_window.size.y)?
    im_check_lt(ctx, viewport.pos.x + hole_offset.x + hole_size.x, right_window.pos.x)?
    im_check_lt(ctx, viewport.pos.y + hole_offset.y + hole_size.y, down_window.pos.y)?
    return .Ok
}

// [SECTION] docking_preserve_docking_info

/** Test preserving docking information of closed windows. (#3716) */
docking_preserve_docking_info #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_preserve_docking_info", docking_preserve_docking_info_test),
        docking_tests_vars_showing(3)
    )
}

docking_preserve_docking_info_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DockingTestsGenericVars](ctx)

    window1 :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    window2 :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)
    dock_clear(ctx, "AAA", "BBB", "CCC")
    dock_into_id(ctx, get_id(ctx, "AAA"), vars.dock_space_id, .Left)
    dock_into(ctx, "BBB", "AAA")
    vars.show_window[0] = false
    yield(ctx, 3)
    dock_into(ctx, "CCC", "BBB", .Down)
    vars.show_window[0] = true
    yield(ctx, 3)
    im_check(ctx, window1.dock_id != 0)?
    im_check(ctx, window1.dock_id == window2.dock_id)?
    return .Ok
}

// [SECTION] docking_focus_from_menu

/** Test docked window focusing from the window/collapse menu. */
docking_focus_from_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_POPUP_TESTS_PORTED && imgui.WIDGETS_SELECTABLE_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_focus_from_menu", docking_focus_from_menu_test),
        docking_tests_vars_showing(3)
    )
}

docking_focus_from_menu_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    windows :: string.["//AAA", "//BBB", "//CCC"]
    dock_clear(ctx, "AAA", "BBB", "CCC")
    dock_into(ctx, "BBB", "AAA")
    dock_into(ctx, "CCC", "BBB")

    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        tree :: window.root_window_dock_tree or_return im_check(ctx, false)
        host_node :: tree.dock_node_as_host or_return im_check(ctx, false)
        item_click_id(ctx, imgui.dock_node_get_window_menu_button_id(host_node))
        set_ref(ctx, "//$FOCUSED")
        item_click(ctx, imgui.window_name(window))
        im_check(ctx, g.nav_window == window)?
    }
    return .Ok
}

// [SECTION] docking_focus_from_host

/** Test docked window focusing. */
docking_focus_from_host #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_POPUP_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_focus_from_host", docking_focus_from_host_test),
        docking_tests_vars_showing(2)
    )
}

docking_focus_from_host_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    windows :: string.["//AAA", "//BBB"]
    dock_clear(ctx, "AAA", "BBB")
    dock_into(ctx, "BBB", "AAA", .Right)

    // Test focusing window by clicking on it.
    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        mouse_set_viewport(ctx, window)
        mouse_move_to_pos(ctx, window_rect_center(window))
        mouse_click(ctx)
        im_check(ctx, g.nav_window == window)?
    }

    // Test focusing window by clicking its tab.
    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        item_click(ctx, imgui.window_name(window))
        im_check(ctx, g.nav_window == window)?
    }

    // Test focusing window by clicking empty space in its tab bar.
    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        tab_bar :: dock_node_tab_bar_of(window.dock_node) or_return im_check(ctx, false)
        bar_rect :: tab_bar.bar_rect
        mouse_set_viewport(ctx, window)
        mouse_move_to_pos(ctx, imgui.rect_get_center(&bar_rect) + f32.[imgui.rect_get_width(&bar_rect) * 0.4, 0.0])
        mouse_click(ctx)
        // ctx->MouseDragWithDelta(ImVec2(3.0f * (i % 2 == 0 ? -1.0f : +1.0f), 0.0f));
        im_check(ctx, g.nav_window == window)?
    }

    // Check whether collapse button interaction focuses window.
    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        // FIXME-TESTS: Standardize access to window/collapse menu ID (there are 6 instances in tests)
        node :: window.dock_node or_return im_check(ctx, false)
        item_click_id(ctx, imgui.dock_node_get_window_menu_button_id(node))
        key_press(ctx, key(.Escape))
        im_check(ctx, g.nav_window == window)?
    }

    // Check whether focus is maintained after splitter interaction.
    last_focused_window :: g.nav_window or_return im_check(ctx, false)

    root_dock :: last_focused_window.root_window_dock_tree or_return im_check(ctx, false)
    host_node :: root_dock.dock_node_as_host or_return im_check(ctx, false)
    storage : u8[96]
    splitter_id :: get_id(
        ctx,
        format_into(storage, "%/$$%/##Splitter", imgui.window_name(root_dock), cast[i32](host_node.id))
    )
    mouse_move_id(ctx, splitter_id)
    mouse_drag_with_delta(ctx, f32.[0.0, 10.0])
    /*
     * FIXME-TESTS: This would fail due to a bug (#3820): IMGUI_BROKEN_TESTS upstream checks g.NavWindow ==
     * last_focused_window here.
     */
    _ = last_focused_window
    return .Ok
}

// [SECTION] docking_focus_from_host_nav

/** Test docked window focusing using keyboard navigation (#8997) */
docking_focus_from_host_nav #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_POPUP_TESTS_PORTED && DRIVER_NAV_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_focus_from_host_nav", docking_focus_from_host_nav_test),
        docking_tests_vars_showing(3)
    )
}

docking_focus_from_host_nav_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    windows :: string.["//AAA", "//BBB", "//CCC"]
    dock_clear(ctx, "AAA", "BBB", "CCC")
    dock_into(ctx, "BBB", "AAA", .None)
    dock_into(ctx, "CCC", "AAA", .None)
    for i in 0..<windows.count {
        window :: get_window_by_ref(ctx, windows[i]) or_return im_check(ctx, false)
        window.nav_last_ids[0] = 0
        window.nav_last_ids[1] = 0
    }
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, windows[2]))?
    im_check_eq(ctx, g.nav_id, get_id(ctx, "//CCC/Button 1"))?

    key_press(ctx, imgui.ImGuiMod_Alt)
    key_press(ctx, key(.LeftArrow))
    key_press(ctx, key(.LeftArrow))
    key_press(ctx, key(.Space))
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, windows[0]))?
    // Test that NavInit has been performed on the newly appearing window
    im_check_eq(ctx, g.nav_id, get_id(ctx, "//AAA/Button 1"))?
    return .Ok
}

// [SECTION] docking_focus_nodes_1

/** Test dock node focused flag. Test with child window injected into host window */
docking_focus_nodes_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_focus_nodes_1",
            gui_func = docking_focus_nodes_1_gui,
            test_func = docking_focus_nodes_1_test,
        }
    )
}

docking_focus_nodes_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    vars.dock_id = imgui.get_id(g, "Dockspace")
    _ = imgui.dock_space(g, vars.dock_id, f32.[0.0, 0.0], imgui.ImGuiDockNodeFlags_PassthruCentralNode)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "A", null, NO_SAVED)
    imgui.end(g)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "B", null, NO_SAVED)
    imgui.end(g)
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "C", null, NO_SAVED)
    imgui.end(g)
    match imgui.dock_builder_get_central_node(g, vars.dock_id) {
        case Some(node) => {
            imgui.set_cursor_screen_pos(g, node.pos + f32.[10, 10])
            _ = imgui.begin_child(g, "InjectedChild", node.size - f32.[200, 20], imgui.ImGuiChildFlags_Borders)
            imgui.end_child(g)
        }
        case None => {}
    }
    imgui.end(g)
    return .Ok
}

docking_focus_nodes_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    window_resize(ctx, "Test Window", f32.[600.0, 600.0])
    dock_clear(ctx, "A", "B", "C")
    dock_into_id(ctx, get_id(ctx, "A"), vars.dock_id, .Left, true)
    dock_into_id(ctx, get_id(ctx, "B"), vars.dock_id, .Down, true)
    dock_into(ctx, "C", "B")
    window :: get_window_by_ref(ctx, "A") or_return im_check(ctx, false)
    window_child :: window_info(ctx, "Test Window/InjectedChild").window or_return im_check(ctx, false)
    window_node :: window.dock_node or_return im_check(ctx, false)
    node_root :: imgui.dock_node_get_root_node(window_node)
    node_split :: dock_node_child_of(node_root, 0)
    node_a :: dock_node_child_of(node_split, 0)
    node_central :: dock_node_child_of(node_split, 1)
    node_bc :: dock_node_child_of(node_root, 1)

    // Verify that only clicked node is focused.
    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "A"))
    mouse_click(ctx)
    im_check_eq(ctx, dock_node_is_focused(node_central), false)?
    im_check_eq(ctx, node_root.is_focused, false)?
    im_check_eq(ctx, dock_node_is_focused(node_split), false)?
    im_check_eq(ctx, dock_node_is_focused(node_a), true)?
    im_check_eq(ctx, dock_node_is_focused(node_bc), false)?

    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "B"))
    mouse_click(ctx)
    im_check_eq(ctx, dock_node_is_focused(node_central), false)?
    im_check_eq(ctx, node_root.is_focused, false)?
    im_check_eq(ctx, dock_node_is_focused(node_split), false)?
    im_check_eq(ctx, dock_node_is_focused(node_a), false)?
    im_check_eq(ctx, dock_node_is_focused(node_bc), true)?

    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "C"))
    mouse_click(ctx)
    im_check_eq(ctx, dock_node_is_focused(node_central), false)?
    im_check_eq(ctx, node_root.is_focused, false)?
    im_check_eq(ctx, dock_node_is_focused(node_split), false)?
    im_check_eq(ctx, dock_node_is_focused(node_a), false)?
    im_check_eq(ctx, dock_node_is_focused(node_bc), true)?

    // Clicking another node and then central node does not focus any other nodes.
    mouse_move_to_pos(ctx, window_rect_tr(window_child) + f32.[10.0, 10.0])
    mouse_click(ctx)
    im_check_eq(ctx, node_root.is_focused, false)?
    im_check_eq(ctx, dock_node_is_focused(node_split), false)?
    im_check_eq(ctx, dock_node_is_focused(node_a), false)?
    im_check_eq(ctx, dock_node_is_focused(node_bc), false)?
    // IMGUI_BROKEN_TESTS upstream, left out: clicking central node focuses it even with _PassthruCentralNode flag.

    // Clicking another node and then central node does not focus any other node flags.
    mouse_move_to_pos(ctx, get_window_titlebar_point(ctx, "C"))
    mouse_click(ctx)
    mouse_move_to_pos(ctx, window_rect_center(window_child))
    mouse_click(ctx)
    im_check_eq(ctx, node_root.is_focused, false)?
    im_check_eq(ctx, dock_node_is_focused(node_split), false)?
    im_check_eq(ctx, dock_node_is_focused(node_a), false)?
    im_check_eq(ctx, dock_node_is_focused(node_bc), false)?
    im_check_eq(ctx, dock_node_is_focused(node_central), false)?
    return .Ok
}

// [SECTION] docking_focus_nodes_nested

docking_focus_nodes_nested #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_focus_nodes_nested",
            gui_func = docking_focus_nodes_nested_gui,
            test_func = docking_focus_nodes_nested_test,
        }
    )
}

docking_focus_nodes_nested_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    _ = imgui.dock_space(g, imgui.get_id(g, "Dockspace1"))

    _ = imgui.begin(g, "A1", null, NO_SAVED)
    imgui.text(g, "SpacerSpacerSpacer-SpacerSpacerSpacer")
    imgui.text(g, "SpacerSpacerSpacer-SpacerSpacerSpacer")
    _ = imgui.dock_space(g, imgui.get_id(g, "Dockspace2"))
    imgui.end(g)
    _ = imgui.begin(g, "A2", null, NO_SAVED)
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.end(g)

    _ = imgui.begin(g, "B1", null, NO_SAVED)
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.text(g, "SpacerSpacerSpacer")
    _ = imgui.dock_space(g, imgui.get_id(g, "Dockspace3"))
    imgui.end(g)
    _ = imgui.begin(g, "B2", null, NO_SAVED)
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.end(g)

    _ = imgui.begin(g, "C1", null, NO_SAVED)
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.end(g)
    _ = imgui.begin(g, "C2", null, NO_SAVED)
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.text(g, "SpacerSpacerSpacer")
    imgui.end(g)

    imgui.end(g)
    return .Ok
}

docking_focus_nodes_nested_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_resize(ctx, "Test Window", f32.[600.0, 600.0])
    dock_clear(ctx, "A1", "A2", "B1", "B2", "C1", "C2")
    dock_into(ctx, "A1", "//Test Window/Dockspace1", .Left, true)
    dock_into(ctx, "A2", "//Test Window/Dockspace1", .Down, true)
    dock_into(ctx, "B1", "//A1/Dockspace2", .Left, true)
    dock_into(ctx, "B2", "//A1/Dockspace2", .Down, true)
    dock_into(ctx, "C1", "//B1/Dockspace3", .Left, true)
    // Very small node made us land over the splitter, which prior to 2022/10/24 was broken.
    dock_into(ctx, "C2", "//B1/Dockspace3", .Down, true)

    item_click(ctx, "A1")
    im_check(ctx, window_dock_node_is_focused(ctx, "A1") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "A2") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B2") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C2") == false)?

    item_click(ctx, "C1")
    im_check(ctx, window_dock_node_is_focused(ctx, "A1") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B1") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C1") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "A2") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B2") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C2") == false)?

    item_click(ctx, "A2")
    im_check(ctx, window_dock_node_is_focused(ctx, "A1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "A2") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B2") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C2") == false)?

    item_click(ctx, "B2")
    im_check(ctx, window_dock_node_is_focused(ctx, "A1") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C1") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "A2") == false)?
    im_check(ctx, window_dock_node_is_focused(ctx, "B2") == true)?
    im_check(ctx, window_dock_node_is_focused(ctx, "C2") == false)?
    return .Ok
}

// [SECTION] docking_tab_state

/** Test restoring dock tab state in independent and split windows. */
docking_tab_state #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_tab_state",
            gui_func = docking_tab_state_gui,
            test_func = docking_tab_state_test,
        },
        docking_tests_vars_showing(6)
    )
}

docking_tab_state_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    /*
     * FIXME-DOCKING
     * IMGUI_BROKEN_TESTS upstream, a note: very interestingly, without the DockMultiClear() and with
     * io.ConfigDockingAlwaysTabBar=true, we get a crash when running a "docking_tab_state", "docking_focus_from_host",
     * "docking_tab_state" sequence. Begin("CCC") -> BeginDocked() binds CCC to an HostWindow which wasn't active at
     * beginning of the frame, and it asserts in Begin(). Need to clarify into a simpler repro
     */
    if is_first_gui_frame(ctx) {
        dock_clear(ctx, "AAA", "BBB", "CCC", "DDD", "EEE", "FFF")
    }

    return docking_tests_generic_gui_func(ctx)
}

docking_tab_state_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DockingTestsGenericVars](ctx)
    window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    window_ddd :: get_window_by_ref(ctx, "DDD") or_return im_check(ctx, false)

    for variant in 0..<2 {
        log_info(ctx, "TEST CASE %", variant)
        dock_clear(ctx, "AAA", "BBB", "CCC", "DDD", "EEE", "FFF")

        if variant == 1 {
            dock_into(ctx, "DDD", "AAA", .Right)
        }
        dock_into(ctx, "BBB", "AAA")
        dock_into(ctx, "CCC", "BBB")
        dock_into(ctx, "EEE", "DDD")
        dock_into(ctx, "FFF", "EEE")

        tab_bar_aaa := dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        tab_bar_ddd := dock_node_tab_bar_of(window_ddd.dock_node) or_return im_check(ctx, false)

        // Rearrange tabs and set active tab.
        item_drag_and_drop(ctx, "CCC/#TAB", "AAA/#TAB")
        item_drag_and_drop(ctx, "DDD/#TAB", "FFF/#TAB")
        item_click(ctx, "AAA/#TAB")
        item_click(ctx, "FFF/#TAB")

        // Verify initial order.
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar_aaa, "CCC", "AAA", "BBB"))?
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar_ddd, "EEE", "FFF", "DDD"))?

        im_check(ctx, tab_bar_aaa.visible_tab_contents_id == tab_bar_tab_id_at(tab_bar_aaa, 1))?
        im_check(ctx, tab_bar_ddd.visible_tab_contents_id == tab_bar_tab_id_at(tab_bar_ddd, 1))?

        // Hide and show all windows.
        docking_tests_generic_vars_set_show_windows(vars, 7, false)
        yield(ctx, 2)
        docking_tests_generic_vars_set_show_windows(vars, 7, true)
        yield(ctx, 2)

        // Verify tab order is preserved.
        tab_bar_aaa = dock_node_tab_bar_of(window_aaa.dock_node) or_return im_check(ctx, false)
        tab_bar_ddd = dock_node_tab_bar_of(window_ddd.dock_node) or_return im_check(ctx, false)
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar_aaa, "CCC", "AAA", "BBB"))?
        im_check(ctx, tab_bar_compare_order(ctx, tab_bar_ddd, "EEE", "FFF", "DDD"))?

        /*
         * Verify active window is preserved.
         * FIXME-TESTS: This fails due to a bug: under IMGUI_BROKEN_TESTS upstream, left out.
         */
    }
    return .Ok
}

// [SECTION] docking_undock_simple

/** Test dock node retention when second window in two-way split is undocked. */
docking_undock_simple #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_undock_simple", docking_undock_simple_test),
        docking_tests_vars_showing(2)
    )
}

docking_undock_simple_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window0 :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    window1 :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)
    dock_clear(ctx, "AAA", "BBB")
    dock_into(ctx, "BBB", "AAA", .Right)
    im_check(ctx, window0.dock_node != null)?
    im_check(ctx, window1.dock_node != null)?
    original_node :: dock_node_parent_of(window0.dock_node)
    undock_window(ctx, "BBB")
    // Undocking BBB keeps a parent dock node in AAA
    im_check(ctx, window0.dock_node == original_node)?
    // Undocked window
    im_check(ctx, window_is_undocked_or_standalone(window1))?
    return .Ok
}

// [SECTION] docking_undock_large

/** Test undocking window from dockspace covering entire window. */
docking_undock_large #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_undock_large",
            gui_func = docking_undock_large_gui,
            test_func = docking_undock_large_test,
        }
    )
}

docking_undock_large_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    dockspace_id :: imgui.dock_space_over_viewport(
        g,
        0,
        main_viewport_const(g),
        imgui.ImGuiDockNodeFlags_PassthruCentralNode
    )
    imgui.set_next_window_dock_id(g, dockspace_id, .Appearing)
    _ = imgui.begin(g, "Window 1", null, NO_SAVED)
    imgui.text(g, "This is window 1")
    imgui.end(g)
    return .Ok
}

docking_undock_large_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    main_viewport :: imgui.get_main_viewport(g) or_return im_check(ctx, false)
    monitor :: imgui.get_viewport_platform_monitor(g, main_viewport) or_return im_check(ctx, false)
    window :: get_window_by_ref(ctx, "Window 1") or_return im_check(ctx, false)
    im_check(ctx, window.dock_node != null)?

    initial_size :: main_viewport.size
    im_check(ctx, window.size.x == initial_size.x)?
    im_check(ctx, window.size.y == initial_size.y)?

    // Undock
    item_drag_with_delta(ctx, "Window 1/#TAB", f32.[imgui.get_font_size(g) * 3, imgui.get_font_size(g) * 3])
    im_check(ctx, window_is_undocked_or_standalone(window))?

    expect_size : imgui.ImVec2
    min_size :: main_viewport.size * f32.[0.90, 0.90]
    if (ctx.ui_context.io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
        // Viewport can be bigger than main viewport, but no larger than containing monitor
        expect_size = linalg_min(linalg_max(window.size, min_size), monitor.work_size)
    }
    else {
        // Always smaller than main viewport
        expect_size = min_size
    }

    im_check(ctx, window.size.x <= expect_size.x)?
    im_check(ctx, window.size.y <= expect_size.y)?
    return .Ok
}

/** ImMin on vectors. */
linalg_min :: fn(a : imgui.ImVec2, b : imgui.ImVec2) -> imgui.ImVec2 {
    return f32.[min(a.x, b.x), min(a.y, b.y)]
}

/** ImMax on vectors. */
linalg_max :: fn(a : imgui.ImVec2, b : imgui.ImVec2) -> imgui.ImVec2 {
    return f32.[max(a.x, b.x), max(a.y, b.y)]
}

// [SECTION] docking_undock_from_dockspace_size

/** Test that undocking a whole _node_ doesn't lose/reset size */
docking_undock_from_dockspace_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_undock_from_dockspace_size",
            gui_func = docking_undock_from_dockspace_size_gui,
            test_func = docking_undock_from_dockspace_size_test,
        },
        docking_tests_vars_showing(2)
    )
}

docking_undock_from_dockspace_size_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if is_first_test_frame(ctx) {
        dockspace_id :: get_id(ctx, "//Test Window/dockspace")
        imgui.dock_builder_remove_node(g, dockspace_id)
        _ = imgui.dock_builder_add_node(g, dockspace_id, imgui.ImGuiDockNodeFlags_DockSpace)
        imgui.dock_builder_dock_window(g, "AAA", dockspace_id)
        imgui.dock_builder_dock_window(g, "BBB", dockspace_id)
    }
    return docking_tests_generic_gui_func(ctx)
}

docking_undock_from_dockspace_size_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    dockspace_id :: get_id(ctx, "//Test Window/dockspace")

    window_a :: imgui.find_window_by_name(g, "AAA") or_return im_check(ctx, false)
    window_b :: imgui.find_window_by_name(g, "BBB") or_return im_check(ctx, false)
    window_a_size_old :: window_a.size
    window_b_size_old :: window_b.size
    im_check_eq(ctx, dock_node_id_of(window_a.dock_node), dockspace_id)?

    undock_node(ctx, dockspace_id)

    im_check(ctx, window_a.dock_node != null)?
    im_check(ctx, window_b.dock_node != null)?
    im_check(ctx, window_a.dock_node == window_b.dock_node)?
    // Actually undocked?
    im_check_ne(ctx, dock_node_id_of(window_a.dock_node), dockspace_id)?
    window_a_size_new :: window_a.size
    window_b_size_new :: window_b.size
    node_a :: window_a.dock_node or_return im_check(ctx, false)
    im_check_eq(ctx, node_a.size, window_b_size_new)?
    im_check_eq(ctx, window_a_size_old, window_a_size_new)?
    im_check_eq(ctx, window_b_size_old, window_b_size_new)?
    return .Ok
}

// [SECTION] docking_undock_focus_retention

/*
 * Test focus retention during undocking when new window appears.
 *  "Dock A and B, when A is visible it also shows NON-child A2.
 *  "Focus B, undock B -> verify that while dragging B it stays focused, even thought A2 just appears. (#3392)"
 */
docking_undock_focus_retention #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && DRIVER_MOUSE_FRAMES_AS_ENGINE)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_undock_focus_retention",
            gui_func = docking_undock_focus_retention_gui,
            test_func = docking_undock_focus_retention_test,
        }
    )
}

docking_undock_focus_retention_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[200, 100])
    if imgui.begin(g, "Window A", null, NO_SAVED) {
        imgui.text_unformatted(g, "lorem ipsum")

        _ = imgui.begin(g, "Window A2", null, NO_SAVED)
        imgui.text_unformatted(g, "lorem ipsum")
        imgui.end(g)
    }
    imgui.end(g)

    imgui.set_next_window_size(g, f32.[200, 100])
    _ = imgui.begin(g, "Window B", null, NO_SAVED)
    imgui.text_unformatted(g, "lorem ipsum")
    imgui.end(g)
    return .Ok
}

docking_undock_focus_retention_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    window_collapse(ctx, "Window A", false)
    dock_clear(ctx, "Window A", "Window B")
    window_b :: get_window_by_ref(ctx, "Window B") or_return im_check(ctx, false)
    window_a2 :: get_window_by_ref(ctx, "Window A2") or_return im_check(ctx, false)

    // Window A2 is visible when all windows are undocked.
    im_check(ctx, window_a2.active)?
    window_focus(ctx, "Window A")
    dock_into(ctx, "Window B", "Window A")

    // Window A2 gets hidden when Window B is docked as it becomes the active window in the dock.
    im_check(ctx, !window_a2.active)?

    /*
     * Undock Window B.
     * FIXME-TESTS: This block is a slightly modified version of the UndockWindow() code which itself is using
     * ItemDragWithDelta(), we cannot use UndockWindow() only because we perform our checks in the middle of the
     * operation.
     */
    {
        if !g.io.config_docking_with_shift {
            // Disable docking
            key_down(ctx, imgui.ImGuiMod_Shift)
        }
        mouse_move_id(ctx, window_b.tab_id, ImGuiTestOpFlags_NoCheckHoveredId)
        mouse_down(ctx, .Left)

        h :: window_b.title_bar_height
        mouse_move_to_pos(ctx, g.io.mouse_pos + (f32.[h, h] * -2))
        yield(ctx)

        // Window A2 becomes visible during undock operation, but does not capture focus.
        im_check(ctx, window_a2.active)?
        im_check(ctx, g.moving_window == window_b)?
        im_check(ctx, focus_order_last(g) == window_b)?

        mouse_up(ctx, .Left)
        if !g.io.config_docking_with_shift {
            key_up(ctx, imgui.ImGuiMod_Shift)
        }
    }
    return .Ok
}

// [SECTION] docking_sizing_1

/** Test resizing */
docking_sizing_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_sizing_1",
            gui_func = docking_sizing_1_gui,
            test_func = docking_sizing_1_test,
        },
        DockingTestsGenericVars.{}
    )
}

docking_sizing_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingTestsGenericVars](ctx)

    // dockMainId, dockTopRightId, dockTopLeftId, dockDownId
    dock_main_id :: &vars.nodes_id[0]
    dock_top_right_id :: &vars.nodes_id[1]
    dock_top_left_id :: &vars.nodes_id[2]
    dock_down_id :: &vars.nodes_id[3]

    if ctx.first_gui_frame {
        root_id : imgui.ImGuiID
        dock_main_id^ = imgui.get_id(g, "Test Node")
        root_id = dock_main_id^
        imgui.dock_builder_remove_node(g, dock_main_id^)
        _ = imgui.dock_builder_add_node(g, dock_main_id^, imgui.ImGuiDockNodeFlags_CentralNode)
        imgui.dock_builder_set_node_pos(g, dock_main_id^, main_viewport_pos(g) + f32.[20, 20])
        imgui.dock_builder_set_node_size(g, dock_main_id^, f32.[1000, 500])

        _ = imgui.dock_builder_split_node(g, dock_main_id^, .Right, 0.20, dock_top_right_id, dock_main_id)
        _ = imgui.dock_builder_split_node(g, dock_main_id^, .Left, 0.20 / 0.80 + 0.002, dock_top_left_id, dock_main_id)
        _ = imgui.dock_builder_split_node(g, dock_main_id^, .Down, 0.20, dock_down_id, dock_main_id)
        imgui.dock_builder_dock_window(g, "dockMainId", dock_main_id^)
        imgui.dock_builder_dock_window(g, "dockTopRightId", dock_top_right_id^)
        imgui.dock_builder_dock_window(g, "dockTopLeftId", dock_top_left_id^)
        imgui.dock_builder_dock_window(g, "dockDownId", dock_down_id^)
        imgui.dock_builder_finish(g, root_id)
    }

    /*
     * FIXME-TESTS: DockBuilderDockWindow() doesn't work on windows that haven't been created and use
     * ImGuiWindowFlags_NoSavedSettings Upstream reads it into a function static once; the style isn't changed while the
     * test runs
     */
    docking_separator_size :: imgui.get_style(g).docking_separator_size
    {
        _ = imgui.begin(g, "dockMainId", null, NO_SAVED * 0)
        sz :: imgui.get_window_size(g)
        // if (ctx->FirstGuiFrame) // FIXME-DOCK: window size will be pulled from last settings until node appears
        if vars.step == 1 {
            im_check(ctx, imgui.get_window_dock_id(g) == dock_main_id^)?
            im_check_no_ret(ctx, abs(sz.x - (1000 - 200 - 200)) <= docking_separator_size * 2)
            im_check_no_ret(ctx, abs(sz.y - (500 - 100)) <= docking_separator_size * 2)
        }
        if vars.step == 2 {
            im_check_no_ret(ctx, abs(sz.x - (1000 - 300 - 300)) <= docking_separator_size * 2)
            im_check_no_ret(ctx, abs(sz.y - (400 - 100)) <= docking_separator_size * 2)
        }
        imgui.text(g, "(%{.1},%{.1})", sz.x, sz.y)
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "dockTopRightId", null, NO_SAVED * 0)
        sz :: imgui.get_window_size(g)
        // if (ctx->FirstGuiFrame) // FIXME-DOCK: window size will be pulled from last settings until node appears
        if vars.step == 1 {
            im_check(ctx, imgui.get_window_dock_id(g) == dock_top_right_id^)?
            im_check_no_ret(ctx, abs(sz.x - 200) <= docking_separator_size * 2)
            im_check_no_ret(ctx, abs(sz.y - 500) <= docking_separator_size * 2)
        }
        if vars.step == 2 {
            /*
             * IMGUI_BROKEN_TESTS upstream, left out: ImFabs(sz.x - 100) <= docking_separator_size * 2 (Docking size
             * application is depth-first, so L|C|R will not resize neatly yet)
             */
            im_check_no_ret(ctx, abs(sz.y - 400) <= docking_separator_size * 2)
        }
        imgui.text(g, "(%{.1},%{.1})", sz.x, sz.y)
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "dockTopLeftId", null, NO_SAVED * 0)
        sz :: imgui.get_window_size(g)
        // if (ctx->FirstGuiFrame) // FIXME-DOCK: window size will be pulled from last settings until node appears
        if vars.step == 1 {
            im_check(ctx, imgui.get_window_dock_id(g) == dock_top_left_id^)?
            im_check_no_ret(ctx, (sz.x - 200) <= docking_separator_size * 2)
            im_check_no_ret(ctx, (sz.y - 500) <= docking_separator_size * 2)
        }
        if vars.step == 2 {
            /*
             * IMGUI_BROKEN_TESTS upstream, left out: (sz.x - 100) <= docking_separator_size * 2 (Docking size
             * application is depth-first, so L|C|R will not resize neatly yet)
             */
            im_check_no_ret(ctx, (sz.y - 400) <= docking_separator_size * 2)
        }
        imgui.text(g, "(%{.1},%{.1})", sz.x, sz.y)
        imgui.end(g)
    }
    {
        _ = imgui.begin(g, "dockDownId", null, NO_SAVED * 0)
        sz :: imgui.get_window_size(g)
        // if (ctx->FirstGuiFrame) // FIXME-DOCK: window size will be pulled from last settings until node appears
        if vars.step == 1 {
            im_check(ctx, imgui.get_window_dock_id(g) == dock_down_id^)?
            im_check_no_ret(ctx, (sz.y - 100) <= docking_separator_size * 2)
        }
        if vars.step == 2 {
            im_check_no_ret(ctx, (sz.y - 100) <= docking_separator_size * 2)
        }

        imgui.text(g, "(%{.1},%{.1})", sz.x, sz.y)
        imgui.end(g)
    }
    return .Ok
}

docking_sizing_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingTestsGenericVars](ctx)
    vars.step = 0
    yield(ctx, 2)

    vars.step = 1
    main_node :: imgui.dock_builder_get_node(g, vars.nodes_id[0]) or_return im_check(ctx, false)
    root_node :: imgui.dock_node_get_root_node(main_node)
    host_window :: root_node.host_window or_return im_check(ctx, false)
    im_check_eq(ctx, host_window.size, f32.[1000, 500])?
    yield(ctx, 2)

    vars.step = 0
    set_ref(ctx, imgui.window_name(host_window))
    window_resize(ctx, "", f32.[800, 400])
    vars.step = 2
    yield(ctx, 2)
    return .Ok
}

// [SECTION] docking_split_payload

/** Test transferring full node payload, even with hidden windows. */
docking_split_payload #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        docking_tests_generic_test("docking_split_payload", docking_split_payload_test),
        docking_tests_vars_showing(3)
    )
}

docking_split_payload_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingTestsGenericVars](ctx)
    window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    window_bbb :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)
    window_ccc :: get_window_by_ref(ctx, "CCC") or_return im_check(ctx, false)

    /*
     * Test variants:
     * BBB | CCC
     * Hide BBB
     * Dock CCC into AAA (0) or dockspace (1)
     * Undock CCC (2, 3)
     * Show BBB
     */
    for variant in 0..<4 {
        // Upstream sets ctx->Test->ArgVariant = variant here, which only shows in its UI
        vars.show_dockspace = (variant & 1) != 0
        docking_tests_generic_vars_set_show_windows(vars, 3, true)
        log_info(ctx, "TEST CASE: %", variant)
        dock_clear(ctx, "AAA", "BBB", "CCC")
        // BBB | CCC
        dock_into(ctx, "BBB", "CCC", .Left)
        // Hide BBB
        vars.show_window[1] = false
        yield(ctx)

        dock_dest :: if vars.show_dockspace { vars.dock_space_id } else { window_aaa.id }
        /*
         * IMGUI_BROKEN_TESTS upstream, left out: ctx->DockInto("CCC", dock_dest) (FIXME-TESTS: Docking from single
         * visible tab (part of a hidden iceberg of node) and docking from collapse button do not behave the same the
         * moment. This currently will undock CCC away from the hidden nodes, which is incorrect but desirable as
         * currently single-window-in-node have various regression compared to single-window.)
         */
        dock_into_id(ctx, window_ccc.dock_id, dock_dest)

        // Undock CCC with hidden BBB.
        if variant >= 2 {
            undock_window(ctx, "CCC")
        }

        /*
         * variant 0: (BBB) | AAA
         * variant 1: [ (BBB) | CCC ]   node CCC is central
         * variant 2: (BBB) | AAA + CCC
         * variant 3: [ ]  + (BBB) | CCC  desirable but currently BBB is simply undocked
         */
        // Show BBB
        vars.show_window[1] = true
        yield(ctx)

        if variant == 0 {
            // variant 0: (BBB) | AAA, CCC ----> BBB | AAA, CCC
            aaa_node :: window_aaa.dock_node or_return im_check(ctx, false)
            root_node :: imgui.dock_node_get_root_node(aaa_node)
            child_0 :: root_node.child_nodes[0] or_return im_check(ctx, false)
            child_1 :: root_node.child_nodes[1] or_return im_check(ctx, false)
            im_check_eq(ctx, child_0.windows.count, 1)?
            im_check_eq(ctx, child_0.id, window_bbb.dock_id)?
            im_check_eq(ctx, child_1.windows.count, 2)?
            im_check_eq(ctx, child_1.id, window_aaa.dock_id)?
            im_check_eq(ctx, child_1.id, window_ccc.dock_id)?
        }
        else if variant == 1 {
            // variant 1: [ (BBB) | CCC ] ----> [ BBB | CCC ]
            ccc_node :: window_ccc.dock_node or_return im_check(ctx, false)
            root_node :: imgui.dock_node_get_root_node(ccc_node)
            im_check(ctx, imgui.dock_node_is_dock_space(root_node))?
            child_0 :: root_node.child_nodes[0] or_return im_check(ctx, false)
            child_1 :: root_node.child_nodes[1] or_return im_check(ctx, false)
            im_check_eq(ctx, child_0.windows.count, 1)?
            im_check_eq(ctx, child_0.id, window_bbb.dock_id)?
            im_check_eq(ctx, child_1.windows.count, 1)?
            im_check_eq(ctx, child_1.id, window_ccc.dock_id)?
            im_check(ctx, imgui.dock_node_is_central_node(child_1))?
        }
        else if variant == 2 {
            // variant 2: (BBB) | AAA + CCC ----> BBB | AAA + CCC
            aaa_node :: window_aaa.dock_node or_return im_check(ctx, false)
            root_node :: imgui.dock_node_get_root_node(aaa_node)
            child_0 :: root_node.child_nodes[0] or_return im_check(ctx, false)
            child_1 :: root_node.child_nodes[1] or_return im_check(ctx, false)
            im_check_eq(ctx, child_0.id, window_bbb.dock_id)?
            im_check_eq(ctx, child_1.id, window_aaa.dock_id)?
            // !=
            im_check_ne(ctx, child_1.id, window_ccc.dock_id)?
        }
        else {
            /*
             * variant 3: [ ]  + BBB | CCC  desirable but current [ BBB | ... ] + CCC
             * DockNode of dockspace is left empty
             */
            root_node :: imgui.dock_builder_get_node(g, dock_dest) or_return im_check(ctx, false)
            im_check(ctx, imgui.dock_node_is_dock_space(root_node))?
            /*
             * IMGUI_BROKEN_TESTS upstream, left out: what's expected (the dockspace empty, BBB | CCC on their own).
             * Current
             */
            im_check(ctx, root_node.child_nodes[0] != null)?
            im_check(ctx, dock_node_id_of(root_node.child_nodes[0]) == window_bbb.dock_id)?
            im_check(ctx, window_ccc.dock_id == 0)?
        }
    }
    return .Ok
}

// [SECTION] docking_window_appearing

/** docking_window_appearing's variables. */
DockingWindowAppearingVars :: struct {
    show_aaa              : bool,
    show_bbb              : bool,
    appearing_aaa         : i32,
    appearing_bbb         : i32,
    with_window_appending : bool,
    set_next_bbb_dock_id  : imgui.ImGuiID,
}

/** Test transferring full node payload, even with hidden windows. */
docking_window_appearing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_window_appearing",
            gui_func = docking_window_appearing_gui,
            test_func = docking_window_appearing_test,
        },
        DockingWindowAppearingVars.{}
    )
}

docking_window_appearing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingWindowAppearingVars](ctx)
    if vars.show_aaa {
        imgui.set_next_window_size(g, f32.[300, 100], .Appearing)
        if imgui.begin(g, "AAA") {
            if imgui.is_window_appearing(g) {
                vars.appearing_aaa += 1
            }
            imgui.text_unformatted(g, "AAA")
            imgui.text(g, "AppearingCount: %, DockNode: %{x}", vars.appearing_aaa, imgui.get_window_dock_id(g))
        }
        imgui.end(g)
        if vars.with_window_appending {
            _ = imgui.begin(g, "AAA")
            imgui.text(g, "(appending)")
            imgui.end(g)
        }
    }
    if vars.show_bbb {
        if vars.set_next_bbb_dock_id != 0 {
            imgui.set_next_window_dock_id(g, vars.set_next_bbb_dock_id, .Appearing)
            vars.set_next_bbb_dock_id = 0
        }
        imgui.set_next_window_size(g, f32.[300, 100], .Appearing)
        ret :: imgui.begin(g, "BBB")
        appearing :: imgui.is_window_appearing(g)
        log_debug(ctx, "BBB ret % appearing %", ret, appearing)
        // if (ImGui::Begin("BBB"))// {} // FIXME: Try with and without
        if ret {
            if appearing {
                vars.appearing_bbb += 1
            }
            imgui.text_unformatted(g, "BBB")
            imgui.text(g, "AppearingCount: %, DockNode: %{x}", vars.appearing_bbb, imgui.get_window_dock_id(g))
        }
        imgui.end(g)
        if vars.with_window_appending {
            _ = imgui.begin(g, "BBB")
            imgui.text(g, "(appending)")
            imgui.end(g)
        }
    }
    imgui.set_next_window_size(g, f32.[300, 100], .Appearing)
    _ = imgui.begin(g, "CCC")
    imgui.text_unformatted(g, "CCC")
    imgui.end(g)
    return .Ok
}

/** Upstream's reappear_window lambda: hide a window two frames, then show it two. */
reappear_window :: fn(ctx : ptr[mut ImGuiTestContext], show_window : ptr[mut bool]) {
    show_window^ = false
    yield(ctx, 2)
    show_window^ = true
    yield(ctx, 2)
}

docking_window_appearing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DockingWindowAppearingVars](ctx)
    for variant in 0..<2 {
        vars.show_aaa = false
        vars.show_bbb = false
        vars.with_window_appending = (variant == 1)
        vars.appearing_aaa = 0
        vars.appearing_bbb = 0
        log_info(ctx, "WithWindowAppending = %", vars.with_window_appending)

        dock_clear(ctx, "AAA", "BBB", "CCC")

        // Not docked
        vars.show_aaa = true
        yield(ctx, 2)
        im_check_eq(ctx, vars.appearing_aaa, 1)?
        vars.show_bbb = true
        yield(ctx, 2)
        im_check_eq(ctx, vars.appearing_bbb, 1)?

        // Docked as tabs
        dock_into(ctx, "BBB", "AAA")
        im_check_eq(ctx, vars.appearing_aaa, 1)?
        im_check_eq(ctx, vars.appearing_bbb, 1)?
        reappear_window(ctx, &vars.show_bbb)
        im_check_eq(ctx, vars.appearing_bbb, 2)?

        // Docked as splits
        dock_clear(ctx, "AAA", "BBB")
        im_check_eq(ctx, vars.appearing_aaa, 1)?
        im_check_eq(ctx, vars.appearing_bbb, 2)?
        // IM_SUSPEND_TESTFUNC();
        dock_into(ctx, "BBB", "AAA", .Right)
        im_check_eq(ctx, vars.appearing_aaa, 1)?
        im_check_eq(ctx, vars.appearing_bbb, 2)?
        reappear_window(ctx, &vars.show_bbb)
        im_check_eq(ctx, vars.appearing_aaa, 1)?
        // <---
        im_check_eq(ctx, vars.appearing_bbb, 3)?

        // Docked using SetNextWindowDockID()
        window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
        vars.set_next_bbb_dock_id = window_aaa.dock_id
        vars.show_bbb = false
        dock_clear(ctx, "AAA", "BBB", "CCC")
        dock_into(ctx, "CCC", "AAA")
        reappear_window(ctx, &vars.show_bbb)
        im_check_eq(ctx, vars.appearing_bbb, 4)?

        // Switching tabs
        window_focus(ctx, "AAA")
        yield(ctx)
        im_check_eq(ctx, vars.appearing_aaa, 2)?
    }
    return .Ok
}

// [SECTION] docking_window_appearing_layout

/** docking_window_appearing_layout's variables. */
DockingWindowAppearingVars2 :: struct {
    show_aaa        : bool,
    show_bbb        : bool,
    log             : bool,
    swap_show_order : bool,
    pos_a           : imgui.ImVec2,
    pos_b           : imgui.ImVec2,
    size_a          : imgui.ImVec2,
    size_b          : imgui.ImVec2,
}

/*
 * Test reappearing windows and how they affect layout of the other windows across frames
 * Among other things, this test how DockContextBindNodeToWindow() calls DockNodeTreeUpdatePosSize() to evaluate
 * upcoming node pos/size mid-frame (improved 2021-12-02)
 */
docking_window_appearing_layout #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_window_appearing_layout",
            gui_func = docking_window_appearing_layout_gui,
            test_func = docking_window_appearing_layout_test,
        },
        DockingWindowAppearingVars2.{}
    )
}

docking_window_appearing_layout_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingWindowAppearingVars2](ctx)

    for n in 0..<2 {
        if vars.show_aaa && ((vars.swap_show_order == false && n == 0) || (vars.swap_show_order == true && n == 1)) {
            _ = imgui.begin(g, "AAA")
            imgui.text_unformatted(g, "AAA")
            vars.pos_a = imgui.get_window_pos(g)
            vars.size_a = imgui.get_window_size(g)
            imgui.text(
                g,
                "Pos (%{.1},%{.1}) Size (%{.1},%{.1})",
                vars.pos_a.x,
                vars.pos_a.y,
                vars.size_a.x,
                vars.size_a.y
            )
            if vars.log {
                log_info(ctx, "AAA Size (%{.1},%{.1})", vars.size_a.x, vars.size_a.y)
            }
            imgui.end(g)
        }
        if vars.show_bbb && ((vars.swap_show_order == true && n == 0) || (vars.swap_show_order == false && n == 1)) {
            _ = imgui.begin(g, "BBB")
            imgui.text_unformatted(g, "BBB")
            vars.pos_b = imgui.get_window_pos(g)
            vars.size_b = imgui.get_window_size(g)
            imgui.text(
                g,
                "Pos (%{.1},%{.1}) Size (%{.1},%{.1})",
                vars.pos_b.x,
                vars.pos_b.y,
                vars.size_b.x,
                vars.size_b.y
            )
            if vars.log {
                log_info(ctx, "BBB Size (%{.1},%{.1})", vars.size_b.x, vars.size_b.y)
            }
            imgui.end(g)
        }
    }
    return .Ok
}

docking_window_appearing_layout_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockingWindowAppearingVars2](ctx)
    vars.show_aaa = true
    vars.show_bbb = true
    dock_clear(ctx, "AAA", "BBB")
    window_resize(ctx, "AAA", f32.[400, 800])
    window_resize(ctx, "BBB", f32.[400, 800])
    dock_into(ctx, "BBB", "AAA", .Down)

    window_aaa :: get_window_by_ref(ctx, "AAA") or_return im_check(ctx, false)
    window_bbb :: get_window_by_ref(ctx, "BBB") or_return im_check(ctx, false)

    vars.log = true

    // Test both submission orders
    for variant in 0..<2 {
        vars.swap_show_order = (variant == 1)
        log_debug(ctx, "Variant %", variant)
        im_check(ctx, vars.size_a.x == 400 && vars.size_a.y <= 400)?
        im_check(ctx, vars.size_b.x == 400 && vars.size_b.y <= 400)?

        // Hiding AAA (top)
        log_debug(ctx, "Hide AAA")
        vars.show_aaa = false
        yield(ctx)
        im_check_no_ret(ctx, vars.size_b.y <= 400)
        yield(ctx)
        im_check_no_ret(ctx, vars.size_b.y == 800)

        // Showing AAA (top)
        log_debug(ctx, "Show AAA")
        vars.show_aaa = true
        // Zealously clear trace of old size to further test that it will be recalculated
        node_aaa :: imgui.dock_builder_get_node(g, window_aaa.dock_id) or_return im_check(ctx, false)
        node_aaa.size = f32.[666.0, 666.0]
        vars.size_a = node_aaa.size
        window_aaa.size_full = vars.size_a
        window_aaa.size = window_aaa.size_full
        yield(ctx)
        im_check_no_ret(ctx, vars.size_a.y <= 400)
        // Behavior changed/fixed on 2021/12/02
        im_check_no_ret(ctx, vars.size_b.y == 800)
        yield(ctx)
        im_check_no_ret(ctx, vars.size_a.y <= 400)
        im_check_no_ret(ctx, vars.size_b.y <= 400)

        // Hiding BBB (bottom)
        log_debug(ctx, "Hide BBB")
        vars.show_bbb = false
        yield(ctx)
        im_check_no_ret(ctx, vars.size_a.y <= 400)
        yield(ctx)
        im_check_no_ret(ctx, vars.size_a.y == 800)

        // Showing BBB (bottom)
        log_debug(ctx, "Show BBB")
        vars.show_bbb = true
        // Zealously clear trace of old size to further test that it will be recalculated
        node_bbb :: imgui.dock_builder_get_node(g, window_bbb.dock_id) or_return im_check(ctx, false)
        node_bbb.size = f32.[666.0, 666.0]
        vars.size_b = node_bbb.size
        window_bbb.size_full = vars.size_b
        window_bbb.size = window_bbb.size_full
        yield(ctx)
        // Behavior changed/fixed on 2021/12/02
        im_check_no_ret(ctx, vars.size_a.y == 800)
        im_check_no_ret(ctx, vars.size_b.y <= 400)
        yield(ctx)
        im_check_no_ret(ctx, vars.size_a.y <= 400)
        im_check_no_ret(ctx, vars.size_b.y <= 400)
    }
    return .Ok
}

// [SECTION] docking_popup_parent

/** Test an edge case with FindBlockingModal() requiring ParentWindowInBeginStack to be set (#5401) */
docking_popup_parent #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "docking", name = "docking_popup_parent", gui_func = docking_popup_parent_gui}
    )
}

docking_popup_parent_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    dockspace_id :: imgui.get_id(g, "RootDockspace")
    if is_first_gui_frame(ctx) {
        imgui.dock_builder_remove_node(g, dockspace_id)
        _ = imgui.dock_space(g, dockspace_id)
        node_1 : imgui.ImGuiID = 0
        node_2 :: imgui.dock_builder_split_node(g, dockspace_id, .Right, 0.42, null, &node_1)
        imgui.dock_builder_dock_window(g, "WindowWithPopup", node_1)
        imgui.dock_builder_dock_window(g, "WindowAfterPopup", node_2)
        imgui.dock_builder_finish(g, dockspace_id)
    }
    else {
        _ = imgui.dock_space(g, dockspace_id)
    }
    // Root Window
    imgui.end(g)

    _ = imgui.begin(g, "WindowWithPopup")
    if !imgui.is_popup_open(g, "popup") {
        _ = imgui.open_popup(g, "popup")
    }
    if imgui.begin_popup_modal(g, "popup") {
        imgui.end_popup(g)
    }

    imgui.end(g)

    // Crash occurred here (see #5401)
    _ = imgui.begin(g, "WindowAfterPopup")
    imgui.end(g)
    return .Ok
}

// [SECTION] docking_dockspace_tab_amend

/** docking_dockspace_tab_amend's variables. */
DockspaceTabButtonVars :: struct {
    dock_id : imgui.ImGuiID,
    button_clicks : i32,
}

/**
 * Test DockNodeBeginAmendTabBar() and TabItemButton() use with a dockspace. (#5515) It docks the demo window, and
 * opens its Tools menu's Metrics window.
 */
docking_dockspace_tab_amend #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_POPUP_TESTS_PORTED && DEMO_PORTED && imgui.IMGUI_METRICS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "docking",
            name = "docking_dockspace_tab_amend",
            gui_func = docking_dockspace_tab_amend_gui,
            test_func = docking_dockspace_tab_amend_test,
        },
        DockspaceTabButtonVars.{}
    )
}

docking_dockspace_tab_amend_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockspaceTabButtonVars](ctx)
    vars.dock_id = imgui.dock_space_over_viewport(g)
    window_demo :: get_window_by_ref(ctx, "//Dear ImGui Demo")
    im_check_silent(ctx, window_demo != null)?
    demo :: window_demo or_return .Ok

    /*
     * FIXME: It can be confusing which dock node we are supposed to use. While under normal circumstances using
     *  dockspace ID works, is simple and intuitive thing to do, it breaks when dockspace already has docked windows
     *  that are hidden. For example if we run "docking_dockspace_passthru_padding,docking_dockspace_tab_button"
     *  tests, first test inserts four window into dockspace over viewport and they disappear when test stops. This
     *  test uses same dockspace and docking demo window into central node actually docks it way down the dock node
     *  tree. Since other windows are invisible, this new dock node which is multiple levels deep into dock node
     *  tree contains a tab bar instead of root dockspace node.
     */
    // ImGuiDockNode* node = ImGui::DockContextFindNodeByID(ctx->UiContext, vars.DockId);
    match demo.dock_node {
        case Some(node) => {
            if imgui.dock_node_begin_amend_tab_bar(g, node) {
                if imgui.tab_item_button(g, "+", imgui.ImGuiTabItemFlags_Leading) {
                    vars.button_clicks += 1
                }
                imgui.dock_node_end_amend_tab_bar(g)
            }
        }
        case None => {}
    }
    return .Ok
}

docking_dockspace_tab_amend_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DockspaceTabButtonVars](ctx)
    window_demo :: get_window_by_ref(ctx, "Dear ImGui Demo") or_return im_check(ctx, false)
    dock_into_id(ctx, get_id(ctx, "Dear ImGui Demo"), vars.dock_id)
    im_check(ctx, focus_order_last(g) == window_demo)?

    /*
     * Appended button is functional.
     * FIXME: See GuiFunc.
     */
    item_click_id(ctx, get_id_seed(ctx, "+", dock_node_id_of(window_demo.dock_node)))
    im_check(ctx, vars.button_clicks == 1)?
    /*
     * IMGUI_BROKEN_TESTS upstream, left out: the dock host remains focused.
     * TabItemButton() does not trigger an assert (e926a6).
     */
    item_click_id(ctx, get_id_seed(ctx, "#CLOSE", dock_node_id_of(window_demo.dock_node)))
    item_check(ctx, "Hello, world!/Demo Window")

    /*
     * TabItemButton() did cause a dockspace child window get inserted into g.WindowsFocusOrder which eventually
     * caused a crash (#5515, 0e95cf)..
     * FIXME-TESTS: 2024-09-17: any window obstructing the menu bar would break the test because DockSpaceOverViewport()
     * uses ImGuiWindowFlags_NoBringToFrontOnFocus
     */
    menu_check(ctx, "//Dear ImGui Demo/Tools/Metrics\\/Debugger")
    window_close(ctx, "Dear ImGui Metrics\\/Debugger")
    for window in g.windows_focus_order {
        // Docked windows are converted to child windows and are valid in this list
        if !window.dock_node_is_visible {
            // FIXME-TESTS: Test is not totally correct, see "window_popup_child_without_input_blocking"
            im_check_silent(
                ctx,
                (window.flags & imgui.ImGuiWindowFlags_ChildWindow) == 0
                    || (window.flags & imgui.ImGuiWindowFlags_Popup) != 0
            )?
        }
    }
    return .Ok
}

// [SECTION] docking_settings_invalid_1

/** Test recovery from invalid settings (#9070) */
docking_settings_invalid_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, DOCKING_TESTS_PORTED && imgui.IMGUI_SETTINGS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "docking",
            name = "docking_settings_invalid_1",
            test_func = docking_settings_invalid_1_test,
        }
    )
}

/** docking_settings_invalid_1's .ini data, as upstream's (its [WindowOverViewport_11111111] line has no newline). */
DOCKING_SETTINGS_INVALID_1_INI :: "[Window][Window0000]\n"
    + "Pos=121,16\n"
    + "Size=479,759\n"
    + "DockId=0x00000002\n"
    + "[Window][Window0001]\n"
    + "DockId=0x00000003\n"
    + "[Window][Window0002]\n"
    + "Pos=0,16\n"
    + "Size=119,759\n"
    + "DockId=0x00000004\n"
    + "[Window][WindowOverViewport_11111111]"
    + "Pos=0,16\n"
    + "Size=600,759\n"
    + "[Window][Window0003]\n"
    + "Size=450,350\n"
    + "[Docking][Data]\n"
    + "DockSpace     ID=0x08BD597D Window=0x1BBC0F80 Pos=100,116 Size=600,759 Split=X\n"
    + "  DockNode    ID=0x00000002 Parent=0x08BD597D SizeRef=479,800 CentralNode=1 NoTabBar=1 HiddenTabBar=1 Selected=0x5EE3988C\n"
    + "    DockNode  ID=0x00000004 Parent=0x00000001 SizeRef=119,399 NoTabBar=1 HiddenTabBar=1 Selected=0x35623F2B\n"
    + "    DockNode  ID=0x00000004 Parent=0x00000001 SizeRef=119,399 NoTabBar=1 HiddenTabBar=1 Selected=0x35623F2B\n"
    + "  DockNode    ID=0x00000002 Parent=0x08BD597D SizeRef=479,800 CentralNode=1 NoTabBar=1 HiddenTabBar=1 Selected=0x5EE3988C\n"

/**
 * Upstream makes a context of its own here, with the null backend (imgui_impl_null: a display size, a frame time and
 * the font atlas built), loads the settings, and runs a frame's DockSpaceOverViewport: the driver's make_ui_context
 * sets the same up.
 */
docking_settings_invalid_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    engine :: new(ImGuiTestEngine)
    imgui_ctx :: make_ui_context(engine)
    io :: &imgui_ctx.io
    io.config_flags |= imgui.ImGuiConfigFlags_DockingEnable
    imgui.load_ini_settings_from_memory(imgui_ctx, DOCKING_SETTINGS_INVALID_1_INI)
    imgui.new_frame(imgui_ctx)
    _ = imgui.dock_space_over_viewport(imgui_ctx)
    imgui.end_frame(imgui_ctx)
    imgui.destroy_context(imgui_ctx)
    free(engine)
    return .Ok
}
