package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section About Window / ShowAboutWindow().
 */

/** Whether all of this section is ported. */
DEMO_ABOUT_WINDOW_PORTED :: true

/*
 * [SECTION] About Window / ShowAboutWindow()
 * Access from Dear ImGui Demo -> Tools -> About
 */

/** ShowAboutWindow's statics. */
ShowAboutWindowState :: struct {
    show_config_info : bool,
}

/**
 * Create About window. display Dear ImGui version, credits and build/system information.
 *
 * @param state Its statics, kept by the caller from frame to frame.
 * @param p_open Set false when the window's close button is clicked; null for no close button.
 */
show_about_window :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowAboutWindowState],
    p_open : ptr[mut bool]? = null
) {
    if !imgui.begin(g, "About Dear ImGui", p_open, imgui.ImGuiWindowFlags_AlwaysAutoResize) {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 8545, "Tools/About Dear ImGui")
    imgui.text(g, "Dear ImGui % (%)", imgui.DEAR_IMGUI_VERSION, imgui.DEAR_IMGUI_VERSION_NUM)

    _ = imgui.text_link_open_url(g, "Homepage", "https://github.com/ocornut/imgui")
    imgui.same_line(g)
    _ = imgui.text_link_open_url(g, "FAQ", "https://github.com/ocornut/imgui/blob/master/docs/FAQ.md")
    imgui.same_line(g)
    _ = imgui.text_link_open_url(g, "Wiki", "https://github.com/ocornut/imgui/wiki")
    imgui.same_line(g)
    _ = imgui.text_link_open_url(g, "Extensions", "https://github.com/ocornut/imgui/wiki/Useful-Extensions")
    imgui.same_line(g)
    _ = imgui.text_link_open_url(g, "Releases", "https://github.com/ocornut/imgui/releases")
    imgui.same_line(g)
    _ = imgui.text_link_open_url(g, "Funding", "https://github.com/ocornut/imgui/wiki/Funding")

    imgui.separator(g)
    imgui.text(g, "(c) 2014-2026 Omar Cornut")
    imgui.text(g, "Developed by Omar Cornut and all Dear ImGui contributors.")
    imgui.text(g, "Dear ImGui is licensed under the MIT License, see LICENSE for more information.")
    imgui.text(g, "If your company uses this, please consider funding the project.")

    _ = imgui.checkbox(g, "Config/Build Information", &state.show_config_info)
    if state.show_config_info {
        io :: imgui.get_io(g)
        style :: imgui.get_style(g)

        copy_to_clipboard :: imgui.button(g, "Copy to clipboard")
        child_size :: f32.[0, imgui.get_text_line_height_with_spacing(g) * 18]
        _ = imgui.begin_child_id(g, imgui.get_id(g, "cfg_infos"), child_size, imgui.ImGuiChildFlags_FrameStyle)
        if copy_to_clipboard {
            imgui.log_to_clipboard(g)
            imgui.log_text(g, "// (Copy from the next line. Keep the ``` markers for formatting.)\n")
            // Back quotes will make text appears without formatting when pasting on GitHub
            imgui.log_text(g, "```cpp\n")
        }

        imgui.text(g, "Dear ImGui % (%)", imgui.DEAR_IMGUI_VERSION, imgui.DEAR_IMGUI_VERSION_NUM)
        imgui.separator(g)
        imgui.text(
            g,
            "sizeof(size_t): %, sizeof(ImDrawIdx): %, sizeof(ImDrawVert): %",
            cast[i32](size_of(usize)),
            cast[i32](size_of(imgui.ImDrawIdx)),
            cast[i32](size_of(imgui.ImDrawVert))
        )
        /*
         * Upstream: lists the C and C++ defines it was compiled with (__cplusplus, imconfig.h's IMGUI_DISABLE_*
         * options, _WIN32, _WIN64, __linux__, __APPLE__, _MSC_VER, _MSVC_LANG, __MINGW32__, __MINGW64__, __GNUC__,
         * __clang_version__, __EMSCRIPTEN__, NDEBUG). The port has no preprocessor and is as upstream is with none of
         * imconfig.h's options set (README, What Isn't Ported), but for the obsolete API, which is never there: the
         * target Hemera compiled it for stands in for the compiler and platform defines. The test engine's hooks are
         * always compiled in (g.test_engine_hooks), and the docking branch always has viewports and docking, so those
         * four defines, IMGUI_DISABLE_OBSOLETE_FUNCTIONS with them, are always listed.
         */
        imgui.text(g, "target: OS=%, TARGET_ARCH=%", OS, TARGET_ARCH)
        imgui.text(g, "define: IMGUI_ENABLE_TEST_ENGINE")
        imgui.text(g, "define: IMGUI_DISABLE_OBSOLETE_FUNCTIONS")
        imgui.text(g, "define: IMGUI_HAS_VIEWPORT")
        imgui.text(g, "define: IMGUI_HAS_DOCK")

        /*
         * Heuristic to detect no-op IM_ASSERT() macros
         * - This is designed so people opening bug reports would convey and notice that they have disabled asserts for
         *   Dear ImGui code.
         * - 16 is > strlen("((void)(_EXPR))") which we suggested in our imconfig.h template as a possible way to
         *   disable.
         * Upstream: IM_ASSERT is a macro that NDEBUG or imconfig.h can strip to nothing. The port's is Hemera's assert,
         * a function, whose argument always runs and which has no expansion to measure, so both checks pass
         */
        assert_runs_expression :: true
        assert_expand_ok :: true
        assert_maybe_disabled :: !assert_runs_expression || !assert_expand_ok
        imgui.text(
            g,
            "IM_ASSERT: runs expression: %1. expand size: %2%3",
            if assert_runs_expression { "OK" } else { "KO" },
            if assert_expand_ok { "OK" } else { "KO" },
            if assert_maybe_disabled { " (MAYBE DISABLED?!)" } else { "" }
        )
        if assert_maybe_disabled {
            imgui.same_line(g)
            help_marker(
                g,
                "IM_ASSERT() calls assert() by default. Compiling with NDEBUG will usually strip out assert() to nothing, "
                    + "which is NOT recommended because we use asserts to notify of programmer mistakes!"
            )
        }

        imgui.separator(g)
        // Upstream tells a NULL name from an empty one; the port's names are strings, "" for none
        imgui.text(
            g,
            "io.BackendPlatformName: %",
            if io.backend_platform_name.count != 0 { io.backend_platform_name } else { "NULL" }
        )
        imgui.text(
            g,
            "io.BackendRendererName: %",
            if io.backend_renderer_name.count != 0 { io.backend_renderer_name } else { "NULL" }
        )
        imgui.text(g, "io.ConfigFlags: 0x%{08X}", io.config_flags)
        if (io.config_flags & imgui.ImGuiConfigFlags_NavEnableKeyboard) != 0 {
            imgui.text(g, " NavEnableKeyboard")
        }
        if (io.config_flags & imgui.ImGuiConfigFlags_NavEnableGamepad) != 0 {
            imgui.text(g, " NavEnableGamepad")
        }
        if (io.config_flags & imgui.ImGuiConfigFlags_NoMouse) != 0 {
            imgui.text(g, " NoMouse")
        }
        if (io.config_flags & imgui.ImGuiConfigFlags_NoMouseCursorChange) != 0 {
            imgui.text(g, " NoMouseCursorChange")
        }
        if (io.config_flags & imgui.ImGuiConfigFlags_NoKeyboard) != 0 {
            imgui.text(g, " NoKeyboard")
        }
        if (io.config_flags & imgui.ImGuiConfigFlags_DockingEnable) != 0 {
            imgui.text(g, " DockingEnable")
        }
        if (io.config_flags & imgui.ImGuiConfigFlags_ViewportsEnable) != 0 {
            imgui.text(g, " ViewportsEnable")
        }
        if io.mouse_draw_cursor {
            imgui.text(g, "io.MouseDrawCursor")
        }
        if io.config_dpi_scale_fonts {
            imgui.text(g, "io.ConfigDpiScaleFonts")
        }
        if io.config_dpi_scale_viewports {
            imgui.text(g, "io.ConfigDpiScaleViewports")
        }
        if io.config_viewports_no_auto_merge {
            imgui.text(g, "io.ConfigViewportsNoAutoMerge")
        }
        if io.config_viewports_no_task_bar_icon {
            imgui.text(g, "io.ConfigViewportsNoTaskBarIcon")
        }
        if io.config_viewports_no_decoration {
            imgui.text(g, "io.ConfigViewportsNoDecoration")
        }
        if io.config_viewports_no_default_parent {
            imgui.text(g, "io.ConfigViewportsNoDefaultParent")
        }
        if io.config_docking_no_split {
            imgui.text(g, "io.ConfigDockingNoSplit")
        }
        if io.config_docking_no_docking_over {
            imgui.text(g, "io.ConfigDockingNoDockingOver")
        }
        if io.config_docking_with_shift {
            imgui.text(g, "io.ConfigDockingWithShift")
        }
        if io.config_docking_always_tab_bar {
            imgui.text(g, "io.ConfigDockingAlwaysTabBar")
        }
        if io.config_docking_transparent_payload {
            imgui.text(g, "io.ConfigDockingTransparentPayload")
        }
        if io.config_mac_osx_behaviors {
            imgui.text(g, "io.ConfigMacOSXBehaviors")
        }
        if io.config_nav_move_set_mouse_pos {
            imgui.text(g, "io.ConfigNavMoveSetMousePos")
        }
        if io.config_nav_capture_keyboard {
            imgui.text(g, "io.ConfigNavCaptureKeyboard")
        }
        if io.config_input_text_cursor_blink {
            imgui.text(g, "io.ConfigInputTextCursorBlink")
        }
        if io.config_windows_resize_from_edges {
            imgui.text(g, "io.ConfigWindowsResizeFromEdges")
        }
        if io.config_windows_move_from_title_bar_only {
            imgui.text(g, "io.ConfigWindowsMoveFromTitleBarOnly")
        }
        if io.config_memory_compact_timer >= 0.0 {
            imgui.text(g, "io.ConfigMemoryCompactTimer = %{.1}", io.config_memory_compact_timer)
        }
        imgui.text(g, "io.BackendFlags: 0x%{08X}", io.backend_flags)
        if (io.backend_flags & imgui.ImGuiBackendFlags_HasGamepad) != 0 {
            imgui.text(g, " HasGamepad")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_HasMouseCursors) != 0 {
            imgui.text(g, " HasMouseCursors")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_HasSetMousePos) != 0 {
            imgui.text(g, " HasSetMousePos")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_PlatformHasViewports) != 0 {
            imgui.text(g, " PlatformHasViewports")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_HasMouseHoveredViewport) != 0 {
            imgui.text(g, " HasMouseHoveredViewport")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_HasParentViewport) != 0 {
            imgui.text(g, " HasParentViewport")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_RendererHasVtxOffset) != 0 {
            imgui.text(g, " RendererHasVtxOffset")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_RendererHasTextures) != 0 {
            imgui.text(g, " RendererHasTextures")
        }
        if (io.backend_flags & imgui.ImGuiBackendFlags_RendererHasViewports) != 0 {
            imgui.text(g, " RendererHasViewports")
        }
        imgui.separator(g)
        /*
         * Upstream reads io.Fonts and its TexData without checking; the port's are optional: without io.Fonts its two
         * lines are left out, and without TexData its size shows as 0,0
         */
        match io.fonts {
            case Some(fonts) => {
                tex_size : i32[2]
                match fonts.tex_data {
                    case Some(tex_data) => tex_size = i32.[tex_data.width, tex_data.height]
                    case None => {}
                }
                imgui.text(
                    g,
                    "io.Fonts: % fonts, Flags: 0x%{08X}, TexSize: %,%",
                    cast[i32](fonts.fonts.count),
                    fonts.flags,
                    tex_size[0],
                    tex_size[1]
                )
                imgui.text(
                    g,
                    "io.Fonts->FontLoaderName: %",
                    if fonts.font_loader_name.count != 0 { fonts.font_loader_name } else { "NULL" }
                )
            }
            case None => {}
        }
        imgui.text(g, "io.DisplaySize: %{.2},%{.2}", io.display_size.x, io.display_size.y)
        imgui.text(
            g,
            "io.DisplayFramebufferScale: %{.2},%{.2}",
            io.display_framebuffer_scale.x,
            io.display_framebuffer_scale.y
        )
        imgui.separator(g)
        imgui.text(g, "style.WindowPadding: %{.2},%{.2}", style.window_padding.x, style.window_padding.y)
        imgui.text(g, "style.WindowBorderSize: %{.2}", style.window_border_size)
        imgui.text(g, "style.FramePadding: %{.2},%{.2}", style.frame_padding.x, style.frame_padding.y)
        imgui.text(g, "style.FrameRounding: %{.2}", style.frame_rounding)
        imgui.text(g, "style.FrameBorderSize: %{.2}", style.frame_border_size)
        imgui.text(g, "style.ItemSpacing: %{.2},%{.2}", style.item_spacing.x, style.item_spacing.y)
        imgui.text(g, "style.ItemInnerSpacing: %{.2},%{.2}", style.item_inner_spacing.x, style.item_inner_spacing.y)

        if copy_to_clipboard {
            imgui.log_text(g, "\n```\n")
            imgui.log_finish(g)
        }
        imgui.end_child(g)
    }
    imgui.end(g)
}
