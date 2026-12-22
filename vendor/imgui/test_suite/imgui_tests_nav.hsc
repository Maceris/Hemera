package imgui_test_suite

import testing from "std:testing"
import imgui_demo from "vendor:imgui/demo"
import imgui_test_driver as driver from "vendor:imgui/test_driver"
import imgui from ".."

/*
 * Ported from Dear ImGui's test suite, imgui_test_suite/imgui_tests_nav.cpp: Copyright (c) 2018-2026 Omar Cornut, MIT
 * license (test_suite/LICENSE.txt).
 *
 * Each upstream test is a #test of the same name, its GUI and test functions named after it. A test first skips
 * itself, with needs, until the sections of the port it uses are ported; the version checks upstream has
 * (IMGUI_VERSION_NUM) keep the branch for the version the port is of, and what's under IMGUI_BROKEN_TESTS is left out.
 *
 * Ideas/Specs for future tests, from upstream:
 * - Nav: keep calling SetKeyboardFocusHere() see how MouseDisabledHover is not affected.
 * - Nav: nav to button, verify that io.WantSetMousePos is set and MousePos changed
 * - Nav: use Alt to toggle layer back and forth, verify that io.WantSetMousePos is set and MousePos changed
 * - Nav: PageUp/PageDown/Home/End through flattened child (currently failing)
 * - Nav: Ctrl+tab on window with only Menu layer should switch to menu layer when focusing new window.
 * - Nav: focus on window with only Menu layer should switch layer (not currently the case)
 * - Nav, Cov: Gamepad version of Ctrl+Tab (hold triangle + L/R) is never exercised.
 * - Nav: add "widgets_drag_nav" (much simpler than "widgets_slider_nav"), just exercicing Left<>Right key, shift to
 *   make faster, alt to make slower
 */

// [SECTION] Helpers

/**
 * What every navigation test needs: the window tests' sections (imgui_tests_core.hsc), the IO queue it acts through,
 * navigation itself, and the buttons and text most of them draw.
 */
NAV_TESTS_PORTED :: WINDOW_TESTS_PORTED
    && DRIVER_INPUT_PORTED
    && DRIVER_NAV_PORTED
    && imgui.WIDGETS_MAIN_PORTED
    && imgui.WIDGETS_TEXT_PORTED

/** What a test with menus needs: menus and menu bars, and the popups they open. */
NAV_MENU_TESTS_PORTED :: NAV_TESTS_PORTED && imgui.WIDGETS_MENU_PORTED && imgui.IMGUI_POPUPS_PORTED

/** What a test with text fields needs: InputText. */
NAV_INPUT_TEXT_TESTS_PORTED :: NAV_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED

/** What a test with InputInt fields needs: InputScalar, over InputText. */
NAV_INPUT_INT_TESTS_PORTED :: NAV_INPUT_TEXT_TESTS_PORTED && imgui.WIDGETS_INPUT_SCALAR_PORTED

/**
 * Upstream's `ctx->HasDock ? 2 : 1`: how many times the tests with a docked variant run, the second docked. Once until
 * the driver's docking is ported.
 */
nav_dock_test_count :: fn() -> i32 {
    return if DRIVER_DOCKING_PORTED { 2 } else { 1 }
}

/** g.NavWindow->Name, or "" when no window is focused (where upstream would crash). */
nav_window_name :: fn(g : ptr[mut imgui.ImGuiContext]) -> string {
    match g.nav_window {
        case Some(window) => return imgui.window_name(window)
        case None => return ""
    }
}

/** g.NavWindowingTarget->SkipItems, true when there's no target (where upstream would crash). */
nav_windowing_target_skip_items :: fn(g : ptr[mut imgui.ImGuiContext]) -> bool {
    match g.nav_windowing_target {
        case Some(window) => return window.skip_items
        case None => return true
    }
}

// [SECTION] nav_basic

/**
 * Test opening a new window from a checkbox setting the focus to the new window. In 9ba2028 (2019/01/04) we fixed a
 * bug where holding ImGuiNavInputs_Activate too long on a button would hold the focus on the wrong window. It runs
 * over the demo window and the example's "Hello, world!".
 */
nav_basic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{flags = ImGuiTestFlags_ShowAppUi, category = "nav", name = "nav_basic", test_func = nav_basic_test}
    )
}

nav_basic_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_input_mode(ctx, .Keyboard)
    set_ref(ctx, "Hello, world!")
    item_uncheck(ctx, "Demo Window")
    item_check(ctx, "Demo Window")

    g :: ctx.ui_context
    im_check(ctx, g.nav_window != null && nav_window_id(g) == driver.get_id(ctx, "//Dear ImGui Demo"))?
    return .Ok
}

// [SECTION] nav_scoring_1

/**
 * Test basic scoring. As simple at it is, before our 2023/04/24 the clamping would make this fail with very small
 * windows. It focuses the demo window on the way.
 */
nav_scoring_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.WIDGETS_TREE_NODE_PORTED && TABLES_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "nav",
            name = "nav_scoring_1",
            gui_func = nav_scoring_1_gui,
            test_func = nav_scoring_1_test,
        }
    )
}

nav_scoring_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.collapsing_header(g, "Window options") {
        // 3 way layout, encore we transition to AAAA and not to center most
        if imgui.begin_table(g, "table", 3, imgui.ImGuiTableFlags_None, f32.[0, 0], 0.0) {
            b := false
            _ = imgui.table_next_column(g)
            _ = imgui.checkbox(g, "AAAA", &b)
            _ = imgui.table_next_column(g)
            _ = imgui.checkbox(g, "BBBB", &b)
            _ = imgui.table_next_column(g)
            _ = imgui.checkbox(g, "CCCC", &b)
            _ = imgui.table_next_column(g)
            _ = imgui.checkbox(g, "DDDD", &b)
            _ = imgui.table_next_column(g)
            _ = imgui.checkbox(g, "EEEE", &b)
            _ = imgui.table_next_column(g)
            _ = imgui.checkbox(g, "FFFF", &b)
            imgui.end_table(g)
        }
    }
    imgui.end(g)
    return .Ok
}

nav_scoring_1_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_click(ctx, "Window options")
    item_open(ctx, "Window options")
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window options"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/AAAA"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/DDDD"))?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/AAAA"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/BBBB"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/EEEE"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/FFFF"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/FFFF"))?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/CCCC"))?

    // Test recorded preferred scoring pos
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window options"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/CCCC"))?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/BBBB"))?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window options"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/BBBB"))?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window options"))?

    // Failing move resets preferred pos on this axis
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window options"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/AAAA"))?

    // Test that preferred pos is saved/restored on focus change
    key_press(ctx, key(.RightArrow))
    key_press(ctx, key(.UpArrow))
    // Focus other window
    window_focus(ctx, "//Dear ImGui Demo")
    item_open(ctx, "//Dear ImGui Demo/Help")
    key_press(ctx, key(.DownArrow))
    item_close(ctx, "//Dear ImGui Demo/Help")
    // Ctrl+Tab
    key_press(ctx, g.config_nav_windowing_key_next)
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window options"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "table/BBBB"))?
    return .Ok
}

// [SECTION] nav_esc_popup

/** Test that ESC deactivate InputText without closing current Popup (#2321, #787, #5400). */
nav_esc_popup #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_TEXT_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_esc_popup",
            gui_func = nav_esc_popup_gui,
            test_func = nav_esc_popup_test,
        }
    )
}

nav_esc_popup_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    if imgui.button(g, "Open Popup") {
        _ = imgui.open_popup(g, "Popup", imgui.ImGuiPopupFlags_None)
    }
    if imgui.button(g, "Open Modal") {
        _ = imgui.open_popup(g, "Modal", imgui.ImGuiPopupFlags_None)
    }

    if imgui.begin_popup(g, "Popup", NO_SAVED) || imgui.begin_popup_modal(g, "Modal", null, NO_SAVED) {
        _ = imgui.input_text(g, "Field", vars.str_1[0..<vars.str_1.count], imgui.ImGuiInputTextFlags_None, null, null)
        if is_gui_func_only(ctx) && imgui.is_key_pressed(g, .Escape) && !g.io.nav_visible {
            imgui.close_current_popup(g)
        }
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

nav_esc_popup_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    for variant in 0..<2 {
        log_debug(ctx, "Variant: %", if variant == 0 { "popup" } else { "modal" })
        set_ref(ctx, "Test Window")

        nav_move_to(ctx, if variant == 0 { "Open Popup" } else { "Open Modal" })
        nav_key_activate(ctx)
        popup :: g.nav_window or_return im_check(ctx, false)
        if variant == 0 {
            im_check(ctx, (popup.flags & imgui.ImGuiWindowFlags_Popup) != 0)?
        }
        else {
            im_check(ctx, (popup.flags & imgui.ImGuiWindowFlags_Modal) != 0)?
        }

        // Activate "Field"
        nav_key_input(ctx)
        im_check(ctx, popup.active)?
        im_check(ctx, g.active_id == get_id_seed(ctx, "Field", popup.id))?

        key_press(ctx, key(.Escape))
        im_check(ctx, popup.active)?
        im_check(ctx, g.active_id == 0)?
        im_check(ctx, g.io.nav_visible)?

        key_press(ctx, key(.Escape))
        if variant == 0 {
            // Ordinary popups are closed immediately.
            im_check(ctx, !popup.active)?
        }
        else {
            // Modals do not auto-close, instead they deactivate navigation.
            im_check(ctx, popup.active)?
            im_check(ctx, !g.io.nav_visible)?
        }
    }
    return .Ok
}

// [SECTION] nav_menu_alt_key

/**
 * Test that Alt toggle layer, test that AltGr doesn't.
 * Test that toggling layer steals active id.
 * Test that toggling layer is canceled by character typing or any other key (#370)
 * Test that ESC closes a menu
 * All those are performed on child and popups windows as well.
 */
nav_menu_alt_key #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_menu_alt_key",
            gui_func = nav_menu_alt_key_gui,
            test_func = nav_menu_alt_key_test,
        }
    )
}

/** nav_menu_alt_key's menu_content lambda. */
nav_menu_alt_key_menu_content :: fn(g : ptr[mut imgui.ImGuiContext]) {
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File", true) {
            imgui.text(g, "Blah")
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Edit", true) {
            imgui.text(g, "Blah")
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
}

/** nav_menu_alt_key's window_content lambda. */
nav_menu_alt_key_window_content :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.input_text(g, "Input", vars.str_1[0..<vars.str_1.count], imgui.ImGuiInputTextFlags_None, null, null)
    vars.id = imgui.get_item_id(g)
}

nav_menu_alt_key_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    match ctx.generic_vars.step {
        case 0 => {
            _ = imgui.begin(g, "Test window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
            nav_menu_alt_key_menu_content(g)
            nav_menu_alt_key_window_content(ctx)
            imgui.end(g)
        }
        case 1 => {
            _ = imgui.begin(g, "Test window", null, NO_SAVED)
            _ = imgui.begin_child(
                g,
                "Child",
                f32.[500, 500],
                imgui.ImGuiChildFlags_Borders,
                imgui.ImGuiWindowFlags_MenuBar
            )
            nav_menu_alt_key_menu_content(g)
            nav_menu_alt_key_window_content(ctx)
            imgui.end_child(g)
            imgui.end(g)
        }
        case 2 => {
            if !imgui.is_popup_open(g, "Test window") {
                _ = imgui.open_popup(g, "Test window")
            }
            if imgui.begin_popup_modal(g, "Test window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar) {
                nav_menu_alt_key_menu_content(g)
                nav_menu_alt_key_window_content(ctx)
                imgui.end_popup(g)
            }
        }
        case 3 => {
            // Test toggling between nav layers when menu layer only has generic buttons. (#5463, #4792)
            _ = imgui.begin(g, "Test window", &ctx.generic_vars.bool_1, NO_SAVED)
            nav_menu_alt_key_window_content(ctx)
            imgui.end(g)
        }
        case _ => {}
    }
    return .Ok
}

nav_menu_alt_key_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // FIXME-TESTS: Fails if window is resized too small
    g :: ctx.ui_context
    im_check(ctx, (g.io.config_flags & imgui.ImGuiConfigFlags_NavEnableKeyboard) != 0)?

    for step in 0..<4 {
        log_info(ctx, "STEP %", step)
        // Enable modal popup?
        ctx.generic_vars.step = cast[i32](step)
        popup_close_all(ctx)
        yield(ctx)

        // "Input"
        input_id :: ctx.generic_vars.id
        nav_move_to_id(ctx, input_id)
        set_ref(ctx, "//$FOCUSED")

        im_check(ctx, g.open_popup_stack.count == (if step == 2 { 1 } else { 0 }))?
        im_check(ctx, g.nav_layer == .Main)?
        key_press(ctx, imgui.ImGuiMod_Alt)
        im_check(ctx, g.nav_layer == .Menu)?
        menu_item_1 :: if step == 3 { "#COLLAPSE" } else { "##MenuBar/File" }
        menu_item_2 :: if step == 3 { "#CLOSE" } else { "##MenuBar/Edit" }
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, menu_item_1))?
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, menu_item_2))?

        key_press(ctx, imgui.ImGuiMod_Alt)
        im_check(ctx, g.nav_layer == .Main)?
        key_press(ctx, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Alt)
        im_check(ctx, g.nav_layer == .Main)?
        // Verify nav id is reset for menu layer
        key_press(ctx, imgui.ImGuiMod_Alt)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, menu_item_1))?
        key_press(ctx, imgui.ImGuiMod_Alt)

        // Test that toggling layer steals active id.
        nav_move_to_id(ctx, input_id)
        nav_key_input(ctx)
        im_check_eq(ctx, g.active_id, input_id)?
        key_press(ctx, imgui.ImGuiMod_Alt)
        if g.io.config_mac_osx_behaviors {
            // On OSX, InputText() claims Alt mod
            im_check_eq(ctx, g.active_id, input_id)?
            // ESC to leave layer
            key_press(ctx, key(.Escape))
        }
        else {
            im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
            im_check(ctx, g.nav_layer == .Menu)?
            // ESC to leave layer
            key_press(ctx, key(.Escape))
        }
        im_check(ctx, g.nav_layer == .Main)?
        im_check(ctx, g.nav_id == input_id)?

        // Test that toggling layer is canceled by character typing (#370)
        nav_move_to_id(ctx, input_id)
        nav_key_input(ctx)
        im_check_eq(ctx, g.active_id, input_id)?
        key_down(ctx, imgui.ImGuiMod_Alt)
        key_chars(ctx, "ABC")
        key_up(ctx, imgui.ImGuiMod_Alt)
        im_check(ctx, g.nav_layer == .Main)?
        im_check_eq(ctx, g.active_id, input_id)?
        key_press(ctx, key(.Escape))

        // Test that toggling layer is canceled by character typing (#370)
        im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
        key_down(ctx, imgui.ImGuiMod_Alt)
        key_press(ctx, key(.Apostrophe))
        key_up(ctx, imgui.ImGuiMod_Alt)
        im_check(ctx, g.nav_layer == .Main)?
        im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
    }
    return .Ok
}

// [SECTION] nav_menu_alt_key_disabled

/** Test that Alt key doesn't steal ActiveId when using ImGuiWindowFlags_NoNavInputs (#8231). */
nav_menu_alt_key_disabled #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_menu_alt_key_disabled",
            gui_func = nav_menu_alt_key_disabled_gui,
            test_func = nav_menu_alt_key_disabled_test,
        }
    )
}

nav_menu_alt_key_disabled_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(
        g,
        "Test Window",
        null,
        imgui.ImGuiWindowFlags_MenuBar
            | imgui.ImGuiWindowFlags_NoNavInputs
            | NO_SAVED
            | imgui.ImGuiWindowFlags_AlwaysAutoResize
    )
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File", true) {
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    buf : u8[16]
    _ = imgui.input_text(g, "Input", buf[0..<buf.count], imgui.ImGuiInputTextFlags_None, null, null)
    imgui.end(g)
    return .Ok
}

nav_menu_alt_key_disabled_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_input(ctx, "Input")
    im_check_eq(ctx, imgui.get_active_id(g), driver.get_id(ctx, "Input"))?
    key_press(ctx, imgui.ImGuiMod_Alt)
    key_press(ctx, key(.LeftAlt))
    im_check_eq(ctx, imgui.get_active_id(g), driver.get_id(ctx, "Input"))?
    return .Ok
}

// [SECTION] nav_home_end_keys

/** Test navigation home and end keys. */
nav_home_end_keys #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_home_end_keys",
            gui_func = nav_home_end_keys_gui,
            test_func = nav_home_end_keys_test,
        }
    )
}

nav_home_end_keys_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[100, 150])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    for i in 0..<10 {
        storage : u8[32]
        _ = imgui.button(g, format_into(storage, "Button %", i))
    }
    imgui.end(g)
    return .Ok
}

nav_home_end_keys_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    im_check(ctx, (g.io.config_flags & imgui.ImGuiConfigFlags_NavEnableKeyboard) != 0)?
    window :: imgui.find_window_by_name(g, "Test Window") or_return im_check(ctx, false)
    set_ref(ctx, "Test Window")
    set_input_mode(ctx, .Keyboard)

    im_check(ctx, g.nav_id == imgui.window_get_id(g, window, "Button 0"))?
    im_check(ctx, window.scroll.y == 0)?
    // Navigate to the middle of window
    for i in 0..<5 {
        key_press(ctx, key(.DownArrow))
    }
    im_check(ctx, g.nav_id == imgui.window_get_id(g, window, "Button 5"))?
    im_check(ctx, window.scroll.y > 0 && window.scroll.y < window.scroll_max.y)?
    // From the middle to the end
    key_press(ctx, key(.End))
    im_check(ctx, g.nav_id == imgui.window_get_id(g, window, "Button 9"))?
    im_check(ctx, window.scroll.y == window.scroll_max.y)?
    // From the end to the start
    key_press(ctx, key(.Home))
    im_check(ctx, g.nav_id == imgui.window_get_id(g, window, "Button 0"))?
    im_check(ctx, window.scroll.y == 0)?
    return .Ok
}

// [SECTION] nav_menu_wraparound

/** Test vertical wrap-around in menus/popups. It runs over the demo window. */
nav_menu_wraparound #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // "Menu" is the demo's ShowExampleMenuFile, in Example: Main Menu Bar's section
    needs(t, NAV_MENU_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "nav",
            name = "nav_menu_wraparound",
            test_func = nav_menu_wraparound_test,
        }
    )
}

nav_menu_wraparound_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")
    menu_click(ctx, "Menu")
    im_check(ctx, g.nav_id == driver.get_id(ctx, "//$FOCUSED/New"))?
    key_press(ctx, key(.UpArrow))
    im_check(ctx, g.nav_id == driver.get_id(ctx, "//$FOCUSED/Quit"))?
    key_press(ctx, key(.DownArrow))
    im_check(ctx, g.nav_id == driver.get_id(ctx, "//$FOCUSED/New"))?
    return .Ok
}

// [SECTION] nav_menu_close

/**
 * nav_menu_close's variables: ctx->Test->ArgVariant, which ImGuiTest doesn't have yet, so it's kept with the test
 * here.
 */
NavMenuCloseVars :: struct {
    arg_variant : i32,
}

/** Test menu closing with left arrow key. (#4510) */
nav_menu_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED && imgui.WIDGETS_TAB_BAR_PORTED && imgui.WIDGETS_TAB_ITEM_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_menu_close",
            gui_func = nav_menu_close_gui,
            test_func = nav_menu_close_test,
        },
        NavMenuCloseVars.{}
    )
}

nav_menu_close_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavMenuCloseVars](ctx)
    imgui.set_next_window_size(g, f32.[600, 600])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "Menu", true) {
            if imgui.begin_menu(g, "Submenu1", true) {
                _ = imgui.menu_item(g, "A", "", false, true)
                _ = imgui.menu_item(g, "B", "", false, true)
                _ = imgui.menu_item(g, "C", "", false, true)
                _ = imgui.menu_item(g, "D", "", false, true)
                imgui.end_menu(g)
            }
            if imgui.begin_menu(g, "Submenu2", true) {
                use_child :: vars.arg_variant == 1
                if !use_child
                    || imgui.begin_child(
                        g,
                        "Child",
                        f32.[0.0, 0.0],
                        imgui.ImGuiChildFlags_Borders
                            | imgui.ImGuiChildFlags_AutoResizeX
                            | imgui.ImGuiChildFlags_AutoResizeY
                    ) {
                    if imgui.begin_tab_bar(g, "Tabs", imgui.ImGuiTabBarFlags_None) {
                        if begin_tab_item_no_close(g, "Tab 1", imgui.ImGuiTabItemFlags_None) {
                            imgui.end_tab_item(g)
                        }
                        if begin_tab_item_no_close(g, "Tab 2", imgui.ImGuiTabItemFlags_None) {
                            imgui.end_tab_item(g)
                        }
                        imgui.end_tab_bar(g)
                    }
                }
                if use_child {
                    imgui.end_child(g)
                }
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    imgui.end(g)
    return .Ok
}

nav_menu_close_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavMenuCloseVars](ctx)

    for variant in 0..<2 {
        vars.arg_variant = cast[i32](variant)
        log_debug(ctx, "Variant: %", variant)
        set_ref(ctx, "Test Window")
        menu_click(ctx, "Menu/Submenu1")
        key_press(ctx, key(.RightArrow))
        im_check(ctx, g.nav_id == driver.get_id(ctx, "//###Menu_01/A"))?
        im_check(ctx, g.nav_cursor_visible == true)?
        key_press(ctx, key(.DownArrow))
        im_check(ctx, g.nav_id == driver.get_id(ctx, "//###Menu_01/B"))?
        key_press(ctx, key(.LeftArrow))
        // Ensure navigation doesn't get us to Submenu2 which is at same Y position as B
        im_check(ctx, g.nav_id == driver.get_id(ctx, "//###Menu_00/Submenu1"))?

        menu_click(ctx, "Menu/Submenu2")
        if variant == 0 {
            set_ref(ctx, "###Menu_01")
        }
        else {
            child_id :: window_info(ctx, "//###Menu_01/Child").id
            set_ref_id(ctx, child_id)
        }
        item_click(ctx, "Tabs/Tab 1")
        // Activate nav, navigate to next tab
        key_press(ctx, key(.RightArrow))
        im_check(ctx, g.nav_id == driver.get_id(ctx, "Tabs/Tab 2"))?
        // Navigate to first tab, not closing menu
        key_press(ctx, key(.LeftArrow))
        im_check(ctx, g.nav_id == driver.get_id(ctx, "Tabs/Tab 1"))?
        if variant == 1 {
            // Navigation fails, not closing menu
            key_press(ctx, key(.LeftArrow))
            im_check(ctx, g.nav_id == driver.get_id(ctx, "Tabs/Tab 1"))?
            // Exit child window nav
            key_press(ctx, key(.Escape))
        }
        // Close 2nd level menu
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, imgui.im_hash_str(nav_window_name(g), 0), imgui.im_hash_str("###Menu_00", 0))?
        // Close 1st level menu
        key_press(ctx, key(.LeftArrow))
        im_check_str_eq(ctx, nav_window_name(g), "Test Window")?
    }

    /*
     * Test current menu behaviors. They are inconsistent, further discussion at
     * https://github.com/ocornut/imgui_private/issues/19.
     */
    set_ref(ctx, "Test Window")
    menu_click(ctx, "Menu/Submenu1")
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    // Left key closes a menu if menu item was clicked.
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.open_popup_stack.count, 0)?

    menu_click(ctx, "Menu")
    item_action(ctx, .Hover, "//$FOCUSED/Submenu1", ImGuiTestOpFlags_NoFocusWindow)
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    // Right key closes a menu if item was hovered.
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.open_popup_stack.count, 0)?

    menu_click(ctx, "Menu/Submenu1")
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    // Right key maintains submenu open if menu item was clicked.
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/A"))?
    // Down key correctly moves to a second item in submenu.
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/B"))?

    popup_close_all(ctx)
    menu_click(ctx, "Menu")
    item_action(ctx, .Hover, "//$FOCUSED/Submenu1", ImGuiTestOpFlags_NoFocusWindow)
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    // Right key maintains submenu open if menu item was hovered.
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.open_popup_stack.count, 2)?
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/A"))?
    // Down key correctly moves to a second item in submenu.
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/B"))?
    return .Ok
}

// [SECTION] nav_menu_menuset

/** nav_menu_menuset's variables: its GUI function's static float ff. */
NavMenuMenusetVars :: struct {
    ff : f32 = 0.5,
}

/** Test navigation across menuset_is_open and ImGuiItemFlags_NoWindowHoverableCheck (#5730). */
nav_menu_menuset #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_menu_menuset",
            gui_func = nav_menu_menuset_gui,
            test_func = nav_menu_menuset_test,
        },
        NavMenuMenusetVars.{}
    )
}

nav_menu_menuset_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavMenuMenusetVars](ctx)
    if imgui.begin(g, "Test Window", null, NO_SAVED) {
        if imgui.begin_menu(g, "Menu1", true) {
            _ = imgui.menu_item(g, "MenuItem1", "", false, true)
            imgui.text(g, "hovered: %", count_of(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)))
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Menu2", true) {
            _ = imgui.slider_float(g, "float1", &vars.ff, 0.0, 1.0)
            _ = imgui.menu_item(g, "MenuItem2", "", false, true)
            imgui.text(g, "hovered: %", count_of(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)))
            _ = imgui.menu_item(g, "MenuItem2b", "", false, true)
            _ = imgui.menu_item(g, "MenuItem2c", "", false, true)
            imgui.end_menu(g)
        }
        imgui.text(g, "hovered: %", count_of(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)))
        if imgui.begin_menu(g, "Menu3", true) {
            _ = imgui.menu_item(g, "MenuItem3", "", false, true)
            imgui.end_menu(g)
        }
        _ = imgui.menu_item(g, "MenuItemOutside", "", false, true)
        // FIXME-TESTS: Support fixed in 18832, need test.
        imgui.text(g, "hovered: %", count_of(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None)))
    }
    imgui.end(g)
    return .Ok
}

nav_menu_menuset_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "//Test Window")
    // Get out of the way
    mouse_move(ctx, "MenuItemOutside")
    // FIXME: ItemClick() would open menu and take focus to sub-menu
    nav_move_to(ctx, "Menu1")
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Menu2"))?
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/float1"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/MenuItem2"))?
    key_press(ctx, key(.LeftArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Menu2"))?
    return .Ok
}

// [SECTION] nav_ctrl_tab_focusing

/** Test CTRL+TAB window focusing. */
nav_ctrl_tab_focusing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_ctrl_tab_focusing",
            gui_func = nav_ctrl_tab_focusing_gui,
            test_func = nav_ctrl_tab_focusing_test,
        }
    )
}

nav_ctrl_tab_focusing_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text_unformatted(g, "Not empty space")
    imgui.end(g)

    _ = imgui.begin(g, "Window 2", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.button(g, "Button Out")
    _ = imgui.begin_child(g, "Child", f32.[50, 50], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button In")
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_focusing_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Generally ImGuiMod_Ctrl | ImGuiKey_Tab. Using _Super on Mac.
    chord_ctrl_tab :: g.config_nav_windowing_key_next

    // FIXME-TESTS: Facilitate usage of variants
    test_count :: nav_dock_test_count()
    for test_n in 0..<test_count {
        log_debug(ctx, "TEST CASE %", test_n)
        dock_clear(ctx, "Window 1", "Window 2")
        if test_n == 1 {
            dock_into(ctx, "Window 1", "Window 2")
        }

        // Set up window focus order.
        window_focus(ctx, "Window 1")
        window_focus(ctx, "Window 2")

        key_press(ctx, chord_ctrl_tab)
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 1"))?

        // Intentionally perform a "SLOW" ctrl-tab to make sure the UI appears!
        key_down(ctx, chord_ctrl_tab & imgui.ImGuiMod_Mask_)
        key_press(ctx, chord_ctrl_tab & ~imgui.ImGuiMod_Mask_)
        sleep_no_skip(ctx, 0.5, 0.1)
        im_check(ctx, g.nav_windowing_target == get_window_by_ref(ctx, "Window 2"))?
        im_check(ctx, nav_windowing_target_skip_items(g) == false)?
        key_up(ctx, chord_ctrl_tab & imgui.ImGuiMod_Mask_)
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

        // Test previous windowing key combo with UI
        key_down(ctx, chord_ctrl_tab & imgui.ImGuiMod_Mask_)
        key_press(ctx, chord_ctrl_tab & ~imgui.ImGuiMod_Mask_)
        sleep_no_skip(ctx, 0.5, 0.1)
        im_check(ctx, g.nav_windowing_target == get_window_by_ref(ctx, "Window 1"))?
        im_check(ctx, nav_windowing_target_skip_items(g) == false)?
        // FIXME: In theory should use g.ConfigNavWindowingKeyPrev
        key_press(ctx, imgui.ImGuiMod_Shift | (chord_ctrl_tab & ~imgui.ImGuiMod_Mask_))
        im_check(ctx, g.nav_windowing_target == get_window_by_ref(ctx, "Window 2"))?
        im_check(ctx, nav_windowing_target_skip_items(g) == false)?
        key_up(ctx, chord_ctrl_tab & imgui.ImGuiMod_Mask_)
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

        // Set up window focus order, focus child window.
        window_focus(ctx, "Window 1")
        // FIXME: Needed for case when docked
        window_focus(ctx, "Window 2")
        item_click_id(ctx, get_id_seed(ctx, "Button In", window_info(ctx, "Window 2/Child").id))

        key_press(ctx, chord_ctrl_tab)
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 1"))?

        // Test CTRL+Tabbing from null focus
        imgui.focus_window(g, null)
        key_press(ctx, chord_ctrl_tab)
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 1"))?
    }
    return .Ok
}

// [SECTION] nav_ctrl_tab_popups

/** Test CTRL+TAB window focusing with open popup. It goes through the demo window. */
nav_ctrl_tab_popups #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.IMGUI_POPUPS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "nav",
            name = "nav_ctrl_tab_popups",
            gui_func = nav_ctrl_tab_popups_gui,
            test_func = nav_ctrl_tab_popups_test,
        }
    )
}

nav_ctrl_tab_popups_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    imgui.text_unformatted(g, "Not empty space")
    if imgui.button(g, "Popup 1") {
        _ = imgui.open_popup(g, "Popup 1", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup 1", imgui.ImGuiWindowFlags_None) {
        imgui.text(g, "This is Popup 1")
        imgui.end_popup(g)
    }
    if imgui.button(g, "Popup 2") {
        _ = imgui.open_popup(g, "Popup 2", imgui.ImGuiPopupFlags_None)
    }
    if imgui.begin_popup(g, "Popup 2", imgui.ImGuiWindowFlags_ChildWindow) {
        imgui.text(g, "This is Popup 2")
        imgui.end_popup(g)
    }
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_popups_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Generally ImGuiMod_Ctrl | ImGuiKey_Tab. Using _Super on Mac.
    chord_ctrl_tab :: g.config_nav_windowing_key_next

    dock_clear(ctx, "Dear ImGui Demo", "Test Window")
    window_focus(ctx, "Dear ImGui Demo")
    window_focus(ctx, "Test Window")
    item_click(ctx, "Test Window/Popup 1")
    key_down(ctx, chord_ctrl_tab & imgui.ImGuiMod_Mask_)
    // to Test Window
    key_press(ctx, key(.Tab))
    // to Dear ImGui Demo
    key_press(ctx, key(.Tab))
    key_up(ctx, chord_ctrl_tab & imgui.ImGuiMod_Mask_)
    yield(ctx, 2)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Dear ImGui Demo"))?
    im_check(ctx, g.open_popup_stack.count == 0)?

    key_press(ctx, chord_ctrl_tab)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Test Window"))?
    item_click(ctx, "Test Window/Popup 2")
    // To Dear ImGui Demo
    key_press(ctx, chord_ctrl_tab)
    yield(ctx, 2)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Dear ImGui Demo"))?
    im_check(ctx, g.open_popup_stack.count == 0)?
    return .Ok
}

// [SECTION] nav_ctrl_tab_nav_id_restore

/** Test NavID restoration during CTRL+TAB focusing. */
nav_ctrl_tab_nav_id_restore #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_ctrl_tab_nav_id_restore",
            gui_func = nav_ctrl_tab_nav_id_restore_gui,
            test_func = nav_ctrl_tab_nav_id_restore_test,
        }
    )
}

nav_ctrl_tab_nav_id_restore_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.button(g, "Button 1")
    imgui.end(g)

    _ = imgui.begin(g, "Window 2", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.begin_child(g, "Child", f32.[50, 50], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button 2")
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_nav_id_restore_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Generally ImGuiMod_Ctrl | ImGuiKey_Tab. Using _Super on Mac.
    chord_ctrl_tab :: g.config_nav_windowing_key_next

    // FIXME-TESTS: Facilitate usage of variants
    test_count :: nav_dock_test_count()
    for test_n in 0..<test_count {
        log_debug(ctx, "TEST CASE %", test_n)
        dock_clear(ctx, "Window 1", "Window 2")
        if test_n == 1 {
            dock_into(ctx, "Window 2", "Window 1")
        }

        win1_button_ref :: "Window 1/Button 1"
        win2_button_id :: get_id_seed(ctx, "Button 2", window_info(ctx, "Window 2/Child").id)

        // Focus Window 1, navigate to the button
        window_focus(ctx, "Window 1")
        nav_move_to(ctx, win1_button_ref)

        // Focus Window 2, ensure nav id was changed, navigate to the button
        window_focus(ctx, "Window 2")
        im_check_ne(ctx, driver.get_id(ctx, win1_button_ref), g.nav_id)?
        nav_move_to_id(ctx, win2_button_id)

        // Ctrl+Tab back to previous window, check if nav id was restored
        key_press(ctx, chord_ctrl_tab)
        im_check_eq(ctx, driver.get_id(ctx, win1_button_ref), g.nav_id)?

        // Ctrl+Tab back to previous window, check if nav id was restored
        key_press(ctx, chord_ctrl_tab)
        im_check_eq(ctx, win2_button_id, g.nav_id)?
    }
    return .Ok
}

// [SECTION] nav_ctrl_tab_auto_menu_layer

/**
 * Test that CTRL+Tabbing into a window select its nav layer if it is the only one available.
 * FIXME: window appearing currently doesn't do the same
 */
nav_ctrl_tab_auto_menu_layer #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_ctrl_tab_auto_menu_layer",
            gui_func = nav_ctrl_tab_auto_menu_layer_gui,
            test_func = nav_ctrl_tab_auto_menu_layer_test,
        }
    )
}

nav_ctrl_tab_auto_menu_layer_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File", true) {
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Edit", true) {
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
    imgui.text(g, "Hello")
    imgui.end(g)

    _ = imgui.begin(g, "Window 2", null, NO_SAVED)
    _ = imgui.button(g, "Hello")
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_auto_menu_layer_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    // Generally ImGuiMod_Ctrl | ImGuiKey_Tab. Using _Super on Mac.
    chord_ctrl_tab :: g.config_nav_windowing_key_next

    window_focus(ctx, "Window 1")
    window_focus(ctx, "Window 2")
    key_press(ctx, chord_ctrl_tab)
    im_check_str_eq(ctx, nav_window_name(g), "Window 1")?
    im_check(ctx, g.nav_layer == .Menu)?
    key_press(ctx, chord_ctrl_tab)
    im_check_str_eq(ctx, nav_window_name(g), "Window 2")?
    im_check(ctx, g.nav_layer == .Main)?
    return .Ok
}

// [SECTION] nav_ctrl_tab_takes_activeid_away

/** Test that CTRL+Tab steal active id (#2380). */
nav_ctrl_tab_takes_activeid_away #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_ctrl_tab_takes_activeid_away",
            gui_func = nav_ctrl_tab_takes_activeid_away_gui,
            test_func = nav_ctrl_tab_takes_activeid_away_test,
        }
    )
}

nav_ctrl_tab_takes_activeid_away_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test window 1", null, NO_SAVED)
    imgui.text(g, "This is test window 1")
    _ = imgui.input_text(g, "InputText", vars.str_1[0..<vars.str_1.count], imgui.ImGuiInputTextFlags_None, null, null)
    imgui.end(g)
    _ = imgui.begin(g, "Test window 2", null, NO_SAVED)
    imgui.text(g, "This is test window 2")
    _ = imgui.input_text(g, "InputText", vars.str_2[0..<vars.str_2.count], imgui.ImGuiInputTextFlags_None, null, null)
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_takes_activeid_away_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    // FIXME-TESTS: Fails if window is resized too small
    g :: ctx.ui_context
    // Generally ImGuiMod_Ctrl | ImGuiKey_Tab. Using _Super on Mac.
    chord_ctrl_tab :: g.config_nav_windowing_key_next
    set_input_mode(ctx, .Keyboard)
    set_ref(ctx, "Test window 1")
    item_input(ctx, "InputText")
    key_chars_append(ctx, "123")
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "InputText"))?
    key_press(ctx, chord_ctrl_tab)
    im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
    sleep(ctx, 1.0)
    return .Ok
}

// [SECTION] nav_ctrl_tab_customization

/** Test CTRL+TAB customization (#4828). */
nav_ctrl_tab_customization #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_ctrl_tab_customization",
            gui_func = nav_ctrl_tab_customization_gui,
            test_func = nav_ctrl_tab_customization_test,
        }
    )
}

nav_ctrl_tab_customization_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED)
    imgui.text_unformatted(g, "Oh dear")
    imgui.end(g)

    _ = imgui.begin(g, "Window 2", null, NO_SAVED)
    imgui.text_unformatted(g, "Oh dear")
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_customization_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    // Configure custom windowing key combinations
    g.config_nav_windowing_key_next = imgui.ImGuiMod_Alt | key(.N)
    g.config_nav_windowing_key_prev = imgui.ImGuiMod_Alt | key(.P)

    /*
     * Dock windows together
     * This tests edge case where the alt gets grabbed by the docking tab bar instead of windowing
     * See https://github.com/ocornut/imgui_test_engine/pull/17#issuecomment-1478643518
     */
    // Until the driver's docking is ported
    if DRIVER_DOCKING_PORTED {
        dock_clear(ctx, "Window 1", "Window 2")
        dock_into(ctx, "Window 1", "Window 2")
    }

    // Set up window focus order.
    window_focus(ctx, "Window 1")
    window_focus(ctx, "Window 2")

    // Press default windowing keys and ensure window focus is unchanged
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Tab))
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

    key_press(ctx, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Shift | key(.Tab))
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

    // Press custom windowing key and ensure focus changed
    key_press(ctx, imgui.ImGuiMod_Alt | key(.N))
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 1"))?

    // Intentionally perform a "SLOW" windowing key combo to make sure the UI appears!
    key_down(ctx, imgui.ImGuiMod_Alt)
    key_press(ctx, key(.N))
    sleep_no_skip(ctx, 0.5, 0.1)
    im_check(ctx, g.nav_windowing_target == get_window_by_ref(ctx, "Window 2"))?
    im_check_eq(ctx, nav_windowing_target_skip_items(g), false)?
    key_up(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

    // Test previous windowing key combo with UI
    key_down(ctx, imgui.ImGuiMod_Alt)
    key_press(ctx, key(.N))
    sleep_no_skip(ctx, 0.5, 0.1)
    im_check(ctx, g.nav_windowing_target == get_window_by_ref(ctx, "Window 1"))?
    im_check_eq(ctx, nav_windowing_target_skip_items(g), false)?
    key_press(ctx, key(.P))
    im_check(ctx, g.nav_windowing_target == get_window_by_ref(ctx, "Window 2"))?
    im_check_eq(ctx, nav_windowing_target_skip_items(g), false)?
    key_up(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

    // Disable windowing key combinations
    g.config_nav_windowing_key_next = 0
    g.config_nav_windowing_key_prev = 0

    // Set up window focus order.
    window_focus(ctx, "Window 1")
    window_focus(ctx, "Window 2")

    // Press Ctrl+Tab and Ctrl+Shift+Tab and ensure window focus is unchanged
    key_press(ctx, imgui.ImGuiMod_Ctrl | key(.Tab))
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?

    key_press(ctx, imgui.ImGuiMod_Ctrl | imgui.ImGuiMod_Shift | key(.Tab))
    im_check(ctx, g.nav_window == get_window_by_ref(ctx, "Window 2"))?
    return .Ok
}

// [SECTION] nav_ctrl_tab_callback

/** Test Ctrl+Tab with callback at end of drawlist (crash fixed in 18973). */
nav_ctrl_tab_callback #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_ctrl_tab_callback",
            gui_func = nav_ctrl_tab_callback_gui,
            test_func = nav_ctrl_tab_callback_test,
        }
    )
}

/** nav_ctrl_tab_callback's dummy_callback: does nothing. */
nav_ctrl_tab_callback_dummy :: fn(parent_list : ptr[imgui.ImDrawList], cmd : ptr[imgui.ImDrawCmd]) {}

nav_ctrl_tab_callback_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.button(g, "Button 1")
    imgui.draw_list_add_callback(imgui.get_window_draw_list(g), nav_ctrl_tab_callback_dummy, null)
    imgui.end(g)

    _ = imgui.begin(g, "Window 2", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.button(g, "Button 2")
    imgui.end(g)
    return .Ok
}

nav_ctrl_tab_callback_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    window_focus(ctx, "Window 1")
    window_focus(ctx, "Window 2")
    key_down(ctx, imgui.ImGuiMod_Ctrl)
    sleep_no_skip(ctx, 1.0, 0.50)
    key_press(ctx, key(.Tab))
    sleep_no_skip(ctx, 1.0, 0.50)
    key_press(ctx, key(.Tab))
    sleep_no_skip(ctx, 1.0, 0.50)
    key_press(ctx, key(.Tab))
    key_up(ctx, imgui.ImGuiMod_Ctrl)
    return .Ok
}

// [SECTION] nav_activate

/** Test remote ActivateItemByID(). */
nav_activate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "nav", name = "nav_activate", gui_func = nav_activate_gui, test_func = nav_activate_test}
    )
}

nav_activate_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    activate_target :: driver.get_id(
        ctx,
        if vars.step == 0 { "//Test Window/Button" } else { "//Test Window/InputText" }
    )

    if imgui.button(g, "Activate Src 0") {
        imgui.activate_item_by_id(g, activate_target)
    }
    if imgui.button(g, "Button") {
        vars.int_1 += 1
    }
    imgui.same_line(g)
    imgui.text(g, "%", vars.int_1)
    _ = imgui.input_text(g, "InputText", vars.str_1[0..<vars.str_1.count], imgui.ImGuiInputTextFlags_None, null, null)
    if imgui.button(g, "Activate Src 1") {
        imgui.activate_item_by_id(g, activate_target)
    }
    imgui.end(g)

    _ = imgui.begin(g, "Window 2", null, NO_SAVED)
    if imgui.button(g, "Activate Src 2") {
        imgui.activate_item_by_id(g, activate_target)
    }
    imgui.end(g)
    return .Ok
}

nav_activate_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    im_check(ctx, vars.int_1 == 0)?
    set_ref(ctx, "Test Window")

    vars.step = 0
    yield(ctx)
    item_click(ctx, "Activate Src 0")
    im_check(ctx, vars.int_1 == 1)?
    item_click(ctx, "Activate Src 1")
    im_check(ctx, vars.int_1 == 2)?
    item_click(ctx, "//Window 2/Activate Src 2")
    im_check(ctx, vars.int_1 == 3)?

    vars.step = 1
    yield(ctx)
    item_click(ctx, "Activate Src 0")
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//Test Window/InputText"))?
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//Test Window/InputText"))?
    // Wait for route
    yield(ctx)
    key_press(ctx, key(.Escape))
    im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
    item_click(ctx, "//Window 2/Activate Src 2")
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//Test Window/InputText"))?
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//Test Window/InputText"))?
    return .Ok
}

// [SECTION] nav_input

/** Test NavInput (#2321 and many others). */
nav_input #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{category = "nav", name = "nav_input", gui_func = nav_input_gui, test_func = nav_input_test}
    )
}

nav_input_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    _ = imgui.input_text(g, "InputText", vars.str_1[0..<vars.str_1.count], imgui.ImGuiInputTextFlags_None, null, null)
    if imgui.button(g, "Button") {
        vars.int_1 += 1
    }
    imgui.end(g)
    return .Ok
}

nav_input_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")
    nav_move_to(ctx, "InputText")

    // Cross/Activate to apply + release ActiveId
    nav_key_input(ctx)
    im_check(ctx, g.active_id == driver.get_id(ctx, "//Test Window/InputText"))?
    key_chars_replace_enter(ctx, "0")
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "0")?
    nav_key_input(ctx)
    key_chars_replace(ctx, "123")
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "123")?
    // validate even with io.ConfigInputTextEnterKeepActive=true
    key_press(ctx, imgui.ImGuiMod_Shift | key(.Enter))
    im_check(ctx, g.active_id == 0)?
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "123")?

    // Circle/Cancel to revert + release ActiveId
    nav_key_input(ctx)
    key_chars_replace_enter(ctx, "0")
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "0")?
    nav_key_input(ctx)
    key_chars_replace(ctx, "123")
    key_press(ctx, key(.Escape))
    im_check(ctx, g.active_id == 0)?
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "0")?

    // Triangle/Input again to release active id + apply?
    nav_key_input(ctx)
    key_chars_replace_enter(ctx, "0")
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "0")?
    nav_key_input(ctx)
    key_chars_replace(ctx, "123")
    key_press(ctx, imgui.ImGuiMod_Shift | key(.Enter))
    im_check(ctx, g.active_id == 0)?
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "123")?

    // Verify that NavInput triggers buttons (#5606)
    vars.int_1 = 0
    nav_move_to(ctx, "Button")
    nav_key_input(ctx)
    im_check(ctx, vars.int_1 > 0)?
    return .Ok
}

// [SECTION] nav_focus_restore_on_missing_window

/** Test NavID restoration when focusing another window or STOPPING to submit another world. */
nav_focus_restore_on_missing_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_restore_on_missing_window",
            gui_func = nav_focus_restore_on_missing_window_gui,
            test_func = nav_focus_restore_on_missing_window_test,
        }
    )
}

nav_focus_restore_on_missing_window_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.button(g, "Button 1")
    _ = imgui.button(g, "Button 2")
    _ = imgui.begin_child(g, "Child", f32.[100, 100], imgui.ImGuiChildFlags_Borders)
    _ = imgui.button(g, "Button 3")
    _ = imgui.button(g, "Button 4")
    imgui.end_child(g)
    _ = imgui.button(g, "Button 5")
    imgui.end(g)

    if !ctx.generic_vars.bool_1 {
        return .Ok
    }
    _ = imgui.begin(g, "Window 2", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)
    _ = imgui.button(g, "Button 2")
    imgui.end(g)
    return .Ok
}

nav_focus_restore_on_missing_window_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    // FIXME-TESTS: Facilitate usage of variants
    test_count :: nav_dock_test_count()
    for test_n in 0..<test_count {
        log_debug(ctx, "TEST CASE %", test_n)
        ctx.generic_vars.bool_1 = true
        yield(ctx, 2)
        dock_clear(ctx, "Window 1", "Window 2")
        if test_n == 1 {
            dock_into(ctx, "Window 2", "Window 1")
        }
        window_focus(ctx, "Window 1")
        nav_move_to(ctx, "Window 1/Button 1")

        window_focus(ctx, "Window 2")
        nav_move_to(ctx, "Window 2/Button 2")

        window_focus(ctx, "Window 1")
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window 1/Button 1"))?

        window_focus(ctx, "Window 2")
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window 2/Button 2"))?

        ctx.generic_vars.bool_1 = false
        yield(ctx, 2)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window 1/Button 1"))?
    }

    // Test entering child window and leaving it.
    window_focus(ctx, "Window 1")
    nav_move_to(ctx, "Window 1/Child")
    im_check(ctx, g.nav_id == driver.get_id(ctx, "Window 1/Child"))?
    im_check(ctx, (nav_window_flags(g) & imgui.ImGuiWindowFlags_ChildWindow) == 0)?

    // Enter child window
    nav_key_activate(ctx)
    im_check(ctx, (nav_window_flags(g) & imgui.ImGuiWindowFlags_ChildWindow) != 0)?
    // Manipulate something
    key_press(ctx, key(.DownArrow))
    // Can't easily include child window name in ID because the / gets inhibited...
    im_check(ctx, g.nav_id == driver.get_id(ctx, "//$FOCUSED/Button 4"))?
    nav_key_activate(ctx)
    // Leave child window
    key_press(ctx, key(.Escape))
    // Focus resumes last location before entering child window
    im_check(ctx, g.nav_id == driver.get_id(ctx, "Window 1/Child"))?
    return .Ok
}

// [SECTION] nav_focus_restore_menu

/** Test NavID restoration after activating menu item. It runs over the demo window. */
nav_focus_restore_menu #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // "Menu" is the demo's ShowExampleMenuFile, in Example: Main Menu Bar's section
    needs(t, NAV_MENU_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "nav",
            name = "nav_focus_restore_menu",
            test_func = nav_focus_restore_menu_test,
        }
    )
}

nav_focus_restore_menu_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    demo_window :: get_window_by_ref(ctx, "Dear ImGui Demo") or_return im_check(ctx, false)

    // FIXME-TESTS: Facilitate usage of variants
    test_count :: nav_dock_test_count()
    for test_n in 0..<test_count {
        log_debug(ctx, "TEST CASE %", test_n)
        set_ref(ctx, "")
        dock_clear(ctx, "Dear ImGui Demo", "Hello, world!")
        if test_n == 0 && DRIVER_DOCKING_PORTED {
            dock_into(ctx, "Dear ImGui Demo", "Hello, world!")
        }
        set_ref(ctx, "Dear ImGui Demo")
        item_close_all(ctx, "")

        /*
         * Test simple focus restoration.
         * Focus item.
         */
        nav_move_to(ctx, "Configuration")
        // Focus menu.
        key_press(ctx, imgui.ImGuiMod_Alt)
        im_check(ctx, g.nav_layer == .Menu)?
        // Open menu, focus first item in the menu.
        nav_key_activate(ctx)
        // Activate first item in the menu.
        nav_key_activate(ctx)
        // Verify NavId was restored to initial value.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Configuration"))?

        /*
         * Test focus restoration to the item within a child window.
         * FIXME-TESTS: Feels like this would be simpler with our own GuiFunc.
         * Navigate to the child window.
         */
        nav_move_to(ctx, "Layout & Scrolling")
        nav_key_activate(ctx)
        nav_move_to(ctx, "Scrolling")
        // FIXME-TESTS: Could query current g.NavWindow instead of making names?
        nav_key_activate(ctx)
        child_window :: window_info(ctx, "Scrolling/scrolling").window or_return im_check(ctx, false)
        set_ref_id(ctx, child_window.id)
        // Required because buttons do not register their IDs when out of view (SkipItems == true).
        scroll_to_id(ctx, demo_window.id, .Y, (child_window.pos - demo_window.dc.cursor_start_pos).y)
        // Focus item within a child window.
        nav_move_to(ctx, "$$1/1")
        // Focus menu
        key_press(ctx, imgui.ImGuiMod_Alt)
        // Open menu, focus first item in the menu.
        nav_key_activate(ctx)
        // Activate first item in the menu.
        nav_key_activate(ctx)
        // Verify NavId was restored to initial value.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "$$1/1"))?

        set_ref(ctx, "Dear ImGui Demo")
        item_close(ctx, "Scrolling")
        item_close(ctx, "Layout & Scrolling")
    }
    return .Ok
}

// [SECTION] nav_focus_clear_on_void

/** Test loss of navigation focus when clicking on empty viewport space (#3344). It runs over the demo window. */
nav_focus_clear_on_void #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "nav",
            name = "nav_focus_clear_on_void",
            test_func = nav_focus_clear_on_void_test,
        }
    )
}

nav_focus_clear_on_void_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")

    for mouse_button in 0..<2 {
        item_open(ctx, "Help")
        item_close(ctx, "Help")
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Help"))?
        im_check(ctx, g.nav_window == get_window_by_ref(ctx, ""))?
        // FIXME-TESTS: Should test for both cases.
        im_check(ctx, (g.io.config_flags & imgui.ImGuiConfigFlags_NavEnableKeyboard) != 0)?
        im_check(ctx, g.io.want_capture_mouse == true)?
        // FIXME-TESTS: This depends on ImGuiConfigFlags_NavNoCaptureKeyboard being cleared. Should test for both cases.
        im_check(ctx, g.io.want_capture_keyboard == true)?

        mouse_click_on_void(
            ctx,
            if mouse_button == 0 { imgui.ImGuiMouseButton.Left } else { imgui.ImGuiMouseButton.Right }
        )
        if mouse_button == 0 {
            // Clarify specs: IM_CHECK(g.NavId == 0)
            im_check(ctx, g.nav_window == null)?
            im_check(ctx, g.io.want_capture_mouse == false)?
            im_check(ctx, g.io.want_capture_keyboard == false)?
        }
    }
    return .Ok
}

// [SECTION] nav_focus_scope_1

/**
 * Test inheritance (and lack of) of FocusScope.
 * FIXME-TESTS: could test for actual propagation of focus scope from<>into nav data
 */
nav_focus_scope_1 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, WINDOW_TESTS_PORTED)?
    return run_test(t, ImGuiTest.{category = "nav", name = "nav_focus_scope_1", gui_func = nav_focus_scope_1_gui})
}

nav_focus_scope_1_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    focus_scope_id :: imgui.get_id(g, "MyScope")

    im_check_eq(ctx, imgui.get_current_focus_scope(g), imgui.get_id(g, ""))?
    _ = imgui.begin_child(g, "Child 1", f32.[100, 100])
    im_check_eq(ctx, imgui.get_current_focus_scope(g), imgui.get_id(g, ""))?
    imgui.end_child(g)

    imgui.push_focus_scope(g, focus_scope_id)
    im_check_eq(ctx, imgui.get_current_focus_scope(g), focus_scope_id)?
    _ = imgui.begin_child(g, "Child 1", f32.[100, 100])
    // Append
    im_check_eq(ctx, imgui.get_current_focus_scope(g), imgui.get_id(g, ""))?
    imgui.end_child(g)
    _ = imgui.begin_child(g, "Child 2", f32.[100, 100])
    // New child
    im_check_eq(ctx, imgui.get_current_focus_scope(g), imgui.get_id(g, ""))?
    imgui.end_child(g)
    im_check_eq(ctx, imgui.get_current_focus_scope(g), focus_scope_id)?

    // Should not inherit
    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    im_check_eq(ctx, imgui.get_current_focus_scope(g), imgui.get_id(g, ""))?
    imgui.end(g)

    // ...Unless flattened child
    _ = imgui.begin_child(
        g,
        "Child 3",
        f32.[100, 100],
        imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_NavFlattened
    )
    // New child
    im_check_eq(ctx, imgui.get_current_focus_scope(g), focus_scope_id)?
    imgui.end_child(g)
    imgui.pop_focus_scope(g)

    im_check_eq(ctx, imgui.get_current_focus_scope(g), imgui.get_id(g, ""))?
    imgui.end(g)
    return .Ok
}

// [SECTION] nav_focus_scope_2

/** Focus scopes and tabbing. Also see "nav_tabbing_flattened". */
nav_focus_scope_2 #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_scope_2",
            gui_func = nav_focus_scope_2_gui,
            test_func = nav_focus_scope_2_test,
        }
    )
}

nav_focus_scope_2_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    _ = imgui.button(g, "0")

    imgui.separator(g)
    imgui.push_focus_scope(g, imgui.get_id(g, "Scope 1"))
    _ = imgui.button(g, "1A")
    _ = imgui.button(g, "1B")
    _ = imgui.button(g, "1C")
    imgui.pop_focus_scope(g)

    imgui.separator(g)
    imgui.push_focus_scope(g, imgui.get_id(g, "Scope 2"))
    _ = imgui.button(g, "2A")
    _ = imgui.button(g, "2B")
    _ = imgui.button(g, "2C")
    imgui.pop_focus_scope(g)

    imgui.end(g)
    return .Ok
}

nav_focus_scope_2_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    item_click(ctx, "0")
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0"))?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0"))?

    item_click(ctx, "1A")
    key_press(ctx, key(.Tab))
    // Highlight reappears after we mouse-click
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1A"))?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1B"))?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1C"))?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1A"))?
    key_press(ctx, key(.Tab) | imgui.ImGuiMod_Shift)
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1C"))?

    item_click(ctx, "2C")
    key_press(ctx, key(.Tab))
    // Highlight reappears after we mouse-click
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "2C"))?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "2A"))?
    return .Ok
}

// [SECTION] nav_focus_default

/**
 * The variables of nav_focus_default, nav_focus_default_multi and nav_focus_flattened_default; buf is
 * nav_focus_default's GUI function's static char buf[32].
 */
DefaultFocusVars :: struct {
    show_windows : bool = true,
    set_focus    : bool = false,
    menu_layer   : bool = false,
    buf          : u8[32],
}

/** Check setting default focus. */
nav_focus_default #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED && imgui.WIDGETS_INPUT_TEXT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_default",
            gui_func = nav_focus_default_gui,
            test_func = nav_focus_default_test,
        },
        DefaultFocusVars.{}
    )
}

nav_focus_default_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultFocusVars](ctx)
    if !vars.show_windows {
        return .Ok
    }

    // + ImGui::GetStyle().WindowPadding.y * 2.0f;
    h :: imgui.get_frame_height(g) * 3 + 1
    // Sensitive to window width because SetItemDefaultFocus() doesn't keeps both item X1/X2 borders visible by default.
    imgui.set_next_window_size(g, f32.[200, h])
    _ = imgui.begin(g, "Window", null, NO_SAVED | imgui.ImGuiWindowFlags_MenuBar)
    if imgui.begin_menu_bar(g) {
        _ = imgui.menu_item(g, "Item 1", "", false, true)
        _ = imgui.menu_item(g, "Item 2", "", false, true)
        if vars.set_focus && vars.menu_layer {
            imgui.set_item_default_focus(g)
        }
        imgui.end_menu_bar(g)
    }
    imgui.set_cursor_pos_y(g, imgui.get_cursor_pos_y(g) + 200)
    _ = imgui.input_text(g, "##1", vars.buf[0..<vars.buf.count], imgui.ImGuiInputTextFlags_None, null, null)
    _ = imgui.input_text(g, "##2", vars.buf[0..<vars.buf.count], imgui.ImGuiInputTextFlags_None, null, null)
    if vars.set_focus && !vars.menu_layer {
        imgui.set_item_default_focus(g)
    }
    imgui.end(g)
    return .Ok
}

nav_focus_default_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultFocusVars](ctx)
    window :: get_window_by_ref(ctx, "Window") or_return im_check(ctx, false)

    /*
     * Variant 0: verify ##2 is not scrolled into view and ##1 is focused (SetItemDefaultFocus() not used).
     * Variant 1: verify ##2 is scrolled into view and focused (SetItemDefaultFocus() is used).
     */
    for variant in 0..<2 {
        log_debug(ctx, "Test variant: % default focus override", if variant != 0 { "with" } else { "without" })
        vars.set_focus = variant == 1
        vars.show_windows = true
        yield(ctx, 2)
        im_check(ctx, g.nav_layer == .Main)?
        if !vars.set_focus {
            im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window/##1"))?
        }
        else {
            im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Window/##2"))?
        }
        input :: item_info(ctx, "Window/##2")
        im_check_eq(ctx, imgui.rect_contains_rect(&window.inner_clip_rect, input.rect_full), vars.set_focus)?
        // Reset scrolling.
        imgui.set_scroll_y_window(window, 0)
        vars.show_windows = false
        yield(ctx, 2)
    }

    // Upstream's IMGUI_BROKEN_TESTS part (SetItemDefaultFocus() in the menu layer) is left out
    return .Ok
}

// [SECTION] nav_focus_default_multi

/** Check setting default focus for multiple windows simultaneously. */
nav_focus_default_multi #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_default_multi",
            gui_func = nav_focus_default_multi_gui,
            test_func = nav_focus_default_multi_test,
        },
        DefaultFocusVars.{}
    )
}

nav_focus_default_multi_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultFocusVars](ctx)
    if !vars.show_windows {
        return .Ok
    }

    for n in 0..<4 {
        storage : u8[16]
        _ = imgui.begin(
            g,
            format_into(storage, "Window %", n + 1),
            null,
            NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize
        )
        if n < 3 {
            _ = imgui.button(g, "Button 1")
            _ = imgui.button(g, "Button 2")
            if n >= 1 {
                imgui.set_item_default_focus(g)
            }
            _ = imgui.button(g, "Button 3")
        }
        imgui.end(g)
    }
    return .Ok
}

nav_focus_default_multi_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: get_vars[DefaultFocusVars](ctx)

    vars.show_windows = true
    yield(ctx, 2)
    // Upstream's IMGUI_BROKEN_TESTS checks of Window 1 to 3's NavLastIds are left out
    window4 :: get_window_by_ref(ctx, "Window 4") or_return im_check(ctx, false)
    im_check_eq_no_ret(ctx, window4.nav_last_ids[0], cast[imgui.ImGuiID](0))
    return .Ok
}

// [SECTION] nav_flattened

/** Check usage of _NavFlattened flag. */
nav_flattened #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.IMGUI_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_flattened",
            gui_func = nav_flattened_gui,
            test_func = nav_flattened_test,
        }
    )
}

nav_flattened_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    imgui.begin_group(g)
    _ = imgui.button(g, "Button 1")
    _ = imgui.button(g, "Button 2")
    _ = imgui.button(g, "Button 3")
    imgui.end_group(g)

    imgui.same_line(g)
    _ = imgui.begin_child(g, "Child 1", f32.[200, 200], imgui.ImGuiChildFlags_NavFlattened)
    _ = imgui.button(g, "Child 1 Button 1")
    _ = imgui.button(g, "Child 1 Button 2")
    _ = imgui.button(g, "Child 1 Button 3")
    imgui.end_child(g)

    imgui.same_line(g)
    _ = imgui.begin_child(g, "Child 2", f32.[200, 200], imgui.ImGuiChildFlags_NavFlattened)
    _ = imgui.button(g, "Child 2 Button 1")
    _ = imgui.button(g, "Child 2 Button 2")
    _ = imgui.button(g, "Child 2 Button 3")
    imgui.end_child(g)

    imgui.same_line(g)
    _ = imgui.begin_child(g, "Child 3", f32.[200, 200], imgui.ImGuiChildFlags_NavFlattened)
    _ = imgui.begin_child(g, "Child 3B", f32.[0, 0], imgui.ImGuiChildFlags_NavFlattened)
    _ = imgui.button(g, "Child 3B Button 1")
    _ = imgui.button(g, "Child 3B Button 2")
    _ = imgui.button(g, "Child 3B Button 3")
    imgui.end_child(g)
    imgui.end_child(g)

    /*
     * FIXME-NAV: To test PageUp/PageDown/Home/End later
     * ImGui::BeginChild("Child 4", ImVec2(200, 200), ImGuiChildFlags_NavFlattened);
     * ImGui::Button("Child 4 Button 1");
     * ImGui::Button("Child 4 Button 2");
     * ImGui::Button("Child 4 Button 3");
     * ImGui::EndChild();
     */

    imgui.end(g)
    return .Ok
}

nav_flattened_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    // Auto fit
    window_resize(ctx, "//Test Window", f32.[0.0, 0.0])

    // Navigating in child
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//Test Window/Button 1"))?
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//Test Window/Button 2"))?
    key_press(ctx, key(.RightArrow))

    // Parent -> Child
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Child 1 Button 2"))?
    key_press(ctx, key(.UpArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Child 1 Button 1"))?

    // Child -> Parent
    key_press(ctx, key(.LeftArrow))
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//Test Window/Button 2"))?

    // Parent -> Child -> Child
    key_press(ctx, key(.RightArrow))
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Child 2 Button 2"))?

    // Child -> nested Child
    key_press(ctx, key(.RightArrow))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Child 3B Button 2"))?

    // Test focus loss + restore by clicking on resize grip
    window :: get_window_by_ref(ctx, "//Test Window") or_return im_check(ctx, false)
    item_click_id(ctx, imgui.get_window_resize_handle_id(window, 7))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "//$FOCUSED/Child 3B Button 2"))?

    // FIXME: test PageUp/PageDown on child
    return .Ok
}

// [SECTION] nav_focus_flattened_default

/** Check default focus with _NavFlattened flag. */
nav_focus_flattened_default #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.IMGUI_LAYOUT_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_flattened_default",
            gui_func = nav_focus_flattened_default_gui,
            test_func = nav_focus_flattened_default_test,
        },
        DefaultFocusVars.{}
    )
}

nav_focus_flattened_default_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultFocusVars](ctx)
    if !vars.show_windows {
        return .Ok
    }

    _ = imgui.begin(g, "Window 1", null, NO_SAVED | imgui.ImGuiWindowFlags_AlwaysAutoResize)

    _ = imgui.begin_child(g, "Child 0", f32.[200, 200], imgui.ImGuiChildFlags_NavFlattened)
    _ = imgui.button(g, "Child 0 Button 1")
    _ = imgui.button(g, "Child 0 Button 2")
    _ = imgui.button(g, "Child 0 Button 3")
    imgui.end_child(g)

    imgui.same_line(g)
    imgui.begin_group(g)
    _ = imgui.button(g, "Button 1")
    _ = imgui.button(g, "Button 2")
    _ = imgui.button(g, "Button 3")
    imgui.end_group(g)

    imgui.same_line(g)
    _ = imgui.begin_child(g, "Child 1", f32.[200, 200], imgui.ImGuiChildFlags_NavFlattened)
    _ = imgui.button(g, "Child 1 Button 1")
    _ = imgui.button(g, "Child 1 Button 2")
    if vars.set_focus {
        imgui.set_item_default_focus(g)
    }
    _ = imgui.button(g, "Child 1 Button 3")
    imgui.end_child(g)

    imgui.end(g)
    return .Ok
}

nav_focus_flattened_default_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[DefaultFocusVars](ctx)

    // Test implicit default init on flattened window
    vars.show_windows = true
    vars.set_focus = false
    yield(ctx, 2)
    im_check_eq(ctx, g.nav_id, get_id_seed(ctx, "Child 0 Button 1", window_info(ctx, "Window 1/Child 0").id))?
    vars.show_windows = false
    yield(ctx, 2)

    // Test using SetItemDefaultFocus() on flattened window
    vars.show_windows = true
    vars.set_focus = true
    yield(ctx, 2)
    im_check_eq(ctx, g.nav_id, get_id_seed(ctx, "Child 1 Button 2", window_info(ctx, "Window 1/Child 1").id))?
    return .Ok
}

// [SECTION] nav_highlight

/** Check nav keyboard/mouse highlight flags. It runs over the demo window. */
nav_highlight #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && DEMO_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            flags = ImGuiTestFlags_ShowAppUi,
            category = "nav",
            name = "nav_highlight",
            test_func = nav_highlight_test,
        }
    )
}

nav_highlight_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Dear ImGui Demo")
    mouse_move(ctx, "Help")
    im_check(ctx, g.nav_cursor_visible == false)?
    im_check(ctx, g.nav_highlight_item_under_nav == false)?
    nav_move_to(ctx, "Configuration")
    im_check(ctx, g.nav_cursor_visible == true)?
    im_check(ctx, g.nav_highlight_item_under_nav == true)?
    key_press(ctx, key(.UpArrow))
    im_check(ctx, g.nav_id == driver.get_id(ctx, "Help"))?
    im_check(ctx, g.nav_cursor_visible == true)?
    im_check(ctx, g.nav_highlight_item_under_nav == true)?
    mouse_move(ctx, "Help")
    // Moving mouse doesn't set this to true: rect will be visible but NavId not marked as "hovered"
    im_check(ctx, g.nav_cursor_visible == true)?
    im_check(ctx, g.nav_highlight_item_under_nav == false)?

    key_press(ctx, imgui.ImGuiMod_Alt)
    im_check(ctx, g.nav_cursor_visible == true)?
    im_check(ctx, g.nav_highlight_item_under_nav == true)?

    // Switching from Mouse to keyboard
    item_open(ctx, "Inputs & Focus")
    item_open(ctx, "Tabbing")
    item_click(ctx, "Tabbing/2")
    im_check(ctx, g.nav_cursor_visible == false)?
    key_press(ctx, key(.Tab))
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Tabbing/3"))?
    im_check(ctx, g.nav_cursor_visible == true)?
    return .Ok
}

// [SECTION] nav_appended_popup

/** Test navigation in popups that are appended across multiple calls to BeginPopup()/EndPopup(). (#3223) */
nav_appended_popup #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_MENU_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_appended_popup",
            gui_func = nav_appended_popup_gui,
            test_func = nav_appended_popup_test,
        }
    )
}

nav_appended_popup_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "Menu", true) {
            _ = imgui.menu_item(g, "a", "", false, true)
            _ = imgui.menu_item(g, "b", "", false, true)
            imgui.end_menu(g)
        }
        imgui.end_main_menu_bar(g)
    }
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "Menu", true) {
            _ = imgui.menu_item(g, "c", "", false, true)
            _ = imgui.menu_item(g, "d", "", false, true)
            imgui.end_menu(g)
        }
        imgui.end_main_menu_bar(g)
    }
    return .Ok
}

nav_appended_popup_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "##MainMenuBar")

    // Open menu, focus first "a" item.
    menu_click(ctx, "Menu")
    // FIXME
    key_press(ctx, imgui.ImGuiMod_Alt)
    nav_window :: g.nav_window or_return im_check(ctx, false)
    set_ref_window(ctx, nav_window)

    // Navigate to "c" item.
    im_check_eq(ctx, imgui.get_focus_id(g), driver.get_id(ctx, "a"))?
    key_press(ctx, key(.DownArrow))
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.get_focus_id(g), driver.get_id(ctx, "c"))?
    key_press(ctx, key(.DownArrow))
    key_press(ctx, key(.DownArrow))
    im_check_eq(ctx, imgui.get_focus_id(g), driver.get_id(ctx, "a"))?
    return .Ok
}

// [SECTION] nav_from_clipped_item

/**
 * Test nav from non-visible focus with keyboard/gamepad. With gamepad, the navigation resumes on the next visible item
 * instead of next item after focused one.
 */
nav_from_clipped_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_from_clipped_item",
            gui_func = nav_from_clipped_item_gui,
            test_func = nav_from_clipped_item_test,
        }
    )
}

nav_from_clipped_item_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    imgui.set_next_window_size(g, vars.window_size, .Always)
    _ = imgui.begin(
        g,
        "Test Window",
        null,
        NO_SAVED | imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar | imgui.ImGuiWindowFlags_AlwaysHorizontalScrollbar
    )
    for y in 0..<6 {
        for x in 0..<6 {
            storage : u8[16]
            _ = imgui.button(g, format_into(storage, "Button %,%", x, y))
            if x < 5 {
                imgui.same_line(g)
            }

            // Window size is such that only 3x3 buttons are visible at a time.
            if vars.window_size.y == 0.0 && y == 3 && x == 2 {
                // FIXME: Calculate Window Size from Decoration Size
                vars.window_size = imgui.get_cursor_pos(g) + f32.[g.style.scrollbar_size, g.style.scrollbar_size]
            }
        }
    }
    imgui.end(g)
    return .Ok
}

/** nav_from_clipped_item's get_focus_item_rect lambda: the main layer's navigation rectangle, in screen pixels. */
nav_from_clipped_item_focus_item_rect :: fn(window : ptr[mut imgui.ImGuiWindow]) -> imgui.ImRect {
    return imgui.window_rect_rel_to_abs(window, window.nav_rect_rel[0])
}

nav_from_clipped_item_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    // Test keyboard & gamepad behaviors
    for n in 0..<2 {
        input_source :: if n == 0 { imgui.ImGuiInputSource.Keyboard } else { imgui.ImGuiInputSource.Gamepad }
        keyboard :: input_source == .Keyboard
        set_input_mode(ctx, input_source)
        /*
         * FIXME-NAV: Should be set by above ctx->SetInputMode(ImGuiInputSource_Gamepad) call, but those states are a
         * mess.
         * ctx->UiContext->NavInputSource = input_source;
         */

        // Down
        nav_move_to(ctx, "Button 0,0")
        scroll_to_x(ctx, "", 0.0)
        scroll_to_bottom(ctx, "")
        key_press(ctx, key(if keyboard { imgui.ImGuiKey.DownArrow } else { imgui.ImGuiKey.GamepadDpadDown }))
        if keyboard {
            // Started Nav from Button 0,0 (Previous NavID)
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 0,1"))?
        }
        else {
            // Started Nav from Button 0,2 (Visible)
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 0,3"))?
        }

        // Move to opposite direction than previous operation in order to trigger scrolling focused item into view
        key_press(ctx, key(.UpArrow))
        // Ensure item scrolled into view is fully visible
        im_check(ctx, imgui.rect_contains_rect(&window.inner_rect, nav_from_clipped_item_focus_item_rect(window)))?

        // Up
        nav_move_to(ctx, "Button 0,4")
        scroll_to_x(ctx, "", 0)
        scroll_to_top(ctx, "")
        key_press(ctx, key(if keyboard { imgui.ImGuiKey.UpArrow } else { imgui.ImGuiKey.GamepadDpadUp }))
        if keyboard {
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 0,3"))?
        }
        else {
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 0,2"))?
        }

        key_press(ctx, key(.DownArrow))
        im_check(ctx, imgui.rect_contains_rect(&window.inner_rect, nav_from_clipped_item_focus_item_rect(window)))?

        // Right
        nav_move_to(ctx, "Button 0,0")
        scroll_to_x(ctx, "", window.scroll_max.x)
        scroll_to_top(ctx, "")
        key_press(ctx, key(if keyboard { imgui.ImGuiKey.RightArrow } else { imgui.ImGuiKey.GamepadDpadRight }))
        if keyboard {
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 1,0"))?
        }
        else {
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 3,0"))?
        }

        key_press(ctx, key(.LeftArrow))
        im_check(ctx, imgui.rect_contains_rect(&window.inner_rect, nav_from_clipped_item_focus_item_rect(window)))?

        // Left
        nav_move_to(ctx, "Button 4,0")
        scroll_to_x(ctx, "", 0)
        scroll_to_top(ctx, "")
        key_press(ctx, key(if keyboard { imgui.ImGuiKey.LeftArrow } else { imgui.ImGuiKey.GamepadDpadLeft }))
        if keyboard {
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 3,0"))?
        }
        else {
            im_check_eq(ctx, imgui.get_focus_id(ctx.ui_context), driver.get_id(ctx, "Button 2,0"))?
        }

        key_press(ctx, key(if keyboard { imgui.ImGuiKey.RightArrow } else { imgui.ImGuiKey.GamepadDpadRight }))
        im_check(ctx, imgui.rect_contains_rect(&window.inner_rect, nav_from_clipped_item_focus_item_rect(window)))?
    }
    return .Ok
}

// [SECTION] nav_page_home_end_arrows

/** Test PageUp/PageDown/Home/End/arrow keys. */
nav_page_home_end_arrows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_page_home_end_arrows",
            gui_func = nav_page_home_end_arrows_gui,
            test_func = nav_page_home_end_arrows_test,
        }
    )
}

nav_page_home_end_arrows_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    if is_gui_func_only(ctx) {
        _ = imgui.begin(g, "Config", null, NO_SAVED | imgui.ImGuiWindowFlags_NoFocusOnAppearing)
        _ = imgui.checkbox(g, "UseClipper", &vars.use_clipper)
        imgui.end(g)
    }

    imgui.set_next_window_size(g, f32.[100, vars.window_size.y], .Always)

    // FIXME-NAV: Lack of ImGuiWindowFlags_NoCollapse breaks window scrolling without activable items.
    _ = imgui.begin(
        g,
        "Test Window",
        null,
        NO_SAVED
            | imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar
            | imgui.ImGuiWindowFlags_AlwaysHorizontalScrollbar
            | imgui.ImGuiWindowFlags_NoCollapse
    )
    vars.window_size.y = imgui.im_floor(
        imgui.get_cursor_pos_y(g)
            + imgui.get_text_line_height_with_spacing(g) * 20.8
            + imgui.get_style(g).scrollbar_size
    )
    storage : u8[16]
    if vars.use_clipper {
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, 200)
        loop {
            for i in clipper.display_start..<clipper.display_end {
                _ = imgui.small_button(g, format_into(storage, "OK %", i))
                imgui.same_line(g)
                _ = imgui.small_button(g, format_into(storage, "OK B%", i))
            }
        }
        while imgui.list_clipper_step(g, &clipper)
    }
    else {
        for i in 0..<200 {
            _ = imgui.small_button(g, format_into(storage, "OK %", i))
            imgui.same_line(g)
            _ = imgui.small_button(g, format_into(storage, "OK B%", i))
        }
    }
    imgui.end(g)
    return .Ok
}

nav_page_home_end_arrows_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    set_ref(ctx, "Test Window")
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    for step in 0..<2 {
        vars.use_clipper = step == 1
        log_info(ctx, "STEP %", step)

        // Test page up/page down/home/end keys WITH navigable items.
        yield(ctx, 2)
        g.nav_id = 0
        // memset(window->NavRectRel, 0, sizeof(window->NavRectRel));
        scroll_to_x(ctx, "", 0.0)
        scroll_to_y(ctx, "", 0.0)

        key_press(ctx, key(.PageDown))
        // Now focus changes to a last visible button.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 20"))?
        // Window is not scrolled.
        im_check(ctx, window.scroll.y == 0.0)?
        key_press(ctx, key(.PageDown))
        // Focus item on the next "page".
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 40"))?
        im_check(ctx, window.scroll.y > 0.0)?
        // Focus last item.
        key_press(ctx, key(.End))
        im_check(ctx, window.scroll.y == window.scroll_max.y)?
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 199"))?
        key_press(ctx, key(.PageUp))
        // Focus first item visible in the last section.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 179"))?
        // Window is not scrolled.
        im_check(ctx, window.scroll.y == window.scroll_max.y)?
        key_press(ctx, key(.PageUp))
        // Focus first item of previous "page".
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 159"))?
        // Window is not scrolled.
        im_check(ctx, 0 < window.scroll.y && window.scroll.y < window.scroll_max.y)?
        key_press(ctx, key(.RightArrow))
        im_check(ctx, window.scroll.x > 0.0)?
        // Focus first item in a second column, scrollbar moves.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK B159"))?
        key_press(ctx, key(.LeftArrow))
        // Focus first item in a second column, scrollbar moves.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 159"))?
        key_press(ctx, key(.Home))
        // Focus very first item.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 0"))?
        // Window is scrolled to the start.
        im_check_eq(ctx, window.scroll.y, 0.0)?

        /*
         * Test arrows keys WITH navigable items.
         * (This is a duplicate of most basic nav tests)
         */
        key_press(ctx, key(.DownArrow))
        im_check(ctx, window.scroll.y == 0.0)?
        // Focus second item without moving scrollbar.
        im_check(ctx, g.nav_id == driver.get_id(ctx, "OK 1"))?
        key_press(ctx, key(.UpArrow))
        im_check(ctx, window.scroll.y == 0.0)?
        // Focus first item without moving scrollbar.
        im_check(ctx, g.nav_id == driver.get_id(ctx, "OK 0"))?
        im_check(ctx, window.scroll.x == 0.0)?
        key_press(ctx, key(.RightArrow))
        im_check(ctx, window.scroll.x > 0.0)?
        // Focus first item in a second column, scrollbar moves.
        im_check(ctx, g.nav_id == driver.get_id(ctx, "OK B0"))?
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, window.scroll.x, 0.0)?
        // Focus first item in first column, scrollbar moves back.
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "OK 0"))?
    }
    return .Ok
}

// [SECTION] nav_scroll_when_no_items

/** Test PageUp/PageDown/Home/End/arrow keys, in a window with no items to navigate to. */
nav_scroll_when_no_items #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_scroll_when_no_items",
            gui_func = nav_scroll_when_no_items_gui,
            test_func = nav_scroll_when_no_items_test,
        }
    )
}

nav_scroll_when_no_items_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    if is_gui_func_only(ctx) {
        _ = imgui.begin(g, "Config", null, NO_SAVED)
        _ = imgui.checkbox(g, "UseClipper", &vars.use_clipper)
        imgui.end(g)
    }

    // FIXME-NAV: Lack of ImGuiWindowFlags_NoCollapse breaks window scrolling without activable items.
    imgui.set_next_window_size(g, f32.[imgui.calc_text_size(g, "OK 8").x, vars.window_size.y], .Always)
    _ = imgui.begin(
        g,
        "Test Window",
        null,
        NO_SAVED
            | imgui.ImGuiWindowFlags_AlwaysVerticalScrollbar
            | imgui.ImGuiWindowFlags_AlwaysHorizontalScrollbar
            | imgui.ImGuiWindowFlags_NoCollapse
    )
    vars.window_size.y = imgui.im_floor(
        imgui.get_cursor_pos_y(g) + imgui.get_frame_height_with_spacing(g) * 3.0 + imgui.get_style(g).scrollbar_size
    )
    storage : u8[16]
    if vars.use_clipper {
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, 20)
        loop {
            for i in clipper.display_start..<clipper.display_end {
                imgui.text_unformatted(g, format_into(storage, "OK %", i))
                imgui.same_line(g)
                imgui.text_unformatted(g, format_into(storage, "OK 5%", i))
            }
        }
        while imgui.list_clipper_step(g, &clipper)
    }
    else {
        for i in 0..<20 {
            imgui.text_unformatted(g, format_into(storage, "OK %", i))
            imgui.same_line(g)
            imgui.text_unformatted(g, format_into(storage, "OK 5%", i))
        }
    }
    imgui.end(g)
    return .Ok
}

nav_scroll_when_no_items_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    set_ref(ctx, "Test Window")
    vars :: &ctx.generic_vars
    window :: get_window_by_ref(ctx, "") or_return im_check(ctx, false)

    for step in 0..<2 {
        vars.use_clipper = step == 1
        log_info(ctx, "STEP %", step)

        /*
         * Test page up/page down/home/end keys WITHOUT any navigable items.
         * We have a scrollbar
         */
        im_check(ctx, window.scroll_max.y > 0.0)?
        // Reset starting position.
        imgui.set_scroll_y_window(window, 0.0)
        imgui.set_scroll_x_window(window, 0.0)

        // Scrolled down some, but not to the bottom.
        key_hold(ctx, key(.PageDown), 0.1)
        im_check(ctx, 0 < window.scroll.y && window.scroll.y < window.scroll_max.y)?
        // Scrolled all the way to the bottom.
        key_press(ctx, key(.End))
        im_check_eq(ctx, window.scroll.y, window.scroll_max.y)?
        // Scrolled up some, but not all the way to the top.
        last_scroll :: window.scroll.y
        key_hold(ctx, key(.PageUp), 0.1)
        im_check(ctx, 0 < window.scroll.y && window.scroll.y < last_scroll)?
        // Scrolled all the way to the top.
        key_press(ctx, key(.Home))
        im_check_eq(ctx, window.scroll.y, 0.0)?

        /*
         * Test arrows keys WITHOUT any navigable items
         * Scrolled window down by one tick.
         */
        key_hold(ctx, key(.DownArrow), 0.1)
        im_check_gt(ctx, window.scroll.y, 0.0)?
        // Scrolled window up by one tick (back to the top).
        key_hold(ctx, key(.UpArrow), 0.1)
        im_check_eq(ctx, window.scroll.y, 0.0)?
        im_check_eq(ctx, window.scroll.x, 0.0)?
        // Scrolled window right by one tick.
        key_hold(ctx, key(.RightArrow), 0.1)
        im_check_gt(ctx, window.scroll.x, 0.0)?
        // Scrolled window left by one tick (back to the start).
        key_hold(ctx, key(.LeftArrow), 0.1)
        im_check_eq(ctx, window.scroll.x, 0.0)?
    }
    return .Ok
}

// [SECTION] nav_tabbing_basic

/**
 * nav_tabbing_basic's variables: Bufs is 256 buffers of 5 bytes, the first five "buf0" to "buf4" (make_tabbing_vars).
 */
TabbingVars :: struct {
    step        : i32,
    widget_type : i32,
    floats      : f32[5],
    bufs        : u8[5][256],
}

/** TabbingVars as upstream's initializers make it: bufs[n] is "buf<n>" for the first five. */
make_tabbing_vars :: fn() -> TabbingVars {
    vars := TabbingVars.{}
    storage : u8[8]
    buffer_set(vars.bufs[0][0..<5], format_into(storage, "buf%", 0))
    buffer_set(vars.bufs[1][0..<5], format_into(storage, "buf%", 1))
    buffer_set(vars.bufs[2][0..<5], format_into(storage, "buf%", 2))
    buffer_set(vars.bufs[3][0..<5], format_into(storage, "buf%", 3))
    buffer_set(vars.bufs[4][0..<5], format_into(storage, "buf%", 4))
    return vars
}

/** Test using TAB to cycle through items. */
nav_tabbing_basic #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_INT_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED && imgui.WIDGETS_DRAG_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_tabbing_basic",
            gui_func = nav_tabbing_basic_gui,
            test_func = nav_tabbing_basic_test,
        },
        make_tabbing_vars()
    )
}

/** nav_tabbing_basic's out_widget lambda: item n's widget of the kind vars.widget_type says, over buf and v. */
nav_tabbing_basic_out_widget :: fn(
    g : ptr[mut imgui.ImGuiContext],
    widget_type : i32,
    label : string,
    buf : mut u8[],
    v : ptr[mut f32]
) {
    if widget_type == 0 {
        _ = imgui.input_text(g, label, buf, imgui.ImGuiInputTextFlags_None, null, null)
    }
    if widget_type == 1 {
        _ = imgui.slider_float(g, label, v, 0.0, 1.0)
    }
    if widget_type == 2 {
        _ = imgui.drag_float(g, label, v, 0.1, 0.0, 1.0)
    }
    if widget_type == 3 {
        _ = imgui.input_text_multiline(
            g,
            label,
            buf,
            f32.[0, imgui.get_text_line_height(g) * 2],
            imgui.ImGuiInputTextFlags_None,
            null,
            null
        )
    }
}

nav_tabbing_basic_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabbingVars](ctx)

    flags := NO_SAVED
    if vars.step == 0 {
        imgui.set_next_window_pos(g, get_main_monitor_work_pos(ctx) + f32.[10, 10])
        flags |= imgui.ImGuiWindowFlags_AlwaysAutoResize
    }
    if vars.step == 1 {
        // Ensure items are clipped
        imgui.set_next_window_size(g, f32.[100, 1])
    }
    _ = imgui.begin(g, "Test Window", null, flags)

    /*
     * ImGui::SetNextItemWidth(50);
     * ImGui::SliderInt("WidgetType", &vars.WidgetType, 0, 3);
     */
    if imgui.shortcut(g, key(.F1)) {
        vars.widget_type = clamp(vars.widget_type - 1, 0, 4)
    }
    if imgui.shortcut(g, key(.F2)) {
        vars.widget_type = clamp(vars.widget_type + 1, 0, 4)
    }
    for n in 0..<10 {
        imgui.text(g, "Filler")
    }

    nav_tabbing_basic_out_widget(g, vars.widget_type, "Item0", vars.bufs[0][0..<5], &vars.floats[0])
    nav_tabbing_basic_out_widget(g, vars.widget_type, "Item1", vars.bufs[1][0..<5], &vars.floats[1])
    if vars.step == 1 {
        im_check(ctx, !imgui.is_item_visible(g))?
    }
    imgui.push_item_flag(g, imgui.ImGuiItemFlags_NoTabStop, true)
    nav_tabbing_basic_out_widget(g, vars.widget_type, "Item2", vars.bufs[2][0..<5], &vars.floats[2])
    imgui.pop_item_flag(g)
    nav_tabbing_basic_out_widget(g, vars.widget_type, "Item3", vars.bufs[3][0..<5], &vars.floats[3])
    nav_tabbing_basic_out_widget(g, vars.widget_type, "Item4", vars.bufs[4][0..<5], &vars.floats[4])

    imgui.end(g)
    return .Ok
}

nav_tabbing_basic_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[TabbingVars](ctx)

    set_ref(ctx, "Test Window")
    for widget_type in 0..<4 {
        vars.widget_type = cast[i32](widget_type)
        for step in 0..<2 {
            // Tabbing through clipped items is yet unsupported (upstream runs step 1 only under IMGUI_BROKEN_TESTS)
            if step == 1 {
                continue
            }
            vars.step = cast[i32](step)
            /*
             * Step 0: Make sure tabbing works on unclipped widgets
             * Step 1: Make sure tabbing works on clipped widgets
             */
            log_info(ctx, "STEP % WidgetType=%", vars.step, vars.widget_type)

            im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item0"))?
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item1"))?
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item3"))?
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item4"))?

            // Test wrapping
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item0"))?

            // Test Shift+Tab
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item4"))?
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item3"))?
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item1"))?
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item0"))?
            key_press(ctx, key(.Escape))

            /*
             * Test departing from a TabStop=0 item
             * <-- Activate with mouse
             */
            item_input(ctx, "Item2")
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item2"))?
            key_press(ctx, key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item3"))?
            // <-- Activate with mouse
            item_input(ctx, "Item2")
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item2"))?
            key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
            im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Item1"))?

            // <-- Activate with mouse. This disable nav cursor.
            item_input(ctx, "Item0")
            key_press(ctx, key(.Escape))
        }
    }
    return .Ok
}

// [SECTION] nav_tabbing_clipped

/** Test tabbing through clipped/non-visible items (#4449) + using ImGuiListClipper. */
nav_tabbing_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_INT_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_tabbing_clipped",
            gui_func = nav_tabbing_clipped_gui,
            test_func = nav_tabbing_clipped_test,
        }
    )
}

nav_tabbing_clipped_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars

    // Ensure items are clipped
    imgui.set_next_window_size(g, f32.[400, 100])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    /*
     * if (vars.Step == 0)
     * {
     *     for (int n = 0; n < 50; n++)
     *         ImGui::InputInt(Str30f("Input%d", n).c_str(), &vars.Int1, 0, 0);
     * }
     * else
     */
    {
        clipper := imgui.ImGuiListClipper.{}
        imgui.list_clipper_begin(g, &clipper, 50)
        loop {
            for n in clipper.display_start..<clipper.display_end {
                storage : u8[32]
                _ = imgui.input_int(
                    g,
                    format_into(storage, "Input%", n),
                    &vars.int_1,
                    0,
                    0,
                    imgui.ImGuiInputTextFlags_None
                )
            }
        }
        while imgui.list_clipper_step(g, &clipper)
    }
    imgui.end(g)
    return .Ok
}

nav_tabbing_clipped_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    storage : u8[32]
    for n in 0..<52 {
        key_press(ctx, key(.Tab))
        im_check_eq(ctx, g.active_id, driver.get_id(ctx, format_into(storage, "Input%", n % 50)))?
    }
    // Should be on 51
    for n in 0..<4 {
        im_check_eq(ctx, g.active_id, driver.get_id(ctx, format_into(storage, "Input%", (51 - n) % 50)))?
        key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))
        im_check_eq(ctx, g.active_id, driver.get_id(ctx, format_into(storage, "Input%", (50 - n) % 50)))?
    }
    return .Ok
}

// [SECTION] nav_tabbing_flattened

/**
 * Test tabbing through flattened windows (cad790d4).
 * Also test for clipped windows item not being clipped when tabbing through a normally clipped child (e790fc0e)
 */
nav_tabbing_flattened #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_INT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_tabbing_flattened",
            gui_func = nav_tabbing_flattened_gui,
            test_func = nav_tabbing_flattened_test,
        }
    )
}

/** nav_tabbing_flattened's InputInt fields first to last - 1, named "Input<n>", all over vars.int_1. */
nav_tabbing_flattened_inputs :: fn(ctx : ptr[mut ImGuiTestContext], first : i32, last : i32) {
    g :: ctx.ui_context
    for n in first..<last {
        storage : u8[32]
        _ = imgui.input_int(
            g,
            format_into(storage, "Input%", n),
            &ctx.generic_vars.int_1,
            0,
            0,
            imgui.ImGuiInputTextFlags_None
        )
    }
}

nav_tabbing_flattened_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    nav_tabbing_flattened_inputs(ctx, 0, 4)

    child_flags :: imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_NavFlattened
    _ = imgui.begin_child(g, "Child 1", f32.[0, imgui.get_frame_height_with_spacing(g) * 3], child_flags)
    nav_tabbing_flattened_inputs(ctx, 4, 8)
    imgui.end_child(g)

    nav_tabbing_flattened_inputs(ctx, 8, 10)

    _ = imgui.begin_child(g, "Child 2", f32.[0, imgui.get_frame_height_with_spacing(g) * 3], child_flags)
    nav_tabbing_flattened_inputs(ctx, 10, 14)
    _ = imgui.begin_child(g, "Child 3", f32.[0, imgui.get_frame_height_with_spacing(g) * 3], child_flags)
    nav_tabbing_flattened_inputs(ctx, 14, 18)
    imgui.end_child(g)
    nav_tabbing_flattened_inputs(ctx, 18, 20)
    imgui.end_child(g)
    imgui.end(g)
    return .Ok
}

nav_tabbing_flattened_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    item_info := ImGuiTestItemInfo.{}
    storage : u8[32]
    set_ref(ctx, "Test Window")
    for n in 0..<22 {
        key_press(ctx, key(.Tab))
        item_info = item_info_id(ctx, g.active_id)
        im_check(ctx, item_info.id != 0)?
        im_check_str_eq(ctx, test_item_info_debug_label(&item_info), format_into(storage, "Input%", n % 20))?
    }
    // Should be on 21
    for n in 0..<4 {
        item_info = item_info_id(ctx, g.active_id)
        im_check(ctx, item_info.id != 0)?
        im_check_str_eq(ctx, test_item_info_debug_label(&item_info), format_into(storage, "Input%", (21 - n) % 20))?

        key_press(ctx, imgui.ImGuiMod_Shift | key(.Tab))

        item_info = item_info_id(ctx, g.active_id)
        im_check(ctx, item_info.id != 0)?
        im_check_str_eq(ctx, test_item_info_debug_label(&item_info), format_into(storage, "Input%", (20 - n) % 20))?
    }
    return .Ok
}

// [SECTION] nav_focus_api

/** Test SetKeyboardFocusHere(). */
nav_focus_api #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_INT_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_api",
            gui_func = nav_focus_api_gui,
            test_func = nav_focus_api_test,
        }
    )
}

nav_focus_api_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    vars :: &ctx.generic_vars
    str_1 :: vars.str_1[0..<vars.str_1.count]
    str_2 :: vars.str_2[0..<vars.str_2.count]
    no_flags :: imgui.ImGuiInputTextFlags_None
    if vars.step == 1 {
        imgui.set_keyboard_focus_here(g)
        _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
    }
    else if vars.step == 2 {
        _ = imgui.input_text(g, "Text2", str_1, no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
        imgui.set_keyboard_focus_here(g, -1)
    }
    else if vars.step == 3 {
        // Multiple overriding calls in same frame (last gets it)
        imgui.set_keyboard_focus_here(g)
        _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
        imgui.set_keyboard_focus_here(g)
        _ = imgui.input_text(g, "Text2", str_1, no_flags, null, null)
    }
    else if vars.step == 4 {
        // Sub-component
        imgui.set_keyboard_focus_here(g, 2)
        _ = imgui.slider_float4(g, "Float4", cast[ptr[mut f32[4]]](&vars.float_array[0]), 0.0, 1.0)
    }
    else if vars.step == 5 {
        if vars.bool_1 {
            imgui.set_keyboard_focus_here(g)
            _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
        }
        _ = imgui.input_text(g, "NoFocus1", str_2, no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
    }
    else if vars.step == 6 {
        if vars.bool_1 {
            _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
            imgui.set_keyboard_focus_here(g, -1)
        }
        _ = imgui.input_text(g, "NoFocus1", str_2, no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
    }
    else if vars.step == 7 {
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_NoTabStop, true)
        imgui.set_keyboard_focus_here(g)
        _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
        imgui.pop_item_flag(g)
    }
    else if vars.step == 8 {
        imgui.set_keyboard_focus_here(g)
        _ = imgui.button(g, "Button1")
        test_generic_item_status_query_set(g, &vars.status, false)
    }
    else if vars.step == 9 {
        // #4761
        if imgui.button(g, "Focus") {
            // if (!ImGui::IsAnyItemActive())
            imgui.set_keyboard_focus_here(g)
        }
        _ = imgui.input_text_multiline(g, "TextMultiline1", str_1, f32.[0, 0], no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
    }
    else if vars.step == 10 {
        // #4761
        focus :: imgui.button(g, "Focus")
        _ = imgui.input_text_multiline(g, "TextMultiline2", str_1, f32.[0, 0], no_flags, null, null)
        test_generic_item_status_query_set(g, &vars.status, false)
        if focus {
            // if (!ImGui::IsAnyItemActive())
            imgui.set_keyboard_focus_here(g, -1)
        }
    }
    else if vars.step == 11 {
        // Test non-wrapping of SetKeyboardFocusHere(0)
        _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
        _ = imgui.input_text(g, "Text2", str_1, no_flags, null, null)
        imgui.set_keyboard_focus_here(g, 0)
        _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
        _ = imgui.input_text(g, "Text3", str_1, no_flags, null, null)
        imgui.end(g)
    }
    else if vars.step == 12 {
        // Test non-wrapping of SetKeyboardFocusHere(-1)
        imgui.set_keyboard_focus_here(g, -1)
        _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
        _ = imgui.input_text(g, "Text2", str_1, no_flags, null, null)
        _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
        _ = imgui.input_text(g, "Text3", str_1, no_flags, null, null)
        imgui.end(g)
    }
    imgui.end(g)
    return .Ok
}

nav_focus_api_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")

    // Test focusing next item with SetKeyboardFocusHere(0)
    vars.step = 1
    yield(ctx)
    im_check(ctx, g.active_id == 0)?
    im_check(ctx, vars.status.activated == 0)?
    yield(ctx)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Text1"))?
    im_check(ctx, vars.status.activated == 1)?

    // Test that ActiveID gets cleared when not alive
    vars.step = 0
    yield(ctx, 2)
    im_check(ctx, g.active_id == 0)?

    // Test focusing previous item with SetKeyboardFocusHere(-1)
    vars.step = 2
    yield(ctx)
    im_check(ctx, g.active_id == 0)?
    im_check(ctx, vars.status.activated == 0)?
    yield(ctx)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Text2"))?
    im_check_eq(ctx, vars.status.activated, 1)?

    vars.step = 0
    yield(ctx, 2)

    // Test focusing next item with SetKeyboardFocusHere(0)
    vars.step = 9
    yield(ctx)
    im_check(ctx, g.active_id == 0)?
    im_check(ctx, vars.status.active == 0)?
    item_click(ctx, "Focus")
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "TextMultiline1"))?
    im_check(ctx, vars.status.active == 1)?

    // Test that ActiveID gets cleared when not alive
    vars.step = 0
    yield(ctx, 2)
    im_check(ctx, g.active_id == 0)?

    // Test focusing previous item with SetKeyboardFocusHere(-1)
    vars.step = 10
    yield(ctx)
    im_check(ctx, g.active_id == 0)?
    im_check(ctx, vars.status.active == 0)?
    item_click(ctx, "Focus")
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "TextMultiline2"))?
    im_check_eq(ctx, vars.status.active, 1)?

    // Test non-wrapping of SetKeyboardFocusHere(0)
    vars.step = 11
    yield(ctx, 3)
    im_check(ctx, g.active_id == 0)?

    // Test non-wrapping of SetKeyboardFocusHere(-1)
    vars.step = 12
    yield(ctx, 3)
    im_check(ctx, g.active_id == 0)?

    // Test multiple overriding calls to SetKeyboardFocusHere() in same frame (last gets it)
    vars.step = 0
    yield(ctx, 2)
    vars.step = 3
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Text2"))?

    // Test accessing a sub-component
    vars.step = 0
    yield(ctx, 2)
    vars.step = 4
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Float4/$$2"))?

    // Test focusing next item when it disappears (#432)
    vars.step = 5
    vars.bool_1 = true
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Text1"))?
    im_check_eq(ctx, vars.status.activated, 0)?
    vars.bool_1 = false
    yield(ctx)
    im_check_eq(ctx, vars.status.activated, 0)?
    vars.step = 0
    yield(ctx)

    // Test focusing previous item when it disappears.
    vars.step = 6
    vars.bool_1 = true
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Text1"))?
    im_check_eq(ctx, vars.status.activated, 0)?
    vars.bool_1 = false
    yield(ctx)
    yield(ctx)
    im_check_eq(ctx, g.active_id, cast[imgui.ImGuiID](0))?
    im_check_eq(ctx, vars.status.activated, 0)?

    // Test API focusing an item that has PushTabStop(false)
    vars.step = 7
    yield(ctx, 2)
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "Text1"))?
    im_check_eq(ctx, vars.status.activated, 1)?

    // While we are there verify that we can use the InputText() while repeatedly refocusing it (issue #4682)
    vars.str_1[0] = 0
    /*
     * ctx->ItemNavActivate("Text1"); // Unnecessary and anyway will assert as focus request already in progress,
     * conflicting
     */
    key_chars_replace_enter(ctx, "Hello")
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "Hello")?
    // ctx->ItemNavActivate("Text1");
    key_chars_replace_enter(ctx, "")
    im_check_str_eq(ctx, c_string(vars.str_1[0..<vars.str_1.count]), "")?

    // Test that SetKeyboardFocusHere() on a Button() does not trigger it.
    vars.step = 8
    vars.bool_1 = true
    yield(ctx, 2)
    im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "Button1"))?
    im_check_eq(ctx, vars.status.activated, 0)?
    return .Ok
}

// [SECTION] nav_focus_api_clipped

/** nav_focus_api_clipped's variables. */
SetFocusVars :: struct {
    str_1 : u8[256],
    step : i32,
    status : ImGuiTestGenericItemStatus[3],
}

/** Test SetKeyboardFocusHere() on clipped items (#343, #4079, #2352). */
nav_focus_api_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_TEXT_TESTS_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_api_clipped",
            gui_func = nav_focus_api_clipped_gui,
            test_func = nav_focus_api_clipped_test,
        },
        SetFocusVars.{}
    )
}

/** nav_focus_api_clipped's 50 lines of filler text. */
nav_focus_api_clipped_dummies :: fn(g : ptr[mut imgui.ImGuiContext]) {
    for n in 0..<50 {
        imgui.text(g, "Dummy %", n)
    }
}

nav_focus_api_clipped_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 200], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    vars :: get_vars[SetFocusVars](ctx)
    str_1 :: vars.str_1[0..<vars.str_1.count]
    no_flags :: imgui.ImGuiInputTextFlags_None
    nav_focus_api_clipped_dummies(g)

    _ = imgui.input_text(g, "Text1", str_1, no_flags, null, null)
    test_generic_item_status_query_set(g, &vars.status[0], false)
    if vars.step == 1 {
        imgui.set_keyboard_focus_here(g, -1)
    }

    nav_focus_api_clipped_dummies(g)

    _ = imgui.input_text(g, "Text2", str_1, no_flags, null, null)
    test_generic_item_status_query_set(g, &vars.status[1], false)
    if vars.step == 2 {
        imgui.set_keyboard_focus_here(g, -1)
    }

    nav_focus_api_clipped_dummies(g)

    _ = imgui.input_text(g, "Text3", str_1, no_flags, null, null)
    test_generic_item_status_query_set(g, &vars.status[2], false)
    if vars.step == 3 {
        imgui.set_keyboard_focus_here(g, -1)
    }

    imgui.end(g)
    return .Ok
}

nav_focus_api_clipped_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")

    vars :: get_vars[SetFocusVars](ctx)

    im_check(ctx, g.active_id == 0)?
    vars.step = 1
    // Takes two frame
    yield(ctx)
    im_check(ctx, g.active_id == 0)?
    yield(ctx)
    im_check(ctx, g.active_id == driver.get_id(ctx, "Text1"))?
    im_check(ctx, vars.status[0].visible == 1)?
    im_check(ctx, vars.status[1].visible == 0)?
    im_check(ctx, vars.status[2].visible == 0)?
    yield(ctx, 2)

    vars.step = 2
    yield(ctx, 2)
    im_check(ctx, g.active_id == driver.get_id(ctx, "Text2"))?
    im_check(ctx, vars.status[0].visible == 0)?
    im_check(ctx, vars.status[1].visible == 1)?
    im_check(ctx, vars.status[2].visible == 0)?

    vars.step = 3
    yield(ctx, 2)
    im_check(ctx, g.active_id == driver.get_id(ctx, "Text3"))?
    im_check(ctx, vars.status[0].visible == 0)?
    im_check(ctx, vars.status[1].visible == 0)?
    im_check(ctx, vars.status[2].visible == 1)?

    vars.step = 1
    yield(ctx)
    vars.step = 0
    yield(ctx)
    im_check(ctx, g.active_id == driver.get_id(ctx, "Text1"))?
    im_check(ctx, vars.status[0].visible == 1)?
    im_check(ctx, vars.status[1].visible == 0)?
    im_check(ctx, vars.status[2].visible == 0)?
    return .Ok
}

// [SECTION] nav_focus_api_remote

/** Test SetKeyboardFocusHere() accross windows (#7226). */
nav_focus_api_remote #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_TEXT_TESTS_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_api_remote",
            gui_func = nav_focus_api_remote_gui,
            test_func = nav_focus_api_remote_test,
        }
    )
}

nav_focus_api_remote_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_focus := -1
    _ = imgui.begin(g, "Test Window 1", null, NO_SAVED)
    if imgui.button(g, "Focus A") {
        set_focus = 0
    }
    if imgui.button(g, "Focus B") {
        set_focus = 1
    }
    imgui.end(g)

    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    if imgui.button(g, "Focus A") {
        set_focus = 0
    }
    if imgui.button(g, "Focus B") {
        set_focus = 1
    }
    imgui.end(g)

    dummy : u8[16]
    _ = imgui.begin(g, "Test Window 1", null, NO_SAVED)
    if set_focus == 0 {
        imgui.set_keyboard_focus_here(g)
    }
    _ = imgui.input_text(g, "Item A", dummy[0..<dummy.count], imgui.ImGuiInputTextFlags_None, null, null)
    imgui.end(g)
    _ = imgui.begin(g, "Test Window 2", null, NO_SAVED)
    if set_focus == 1 {
        imgui.set_keyboard_focus_here(g)
    }
    _ = imgui.input_text(g, "Item B", dummy[0..<dummy.count], imgui.ImGuiInputTextFlags_None, null, null)
    imgui.end(g)
    return .Ok
}

nav_focus_api_remote_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    item_click(ctx, "//Test Window 1/Focus A")
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//Test Window 1/Item A"))?
    item_click(ctx, "//Test Window 1/Focus B")
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//Test Window 2/Item B"))?
    item_click(ctx, "//Test Window 2/Focus A")
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//Test Window 1/Item A"))?
    item_click(ctx, "//Test Window 2/Focus B")
    im_check_eq(ctx, g.active_id, driver.get_id(ctx, "//Test Window 2/Item B"))?
    return .Ok
}

// [SECTION] nav_focus_api_on_window_void

/** Test making a focus request upon reacting on a click to e.g. a Text() item. (#9382) */
nav_focus_api_on_window_void #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // Focusing the slider activates it for text input (ImGuiActivateFlags_PreferInput): TempInputScalar, over InputText
    needs(t, NAV_INPUT_INT_TESTS_PORTED && imgui.WIDGETS_SLIDER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_focus_api_on_window_void",
            gui_func = nav_focus_api_on_window_void_gui,
            test_func = nav_focus_api_on_window_void_test,
        }
    )
}

nav_focus_api_on_window_void_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: &ctx.generic_vars
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    imgui.text(g, "Some Text")
    vars.pos = (imgui.get_item_rect_min(g) + imgui.get_item_rect_max(g)) * 0.5
    focus :: imgui.is_item_clicked(g)
    _ = imgui.slider_float(g, "float", &vars.float_1, 0.0, 1.0)
    if focus {
        imgui.set_keyboard_focus_here(g, -1)
    }
    imgui.end(g)
    return .Ok
}

nav_focus_api_on_window_void_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    vars :: &ctx.generic_vars
    set_ref(ctx, "Test Window")
    window_focus(ctx, "")
    mouse_move_to_pos(ctx, vars.pos)
    mouse_click(ctx)
    im_check_eq(ctx, imgui.get_active_id(ctx.ui_context), driver.get_id(ctx, "float"))?
    return .Ok
}

// [SECTION] nav_wrapping

/** nav_wrapping's variables (NavWrappingWars upstream). */
NavWrappingVars :: struct {
    wrap_flags : imgui.ImGuiNavMoveFlags = imgui.ImGuiNavMoveFlags_WrapY,
    use_button : bool = false,
    alt_layout : bool = false,
}

/** Test wrapping behavior. */
nav_wrapping #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && imgui.WIDGETS_SELECTABLE_PORTED)?
    return run_test_with_vars(
        t,
        ImGuiTest.{category = "nav", name = "nav_wrapping", gui_func = nav_wrapping_gui, test_func = nav_wrapping_test},
        NavWrappingVars.{}
    )
}

/** RadioButton(label, &vars.WrapFlags, flags): a radio button setting the wrap flags to flags. */
nav_wrapping_radio :: fn(
    g : ptr[mut imgui.ImGuiContext],
    vars : ptr[mut NavWrappingVars],
    label : string,
    flags : imgui.ImGuiNavMoveFlags
) {
    if imgui.radio_button_bool(g, label, vars.wrap_flags == flags) {
        vars.wrap_flags = flags
    }
}

nav_wrapping_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavWrappingVars](ctx)

    imgui.set_next_window_size(g, f32.[300, 300], .Appearing)

    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    for ny in 0..<4 {
        for nx in 0..<4 {
            if vars.alt_layout == false && ny == 3 && nx >= 2 {
                continue
            }
            if vars.alt_layout == true && nx == 3 && ny >= 2 {
                continue
            }
            if nx > 0 {
                imgui.same_line(g)
            }
            storage : u8[32]
            label :: format_into(storage, "%,%", ny, nx)
            if vars.use_button {
                _ = imgui.button(g, label, f32.[40, 40])
            }
            else {
                _ = imgui.selectable(g, label, true, 0, f32.[40, 40])
            }
        }
    }
    if vars.wrap_flags != 0 {
        imgui.nav_move_request_try_wrapping(g, imgui.get_current_window(g), vars.wrap_flags)
    }
    window_rect :: imgui.window_rect(imgui.get_current_window(g))
    options_pos :: imgui.rect_get_bl(&window_rect)
    imgui.end(g)

    /*
     * Options
     * if (ctx->IsGuiFuncOnly())
     */
    {
        imgui.set_next_window_pos(g, options_pos)
        _ = imgui.begin(g, "Test Options", null, NO_SAVED | imgui.ImGuiWindowFlags_NoFocusOnAppearing)
        nav_wrapping_radio(g, vars, "ImGuiNavMoveFlags_None", imgui.ImGuiNavMoveFlags_None)
        nav_wrapping_radio(g, vars, "ImGuiNavMoveFlags_WrapX", imgui.ImGuiNavMoveFlags_WrapX)
        nav_wrapping_radio(g, vars, "ImGuiNavMoveFlags_WrapY", imgui.ImGuiNavMoveFlags_WrapY)
        nav_wrapping_radio(g, vars, "ImGuiNavMoveFlags_LoopX", imgui.ImGuiNavMoveFlags_LoopX)
        nav_wrapping_radio(g, vars, "ImGuiNavMoveFlags_LoopY", imgui.ImGuiNavMoveFlags_LoopY)
        _ = imgui.checkbox(g, "AltLayout", &vars.alt_layout)
        imgui.end(g)
    }
    return .Ok
}

nav_wrapping_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    vars :: get_vars[NavWrappingVars](ctx)
    vars.use_button = false
    set_ref(ctx, "Test Window")

    for input_source in 0..<2 {
        key_up :: key(if input_source == 0 { imgui.ImGuiKey.UpArrow } else { imgui.ImGuiKey.GamepadDpadUp })
        key_down :: key(if input_source == 0 { imgui.ImGuiKey.DownArrow } else { imgui.ImGuiKey.GamepadDpadDown })
        key_left :: key(if input_source == 0 { imgui.ImGuiKey.LeftArrow } else { imgui.ImGuiKey.GamepadDpadLeft })
        key_right :: key(if input_source == 0 { imgui.ImGuiKey.RightArrow } else { imgui.ImGuiKey.GamepadDpadRight })

        vars.wrap_flags = imgui.ImGuiNavMoveFlags_None
        item_click(ctx, "0,0")
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,1"))?
        key_press(ctx, key_right)
        key_press(ctx, key_right)
        im_check(ctx, g.nav_id == driver.get_id(ctx, "0,3"))?
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,3"))?
        item_click(ctx, "3,1")
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
        item_click(ctx, "2,2")
        key_press(ctx, key_down)
        /*
         * FIXME: 2023/05/15: It is debatable whether pressing down here should reach (3,1). The opposite (3,1) + Right
         * currently doesn't reach (2.2)
         */
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
        key_press(ctx, key_up)
        // Restore preferred pos
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "2,2"))?

        vars.wrap_flags = imgui.ImGuiNavMoveFlags_WrapX
        item_click(ctx, "0,0")
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,1"))?
        key_press(ctx, key_right)
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,3"))?
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "1,0"))?
        // Mash to get to the end of list
        for n in 0..<50 {
            key_press(ctx, key_right)
        }
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
        key_press(ctx, key_left)
        key_press(ctx, key_left)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "2,3"))?

        vars.wrap_flags = imgui.ImGuiNavMoveFlags_LoopX
        item_click(ctx, "0,0")
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,1"))?
        key_press(ctx, key_right)
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,3"))?
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,0"))?
        key_press(ctx, key_left)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,3"))?
        item_click(ctx, "3,0")
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,0"))?
        key_press(ctx, key_left)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
        key_press(ctx, key_left)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,0"))?

        /*
         * FIXME: LoopY/WrapY currently have some issues easy to see with AltLayout=false
         * Presumably due to Y bias since the equivalent problem with AltLayout=true doesn't happen with LoopX/WrapX
         */
        vars.wrap_flags = imgui.ImGuiNavMoveFlags_LoopY
        item_click(ctx, "0,0")
        key_press(ctx, key_right)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,1"))?
        key_press(ctx, key_down)
        key_press(ctx, key_down)
        key_press(ctx, key_down)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
        key_press(ctx, key_down)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "0,1"))?
        key_press(ctx, key_up)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, "3,1"))?
    }

    /*
     * Upstream's IMGUI_BROKEN_TESTS notes:
     * FIXME: LoopY up from 0,2 to 2,2 fails, goes to 3.1 -> maybe looping/wrapping should apply a bias (scoring weight)
     * on the other axis? FIXME: LoopY down from 2,2 to 0,2 fails, goes to 3.1 -> maybe looping/wrapping should apply a
     * bias (scoring weight) on the other axis?
     */
    return .Ok
}

// [SECTION] nav_wrapping_clipped

/**
 * Test wrapping behavior with clipper (test modeled after "nav_focus_api_clipped")
 * This works because CalcListClipping() adds NavScoringRect but is currently not super efficient.
 */
nav_wrapping_clipped #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_INPUT_INT_TESTS_PORTED && imgui.IMGUI_LIST_CLIPPER_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_wrapping_clipped",
            gui_func = nav_wrapping_clipped_gui,
            test_func = nav_wrapping_clipped_test,
        }
    )
}

nav_wrapping_clipped_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    imgui.set_next_window_size(g, f32.[300, 300], .Appearing)
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)
    vars :: &ctx.generic_vars
    clipper := imgui.ImGuiListClipper.{}
    imgui.list_clipper_begin(g, &clipper, 50)
    loop {
        for n in clipper.display_start..<clipper.display_end {
            storage : u8[32]
            _ = imgui.input_int(g, format_into(storage, "Input%", n), &vars.int_1, 0, 0, imgui.ImGuiInputTextFlags_None)
        }
    }
    while imgui.list_clipper_step(g, &clipper)
    imgui.nav_move_request_try_wrapping(g, imgui.get_current_window(g), imgui.ImGuiNavMoveFlags_LoopY)
    imgui.end(g)
    return .Ok
}

nav_wrapping_clipped_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")
    storage : u8[32]

    for input_source in 0..<2 {
        key_up :: key(if input_source == 0 { imgui.ImGuiKey.UpArrow } else { imgui.ImGuiKey.GamepadDpadUp })
        key_down :: key(if input_source == 0 { imgui.ImGuiKey.DownArrow } else { imgui.ImGuiKey.GamepadDpadDown })

        for n in 0..<52 {
            im_check_eq(ctx, g.nav_id, driver.get_id(ctx, format_into(storage, "Input%", n % 50)))?
            key_press(ctx, key_down)
            im_check_eq(ctx, g.nav_id, driver.get_id(ctx, format_into(storage, "Input%", (n + 1) % 50)))?
        }
        // Should be on 51
        for n in 0..<4 {
            im_check_eq(ctx, g.nav_id, driver.get_id(ctx, format_into(storage, "Input%", (52 - n) % 50)))?
            key_press(ctx, key_up)
            im_check_eq(ctx, g.nav_id, driver.get_id(ctx, format_into(storage, "Input%", (51 - n) % 50)))?
        }

        nav_move_to(ctx, "Input0")
    }
    return .Ok
}

// [SECTION] nav_columns_clip

/** Test clipping behavior within columns which are not "push-scrollable" containers (#2221). */
nav_columns_clip #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    needs(t, NAV_TESTS_PORTED && TABLES_PORTED && imgui.TABLES_LEGACY_COLUMNS_PORTED && imgui.WIDGETS_LAYOUT_PORTED)?
    return run_test(
        t,
        ImGuiTest.{
            category = "nav",
            name = "nav_columns_clip",
            gui_func = nav_columns_clip_gui,
            test_func = nav_columns_clip_test,
        }
    )
}

nav_columns_clip_gui :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    sz_large :: f32.[400, 0.0]
    // Auto
    sz_small :: f32.[0.0, 0.0]
    imgui.push_style_var(g, .ButtonTextAlign, f32.[0.0, 0.0])
    imgui.set_next_window_size(g, f32.[200, 500])
    _ = imgui.begin(g, "Test Window", null, NO_SAVED)

    imgui.columns(g, 2)
    _ = imgui.button(g, "0-SMALL", sz_small)
    imgui.next_column(g)
    _ = imgui.button(g, "0-LARGE", sz_large)
    imgui.next_column(g)
    _ = imgui.button(g, "1-LARGE", sz_large)
    imgui.next_column(g)
    _ = imgui.button(g, "1-SMALL", sz_small)
    imgui.columns(g, 1)

    imgui.separator(g)
    if imgui.begin_table(g, "table", 2, imgui.ImGuiTableFlags_None, f32.[0, 0], 0.0) {
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "2-SMALL", sz_small)
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "2-LARGE", sz_large)
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "3-LARGE", sz_large)
        _ = imgui.table_next_column(g)
        _ = imgui.button(g, "3-SMALL", sz_small)
        imgui.end_table(g)
    }
    imgui.end(g)
    imgui.pop_style_var(g)
    return .Ok
}

nav_columns_clip_test :: fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome {
    g :: ctx.ui_context
    set_ref(ctx, "Test Window")

    for set_n in 0..<4 {
        item_l := ""
        item_r := ""
        match set_n {
            case 0 => {
                item_l = "0-SMALL"
                item_r = "0-LARGE"
            }
            case 1 => {
                item_l = "1-LARGE"
                item_r = "1-SMALL"
            }
            case 2 => {
                item_l = "table/2-SMALL"
                item_r = "table/2-LARGE"
            }
            case _ => {
                item_l = "table/3-LARGE"
                item_r = "table/3-SMALL"
            }
        }
        item_click(ctx, item_l)
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, item_l))?
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, item_r))?
        // No-op
        key_press(ctx, key(.RightArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, item_r))?
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, item_l))?
        // No-op
        key_press(ctx, key(.LeftArrow))
        im_check_eq(ctx, g.nav_id, driver.get_id(ctx, item_l))?
    }
    return .Ok
}
