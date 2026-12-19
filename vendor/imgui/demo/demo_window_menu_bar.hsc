package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowMenuBar().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_MENU_BAR_PORTED :: true

// [SECTION] DemoWindowMenuBar()

demo_window_menu_bar :: fn(g : ptr[mut imgui.ImGuiContext], demo_data : ptr[mut ImGuiDemoWindowData]) {
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "Menu", true) {
            imgui_demo_marker(g, 750, "Menu/File")
            // Until Example App: Main Menu Bar is ported
            if DEMO_EXAMPLE_APP_MAIN_MENU_BAR_PORTED {
                show_example_menu_file(g)
            }
            else {
                imgui.text_disabled(g, "(ShowExampleMenuFile isn't ported yet)")
            }
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Examples", true) {
            imgui_demo_marker(g, 756, "Menu/Examples")
            _ = imgui.menu_item_bool_ptr(g, "Main menu bar", "", &demo_data.show_main_menu_bar, true)

            imgui.separator_text(g, "Mini apps")
            _ = imgui.menu_item_bool_ptr(g, "Assets Browser", "", &demo_data.show_app_assets_browser, true)
            _ = imgui.menu_item_bool_ptr(g, "Console", "", &demo_data.show_app_console, true)
            _ = imgui.menu_item_bool_ptr(g, "Custom rendering", "", &demo_data.show_app_custom_rendering, true)
            _ = imgui.menu_item_bool_ptr(g, "Documents", "", &demo_data.show_app_documents, true)
            _ = imgui.menu_item_bool_ptr(g, "Dockspace", "", &demo_data.show_app_dock_space, true)
            _ = imgui.menu_item_bool_ptr(g, "Image Viewer", "", &demo_data.show_app_image_viewer, true)
            _ = imgui.menu_item_bool_ptr(g, "Log", "", &demo_data.show_app_log, true)
            _ = imgui.menu_item_bool_ptr(g, "Property editor", "", &demo_data.show_app_property_editor, true)
            _ = imgui.menu_item_bool_ptr(g, "Simple layout", "", &demo_data.show_app_layout, true)
            _ = imgui.menu_item_bool_ptr(g, "Simple overlay", "", &demo_data.show_app_simple_overlay, true)

            imgui.separator_text(g, "Concepts")
            _ = imgui.menu_item_bool_ptr(g, "Auto-resizing window", "", &demo_data.show_app_auto_resize, true)
            _ = imgui.menu_item_bool_ptr(
                g,
                "Constrained-resizing window",
                "",
                &demo_data.show_app_constrained_resize,
                true
            )
            _ = imgui.menu_item_bool_ptr(g, "Fullscreen window", "", &demo_data.show_app_fullscreen, true)
            _ = imgui.menu_item_bool_ptr(g, "Long text display", "", &demo_data.show_app_long_text, true)
            _ = imgui.menu_item_bool_ptr(g, "Manipulating window titles", "", &demo_data.show_app_window_titles, true)

            imgui.end_menu(g)
        }
        // if (ImGui::MenuItem("MenuItem")) {} // You can also use MenuItem() inside a menu bar!
        if imgui.begin_menu(g, "Tools", true) {
            imgui_demo_marker(g, 783, "Menu/Tools")
            io :: imgui.get_io(g)
            // Upstream sets it false under IMGUI_DISABLE_DEBUG_TOOLS, an imconfig.h option the port doesn't have
            has_debug_tools :: true
            _ = imgui.menu_item_bool_ptr(g, "Metrics/Debugger", "", &demo_data.show_metrics, has_debug_tools)
            if imgui.begin_menu(g, "Debug Options", true) {
                imgui.begin_disabled(g, !has_debug_tools)
                _ = imgui.checkbox(g, "Highlight ID Conflicts", &io.config_debug_highlight_id_conflicts)
                imgui.end_disabled(g)
                _ = imgui.checkbox(g, "Assert on error recovery", &io.config_error_recovery_enable_assert)
                imgui.text_disabled(g, "(see Demo->Configuration for more)")
                imgui.end_menu(g)
            }
            _ = imgui.menu_item_bool_ptr(g, "Debug Log", "", &demo_data.show_debug_log, has_debug_tools)
            _ = imgui.menu_item_bool_ptr(g, "ID Stack Tool", "", &demo_data.show_id_stack_tool, has_debug_tools)
            is_debugger_present :: io.config_debug_is_debugger_present
            // && is_debugger_present))
            if imgui.menu_item(g, "Item Picker", "", false, has_debug_tools) {
                // Until the debug tools are ported
                if imgui.IMGUI_DEBUG_TOOLS_PORTED {
                    imgui.debug_start_item_picker(g)
                }
            }
            if !is_debugger_present {
                imgui.set_item_tooltip(
                    g,
                    "Requires io.ConfigDebugIsDebuggerPresent=true to be set.\n\nWe otherwise disable some extra features to avoid casual users crashing the application."
                )
            }
            _ = imgui.menu_item_bool_ptr(g, "Style Editor", "", &demo_data.show_style_editor, true)
            _ = imgui.menu_item_bool_ptr(g, "About Dear ImGui", "", &demo_data.show_about, true)

            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }
}
