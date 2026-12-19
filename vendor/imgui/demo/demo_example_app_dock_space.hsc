package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Docking, DockSpace / ShowExampleAppDockSpace().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_DOCK_SPACE_PORTED :: true

// [SECTION] Example App: Docking, DockSpace / ShowExampleAppDockSpace()

ImGuiDemoDockspaceArgs :: struct {
    is_fullscreen : bool = true,
    /** Keep WindowPadding to help understand that DockSpace() is a widget inside the window. */
    keep_window_padding : bool = false,
    dock_space_flags : imgui.ImGuiDockNodeFlags = imgui.ImGuiDockNodeFlags_None,
}

/** ShowExampleAppDockSpace's statics. */
ShowExampleAppDockSpaceState :: struct {
    opt_demo_mode : i32 = 0,
    opt_demo_mode_changed : bool = false,
    args : ImGuiDemoDockspaceArgs,
}

/*
 * THIS IS A DEMO FOR ADVANCED USAGE OF DockSpace().
 * MOST REGULAR APPLICATIONS WANTING TO ALLOW DOCKING WINDOWS ON THE EDGE OF YOUR SCREEN CAN SIMPLY USE:
 *    ImGui::NewFrame(); + ImGui::DockSpaceOverViewport();                                                   // Create a
 *    dockspace in main viewport
 * OR:
 *    ImGui::NewFrame(); + ImGui::DockSpaceOverViewport(0, nullptr, ImGuiDockNodeFlags_PassthruCentralNode); // Create a
 *    dockspace in main viewport, where central node is transparent.
 * Demonstrate using DockSpace() to create an explicit docking node within an existing window, with various options.
 * Read https://github.com/ocornut/imgui/wiki/Docking for details.
 * The reasons we do not use DockSpaceOverViewport() in this demo are because:
 * - (1) we allow the host window to be floating/moveable instead of filling the viewport (when args->IsFullscreen ==
 *   false)
 *       which is mostly to showcase the idea that DockSpace() may be submitted anywhere.
 *       Also see 'Demo->Examples->Documents' for a less abstract version of this.
 * - (2) we allow the host window to have padding (when args->UsePadding == true)
 * - (3) we expose a variety of other flags.
 */
show_example_app_dock_space_advanced :: fn(
    g : ptr[mut imgui.ImGuiContext],
    args : ptr[mut ImGuiDemoDockspaceArgs],
    p_open : ptr[mut bool]
) {
    dockspace_flags := args.dock_space_flags

    /*
     * We are using the ImGuiWindowFlags_NoDocking flag to make the parent window not dockable into,
     * because it would be confusing to have two docking targets within each other.
     */
    window_flags := imgui.ImGuiWindowFlags_NoDocking
    if args.is_fullscreen {
        // Fullscreen dockspace: practically the same as calling DockSpaceOverViewport();
        match imgui.get_main_viewport(g) {
            case Some(viewport) => {
                imgui.set_next_window_pos(g, viewport.work_pos)
                imgui.set_next_window_size(g, viewport.work_size)
                imgui.set_next_window_viewport(g, viewport.id)
            }
            case None => {}
        }
        imgui.push_style_var_float(g, imgui.ImGuiStyleVar.WindowRounding, 0.0)
        imgui.push_style_var_float(g, imgui.ImGuiStyleVar.WindowBorderSize, 0.0)
        window_flags |= imgui.ImGuiWindowFlags_NoTitleBar
            | imgui.ImGuiWindowFlags_NoCollapse
            | imgui.ImGuiWindowFlags_NoResize
            | imgui.ImGuiWindowFlags_NoMove
        window_flags |= imgui.ImGuiWindowFlags_NoBringToFrontOnFocus | imgui.ImGuiWindowFlags_NoNavFocus
        window_flags |= imgui.ImGuiWindowFlags_NoBackground
    }
    else {
        // Floating dockspace
        dockspace_flags &= ~imgui.ImGuiDockNodeFlags_PassthruCentralNode
    }

    /*
     * Important: note that we proceed even if Begin() returns false (aka window is collapsed).
     * This is because we want to keep our DockSpace() active. If a DockSpace() is inactive,
     * all active windows docked into it will lose their parent and become undocked.
     * We cannot preserve the docking relationship between an active window and an inactive dockspace, otherwise
     * any change of dockspace/settings would lead to windows being stuck in limbo and never being visible.
     */
    if !args.keep_window_padding {
        imgui.push_style_var(g, imgui.ImGuiStyleVar.WindowPadding, f32.[0.0, 0.0])
    }
    _ = imgui.begin(g, "Window with a DockSpace", p_open, window_flags)
    if !args.keep_window_padding {
        imgui.pop_style_var(g)
    }

    if args.is_fullscreen {
        imgui.pop_style_var(g, 2)
    }

    /*
     * Submit the DockSpace widget inside our window
     * - Note that the id here is different from the one used by DockSpaceOverViewport(), so docking state won't get
     *   transferred between "Basic" and "Advanced" demos.
     * - If we made the ShowExampleAppDockSpaceBasic() calculate its own ID and pass it to DockSpaceOverViewport() the
     *   ID could easily match.
     */
    dockspace_id :: imgui.get_id(g, "MyDockSpace")
    _ = imgui.dock_space(g, dockspace_id, f32.[0.0, 0.0], dockspace_flags)

    imgui.end(g)
}

show_example_app_dock_space_basic :: fn(g : ptr[mut imgui.ImGuiContext], flags : imgui.ImGuiDockNodeFlags) {
    /*
     * Basic version which you can use in many apps:
     * e.g:
     *   ImGui::DockSpaceOverViewport();
     * or:
     *   ImGui::DockSpaceOverViewport(0, nullptr, ImGuiDockNodeFlags_PassthruCentralNode); // Central node will be
     *   transparent
     * or:
     *   ImGuiViewport* viewport = ImGui::GetMainViewport();
     *   ImGui::DockSpaceOverViewport(0, viewport, ImGuiDockNodeFlags_None);
     */

    _ = imgui.dock_space_over_viewport(g, 0, null, flags)
}

/*
 * @param state The app's statics, kept by the caller from frame to frame.
 * @param p_open Set false when a window's close button is clicked.
 */
show_example_app_dock_space :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppDockSpaceState],
    p_open : ptr[mut bool]
) {
    args :: &state.args

    if state.opt_demo_mode == 0 {
        show_example_app_dock_space_basic(g, args.dock_space_flags)
    }
    else {
        show_example_app_dock_space_advanced(g, args, p_open)
    }

    /*
     * Refocus our window to minimize perceived loss of focus when changing mode (caused by the fact that each uses a
     * different window, which would not happen in a real app)
     */
    if state.opt_demo_mode_changed {
        imgui.set_next_window_focus(g)
    }
    _ = imgui.begin(g, "Examples: Dockspace", p_open, imgui.ImGuiWindowFlags_MenuBar)
    state.opt_demo_mode_changed = false
    state.opt_demo_mode_changed |= imgui.radio_button(g, "Basic demo mode", &state.opt_demo_mode, 0)
    state.opt_demo_mode_changed |= imgui.radio_button(g, "Advanced demo mode", &state.opt_demo_mode, 1)

    imgui.separator_text(g, "Options")

    if (imgui.get_io(g).config_flags & imgui.ImGuiConfigFlags_DockingEnable) == 0 {
        show_docking_disabled_message(g)
    }
    else if state.opt_demo_mode == 0 {
        // Allowed flags
        args.dock_space_flags &= imgui.ImGuiDockNodeFlags_PassthruCentralNode
        _ = imgui.checkbox_flags(
            g,
            "Flag: PassthruCentralNode",
            &args.dock_space_flags,
            imgui.ImGuiDockNodeFlags_PassthruCentralNode
        )
    }
    else if state.opt_demo_mode == 1 {
        _ = imgui.checkbox(g, "Fullscreen", &args.is_fullscreen)
        _ = imgui.checkbox(g, "Keep Window Padding", &args.keep_window_padding)
        imgui.same_line(g)
        help_marker(g, "This is mostly exposed to facilitate understanding that a DockSpace() is _inside_ a window.")
        imgui.begin_disabled(g, args.is_fullscreen == false)
        _ = imgui.checkbox_flags(
            g,
            "Flag: PassthruCentralNode",
            &args.dock_space_flags,
            imgui.ImGuiDockNodeFlags_PassthruCentralNode
        )
        imgui.end_disabled(g)
        _ = imgui.checkbox_flags(
            g,
            "Flag: NoDockingOverCentralNode",
            &args.dock_space_flags,
            imgui.ImGuiDockNodeFlags_NoDockingOverCentralNode
        )
        _ = imgui.checkbox_flags(
            g,
            "Flag: NoDockingSplit",
            &args.dock_space_flags,
            imgui.ImGuiDockNodeFlags_NoDockingSplit
        )
        _ = imgui.checkbox_flags(g, "Flag: NoUndocking", &args.dock_space_flags, imgui.ImGuiDockNodeFlags_NoUndocking)
        _ = imgui.checkbox_flags(g, "Flag: NoResize", &args.dock_space_flags, imgui.ImGuiDockNodeFlags_NoResize)
        _ = imgui.checkbox_flags(
            g,
            "Flag: AutoHideTabBar",
            &args.dock_space_flags,
            imgui.ImGuiDockNodeFlags_AutoHideTabBar
        )
    }

    // Show demo options and help
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "Help") {
            imgui.text_unformatted(
                g,
                "This demonstrates the use of ImGui::DockSpace() which allows you to manually\ncreate a docking node _within_ another window."
                    + "\n"
                    + "The \"Basic\" version uses the ImGui::DockSpaceOverViewport() helper. Most applications can probably use this."
            )
            imgui.separator(g)
            imgui.text_unformatted(
                g,
                "When docking is enabled, you can ALWAYS dock MOST window into another! Try it now!"
                    + "\n"
                    + "- Drag from window title bar or their tab to dock/undock."
                    + "\n"
                    + "- Drag from window menu button (upper-left button) to undock an entire node (all windows)."
                    + "\n"
                    + "- Hold SHIFT to disable docking (if io.ConfigDockingWithShift == false, default)"
                    + "\n"
                    + "- Hold SHIFT to enable docking (if io.ConfigDockingWithShift == true)"
            )
            imgui.separator(g)
            imgui.text_unformatted(g, "More details:")
            imgui.bullet(g)
            imgui.same_line(g)
            _ = imgui.text_link_open_url(g, "Docking Wiki page", "https://github.com/ocornut/imgui/wiki/Docking")
            imgui.bullet_text(g, "Read comments in ShowExampleAppDockSpace()")
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }

    imgui.end(g)
}
