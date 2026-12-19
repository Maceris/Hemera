package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Main Menu Bar / ShowExampleAppMainMenuBar().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_MAIN_MENU_BAR_PORTED :: true

/*
 * [SECTION] Example App: Main Menu Bar / ShowExampleAppMainMenuBar()
 * - ShowExampleAppMainMenuBar()
 * - ShowExampleMenuFile()
 */

/**
 * ShowExampleMenuFile's statics, shared by every call of it (the demo's menu bar, the main menu bar, its recursion).
 */
ShowExampleMenuFileState :: struct {
    enabled : bool = true,
    f       : f32  = 0.5,
    n       : i32,
    b       : bool = true,
}

/*
 * Demonstrate creating a "main" fullscreen menu bar and populating it.
 * Note the difference between BeginMainMenuBar() and BeginMenuBar():
 * - BeginMenuBar() = menu-bar inside current window (which needs the ImGuiWindowFlags_MenuBar flag!)
 * - BeginMainMenuBar() = helper to create menu-bar-sized window at the top of the main viewport + call BeginMenuBar()
 *   into it.
 */
show_example_app_main_menu_bar :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut ShowExampleMenuFileState]) {
    if imgui.begin_main_menu_bar(g) {
        if imgui.begin_menu(g, "File") {
            imgui_demo_marker(g, 9222, "Menu/File")
            show_example_menu_file(g, state)
            imgui.end_menu(g)
        }
        if imgui.begin_menu(g, "Edit") {
            imgui_demo_marker(g, 9228, "Menu/Edit")
            if imgui.menu_item(g, "Undo", "Ctrl+Z") {}
            // Disabled item
            if imgui.menu_item(g, "Redo", "Ctrl+Y", false, false) {}
            imgui.separator(g)
            if imgui.menu_item(g, "Cut", "Ctrl+X") {}
            if imgui.menu_item(g, "Copy", "Ctrl+C") {}
            if imgui.menu_item(g, "Paste", "Ctrl+V") {}
            imgui.end_menu(g)
        }
        imgui.end_main_menu_bar(g)
    }
}

/*
 * Note that shortcuts are currently provided for display only
 * (future version will add explicit flags to BeginMenu() to request processing shortcuts)
 */
show_example_menu_file :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut ShowExampleMenuFileState]) {
    imgui_demo_marker(g, 9245, "Examples/Menu")
    _ = imgui.menu_item(g, "(demo menu)", "", false, false)
    if imgui.menu_item(g, "New") {}
    if imgui.menu_item(g, "Open", "Ctrl+O") {}
    if imgui.begin_menu(g, "Open Recent") {
        _ = imgui.menu_item(g, "fish_hat.c")
        _ = imgui.menu_item(g, "fish_hat.inl")
        _ = imgui.menu_item(g, "fish_hat.h")
        if imgui.begin_menu(g, "More..") {
            _ = imgui.menu_item(g, "Hello")
            _ = imgui.menu_item(g, "Sailor")
            if imgui.begin_menu(g, "Recurse..") {
                show_example_menu_file(g, state)
                imgui.end_menu(g)
            }
            imgui.end_menu(g)
        }
        imgui.end_menu(g)
    }
    if imgui.menu_item(g, "Save", "Ctrl+S") {}
    if imgui.menu_item(g, "Save As..") {}

    imgui.separator(g)
    if imgui.begin_menu(g, "Options") {
        imgui_demo_marker(g, 9273, "Examples/Menu/Options")
        _ = imgui.menu_item_bool_ptr(g, "Enabled", "", &state.enabled)
        _ = imgui.begin_child(
            g,
            "child",
            f32.[0, imgui.get_text_line_height_with_spacing(g) * 5.0],
            imgui.ImGuiChildFlags_Borders
        )
        for i in 0..<10 {
            imgui.text(g, "Scrolling Text %", i)
        }
        imgui.end_child(g)
        _ = imgui.slider_float(g, "Value", &state.f, 0.0, 1.0)
        _ = imgui.input_float(g, "Input", &state.f, 0.1)
        _ = imgui.combo(g, "Combo", &state.n, "Yes\0No\0Maybe\0\0")
        imgui.end_menu(g)
    }

    if imgui.begin_menu(g, "Colors") {
        imgui_demo_marker(g, 9290, "Examples/Menu/Colors")
        sz :: imgui.get_text_line_height(g)
        for i in 0..<imgui.ImGuiCol_COUNT {
            name :: imgui.get_style_color_name(cast[imgui.ImGuiCol](i))
            p :: imgui.get_cursor_screen_pos(g)
            imgui.draw_list_add_rect_filled(
                imgui.get_window_draw_list(g),
                p,
                f32.[p.x + sz, p.y + sz],
                imgui.get_color_u32(g, cast[imgui.ImGuiCol](i))
            )
            imgui.dummy(g, f32.[sz, sz])
            imgui.same_line(g)
            _ = imgui.menu_item(g, name)
        }
        imgui.end_menu(g)
    }

    /*
     * Here we demonstrate appending again to the "Options" menu (which we already created above)
     * Of course in this demo it is a little bit silly that this function calls BeginMenu("Options") twice.
     * In a real code-base using it would make senses to use this feature from very different code locations.
     */
    // <-- Append!
    if imgui.begin_menu(g, "Options") {
        imgui_demo_marker(g, 9309, "Examples/Menu/Append to an existing menu")
        _ = imgui.checkbox(g, "SomeOption", &state.b)
        imgui.end_menu(g)
    }

    // Disabled
    if imgui.begin_menu(g, "Disabled", false) {
        assert(false, "a disabled menu doesn't open")
    }
    if imgui.menu_item(g, "Checked", "", true) {}
    imgui.separator(g)
    if imgui.menu_item(g, "Quit", "Alt+F4") {}
}
