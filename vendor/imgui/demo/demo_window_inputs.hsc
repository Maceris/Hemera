package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowInputs().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_INPUTS_PORTED :: true

// [SECTION] DemoWindowInputs()

TABBING_BUF_INITIAL :: #run text_buffer_of(32, "hello")
FOCUS_BUF_INITIAL :: #run text_buffer_of(128, "click on a button to set focus")

/** DemoWindowInputs's statics. */
DemoWindowInputsState :: struct {
    capture_override_mouse : i32 = -1,
    capture_override_keyboard : i32 = -1,
    route_options : imgui.ImGuiInputFlags = imgui.ImGuiInputFlags_Repeat,
    /** Upstream: an ImGuiInputFlags; an i32 here, as RadioButton's int* takes it */
    route_type : i32 = cast[i32](imgui.ImGuiInputFlags_RouteFocused),
    f : f32 = 0.5,
    /** Upstream: buf, in the Tabbing block */
    tabbing_buf : u8[32] = TABBING_BUF_INITIAL,
    /** Upstream: buf, in the Focus from code block */
    focus_buf : u8[128] = FOCUS_BUF_INITIAL,
    f3 : f32[3] = f32.[0.0, 0.0, 0.0],
}

/** Frees what the state holds on the heap. */
free_demo_window_inputs_state :: fn(state : ptr[mut DemoWindowInputsState]) {}

/** The port's own: a bool as upstream's "%d" prints it, 0 or 1. */
inputs_int_of :: fn(value : bool) -> i32 {
    return if value { 1 } else { 0 }
}

/** The port's own: "PRESSED" or "...", as upstream's Shortcut lines print it. */
inputs_pressed_text :: fn(pressed : bool) -> string {
    return if pressed { "PRESSED" } else { "..." }
}

demo_window_inputs :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoWindowInputsState]) {
    if imgui.collapsing_header(g, "Inputs & Focus") {
        io :: imgui.get_io(g)

        // Display inputs submitted to ImGuiIO
        imgui.set_next_item_open(g, true, imgui.ImGuiCond.Once)
        inputs_opened :: imgui.tree_node(g, "Inputs")
        imgui.same_line(g)
        help_marker(
            g,
            "This is a simplified view. See more detailed input state:\n"
                + "- in 'Tools->Metrics/Debugger->Inputs'.\n"
                + "- in 'Tools->Debug Log->IO'."
        )
        if inputs_opened {
            imgui_demo_marker(g, 8240, "Inputs & Focus/Inputs")
            if imgui.is_mouse_pos_valid(g) {
                imgui.text(g, "Mouse pos: (%{g}, %{g})", io.mouse_pos.x, io.mouse_pos.y)
            }
            else {
                imgui.text(g, "Mouse pos: <INVALID>")
            }
            imgui.text(g, "Mouse delta: (%{g}, %{g})", io.mouse_delta.x, io.mouse_delta.y)
            imgui.text(g, "Mouse down:")
            for i in 0..<io.mouse_down.count {
                if imgui.is_mouse_down(g, cast[imgui.ImGuiMouseButton](i)) {
                    imgui.same_line(g)
                    imgui.text(g, "b% (%{.02} secs)", i, io.mouse_down_duration[i])
                }
            }
            imgui.text(g, "Mouse wheel: %{.1}", io.mouse_wheel)
            imgui.text(g, "Mouse clicked count:")
            for i in 0..<io.mouse_down.count {
                if io.mouse_clicked_count[i] > 0 {
                    imgui.same_line(g)
                    imgui.text(g, "b%: %", i, io.mouse_clicked_count[i])
                }
            }

            /*
             * We iterate both legacy native range and named ImGuiKey ranges. This is a little unusual/odd but this
             * allows displaying the data for old/new backends.
             * User code should never have to go through such hoops!
             * You can generally iterate between ImGuiKey_NamedKey_BEGIN and ImGuiKey_NamedKey_END.
             */
            // Upstream's funcs::IsLegacyNativeDupe always returns false, so the port leaves it out
            start_key :: imgui.ImGuiKey_NamedKey_BEGIN
            imgui.text(g, "Keys down:")
            for k in start_key..<imgui.ImGuiKey_NamedKey_END {
                key :: cast[imgui.ImGuiKey](k)
                if !imgui.is_key_down(g, key) {
                    continue
                }
                imgui.same_line(g)
                if k < imgui.ImGuiKey_NamedKey_BEGIN {
                    imgui.text(g, "\"%\"", imgui.get_key_name(key))
                }
                else {
                    imgui.text(g, "\"%\" %", imgui.get_key_name(key), k)
                }
            }
            imgui.text(
                g,
                "Keys mods: %1%2%3%4",
                if io.key_ctrl { "CTRL " } else { "" },
                if io.key_shift { "SHIFT " } else { "" },
                if io.key_alt { "ALT " } else { "" },
                if io.key_super { "SUPER " } else { "" }
            )
            imgui.text(g, "Chars queue:")
            // FIXME: We should convert 'c' to UTF-8 here but the functions are not public.
            for c in io.input_queue_characters {
                imgui.same_line(g)
                shown :: if c > 0x20 && c <= 255 { cast[char](cast[u8](c)) } else { '?' }
                imgui.text(g, "'%' (0x%{04X})", shown, c)
            }

            imgui.tree_pop(g)
        }

        // Display ImGuiIO output flags
        imgui.set_next_item_open(g, true, imgui.ImGuiCond.Once)
        outputs_opened :: imgui.tree_node(g, "Outputs")
        imgui.same_line(g)
        help_marker(
            g,
            "The value of io.WantCaptureMouse and io.WantCaptureKeyboard are normally set by Dear ImGui "
                + "to instruct your application of how to route inputs. Typically, when a value is true, it means "
                + "Dear ImGui wants the corresponding inputs and we expect the underlying application to ignore them.\n\n"
                + "The most typical case is: when hovering a window, Dear ImGui set io.WantCaptureMouse to true, "
                + "and underlying application should ignore mouse inputs (in practice there are many and more subtle "
                + "rules leading to how those flags are set)."
        )
        if outputs_opened {
            imgui_demo_marker(g, 8278, "Inputs & Focus/Outputs")
            imgui.text(g, "io.WantCaptureMouse: %", inputs_int_of(io.want_capture_mouse))
            imgui.text(
                g,
                "io.WantCaptureMouseUnlessPopupClose: %",
                inputs_int_of(io.want_capture_mouse_unless_popup_close)
            )
            imgui.text(g, "io.WantCaptureKeyboard: %", inputs_int_of(io.want_capture_keyboard))
            imgui.text(g, "io.WantTextInput: %", inputs_int_of(io.want_text_input))
            imgui.text(g, "io.WantSetMousePos: %", inputs_int_of(io.want_set_mouse_pos))
            imgui.text(
                g,
                "io.NavActive: %, io.NavVisible: %",
                inputs_int_of(io.nav_active),
                inputs_int_of(io.nav_visible)
            )

            imgui_demo_marker(g, 8286, "Inputs & Focus/Outputs/WantCapture override")
            if imgui.tree_node(g, "WantCapture override") {
                help_marker(
                    g,
                    "Hovering the colored canvas will override io.WantCaptureXXX fields.\n"
                        + "Notice how normally (when set to none), the value of io.WantCaptureKeyboard would be false when hovering "
                        + "and true when clicking."
                )
                capture_override_desc :: string.["None", "Set to false", "Set to true"]
                imgui.set_next_item_width(g, imgui.get_font_size(g) * 15)
                // Bounds: the slider clamps the value to -1..+1, which the checks can't see
                mouse_index :: cast[usize](clamp(state.capture_override_mouse + 1, 0, 2))
                mouse_desc :: if mouse_index < capture_override_desc.count {
                    capture_override_desc[mouse_index]
                }
                else {
                    ""
                }
                _ = imgui.slider_int(
                    g,
                    "SetNextFrameWantCaptureMouse() on hover",
                    &state.capture_override_mouse,
                    -1,
                    1,
                    mouse_desc,
                    imgui.ImGuiSliderFlags_AlwaysClamp
                )
                imgui.set_next_item_width(g, imgui.get_font_size(g) * 15)
                keyboard_index :: cast[usize](clamp(state.capture_override_keyboard + 1, 0, 2))
                keyboard_desc :: if keyboard_index < capture_override_desc.count {
                    capture_override_desc[keyboard_index]
                }
                else {
                    ""
                }
                _ = imgui.slider_int(
                    g,
                    "SetNextFrameWantCaptureKeyboard() on hover",
                    &state.capture_override_keyboard,
                    -1,
                    1,
                    keyboard_desc,
                    imgui.ImGuiSliderFlags_AlwaysClamp
                )

                ref_sz :: imgui.get_frame_height(g) * 4.0
                // Dummy item
                _ = imgui.color_button(
                    g,
                    "##panel",
                    f32.[0.7, 0.1, 0.7, 1.0],
                    imgui.ImGuiColorEditFlags_NoTooltip | imgui.ImGuiColorEditFlags_NoDragDrop,
                    f32.[ref_sz, ref_sz]
                )
                if imgui.is_item_hovered(g) && state.capture_override_mouse != -1 {
                    imgui.set_next_frame_want_capture_mouse(g, state.capture_override_mouse == 1)
                }
                if imgui.is_item_hovered(g) && state.capture_override_keyboard != -1 {
                    imgui.set_next_frame_want_capture_keyboard(g, state.capture_override_keyboard == 1)
                }

                imgui.tree_pop(g)
            }
            imgui.tree_pop(g)
        }

        /*
         * Demonstrate using Shortcut() and Routing Policies.
         * The general flow is:
         * - Code interested in a chord (e.g. "Ctrl+A") declares their intent.
         * - Multiple locations may be interested in same chord! Routing helps find a winner.
         * - Every frame, we resolve all claims and assign one owner if the modifiers are matching.
         * - The lower-level function is 'bool SetShortcutRouting()', returns true when caller got the route.
         * - Most of the time, SetShortcutRouting() is not called directly. User mostly calls Shortcut() with routing
         *   flags.
         * - If you call Shortcut() WITHOUT any routing option, it uses ImGuiInputFlags_RouteFocused.
         * TL;DR: Most uses will simply be:
         * - Shortcut(ImGuiMod_Ctrl | ImGuiKey_A); // Use ImGuiInputFlags_RouteFocused policy.
         */
        if imgui.tree_node(g, "Shortcuts") {
            imgui_demo_marker(g, 8325, "Inputs & Focus/Shortcuts")
            _ = imgui.checkbox_flags(g, "ImGuiInputFlags_Repeat", &state.route_options, imgui.ImGuiInputFlags_Repeat)
            _ = imgui.radio_button(
                g,
                "ImGuiInputFlags_RouteActive",
                &state.route_type,
                cast[i32](imgui.ImGuiInputFlags_RouteActive)
            )
            _ = imgui.radio_button(
                g,
                "ImGuiInputFlags_RouteFocused (default)",
                &state.route_type,
                cast[i32](imgui.ImGuiInputFlags_RouteFocused)
            )
            imgui.indent(g)
            imgui.begin_disabled(g, state.route_type != cast[i32](imgui.ImGuiInputFlags_RouteFocused))
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputFlags_RouteOverActive##0",
                &state.route_options,
                imgui.ImGuiInputFlags_RouteOverActive
            )
            imgui.end_disabled(g)
            imgui.unindent(g)
            _ = imgui.radio_button(
                g,
                "ImGuiInputFlags_RouteGlobal",
                &state.route_type,
                cast[i32](imgui.ImGuiInputFlags_RouteGlobal)
            )
            imgui.indent(g)
            imgui.begin_disabled(g, state.route_type != cast[i32](imgui.ImGuiInputFlags_RouteGlobal))
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputFlags_RouteOverFocused",
                &state.route_options,
                imgui.ImGuiInputFlags_RouteOverFocused
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputFlags_RouteOverActive",
                &state.route_options,
                imgui.ImGuiInputFlags_RouteOverActive
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputFlags_RouteUnlessBgFocused",
                &state.route_options,
                imgui.ImGuiInputFlags_RouteUnlessBgFocused
            )
            imgui.end_disabled(g)
            imgui.unindent(g)
            _ = imgui.radio_button(
                g,
                "ImGuiInputFlags_RouteAlways",
                &state.route_type,
                cast[i32](imgui.ImGuiInputFlags_RouteAlways)
            )
            // Merged flags
            flags := cast[imgui.ImGuiInputFlags](state.route_type) | state.route_options
            if state.route_type != cast[i32](imgui.ImGuiInputFlags_RouteGlobal) {
                flags &= ~(imgui.ImGuiInputFlags_RouteOverFocused
                    | imgui.ImGuiInputFlags_RouteOverActive
                    | imgui.ImGuiInputFlags_RouteUnlessBgFocused)
            }

            imgui.separator_text(g, "Using SetNextItemShortcut()")
            imgui.text(g, "Ctrl+S")
            imgui.set_next_item_shortcut(
                g,
                imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.S),
                flags | imgui.ImGuiInputFlags_Tooltip
            )
            _ = imgui.button(g, "Save")
            imgui.text(g, "Alt+F")
            imgui.set_next_item_shortcut(
                g,
                imgui.ImGuiMod_Alt | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.F),
                flags | imgui.ImGuiInputFlags_Tooltip
            )
            _ = imgui.slider_float(g, "Factor", &state.f, 0.0, 1.0)

            imgui.separator_text(g, "Using Shortcut()")
            line_height :: imgui.get_text_line_height_with_spacing(g)
            key_chord :: imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.A)

            imgui.text(g, "Ctrl+A")
            imgui.text(
                g,
                "IsWindowFocused: %, Shortcut: %",
                inputs_int_of(imgui.is_window_focused(g)),
                inputs_pressed_text(imgui.shortcut(g, key_chord, flags))
            )

            imgui.push_style_color(g, imgui.ImGuiCol.ChildBg, f32.[1.0, 0.0, 1.0, 0.1])

            _ = imgui.begin_child(g, "WindowA", f32.[-imgui.FLT_MIN, line_height * 14], imgui.ImGuiChildFlags_Borders)
            imgui.text(g, "Press Ctrl+A and see who receives it!")
            imgui.separator(g)

            // 1: Window polling for Ctrl+A
            imgui.text(g, "(in WindowA)")
            imgui.text(
                g,
                "IsWindowFocused: %, Shortcut: %",
                inputs_int_of(imgui.is_window_focused(g)),
                inputs_pressed_text(imgui.shortcut(g, key_chord, flags))
            )

            /*
             * 2: InputText also polling for Ctrl+A: it always uses _RouteFocused internally (gets priority when active)
             * (Commented because the owner-aware version of Shortcut() is still in imgui_internal.h)
             * char str[16] = "Press Ctrl+A";
             * ImGui::Spacing();
             * ImGui::InputText("InputTextB", str, IM_COUNTOF(str), ImGuiInputTextFlags_ReadOnly);
             * ImGuiID item_id = ImGui::GetItemID();
             * ImGui::SameLine(); HelpMarker("Internal widgets always use _RouteFocused");
             * ImGui::Text("IsWindowFocused: %d, Shortcut: %s", ImGui::IsWindowFocused(), ImGui::Shortcut(key_chord,
             * flags, item_id) ? "PRESSED" : "...");
             */

            // 3: Dummy child is not claiming the route: focusing them shouldn't steal route away from WindowA
            _ = imgui.begin_child(g, "ChildD", f32.[-imgui.FLT_MIN, line_height * 4], imgui.ImGuiChildFlags_Borders)
            imgui.text(g, "(in ChildD: not using same Shortcut)")
            imgui.text(g, "IsWindowFocused: %", inputs_int_of(imgui.is_window_focused(g)))
            imgui.end_child(g)

            // 4: Child window polling for Ctrl+A. It is deeper than WindowA and gets priority when focused.
            _ = imgui.begin_child(g, "ChildE", f32.[-imgui.FLT_MIN, line_height * 4], imgui.ImGuiChildFlags_Borders)
            imgui.text(g, "(in ChildE: using same Shortcut)")
            imgui.text(
                g,
                "IsWindowFocused: %, Shortcut: %",
                inputs_int_of(imgui.is_window_focused(g)),
                inputs_pressed_text(imgui.shortcut(g, key_chord, flags))
            )
            imgui.end_child(g)

            // 5: In a popup
            if imgui.button(g, "Open Popup") {
                _ = imgui.open_popup(g, "PopupF")
            }
            if imgui.begin_popup(g, "PopupF") {
                imgui.text(g, "(in PopupF)")
                imgui.text(
                    g,
                    "IsWindowFocused: %, Shortcut: %",
                    inputs_int_of(imgui.is_window_focused(g)),
                    inputs_pressed_text(imgui.shortcut(g, key_chord, flags))
                )
                /*
                 * (Commented because the owner-aware version of Shortcut() is still in imgui_internal.h)
                 * ImGui::InputText("InputTextG", str, IM_COUNTOF(str), ImGuiInputTextFlags_ReadOnly);
                 * ImGui::Text("IsWindowFocused: %d, Shortcut: %s", ImGui::IsWindowFocused(), ImGui::Shortcut(key_chord,
                 * flags, ImGui::GetItemID()) ? "PRESSED" : "...");
                 */
                imgui.end_popup(g)
            }
            imgui.end_child(g)
            imgui.pop_style_color(g)

            imgui.tree_pop(g)
        }

        // Display mouse cursors
        if imgui.tree_node(g, "Mouse Cursors") {
            imgui_demo_marker(g, 8417, "Inputs & Focus/Mouse Cursors")
            mouse_cursors_names :: string.[
                "Arrow",
                "TextInput",
                "ResizeAll",
                "ResizeNS",
                "ResizeEW",
                "ResizeNESW",
                "ResizeNWSE",
                "Hand",
                "Wait",
                "Progress",
                "NotAllowed"
            ]
            #assert (mouse_cursors_names.count == imgui.ImGuiMouseCursor_COUNT)

            current :: imgui.get_mouse_cursor(g)
            // Upstream's ImGuiMouseCursor_None is -1; the port's is after the rest, so it fails the same test
            current_n :: cast[u32](current)
            cursor_name :: if current_n < imgui.ImGuiMouseCursor_COUNT { mouse_cursors_names[current_n] } else { "N/A" }
            // Upstream prints ImGuiMouseCursor_None as -1
            current_shown :: if current == imgui.ImGuiMouseCursor.None { -1 } else { cast[i32](current_n) }
            imgui.text(g, "Current mouse cursor = %: %", current_shown, cursor_name)
            imgui.begin_disabled(g, true)
            _ = imgui.checkbox_flags(
                g,
                "io.BackendFlags: HasMouseCursors",
                &io.backend_flags,
                imgui.ImGuiBackendFlags_HasMouseCursors
            )
            imgui.end_disabled(g)

            imgui.text(g, "Hover to see mouse cursors:")
            imgui.same_line(g)
            help_marker(
                g,
                "Your application can render a different mouse cursor based on what ImGui::GetMouseCursor() returns. "
                    + "If software cursor rendering (io.MouseDrawCursor) is set ImGui will draw the right cursor for you, "
                    + "otherwise your backend needs to handle it."
            )
            for i in 0..<imgui.ImGuiMouseCursor_COUNT {
                label_buf : u8[32]
                label :: format_to_buffer(label_buf[..], "Mouse cursor %: %", i, mouse_cursors_names[i])
                imgui.bullet(g)
                _ = imgui.selectable(g, label, false)
                if imgui.is_item_hovered(g) {
                    imgui.set_mouse_cursor(g, cast[imgui.ImGuiMouseCursor](i))
                }
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Tabbing") {
            imgui_demo_marker(g, 8446, "Inputs & Focus/Tabbing")
            imgui.text(g, "Use Tab/Shift+Tab to cycle through keyboard editable fields.")
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "1", state.tabbing_buf[..])
                _ = imgui.input_text(g, "2", state.tabbing_buf[..])
                _ = imgui.input_text(g, "3", state.tabbing_buf[..])
                imgui.push_item_flag(g, imgui.ImGuiItemFlags_NoTabStop, true)
                _ = imgui.input_text(g, "4 (tab skip)", state.tabbing_buf[..])
                imgui.same_line(g)
                help_marker(g, "Item won't be cycled through when using TAB or Shift+Tab.")
                imgui.pop_item_flag(g)
                _ = imgui.input_text(g, "5", state.tabbing_buf[..])
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Focus from code") {
            imgui_demo_marker(g, 8462, "Inputs & Focus/Focus from code")
            focus_1 :: imgui.button(g, "Focus on 1")
            imgui.same_line(g)
            focus_2 :: imgui.button(g, "Focus on 2")
            imgui.same_line(g)
            focus_3 :: imgui.button(g, "Focus on 3")
            has_focus := 0

            /*
             * Until Widgets: InputText and Keyboard/Gamepad Navigation are ported (SetKeyboardFocusHere submits a
             * navigation move request)
             */
            if imgui.WIDGETS_INPUT_TEXT_PORTED && imgui.IMGUI_NAVIGATION_PORTED {
                if focus_1 {
                    imgui.set_keyboard_focus_here(g)
                }
                _ = imgui.input_text(g, "1", state.focus_buf[..])
                if imgui.is_item_active(g) {
                    has_focus = 1
                }

                if focus_2 {
                    imgui.set_keyboard_focus_here(g)
                }
                _ = imgui.input_text(g, "2", state.focus_buf[..])
                if imgui.is_item_active(g) {
                    has_focus = 2
                }

                imgui.push_item_flag(g, imgui.ImGuiItemFlags_NoTabStop, true)
                if focus_3 {
                    imgui.set_keyboard_focus_here(g)
                }
                _ = imgui.input_text(g, "3 (tab skip)", state.focus_buf[..])
                if imgui.is_item_active(g) {
                    has_focus = 3
                }
                imgui.same_line(g)
                help_marker(g, "Item won't be cycled through when using TAB or Shift+Tab.")
                imgui.pop_item_flag(g)
            }
            else {
                imgui.text_disabled(g, "(InputText and keyboard navigation aren't ported yet)")
            }

            if has_focus != 0 {
                imgui.text(g, "Item with focus: %", has_focus)
            }
            else {
                imgui.text(g, "Item with focus: <none>")
            }

            // Use >= 0 parameter to SetKeyboardFocusHere() to focus an upcoming item
            focus_ahead : i32 = -1
            if imgui.button(g, "Focus on X") {
                focus_ahead = 0
            }
            imgui.same_line(g)
            if imgui.button(g, "Focus on Y") {
                focus_ahead = 1
            }
            imgui.same_line(g)
            if imgui.button(g, "Focus on Z") {
                focus_ahead = 2
            }
            // Until Keyboard/Gamepad Navigation is ported (SetKeyboardFocusHere submits a navigation move request)
            if focus_ahead != -1 && imgui.IMGUI_NAVIGATION_PORTED {
                imgui.set_keyboard_focus_here(g, focus_ahead)
            }
            _ = imgui.slider_float3(g, "Float3", &state.f3, 0.0, 1.0)

            imgui.text_wrapped(g, "NB: Cursor & selection are preserved when refocusing last used item in code.")
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Dragging") {
            imgui_demo_marker(g, 8504, "Inputs & Focus/Dragging")
            imgui.text_wrapped(
                g,
                "You can use ImGui::GetMouseDragDelta(0) to query for the dragged amount on any widget."
            )
            for button in 0..<3 {
                mouse_button :: cast[imgui.ImGuiMouseButton](button)
                imgui.text(g, "IsMouseDragging(%):", button)
                imgui.text(g, "  w/ default threshold: %,", inputs_int_of(imgui.is_mouse_dragging(g, mouse_button)))
                imgui.text(g, "  w/ zero threshold: %,", inputs_int_of(imgui.is_mouse_dragging(g, mouse_button, 0.0)))
                imgui.text(g, "  w/ large threshold: %,", inputs_int_of(imgui.is_mouse_dragging(g, mouse_button, 20.0)))
            }

            _ = imgui.button(g, "Drag Me")
            if imgui.is_item_active(g) {
                // Draw a line between the button and the mouse cursor
                match imgui.get_foreground_draw_list(g) {
                    case Some(
                        draw_list
                    ) => imgui.draw_list_add_line(
                        draw_list,
                        io.mouse_clicked_pos[0],
                        io.mouse_pos,
                        imgui.get_color_u32(g, imgui.ImGuiCol.Button),
                        4.0
                    )
                    case None => {}
                }
            }

            /*
             * Drag operations get "unlocked" when the mouse has moved past a certain threshold
             * (the default threshold is stored in io.MouseDragThreshold). You can request a lower or higher
             * threshold using the second parameter of IsMouseDragging() and GetMouseDragDelta().
             */
            value_raw :: imgui.get_mouse_drag_delta(g, .Left, 0.0)
            value_with_lock_threshold :: imgui.get_mouse_drag_delta(g, .Left)
            mouse_delta :: io.mouse_delta
            imgui.text(g, "GetMouseDragDelta(0):")
            imgui.text(
                g,
                "  w/ default threshold: (%{.1}, %{.1})",
                value_with_lock_threshold.x,
                value_with_lock_threshold.y
            )
            imgui.text(g, "  w/ zero threshold: (%{.1}, %{.1})", value_raw.x, value_raw.y)
            imgui.text(g, "io.MouseDelta: (%{.1}, %{.1})", mouse_delta.x, mouse_delta.y)
            imgui.tree_pop(g)
        }
    }
}
