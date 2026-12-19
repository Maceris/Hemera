package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ERROR CHECKING, STATE RECOVERY
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_ERROR_CHECKING_PORTED :: true

// [SECTION] ERROR CHECKING, STATE RECOVERY

/*
 * - DebugCheckVersionAndDataLayout() (called via IMGUI_CHECKVERSION() macros)
 * - ErrorCheckUsingSetCursorPosToExtendParentBoundaries()
 * - ErrorCheckNewFrameSanityChecks()
 * - ErrorCheckEndFrameSanityChecks()
 * - ErrorRecoveryStoreState()
 * - ErrorRecoveryTryToRecoverState()
 * - ErrorRecoveryTryToRecoverWindowState()
 * - ErrorLog()
 */

/*
 * Verify ABI compatibility between caller code and compiled version of Dear ImGui. This helps detect some build issues.
 * Called by IMGUI_CHECKVERSION().
 * Verify that the type sizes are matching between the calling file's compilation unit and imgui.cpp's compilation unit
 * If this triggers you have mismatched headers and compiled code versions.
 * - It could be because of a build issue (using new headers with old compiled code)
 * - It could be because of mismatched configuration #define, compilation settings, packing pragma etc.
 * THE CONFIGURATION SETTINGS MENTIONED IN imconfig.h MUST BE SET FOR ALL COMPILATION UNITS INVOLVED WITH DEAR IMGUI.
 * Which is why it is required you put them in your imconfig file (and NOT only before including imgui.h).
 * Otherwise it is possible that different compilation units would see different structure layouts.
 * If you don't want to modify imconfig.h you can use the IMGUI_USER_CONFIG define to change filename.
 */
/**
 * DebugCheckVersionAndDataLayout: whether a caller's version and sizes are the library's; each mismatch asserts.
 *
 * @param version The caller's DEAR_IMGUI_VERSION.
 * @param sz_io The caller's size_of(ImGuiIO), in bytes; the other sizes likewise, of ImGuiStyle, ImVec2, ImVec4,
 *     ImDrawVert and ImDrawIdx.
 */
debug_check_version_and_data_layout :: fn(
    version : string,
    sz_io : usize,
    sz_style : usize,
    sz_vec2 : usize,
    sz_vec4 : usize,
    sz_vert : usize,
    sz_idx : usize
) -> bool {
    error := false
    if version != DEAR_IMGUI_VERSION {
        error = true
        assert(false, "Mismatched version string!")
    }
    if sz_io != size_of(ImGuiIO) {
        error = true
        assert(false, "Mismatched struct layout!")
    }
    if sz_style != size_of(ImGuiStyle) {
        error = true
        assert(false, "Mismatched struct layout!")
    }
    if sz_vec2 != size_of(ImVec2) {
        error = true
        assert(false, "Mismatched struct layout!")
    }
    if sz_vec4 != size_of(ImVec4) {
        error = true
        assert(false, "Mismatched struct layout!")
    }
    if sz_vert != size_of(ImDrawVert) {
        error = true
        assert(false, "Mismatched struct layout!")
    }
    if sz_idx != size_of(ImDrawIdx) {
        error = true
        assert(false, "Mismatched struct layout!")
    }
    return !error
}

/*
 * Until 1.89 (August 2022, IMGUI_VERSION_NUM < 18814) it was legal to use SetCursorPos()/SetCursorScreenPos()
 * to extend contents size of our parent container (e.g. window contents size, which is used for auto-resizing
 * windows, table column contents size used for auto-resizing columns, group size).
 * This was causing issues and ambiguities and we needed to retire that.
 * 2022/08/05 (1.89): extending contents size boundaries REQUIRES AN ITEM TO BE SUBMITTED. However we gated the new
 * logic behind a '#ifndef IMGUI_DISABLE_OBSOLETE_FUNCTIONS' block. 2025/06/25 (1.92): removed the legacy path and
 * turned it into an assert. It was a mistake that there was a #ifndef before: our obsolescence schedule gets pushed
 * back a bit more :( Previously this would make the window content size ~200x200:
 * Begin(...) + SetCursorScreenPos(GetCursorScreenPos() + ImVec2(200,200)) + End();                      // NOT OK
 * ANYMORE Instead, please submit an item:
 * Begin(...) + SetCursorScreenPos(GetCursorScreenPos() + ImVec2(200,200)) + Dummy(ImVec2(0,0)) + End(); // OK
 * Alternative:
 * Begin(...) + Dummy(ImVec2(200,200)) + End(); // OK
 * The assert below detects when the _last_ call in a window was a SetCursorPos() not followed by an Item,
 * and with a position that would grow the parent contents size.
 * Advanced:
 * - For reference, old logic was causing issues because it meant that SetCursorScreenPos(GetCursorScreenPos())
 * had a side-effect on layout! In particular this caused problems when computing group boundaries.
 * e.g. BeginGroup() + SomeItem() + SetCursorScreenPos(GetCursorScreenPos()) + EndGroup() would cause the
 * group to be taller because auto-sizing generally adds padding on bottom and right side.
 * - While this code is a little twisted, no-one would expect SetXXX(GetXXX()) to have a side-effect.
 * Using vertical alignment patterns would frequently trigger this sort of issue.
 * - See https://github.com/ocornut/imgui/issues/5548 for more details.
 */
error_check_using_set_cursor_pos_to_extend_parent_boundaries :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    assert(window.dc.is_set_pos, "ImGui: no set_cursor_pos to check")
    window.dc.is_set_pos = false
    if window.dc.cursor_pos.x <= window.dc.cursor_max_pos.x && window.dc.cursor_pos.y <= window.dc.cursor_max_pos.y {
        return void
    }
    if window.skip_items {
        return void
    }
    _ = im_assert_user_error(
        g,
        false,
        "Code uses SetCursorPos()/SetCursorScreenPos() to extend window/parent boundaries.\nPlease submit an item e.g. Dummy() afterwards in order to grow window/parent boundaries."
    )

    /*
     * For reference, the old behavior was essentially:
     * window->DC.CursorMaxPos = ImMax(window->DC.CursorMaxPos, window->DC.CursorPos);
     */
}

error_check_new_frame_sanity_checks :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * Upstream first checks the user's IM_ASSERT and IM_VEC2_CLASS_EXTRA macros compile as statements, and on
     * Emscripten tolerates a zero DeltaTime: C build details the port doesn't have.
     */

    /*
     * Check user data
     * (We pass an error message in the assert expression to make it visible to programmers who are not using a
     * debugger, as most assert handlers display their argument)
     */
    assert(g.initialized, "ImGui: the context isn't initialized")
    assert(g.io.delta_time > 0.0 || g.frame_count == 0, "Need a positive DeltaTime!")
    assert(
        g.frame_count == 0 || g.frame_count_ended == g.frame_count,
        "Forgot to call Render() or EndFrame() at the end of the previous frame?"
    )
    assert(g.io.display_size.x >= 0.0 && g.io.display_size.y >= 0.0, "Invalid DisplaySize value!")
    assert(g.style.curve_tessellation_max_error > 0.0, "Invalid style setting!")
    assert(g.style.circle_tessellation_max_error > 0.0, "Invalid style setting!")
    // Allows us to avoid a few clamps in color computations
    assert(g.style.alpha >= 0.0 && g.style.alpha <= 1.0, "Invalid style setting!")
    assert(g.style.window_min_size.x >= 1.0 && g.style.window_min_size.y >= 1.0, "Invalid style setting!")
    // Required otherwise cannot resize from borders.
    assert(g.style.window_border_hover_padding > 0.0, "Invalid style setting!")
    assert(
        g.style.window_menu_button_position == .None
            || g.style.window_menu_button_position == .Left
            || g.style.window_menu_button_position == .Right,
        "ImGui: style.window_menu_button_position is None, Left or Right"
    )
    assert(
        g.style.color_button_position == .Left || g.style.color_button_position == .Right,
        "ImGui: style.color_button_position is Left or Right"
    )
    // Check 0 or 1 option selected, not more.
    assert(
        im_is_power_of_two_or_zero(cast[i32](g.io.config_color_edit_flags & ImGuiColorEditFlags_DisplayMask_)),
        "ImGui: more than one display option in io.config_color_edit_flags"
    )
    // "
    assert(
        im_is_power_of_two_or_zero(cast[i32](g.io.config_color_edit_flags & ImGuiColorEditFlags_DataTypeMask_)),
        "ImGui: more than one data type option in io.config_color_edit_flags"
    )
    // "
    assert(
        im_is_power_of_two_or_zero(cast[i32](g.io.config_color_edit_flags & ImGuiColorEditFlags_PickerMask_)),
        "ImGui: more than one picker option in io.config_color_edit_flags"
    )
    // "
    assert(
        im_is_power_of_two_or_zero(cast[i32](g.io.config_color_edit_flags & ImGuiColorEditFlags_InputMask_)),
        "ImGui: more than one input option in io.config_color_edit_flags"
    )

    assert(
        g.style.tree_lines_flags == ImGuiTreeNodeFlags_DrawLinesNone
            || g.style.tree_lines_flags == ImGuiTreeNodeFlags_DrawLinesFull
            || g.style.tree_lines_flags == ImGuiTreeNodeFlags_DrawLinesToNodes,
        "ImGui: style.tree_lines_flags is one of the DrawLines flags"
    )
    assert(
        g.io.mouse_single_click_delay > g.io.mouse_double_click_time,
        "ImGui: io.mouse_single_click_delay is more than io.mouse_double_click_time"
    )

    // Error handling: we do not accept 100% silent recovery! Please contact me if you feel this is getting in your way.
    if g.io.config_error_recovery {
        assert(
            g.io.config_error_recovery_enable_assert
                || g.io.config_error_recovery_enable_debug_log
                || g.io.config_error_recovery_enable_tooltip
                || g.error_callback != null,
            "ImGui: error recovery with no way to report an error"
        )
    }

    /*
     * Detect if the parameters leading AddFontDefault() to implicitly select either AddFontDefaultBitmap() or
     * AddFontDefaultVector() have changed.
     */
    if g.frame_count == 2 {
        match g.io.fonts {
            case Some(fonts) => {
                match fonts.builder {
                    case Some(builder) => {
                        if builder.loaded_font_default_as_vector != -1 {
                            match get_main_viewport(g) {
                                case Some(main_viewport) => {
                                    // Upstream casts: the main viewport is an ImGuiViewportP
                                    set_current_viewport(g, null, cast[ptr[mut ImGuiViewportP]](main_viewport))
                                }
                                case None => {}
                            }
                            old_heuristic_result_for_using_vector_font :: builder.loaded_font_default_as_vector != 0
                            new_heuristic_result_for_using_vector_font :: im_font_atlas_heuristic_should_use_default_vector_font(
                                fonts
                            )
                            _ = im_assert_user_error(
                                g,
                                old_heuristic_result_for_using_vector_font
                                    == new_heuristic_result_for_using_vector_font,
                                "AddFontDefault() font selection heuristic parameters changed between load/init time and now. Verify which parameters have changed or load a default font explicitly!"
                            )
                        }
                    }
                    case None => {}
                }
            }
            case None => {}
        }
    }

    // Upstream's #ifndef IMGUI_DISABLE_OBSOLETE_FUNCTIONS block remaps obsolete names, which aren't ported.

    /*
     * Perform simple check: error if Docking or Viewport are enabled _exactly_ on frame 1 (instead of frame 0 or
     * later), which is a common error leading to loss of .ini data.
     */
    if g.frame_count == 1
        && (g.io.config_flags & ImGuiConfigFlags_DockingEnable) != 0
        && (g.config_flags_last_frame & ImGuiConfigFlags_DockingEnable) == 0 {
        assert(
            false,
            "Please set DockingEnable before the first call to NewFrame()! Otherwise you will lose your .ini settings!"
        )
    }
    if g.frame_count == 1
        && (g.io.config_flags & ImGuiConfigFlags_ViewportsEnable) != 0
        && (g.config_flags_last_frame & ImGuiConfigFlags_ViewportsEnable) == 0 {
        assert(
            false,
            "Please set ViewportsEnable before the first call to NewFrame()! Otherwise you will lose your .ini settings!"
        )
    }

    // Perform simple checks: multi-viewport and platform windows support
    if (g.io.config_flags & ImGuiConfigFlags_ViewportsEnable) != 0 {
        if (g.io.backend_flags & ImGuiBackendFlags_PlatformHasViewports) != 0
            && (g.io.backend_flags & ImGuiBackendFlags_RendererHasViewports) != 0 {
            assert(
                g.frame_count == 0 || g.frame_count == g.frame_count_platform_ended,
                "Forgot to call UpdatePlatformWindows() in main loop after EndFrame()? Check examples/ applications for reference."
            )
            pio :: &g.platform_io
            assert(pio.platform_create_window != null, "Platform init didn't install handlers?")
            assert(pio.platform_destroy_window != null, "Platform init didn't install handlers?")
            assert(pio.platform_get_window_pos != null, "Platform init didn't install handlers?")
            assert(pio.platform_set_window_pos != null, "Platform init didn't install handlers?")
            assert(pio.platform_get_window_size != null, "Platform init didn't install handlers?")
            assert(pio.platform_set_window_size != null, "Platform init didn't install handlers?")
            assert(pio.monitors.count > 0, "Platform init didn't setup Monitors list?")
            // Bounds: upstream reads g.Viewports[0] trusting the main viewport is there, as it is from CreateContext on
            if g.viewports.count > 0 {
                main_viewport :: g.viewports[0]
                assert(
                    main_viewport.platform_user_data != null || main_viewport.platform_handle != null,
                    "Platform init didn't setup main viewport."
                )
            }
            if g.io.config_docking_transparent_payload && (g.io.config_flags & ImGuiConfigFlags_DockingEnable) != 0 {
                assert(
                    pio.platform_set_window_alpha != null,
                    "Platform_SetWindowAlpha handler is required to use io.ConfigDockingTransparent!"
                )
            }
        }
        else {
            // Disable feature, our backends do not support it
            g.io.config_flags &= ~ImGuiConfigFlags_ViewportsEnable
        }

        // Perform simple checks on platform monitor data + compute a total bounding box for quick early outs
        for n in 0..<g.platform_io.monitors.count {
            mon :: &g.platform_io.monitors[n]
            assert(mon.main_size.x > 0.0 && mon.main_size.y > 0.0, "Monitor main bounds not setup properly.")
            main_rect :: ImRect.{mon.main_pos, mon.main_pos + mon.main_size}
            assert(
                rect_contains_rect(&main_rect, ImRect.{mon.work_pos, mon.work_pos + mon.work_size}),
                "Monitor work bounds not setup properly. If you don't have work area information, just copy MainPos/MainSize into them."
            )
            // Typical correct values would be between 1.0f and 4.0f
            assert(mon.dpi_scale > 0.0 && mon.dpi_scale < 99.0, "Monitor DpiScale is invalid.")
        }
    }
}

error_check_end_frame_sanity_checks :: fn(g : ptr[mut ImGuiContext]) {
    /*
     * Verify that io.KeyXXX fields haven't been tampered with. Key mods should not be modified between NewFrame() and
     * EndFrame() One possible reason leading to this assert is that your backends update inputs _AFTER_ NewFrame().
     * It is known that when some modal native windows called mid-frame takes focus away, some backends such as GLFW
     * will send key release events mid-frame. This would normally trigger this assertion and lead to sheared inputs.
     * We silently accommodate for this case by ignoring the case where all io.KeyXXX modifiers were released (aka
     * key_mod_flags == 0), while still correctly asserting on mid-frame key press events.
     */
    key_mods :: get_merged_mods_from_keys(g)
    assert(
        key_mods == ImGuiMod_None || g.io.key_mods == key_mods,
        "Mismatching io.KeyCtrl/io.KeyShift/io.KeyAlt/io.KeySuper vs io.KeyMods"
    )

    assert(g.current_window_stack.count == 1, "ImGui: a Begin without its End")
    if g.current_window_stack.count == 1 {
        assert(g.current_window_stack[0].window.is_fallback_window, "ImGui: the window left is not the fallback window")
    }
}

// Save current stack sizes. Called e.g. by NewFrame() and by Begin() but may be called for manual recovery.
error_recovery_store_state :: fn(g : ptr[mut ImGuiContext], state_out : ptr[mut ImGuiErrorRecoveryState]) {
    // Upstream reads g.CurrentWindow as it is: get_current_window would mark it written to, drawing the implicit window
    current_window :: window_must(g.current_window)

    state_out.size_of_window_stack = cast[i16](g.current_window_stack.count)
    state_out.size_of_id_stack = cast[i16](current_window.id_stack.count)
    // NOT g.tree_node_stack.count which is a partial stack!
    state_out.size_of_tree_stack = cast[i16](current_window.dc.tree_depth)
    state_out.size_of_color_stack = cast[i16](g.color_stack.count)
    state_out.size_of_style_var_stack = cast[i16](g.style_var_stack.count)
    state_out.size_of_font_stack = cast[i16](g.font_stack.count)
    state_out.size_of_focus_scope_stack = cast[i16](g.focus_scope_stack.count)
    state_out.size_of_group_stack = cast[i16](g.group_stack.count)
    state_out.size_of_item_flags_stack = cast[i16](g.item_flags_stack.count)
    state_out.size_of_begin_popup_stack = cast[i16](g.begin_popup_stack.count)
    state_out.size_of_disabled_stack = g.disabled_stack_size
}

/*
 * Chosen name "Try to recover" over e.g. "Restore" to suggest this is not a 100% guaranteed recovery.
 * Called by e.g. EndFrame() but may be called for manual recovery.
 * Attempt to recover full window stack.
 */
error_recovery_try_to_recover_state :: fn(g : ptr[mut ImGuiContext], state_in : ptr[ImGuiErrorRecoveryState]) {
    // PVS-Studio V1044 is "Loop break conditions do not depend on the number of iterations"
    loop {
        if g.current_window_stack.count <= cast[usize](state_in.size_of_window_stack) {
            break
        }
        /*
         * Recap:
         * - Begin()/BeginChild() return false to indicate the window is collapsed or fully clipped.
         * - Always call a matching End() for each Begin() call, regardless of its return value!
         * - Begin/End and BeginChild/EndChild logic is KNOWN TO BE INCONSISTENT WITH ALL OTHER BEGIN/END FUNCTIONS.
         * - We will fix that in a future major update.
         */
        window :: window_must(g.current_window)
        if (window.flags & ImGuiWindowFlags_ChildWindow) != 0 {
            if is_current_table_in(g, window) {
                _ = im_assert_user_error(g, false, "Missing EndTable()")
                end_table(g)
            }
            else {
                _ = im_assert_user_error(g, false, "Missing EndChild()")
                end_child(g)
            }
        }
        else {
            _ = im_assert_user_error(g, false, "Missing End()")
            end(g)
        }
    }
    if g.current_window_stack.count == cast[usize](state_in.size_of_window_stack) {
        error_recovery_try_to_recover_window_state(g, state_in)
    }
}

/**
 * Whether g.current_table's inner window is a window: upstream's g.CurrentTable->InnerWindow == window. The port's own.
 */
is_current_table_in :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> bool {
    match g.current_table {
        case Some(table) => return is_window(table.inner_window, window)
        case None => return false
    }
}

/*
 * Called by e.g. End() but may be called for manual recovery.
 * Read '// Error Handling [BETA]' block in imgui_internal.h for details.
 * Attempt to recover from incorrect usage of BeginXXX/EndXXX/PushXXX/PopXXX calls.
 */
error_recovery_try_to_recover_window_state :: fn(g : ptr[mut ImGuiContext], state_in : ptr[ImGuiErrorRecoveryState]) {
    loop {
        if !is_current_table_in(g, window_must(g.current_window)) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing EndTable()")
        end_table(g)
    }

    window :: window_must(g.current_window)

    // FIXME: Can't recover from inside BeginTabItem/EndTabItem yet.
    loop {
        tab_bar :: match g.current_tab_bar {
            case Some(it) => it
            case None => break
        }
        if !is_window(tab_bar.window, window) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing EndTabBar()")
        end_tab_bar(g)
    }
    loop {
        multi_select :: match g.current_multi_select {
            case Some(it) => it
            case None => break
        }
        storage :: match multi_select.storage {
            case Some(it) => it
            case None => break
        }
        if !is_window(storage.window, window) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing EndMultiSelect()")
        _ = end_multi_select(g)
    }
    if window.dc.menu_bar_appending {
        _ = im_assert_user_error(g, false, "Missing EndMenuBar()")
        end_menu_bar(g)
    }
    loop {
        if window.dc.tree_depth <= cast[i32](state_in.size_of_tree_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing TreePop()")
        tree_pop(g)
    }
    loop {
        if g.group_stack.count <= cast[usize](state_in.size_of_group_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing EndGroup()")
        end_group(g)
    }
    assert(g.group_stack.count == cast[usize](state_in.size_of_group_stack), "ImGui: the group stack isn't recovered")
    loop {
        if window.id_stack.count <= cast[usize](state_in.size_of_id_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing PopID()")
        pop_id(g)
    }
    loop {
        if g.disabled_stack_size <= state_in.size_of_disabled_stack {
            break
        }
        _ = im_assert_user_error(g, false, "Missing EndDisabled()")
        if (g.current_item_flags & ImGuiItemFlags_Disabled) != 0 {
            end_disabled(g)
        }
        else {
            end_disabled_override_reenable(g)
            if g.current_window_stack.count > 0 {
                g.current_window_stack[g.current_window_stack.count - 1].disabled_override_reenable = false
            }
        }
    }
    assert(g.disabled_stack_size == state_in.size_of_disabled_stack, "ImGui: the disabled stack isn't recovered")
    loop {
        if g.color_stack.count <= cast[usize](state_in.size_of_color_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing PopStyleColor()")
        pop_style_color(g)
    }
    loop {
        if g.item_flags_stack.count <= cast[usize](state_in.size_of_item_flags_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing PopItemFlag()")
        pop_item_flag(g)
    }
    loop {
        if g.style_var_stack.count <= cast[usize](state_in.size_of_style_var_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing PopStyleVar()")
        pop_style_var(g)
    }
    loop {
        if g.font_stack.count <= cast[usize](state_in.size_of_font_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing PopFont()")
        pop_font(g)
    }
    loop {
        if g.focus_scope_stack.count <= cast[usize](state_in.size_of_focus_scope_stack) {
            break
        }
        _ = im_assert_user_error(g, false, "Missing PopFocusScope()")
        pop_focus_scope(g)
    }
    // IM_ASSERT(g.FocusScopeStack.Size == state_in->SizeOfFocusScopeStack);
}

/**
 * ErrorLog: reports a user error, by the io.config_error_recovery_* settings: to the debug log, in an error tooltip,
 * and to g.error_callback.
 *
 * @param msg The error, as text.
 * @return Whether the caller should assert: io.config_error_recovery_enable_assert.
 */
error_log :: fn(g : ptr[mut ImGuiContext], msg : string) -> bool {
    // Output to debug log
    window :: g.current_window
    window_name :: match window {
        case Some(it) => text_before_zero(it.name)
        case None => "NULL"
    }

    if g.io.config_error_recovery_enable_debug_log {
        if g.error_first {
            imgui_debug_log_error(
                g,
                "[imgui-error] (current settings: Assert=%, Log=%, Tooltip=%)\n",
                if g.io.config_error_recovery_enable_assert { 1 } else { 0 },
                if g.io.config_error_recovery_enable_debug_log { 1 } else { 0 },
                if g.io.config_error_recovery_enable_tooltip { 1 } else { 0 }
            )
        }
        imgui_debug_log_error(g, "[imgui-error] In window '%': %\n", window_name, msg)
    }
    g.error_first = false

    // Output to tooltip
    if g.io.config_error_recovery_enable_tooltip {
        if g.within_frame_scope && begin_error_tooltip(g) {
            if g.error_count_current_frame < 20 {
                text(g, "In window '%': %", window_name, msg)
                match window {
                    case Some(it) => {
                        if !it.is_fallback_window || it.was_active {
                            draw_list_add_rect(
                                get_foreground_draw_list_window(g, it),
                                it.pos,
                                it.pos + it.size,
                                im_col32(255, 0, 0, 255)
                            )
                        }
                    }
                    case None => {}
                }
            }
            if g.error_count_current_frame == 20 {
                text(g, "(and more errors)")
            }
            // EndFrame() will amend debug buttons to this window, after all errors have been submitted.
            end_error_tooltip(g)
        }
        g.error_count_current_frame += 1
    }

    // Output to callback
    match g.error_callback {
        case Some(callback) => callback(g, g.error_callback_user_data, msg)
        case None => {}
    }

    // Return whether we should assert
    return g.io.config_error_recovery_enable_assert
}

/*
 * Display an error tooltip when same ID as HoveredId was submitted multiple times.
 * See code in ItemHoverable() for an explanation of why we associate this error to HoveredId + code drawing of
 * rectangles over individual items instances.
 */
error_check_end_frame_finalize_error_tooltip :: fn(g : ptr[mut ImGuiContext]) {
    if g.debug_draw_id_conflicts_id != 0 && g.io.key_ctrl == false {
        g.debug_draw_id_conflicts_count = g.hovered_id_previous_frame_item_count
    }
    if g.debug_draw_id_conflicts_id != 0 && g.debug_item_picker_active == false && begin_error_tooltip(g) {
        text(g, "Programmer error: % visible items with conflicting ID!", g.debug_draw_id_conflicts_count)
        bullet_text(g, "Code should use PushID()/PopID() in loops, or append \"##xx\" to same-label identifiers!")
        bullet_text(g, "Empty label e.g. Button(\"\") == same ID as parent widget/node. Use Button(\"##xx\") instead!")
        /*
         * BulletText("Code intending to use duplicate ID may use e.g. PushItemFlag(ImGuiItemFlags_AllowDuplicateId,
         * true); ... PopItemFlag()"); // Not making this too visible for fear of it being abused.
         */
        bullet_text(
            g,
            "Set io.ConfigDebugHighlightIdConflicts=false to disable this warning in non-programmers builds."
        )
        separator(g)
        if g.io.config_debug_highlight_id_conflicts_show_item_picker {
            text(g, "(Hold Ctrl to: use ")
            same_line(g, 0.0, 0.0)
            if small_button(g, "Item Picker") {
                debug_start_item_picker(g)
            }
            same_line(g, 0.0, 0.0)
            text(g, " to break in item call-stack, or ")
        }
        else {
            text(g, "(Hold Ctrl to: ")
        }
        same_line(g, 0.0, 0.0)
        _ = text_link_open_url(
            g,
            "read FAQ \"About ID Stack System\"",
            "https://github.com/ocornut/imgui/blob/master/docs/FAQ.md#qa-usage"
        )
        same_line(g, 0.0, 0.0)
        text(g, ")")
        end_error_tooltip(g)
    }

    // Amend at end of frame
    if g.error_count_current_frame > 0 && begin_error_tooltip(g) {
        separator(g)
        text(g, "(Hold Ctrl to: ")
        same_line(g, 0.0, 0.0)
        if small_button(g, "Enable Asserts") {
            g.io.config_error_recovery_enable_assert = true
        }
        /*
         * SameLine();
         * if (SmallButton("Hide Error Tooltips"))
         *    g.IO.ConfigErrorRecoveryEnableTooltip = false; // Too dangerous
         */
        same_line(g, 0, 0)
        text(g, ")")
        end_error_tooltip(g)
    }
}

// Pseudo-tooltip. Follow mouse until Ctrl is held. When Ctrl is held we lock position, allowing to click it.
begin_error_tooltip :: fn(g : ptr[mut ImGuiContext]) -> bool {
    window :: find_window_by_name(g, "##Tooltip_Error")
    use_locked_pos := false
    match window {
        case Some(it) => {
            use_locked_pos = g.io.key_ctrl && it.was_active
        }
        case None => {}
    }
    // ImLerp(style.Colors[ImGuiCol_PopupBg], red, 0.15f)
    popup_bg :: g.style.colors[cast[u32](ImGuiCol.PopupBg)]
    red :: f32.[1.0, 0.0, 0.0, 1.0]
    push_style_color(g, .PopupBg, popup_bg + (red - popup_bg) * 0.15)
    if use_locked_pos {
        set_next_window_pos(g, g.error_tooltip_locked_pos)
    }
    is_visible :: begin(
        g,
        "##Tooltip_Error",
        null,
        ImGuiWindowFlags_Tooltip
            | ImGuiWindowFlags_NoDecoration
            | ImGuiWindowFlags_NoMove
            | ImGuiWindowFlags_NoResize
            | ImGuiWindowFlags_NoSavedSettings
            | ImGuiWindowFlags_AlwaysAutoResize
    )
    pop_style_color(g)
    current_window :: current_window_must(g)
    if is_visible && current_window.begin_count == 1 {
        separator_text(g, "MESSAGE FROM DEAR IMGUI")
        bring_window_to_display_front(g, current_window)
        bring_window_to_focus_front(g, current_window)
        g.error_tooltip_locked_pos = get_window_pos(g)
    }
    else if !is_visible {
        end(g)
    }
    return is_visible
}

end_error_tooltip :: fn(g : ptr[mut ImGuiContext]) {
    end(g)
}
