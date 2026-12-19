package imgui_demo

import math from "std:math"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Demo Window / ShowDemoWindow(), and the port's DemoState, which holds what upstream keeps
 * in each demo function's statics.
 */

/** Whether all of this section is ported. */
DEMO_SHOW_DEMO_WINDOW_PORTED :: true

// [SECTION] Demo Window / ShowDemoWindow()

/** Data to be shared across different functions of the demo. */
ImGuiDemoWindowData :: struct {
    // Examples Apps (accessible from the "Examples" menu)
    show_main_menu_bar          : bool,
    show_app_assets_browser     : bool,
    show_app_console            : bool,
    show_app_custom_rendering   : bool,
    show_app_documents          : bool,
    show_app_dock_space         : bool,
    show_app_image_viewer       : bool,
    show_app_log                : bool,
    show_app_layout             : bool,
    show_app_property_editor    : bool,
    show_app_simple_overlay     : bool,
    show_app_auto_resize        : bool,
    show_app_constrained_resize : bool,
    show_app_fullscreen         : bool,
    show_app_long_text          : bool,
    show_app_window_titles      : bool,

    // Dear ImGui Tools (accessible from the "Tools" menu)
    show_metrics       : bool,
    show_debug_log     : bool,
    show_id_stack_tool : bool,
    show_style_editor  : bool,
    show_about         : bool,

    // Other data
    disable_sections : bool,
    live_edit_override : bool,
    live_edit_flags : imgui.ImGuiItemFlags = imgui.ImGuiItemFlags_LiveEditOnInputText,
    /** The tree the Property Editor and Multi-Select demos show, made the first time one needs it; freed with it. */
    demo_tree : ptr[mut ExampleTreeNode]?,
}

/** ~ImGuiDemoWindowData: frees its demo tree. */
free_demo_window_data :: fn(demo_data : ptr[mut ImGuiDemoWindowData]) {
    match demo_data.demo_tree {
        case Some(demo_tree) => example_tree_destroy_node(demo_tree)
        case None => {}
    }
    demo_data.demo_tree = null
}

/** ShowDemoWindow's statics. */
ShowDemoWindowState :: struct {
    /** Stored data */
    demo_data : ImGuiDemoWindowData,

    // Demonstrate the various window flags. Typically you would just use the default!
    no_titlebar       : bool,
    no_scrollbar      : bool,
    no_menu           : bool,
    no_move           : bool,
    no_resize         : bool,
    no_collapse       : bool,
    no_close          : bool,
    no_nav            : bool,
    no_background     : bool,
    no_bring_to_front : bool,
    no_docking        : bool,
    unsaved_document  : bool,
}

/*
 * Upstream's statics in imgui_demo.cpp, one struct for each function that has some, as the README says. The caller
 * owns it: one for each demo window, kept from frame to frame, and freed with free_demo_state.
 */
DemoState :: struct {
    show_demo_window                               : ShowDemoWindowState,
    demo_window_widgets_basic                      : DemoWindowWidgetsBasicState,
    demo_window_widgets_collapsing_headers         : DemoWindowWidgetsCollapsingHeadersState,
    demo_window_widgets_color_and_pickers          : DemoWindowWidgetsColorAndPickersState,
    demo_window_widgets_combo_boxes                : DemoWindowWidgetsComboBoxesState,
    demo_window_widgets_data_types                 : DemoWindowWidgetsDataTypesState,
    demo_window_widgets_drag_and_drop              : DemoWindowWidgetsDragAndDropState,
    demo_window_widgets_drags_and_sliders          : DemoWindowWidgetsDragsAndSlidersState,
    demo_window_widgets_images                     : DemoWindowWidgetsImagesState,
    demo_window_widgets_list_boxes                 : DemoWindowWidgetsListBoxesState,
    demo_window_widgets_live_edit                  : DemoWindowWidgetsLiveEditState,
    demo_window_widgets_mixed_values               : DemoWindowWidgetsMixedValuesState,
    demo_window_widgets_multi_components           : DemoWindowWidgetsMultiComponentsState,
    demo_window_widgets_plotting                   : DemoWindowWidgetsPlottingState,
    demo_window_widgets_progress_bars              : DemoWindowWidgetsProgressBarsState,
    demo_window_widgets_querying_statuses          : DemoWindowWidgetsQueryingStatusesState,
    demo_window_widgets_selectables                : DemoWindowWidgetsSelectablesState,
    demo_window_widgets_selection_and_multi_select : DemoWindowWidgetsSelectionAndMultiSelectState,
    demo_window_widgets_tabs                       : DemoWindowWidgetsTabsState,
    demo_window_widgets_text                       : DemoWindowWidgetsTextState,
    demo_window_widgets_text_filter                : DemoWindowWidgetsTextFilterState,
    demo_window_widgets_text_input                 : DemoWindowWidgetsTextInputState,
    demo_window_widgets_tooltips                   : DemoWindowWidgetsTooltipsState,
    demo_window_widgets_tree_nodes                 : DemoWindowWidgetsTreeNodesState,
    demo_window_widgets_vertical_sliders           : DemoWindowWidgetsVerticalSlidersState,
    demo_window_layout                             : DemoWindowLayoutState,
    demo_window_popups                             : DemoWindowPopupsState,
    demo_window_inputs                             : DemoWindowInputsState,
    show_example_menu_file                         : ShowExampleMenuFileState,
    example_app_console                            : ExampleAppConsole,
    show_example_app_image_viewer                  : ExampleImageViewerData,
    show_example_app_log                           : ShowExampleAppLogState,
    show_example_app_layout                        : ShowExampleAppLayoutState,
    show_example_app_long_text                     : ShowExampleAppLongTextState,
    show_example_app_auto_resize                   : ShowExampleAppAutoResizeState,
    show_example_app_constrained_resize            : ShowExampleAppConstrainedResizeState,
    show_example_app_simple_overlay                : ShowExampleAppSimpleOverlayState,
    show_example_app_fullscreen                    : ShowExampleAppFullscreenState,
    show_example_app_custom_rendering              : ShowExampleAppCustomRenderingState,
    example_app_property_editor                    : ExampleAppPropertyEditor,
    show_example_app_documents                     : ShowExampleAppDocumentsState,
    /** ShowExampleAppAssetsBrowser's static, on the heap once it's first shown. */
    example_app_assets_browser : ptr[mut ExampleAssetsBrowser]?,
}

/** Frees what a DemoState holds on the heap; it can be used again after, as a new one. */
free_demo_state :: fn(state : ptr[mut DemoState]) {
    free_demo_window_data(&state.show_demo_window.demo_data)
    free_demo_window_widgets_state(state)
    free_demo_window_layout_state(&state.demo_window_layout)
    free_demo_window_popups_state(&state.demo_window_popups)
    free_demo_window_inputs_state(&state.demo_window_inputs)
    free_example_app_console(&state.example_app_console)
    free_show_example_app_log_state(&state.show_example_app_log)
    free_show_example_app_long_text_state(&state.show_example_app_long_text)
    free_show_example_app_constrained_resize_state(&state.show_example_app_constrained_resize)
    free_show_example_app_custom_rendering_state(&state.show_example_app_custom_rendering)
    free_example_app_property_editor(&state.example_app_property_editor)
    free_show_example_app_documents_state(&state.show_example_app_documents)
    match state.example_app_assets_browser {
        case Some(browser) => free_example_assets_browser(browser)
        case None => {}
    }
    state.example_app_assets_browser = null
}

/*
 * Demonstrate most Dear ImGui features (this is big function!)
 * You may execute this function to experiment with the UI and understand what it does.
 * You may then search for keywords in the code when you are interested by a specific feature.
 *
 * @param state The demo's statics, kept by the caller from frame to frame.
 * @param p_open Set false when the window's close button is clicked; null for no close button.
 */
show_demo_window :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoState], p_open_in : ptr[mut bool]? = null) {
    /*
     * Upstream asserts the context isn't NULL and checks the ABI (IMGUI_CHECKVERSION): g is a non-null parameter here,
     * and the demo is built with the library
     */

    s :: &state.show_demo_window
    // Stored data
    demo_data :: &s.demo_data
    p_open := p_open_in

    /*
     * Examples Apps (accessible from the "Examples" menu)
     * Until the Example App sections are ported, each shows only once its file's constant is true
     */
    if demo_data.show_main_menu_bar {
        show_example_app_main_menu_bar(g, &state.show_example_menu_file)
    }
    /*
     * Important: Process the Docking app first, as explicit DockSpace() nodes need to be submitted early (read comments
     * near the DockSpace function)
     */
    if demo_data.show_app_dock_space && DEMO_EXAMPLE_APP_DOCK_SPACE_PORTED {
        show_example_app_dock_space(g, &demo_data.show_app_dock_space)
    }
    // ...process the Document app next, as it may also use a DockSpace()
    if demo_data.show_app_documents {
        show_example_app_documents(g, &state.show_example_app_documents, &demo_data.show_app_documents)
    }
    if demo_data.show_app_assets_browser {
        show_example_app_assets_browser(g, &state.example_app_assets_browser, &demo_data.show_app_assets_browser)
    }
    if demo_data.show_app_console {
        show_example_app_console(g, &state.example_app_console, &demo_data.show_app_console)
    }
    if demo_data.show_app_custom_rendering {
        show_example_app_custom_rendering(
            g,
            &state.show_example_app_custom_rendering,
            &demo_data.show_app_custom_rendering
        )
    }
    if demo_data.show_app_image_viewer {
        show_example_app_image_viewer(g, &state.show_example_app_image_viewer, &demo_data.show_app_image_viewer)
    }
    if demo_data.show_app_log {
        show_example_app_log(g, &state.show_example_app_log, &demo_data.show_app_log)
    }
    if demo_data.show_app_layout {
        show_example_app_layout(g, &state.show_example_app_layout, &demo_data.show_app_layout)
    }
    if demo_data.show_app_property_editor {
        show_example_app_property_editor(
            g,
            &state.example_app_property_editor,
            &demo_data.show_app_property_editor,
            demo_data
        )
    }
    if demo_data.show_app_simple_overlay {
        show_example_app_simple_overlay(g, &state.show_example_app_simple_overlay, &demo_data.show_app_simple_overlay)
    }
    if demo_data.show_app_auto_resize {
        show_example_app_auto_resize(g, &state.show_example_app_auto_resize, &demo_data.show_app_auto_resize)
    }
    if demo_data.show_app_constrained_resize {
        show_example_app_constrained_resize(
            g,
            &state.show_example_app_constrained_resize,
            &demo_data.show_app_constrained_resize
        )
    }
    if demo_data.show_app_fullscreen {
        show_example_app_fullscreen(g, &state.show_example_app_fullscreen, &demo_data.show_app_fullscreen)
    }
    if demo_data.show_app_long_text {
        show_example_app_long_text(g, &state.show_example_app_long_text, &demo_data.show_app_long_text)
    }
    if demo_data.show_app_window_titles {
        show_example_app_window_titles(g, &demo_data.show_app_window_titles)
    }

    /*
     * Dear ImGui Tools (accessible from the "Tools" menu)
     * Until Metrics, Debug Log, the debug tools, the about window and the style editor are ported, each is gated
     */
    if demo_data.show_metrics && imgui.IMGUI_METRICS_PORTED {
        imgui.show_metrics_window(g, &demo_data.show_metrics)
    }
    if demo_data.show_debug_log && imgui.IMGUI_DEBUG_LOG_PORTED {
        imgui.show_debug_log_window(g, &demo_data.show_debug_log)
    }
    if demo_data.show_id_stack_tool && imgui.IMGUI_DEBUG_TOOLS_PORTED {
        imgui.show_id_stack_tool_window(g, &demo_data.show_id_stack_tool)
    }
    if demo_data.show_about && DEMO_ABOUT_WINDOW_PORTED {
        show_about_window(g, &demo_data.show_about)
    }
    if demo_data.show_style_editor && DEMO_STYLE_EDITOR_PORTED {
        _ = imgui.begin(g, "Dear ImGui Style Editor", &demo_data.show_style_editor)
        show_style_editor(g)
        imgui.end(g)
    }

    // Demonstrate the various window flags. Typically you would just use the default!
    window_flags : imgui.ImGuiWindowFlags = 0
    if s.no_titlebar {
        window_flags |= imgui.ImGuiWindowFlags_NoTitleBar
    }
    if s.no_scrollbar {
        window_flags |= imgui.ImGuiWindowFlags_NoScrollbar
    }
    if !s.no_menu {
        window_flags |= imgui.ImGuiWindowFlags_MenuBar
    }
    if s.no_move {
        window_flags |= imgui.ImGuiWindowFlags_NoMove
    }
    if s.no_resize {
        window_flags |= imgui.ImGuiWindowFlags_NoResize
    }
    if s.no_collapse {
        window_flags |= imgui.ImGuiWindowFlags_NoCollapse
    }
    if s.no_nav {
        window_flags |= imgui.ImGuiWindowFlags_NoNav
    }
    if s.no_background {
        window_flags |= imgui.ImGuiWindowFlags_NoBackground
    }
    if s.no_bring_to_front {
        window_flags |= imgui.ImGuiWindowFlags_NoBringToFrontOnFocus
    }
    if s.no_docking {
        window_flags |= imgui.ImGuiWindowFlags_NoDocking
    }
    if s.unsaved_document {
        window_flags |= imgui.ImGuiWindowFlags_UnsavedDocument
    }
    if s.no_close {
        // Don't pass our bool* to Begin
        p_open = null
    }

    /*
     * We specify a default position/size in case there's no data in the .ini file.
     * We only do it to make the demo applications a little more welcoming, but typically this isn't required.
     */
    main_viewport :: imgui.main_viewport_p(g)
    imgui.set_next_window_pos(
        g,
        f32.[main_viewport.work_pos.x + 650, main_viewport.work_pos.y + 20],
        imgui.ImGuiCond.FirstUseEver
    )
    imgui.set_next_window_size(g, f32.[550, 680], imgui.ImGuiCond.FirstUseEver)

    // Main body of the Demo window starts here.
    if !imgui.begin(g, "Dear ImGui Demo", p_open, window_flags) {
        // Early out if the window is collapsed, as an optimization.
        imgui.end(g)
        return void
    }

    /*
     * Most framed widgets share a common width setting. Remaining width is used for the label.
     * The width of the frame may be changed with PushItemWidth() or SetNextItemWidth().
     * - Positive value for absolute size, negative value for right-alignment.
     * - The default value is about GetWindowWidth() * 0.65f.
     * - See 'Demo->Layout->Widgets Width' for details.
     * Here we change the frame width based on how much width we want to give to the label.
     */
    // Some amount of width for label, based on font size.
    label_width_base :: imgui.get_font_size(g) * 12
    // ...but always leave some room for framed widgets.
    label_width_max :: imgui.get_content_region_avail(g).x * 0.40
    label_width :: min(label_width_base, label_width_max)
    // Right-align: framed items will leave 'label_width' available for the label.
    imgui.push_item_width(g, -label_width)
    /*
     * e.g. Use 40% width for framed widgets, leaving 60% width for labels:
     *     ImGui::PushItemWidth(ImGui::GetContentRegionAvail().x * 0.40f);
     * e.g. Use 40% width for labels, leaving 60% width for framed widgets:
     *     ImGui::PushItemWidth(-ImGui::GetContentRegionAvail().x * 0.40f);
     * e.g. Use XXX width for labels, leaving the rest for framed widgets:
     *     ImGui::PushItemWidth(ImGui::GetFontSize() * -12);
     */

    // Menu Bar
    demo_window_menu_bar(g, demo_data, &state.show_example_menu_file)

    imgui.text(g, "dear imgui says hello! (%) (%)", imgui.DEAR_IMGUI_VERSION, imgui.DEAR_IMGUI_VERSION_NUM)
    imgui.spacing(g)

    if imgui.collapsing_header(g, "Help") {
        imgui_demo_marker(g, 465, "Help")
        imgui.separator_text(g, "ABOUT THIS DEMO:")
        imgui.bullet_text(g, "Sections below are demonstrating many aspects of the library.")
        imgui.bullet_text(g, "The \"Examples\" menu above leads to more demo contents.")
        imgui.bullet_text(
            g,
            "The \"Tools\" menu above gives access to: About Box, Style Editor,\n"
                + "and Metrics/Debugger (general purpose Dear ImGui debugging tool)."
        )
        imgui.bullet_text(g, "Web demo (w/ source code browser): ")
        imgui.same_line(g, 0, 0)
        _ = imgui.text_link_open_url(g, "https://pthom.github.io/imgui_explorer")

        imgui.separator_text(g, "PROGRAMMER GUIDE:")
        imgui.bullet_text(g, "See the ShowDemoWindow() code in imgui_demo.cpp. <- you are here!")
        imgui.bullet_text(g, "See comments in imgui.cpp.")
        imgui.bullet_text(g, "See example applications in the examples/ folder.")
        imgui.bullet_text(g, "Read the FAQ at ")
        imgui.same_line(g, 0, 0)
        _ = imgui.text_link_open_url(g, "https://www.dearimgui.com/faq/")
        imgui.bullet_text(g, "Set 'io.ConfigFlags |= NavEnableKeyboard' for keyboard controls.")
        imgui.bullet_text(g, "Set 'io.ConfigFlags |= NavEnableGamepad' for gamepad controls.")

        imgui.separator_text(g, "USER GUIDE:")
        show_user_guide(g)
    }

    if imgui.collapsing_header(g, "Configuration") {
        io :: imgui.get_io(g)

        if imgui.tree_node(g, "Configuration##2") {
            imgui_demo_marker(g, 495, "Configuration")
            imgui.separator_text(g, "General")
            _ = imgui.checkbox_flags(
                g,
                "io.ConfigFlags: NavEnableKeyboard",
                &io.config_flags,
                imgui.ImGuiConfigFlags_NavEnableKeyboard
            )
            imgui.same_line(g)
            help_marker(g, "Enable keyboard controls.")
            _ = imgui.checkbox_flags(
                g,
                "io.ConfigFlags: NavEnableGamepad",
                &io.config_flags,
                imgui.ImGuiConfigFlags_NavEnableGamepad
            )
            imgui.same_line(g)
            help_marker(
                g,
                "Enable gamepad controls. Require backend to set io.BackendFlags |= ImGuiBackendFlags_HasGamepad.\n\nRead instructions in imgui.cpp for details."
            )
            _ = imgui.checkbox_flags(g, "io.ConfigFlags: NoMouse", &io.config_flags, imgui.ImGuiConfigFlags_NoMouse)
            imgui.same_line(g)
            help_marker(g, "Instruct dear imgui to disable mouse inputs and interactions.")

            // The "NoMouse" option can get us stuck with a disabled mouse! Let's provide an alternative way to fix it:
            if (io.config_flags & imgui.ImGuiConfigFlags_NoMouse) != 0 {
                if math.truncated_remainder(cast[f32](imgui.get_time(g)), 0.40) < 0.20 {
                    imgui.same_line(g)
                    imgui.text(g, "<<PRESS SPACE TO DISABLE>>")
                }
                // Prevent both being checked
                if imgui.is_key_pressed(g, imgui.ImGuiKey.Space)
                    || (io.config_flags & imgui.ImGuiConfigFlags_NoKeyboard) != 0 {
                    io.config_flags &= ~imgui.ImGuiConfigFlags_NoMouse
                }
            }

            _ = imgui.checkbox_flags(
                g,
                "io.ConfigFlags: NoMouseCursorChange",
                &io.config_flags,
                imgui.ImGuiConfigFlags_NoMouseCursorChange
            )
            imgui.same_line(g)
            help_marker(g, "Instruct backend to not alter mouse cursor shape and visibility.")
            _ = imgui.checkbox_flags(
                g,
                "io.ConfigFlags: NoKeyboard",
                &io.config_flags,
                imgui.ImGuiConfigFlags_NoKeyboard
            )
            imgui.same_line(g)
            help_marker(g, "Instruct dear imgui to disable keyboard inputs and interactions.")

            _ = imgui.checkbox(g, "io.ConfigInputTrickleEventQueue", &io.config_input_trickle_event_queue)
            imgui.same_line(g)
            help_marker(
                g,
                "Enable input queue trickling: some types of events submitted during the same frame (e.g. button down + up) will be spread over multiple frames, improving interactions with low framerates."
            )
            _ = imgui.checkbox(g, "io.MouseDrawCursor", &io.mouse_draw_cursor)
            imgui.same_line(g)
            help_marker(
                g,
                "Instruct Dear ImGui to render a mouse cursor itself. Note that a mouse cursor rendered via your application GPU rendering path will feel more laggy than hardware cursor, but will be more in sync with your other visuals.\n\nSome desktop applications may use both kinds of cursors (e.g. enable software cursor only when resizing/dragging something)."
            )

            imgui.separator_text(g, "Keyboard/Gamepad Navigation")
            _ = imgui.checkbox(g, "io.ConfigNavSwapGamepadButtons", &io.config_nav_swap_gamepad_buttons)
            _ = imgui.checkbox(g, "io.ConfigNavMoveSetMousePos", &io.config_nav_move_set_mouse_pos)
            imgui.same_line(g)
            help_marker(
                g,
                "Directional/tabbing navigation teleports the mouse cursor. May be useful on TV/console systems where moving a virtual mouse is difficult"
            )
            _ = imgui.checkbox(g, "io.ConfigNavCaptureKeyboard", &io.config_nav_capture_keyboard)
            _ = imgui.checkbox(g, "io.ConfigNavEscapeClearFocusItem", &io.config_nav_escape_clear_focus_item)
            imgui.same_line(g)
            help_marker(g, "Pressing Escape clears focused item.")
            _ = imgui.checkbox(g, "io.ConfigNavEscapeClearFocusWindow", &io.config_nav_escape_clear_focus_window)
            imgui.same_line(g)
            help_marker(g, "Pressing Escape clears focused window.")
            _ = imgui.checkbox(g, "io.ConfigNavCursorVisibleAuto", &io.config_nav_cursor_visible_auto)
            imgui.same_line(g)
            help_marker(g, "Using directional navigation key makes the cursor visible. Mouse click hides the cursor.")
            _ = imgui.checkbox(g, "io.ConfigNavCursorVisibleAlways", &io.config_nav_cursor_visible_always)
            imgui.same_line(g)
            help_marker(g, "Navigation cursor is always visible.")

            imgui.separator_text(g, "Docking")
            _ = imgui.checkbox_flags(
                g,
                "io.ConfigFlags: DockingEnable",
                &io.config_flags,
                imgui.ImGuiConfigFlags_DockingEnable
            )
            imgui.same_line(g)
            if io.config_docking_with_shift {
                help_marker(
                    g,
                    "Drag from window title bar or their tab to dock/undock. Hold SHIFT to enable docking.\n\nDrag from window menu button (upper-left button) to undock an entire node (all windows)."
                )
            }
            else {
                help_marker(
                    g,
                    "Drag from window title bar or their tab to dock/undock. Hold SHIFT to disable docking.\n\nDrag from window menu button (upper-left button) to undock an entire node (all windows)."
                )
            }
            if (io.config_flags & imgui.ImGuiConfigFlags_DockingEnable) != 0 {
                imgui.indent(g)
                _ = imgui.checkbox(g, "io.ConfigDockingNoSplit", &io.config_docking_no_split)
                imgui.same_line(g)
                help_marker(
                    g,
                    "Simplified docking mode: disable window splitting, so docking is limited to merging multiple windows together into tab-bars."
                )
                _ = imgui.checkbox(g, "io.ConfigDockingNoDockingOver", &io.config_docking_no_docking_over)
                imgui.same_line(g)
                help_marker(
                    g,
                    "Simplified docking mode: disable window merging into a same tab-bar, so docking is limited to splitting windows."
                )
                _ = imgui.checkbox(g, "io.ConfigDockingWithShift", &io.config_docking_with_shift)
                imgui.same_line(g)
                help_marker(
                    g,
                    "Enable docking when holding Shift only (allow to drop in wider space, reduce visual noise)"
                )
                _ = imgui.checkbox(g, "io.ConfigDockingAlwaysTabBar", &io.config_docking_always_tab_bar)
                imgui.same_line(g)
                help_marker(g, "Create a docking node and tab-bar on single floating windows.")
                _ = imgui.checkbox(g, "io.ConfigDockingTransparentPayload", &io.config_docking_transparent_payload)
                imgui.same_line(g)
                help_marker(
                    g,
                    "Make window or viewport transparent when docking and only display docking boxes on the target viewport. Useful if rendering of multiple viewport cannot be synced. Best used with ConfigViewportsNoAutoMerge."
                )
                imgui.unindent(g)
            }

            imgui.separator_text(g, "Multi-viewports")
            _ = imgui.checkbox_flags(
                g,
                "io.ConfigFlags: ViewportsEnable",
                &io.config_flags,
                imgui.ImGuiConfigFlags_ViewportsEnable
            )
            imgui.same_line(g)
            help_marker(g, "[beta] Enable beta multi-viewports support. See ImGuiPlatformIO for details.")
            if (io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
                imgui.indent(g)
                _ = imgui.checkbox(g, "io.ConfigViewportsNoAutoMerge", &io.config_viewports_no_auto_merge)
                imgui.same_line(g)
                help_marker(
                    g,
                    "Set to make all floating imgui windows always create their own viewport. Otherwise, they are merged into the main host viewports when overlapping it."
                )
                _ = imgui.checkbox(g, "io.ConfigViewportsNoTaskBarIcon", &io.config_viewports_no_task_bar_icon)
                imgui.same_line(g)
                help_marker(
                    g,
                    "(note: some platform backends may not reflect a change of this value for existing viewports, and may need the viewport to be recreated)"
                )
                _ = imgui.checkbox(g, "io.ConfigViewportsNoDecoration", &io.config_viewports_no_decoration)
                imgui.same_line(g)
                help_marker(
                    g,
                    "(note: some platform backends may not reflect a change of this value for existing viewports, and may need the viewport to be recreated)"
                )
                _ = imgui.checkbox(g, "io.ConfigViewportsNoDefaultParent", &io.config_viewports_no_default_parent)
                imgui.same_line(g)
                help_marker(
                    g,
                    "(note: some platform backends may not reflect a change of this value for existing viewports, and may need the viewport to be recreated)"
                )
                _ = imgui.checkbox(
                    g,
                    "io.ConfigViewportsPlatformFocusSetsImGuiFocus",
                    &io.config_viewports_platform_focus_sets_im_gui_focus
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "When a platform window is focused (e.g. using Alt+Tab, clicking Platform Title Bar), apply corresponding focus on imgui windows (may clear focus/active id from imgui windows location in other platform windows). In principle this is better enabled but we provide an opt-out, because some Linux window managers tend to eagerly focus windows (e.g. on mouse hover, or even a simple window pos/size change)."
                )
                imgui.unindent(g)
            }

            /*
             * ImGui::SeparatorText("DPI/Scaling");
             * ImGui::Checkbox("io.ConfigDpiScaleFonts", &io.ConfigDpiScaleFonts);
             * ImGui::SameLine(); HelpMarker("Experimental: Automatically update style.FontScaleDpi when Monitor DPI
             * changes. This will scale fonts but NOT style sizes/padding for now.");
             * ImGui::Checkbox("io.ConfigDpiScaleViewports", &io.ConfigDpiScaleViewports); ImGui::SameLine();
             * HelpMarker("Experimental: Scale Dear ImGui and Platform Windows when Monitor DPI changes.");
             */

            imgui.separator_text(g, "Windows")
            _ = imgui.checkbox(g, "io.ConfigWindowsResizeFromEdges", &io.config_windows_resize_from_edges)
            imgui.same_line(g)
            help_marker(
                g,
                "Enable resizing of windows from their edges and from the lower-left corner.\nThis requires ImGuiBackendFlags_HasMouseCursors for better mouse cursor feedback."
            )
            _ = imgui.checkbox(g, "io.ConfigWindowsMoveFromTitleBarOnly", &io.config_windows_move_from_title_bar_only)
            // [EXPERIMENTAL]
            _ = imgui.checkbox(g, "io.ConfigWindowsCopyContentsWithCtrlC", &io.config_windows_copy_contents_with_ctrl_c)
            imgui.same_line(g)
            help_marker(
                g,
                "*EXPERIMENTAL* Ctrl+C copy the contents of focused window into the clipboard.\n\nExperimental because:\n- (1) has known issues with nested Begin/End pairs.\n- (2) text output quality varies.\n- (3) text output is in submission order rather than spatial order."
            )
            _ = imgui.checkbox(g, "io.ConfigScrollbarScrollByPage", &io.config_scrollbar_scroll_by_page)
            imgui.same_line(g)
            help_marker(
                g,
                "Enable scrolling page by page when clicking outside the scrollbar grab.\nWhen disabled, always scroll to clicked location.\nWhen enabled, Shift+Click scrolls to clicked location."
            )

            imgui.separator_text(g, "Widgets")
            _ = imgui.checkbox(g, "io.ConfigInputTextCursorBlink", &io.config_input_text_cursor_blink)
            imgui.same_line(g)
            help_marker(g, "Enable blinking cursor (optional as some users consider it to be distracting).")
            _ = imgui.checkbox(g, "io.ConfigInputTextEnterKeepActive", &io.config_input_text_enter_keep_active)
            imgui.same_line(g)
            help_marker(g, "Pressing Enter will reactivate item and select all text (single-line only).")
            _ = imgui.checkbox(g, "io.ConfigDragClickToInputText", &io.config_drag_click_to_input_text)
            imgui.same_line(g)
            help_marker(
                g,
                "Enable turning DragXXX widgets into text input with a simple mouse click-release (without moving)."
            )
            _ = imgui.checkbox(g, "io.ConfigMacOSXBehaviors", &io.config_mac_osx_behaviors)
            imgui.same_line(g)
            help_marker(g, "Swap Cmd<>Ctrl keys, enable various MacOS style behaviors.")
            imgui.text(g, "Also see Style->Rendering for rendering options.")

            imgui.separator_text(g, "Settings")
            _ = imgui.checkbox(g, "io.ConfigIniSettingsSaveLastUsedDate", &io.config_ini_settings_save_last_used_date)

            // Also read: https://github.com/ocornut/imgui/wiki/Error-Handling
            imgui.separator_text(g, "Error Handling")

            _ = imgui.checkbox(g, "io.ConfigErrorRecovery", &io.config_error_recovery)
            imgui.same_line(g)
            help_marker(
                g,
                "Options to configure how we handle recoverable errors.\n"
                    + "- Error recovery is not perfect nor guaranteed! It is a feature to ease development.\n"
                    + "- You not are not supposed to rely on it in the course of a normal application run.\n"
                    + "- Possible usage: facilitate recovery from errors triggered from a scripting language or after specific exceptions handlers.\n"
                    + "- Always ensure that on programmers seat you have at minimum Asserts or Tooltips enabled when making direct imgui API call! "
                    + "Otherwise it would severely hinder your ability to catch and correct mistakes!"
            )
            _ = imgui.checkbox(g, "io.ConfigErrorRecoveryEnableAssert", &io.config_error_recovery_enable_assert)
            _ = imgui.checkbox(g, "io.ConfigErrorRecoveryEnableDebugLog", &io.config_error_recovery_enable_debug_log)
            _ = imgui.checkbox(g, "io.ConfigErrorRecoveryEnableTooltip", &io.config_error_recovery_enable_tooltip)
            if !io.config_error_recovery_enable_assert
                && !io.config_error_recovery_enable_debug_log
                && !io.config_error_recovery_enable_tooltip {
                io.config_error_recovery_enable_assert = true
                io.config_error_recovery_enable_debug_log = true
                io.config_error_recovery_enable_tooltip = true
            }

            // Also read: https://github.com/ocornut/imgui/wiki/Debug-Tools
            imgui.separator_text(g, "Debug")
            _ = imgui.checkbox(g, "io.ConfigDebugIsDebuggerPresent", &io.config_debug_is_debugger_present)
            imgui.same_line(g)
            help_marker(
                g,
                "Enable various tools calling IM_DEBUG_BREAK().\n\nRequires a debugger being attached, otherwise IM_DEBUG_BREAK() options will appear to crash your application."
            )
            _ = imgui.checkbox(g, "io.ConfigDebugHighlightIdConflicts", &io.config_debug_highlight_id_conflicts)
            imgui.same_line(g)
            help_marker(g, "Highlight and show an error message when multiple items have conflicting identifiers.")
            imgui.begin_disabled(g)
            _ = imgui.checkbox(g, "io.ConfigDebugBeginReturnValueOnce", &io.config_debug_begin_return_value_once)
            imgui.end_disabled(g)
            imgui.same_line(g)
            help_marker(
                g,
                "First calls to Begin()/BeginChild() will return false.\n\nTHIS OPTION IS DISABLED because it needs to be set at application boot-time to make sense. Showing the disabled option is a way to make this feature easier to discover."
            )
            _ = imgui.checkbox(g, "io.ConfigDebugBeginReturnValueLoop", &io.config_debug_begin_return_value_loop)
            imgui.same_line(g)
            help_marker(
                g,
                "Some calls to Begin()/BeginChild() will return false.\n\nWill cycle through window depths then repeat. Windows should be flickering while running."
            )
            _ = imgui.checkbox(g, "io.ConfigDebugIgnoreFocusLoss", &io.config_debug_ignore_focus_loss)
            imgui.same_line(g)
            help_marker(
                g,
                "Option to deactivate io.AddFocusEvent(false) handling. May facilitate interactions with a debugger when focus loss leads to clearing inputs data."
            )
            _ = imgui.checkbox(
                g,
                "io.ConfigDebugDrawListDefaultsToStrokeLegacy",
                &io.config_debug_draw_list_defaults_to_stroke_legacy
            )
            imgui.same_line(g)
            help_marker(
                g,
                "Option to default all ImDrawList to ImDrawFlags_StrokeLegacy mode, mimicking pre-1.93.0 rendering."
            )
            _ = imgui.checkbox(g, "io.ConfigDebugIniSettings", &io.config_debug_ini_settings)
            imgui.same_line(g)
            help_marker(
                g,
                "Option to save .ini data with extra comments (particularly helpful for Docking, but makes saving slower)."
            )

            imgui.tree_pop(g)
            imgui.spacing(g)
        }

        if imgui.tree_node(g, "Backend Flags") {
            imgui_demo_marker(g, 654, "Configuration/Backend Flags")
            help_marker(
                g,
                "Those flags are set by the backends (imgui_impl_xxx files) to specify their capabilities.\n"
                    + "Here we expose them as read-only fields to avoid breaking interactions with your backend."
            )

            /*
             * Make a local copy to avoid modifying actual backend flags.
             * FIXME: Maybe we need a BeginReadonly() equivalent to keep label bright?
             */
            imgui.begin_disabled(g)
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: HasGamepad",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_HasGamepad
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: HasMouseCursors",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_HasMouseCursors
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: HasSetMousePos",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_HasSetMousePos
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: PlatformHasViewports",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_PlatformHasViewports
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: HasMouseHoveredViewport",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_HasMouseHoveredViewport
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: HasParentViewport",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_HasParentViewport
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: RendererHasVtxOffset",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_RendererHasVtxOffset
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: RendererHasTextures",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_RendererHasTextures
            )
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: RendererHasViewports",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_RendererHasViewports
            )
            imgui.end_disabled(g)

            imgui.tree_pop(g)
            imgui.spacing(g)
        }

        if imgui.tree_node(g, "Style, Fonts") {
            imgui_demo_marker(g, 679, "Configuration/Style, Fonts")
            _ = imgui.checkbox(g, "Style Editor", &demo_data.show_style_editor)
            imgui.same_line(g)
            help_marker(
                g,
                "The same contents can be accessed in 'Tools->Style Editor' or by calling the ShowStyleEditor() function."
            )
            imgui.tree_pop(g)
            imgui.spacing(g)
        }

        if imgui.tree_node(g, "Capture/Logging") {
            imgui_demo_marker(g, 689, "Configuration/Capture, Logging")
            help_marker(
                g,
                "The logging API redirects all text output so you can easily capture the content of "
                    + "a window or a block. Tree nodes can be automatically expanded.\n"
                    + "Try opening any of the contents below in this window and then click one of the \"Log To\" button."
            )
            // Until Logging/Capture is ported
            if imgui.IMGUI_LOGGING_PORTED {
                imgui.log_buttons(g)

                help_marker(
                    g,
                    "You can also call ImGui::LogText() to output directly to the log without a visual output."
                )
                if imgui.button(g, "Copy \"Hello, world!\" to clipboard") {
                    imgui.log_to_clipboard(g, -1)
                    imgui.log_text(g, "Hello, world!")
                    imgui.log_finish(g)
                }
            }
            else {
                imgui.text_disabled(g, "(Logging/Capture isn't ported yet)")
            }
            imgui.tree_pop(g)
        }
    }

    if imgui.collapsing_header(g, "Window options") {
        imgui_demo_marker(g, 709, "Window options")
        // Until Tables: Columns changes is ported
        if imgui.TABLES_COLUMN_CHANGES_PORTED {
            if imgui.begin_table(g, "split", 3) {
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No titlebar", &s.no_titlebar)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No scrollbar", &s.no_scrollbar)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No menu", &s.no_menu)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No move", &s.no_move)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No resize", &s.no_resize)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No collapse", &s.no_collapse)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No close", &s.no_close)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No nav", &s.no_nav)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No background", &s.no_background)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No bring to front", &s.no_bring_to_front)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "No docking", &s.no_docking)
                _ = imgui.table_next_column(g)
                _ = imgui.checkbox(g, "Unsaved document", &s.unsaved_document)
                imgui.end_table(g)
            }
        }
        else {
            // Upstream lays these out in a table of 3 columns; one column until tables are ported
            _ = imgui.checkbox(g, "No titlebar", &s.no_titlebar)
            _ = imgui.checkbox(g, "No scrollbar", &s.no_scrollbar)
            _ = imgui.checkbox(g, "No menu", &s.no_menu)
            _ = imgui.checkbox(g, "No move", &s.no_move)
            _ = imgui.checkbox(g, "No resize", &s.no_resize)
            _ = imgui.checkbox(g, "No collapse", &s.no_collapse)
            _ = imgui.checkbox(g, "No close", &s.no_close)
            _ = imgui.checkbox(g, "No nav", &s.no_nav)
            _ = imgui.checkbox(g, "No background", &s.no_background)
            _ = imgui.checkbox(g, "No bring to front", &s.no_bring_to_front)
            _ = imgui.checkbox(g, "No docking", &s.no_docking)
            _ = imgui.checkbox(g, "Unsaved document", &s.unsaved_document)
        }
    }

    // All demo contents
    demo_window_widgets(g, state, demo_data)
    demo_window_layout(g, &state.demo_window_layout, &state.show_example_menu_file)
    demo_window_popups(g, &state.demo_window_popups, &state.show_example_menu_file)
    // Until DemoWindowTables is ported
    if DEMO_WINDOW_TABLES_PORTED {
        demo_window_tables(g)
    }
    demo_window_inputs(g, &state.demo_window_inputs)

    // End of ShowDemoWindow()
    imgui.pop_item_width(g)
    imgui.end(g)
}
