package imgui_demo

import strings from "std:strings"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsTextInput().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_TEXT_INPUT_PORTED :: true

// [SECTION] DemoWindowWidgetsTextInput()

MULTILINE_TEXT_INITIAL :: #run text_buffer_of(
    1024 * 16,
    "/*\n"
        + " The Pentium F00F bug, shorthand for F0 0F C7 C8,\n"
        + " the hexadecimal encoding of one offending instruction,\n"
        + " more formally, the invalid operand with locked CMPXCHG8B\n"
        + " instruction bug, is a design flaw in the majority of\n"
        + " Intel Pentium, Pentium MMX, and Pentium OverDrive\n"
        + " processors (all in the P5 microarchitecture).\n"
        + "*/\n\n"
        + "label:\n"
        + "\tlock cmpxchg8b eax\n"
)
PASSWORD_INITIAL :: #run text_buffer_of(64, "password123")
ELIDING_PATH_INITIAL :: #run text_buffer_of(128, "/path/to/some/folder/with/long/filename.cpp")

/** DemoWindowWidgetsTextInput's statics. */
DemoWindowWidgetsTextInputState :: struct {
    // Multi-line Text Input
    text : u8[1024 * 16] = MULTILINE_TEXT_INITIAL,
    /** Upstream: flags, in the Multi-line Text Input block */
    multiline_flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_AllowTabInput,

    // Filtered Text Input
    /** Upstream: buf1, in the Filtered Text Input block; so are filtered_buf2 to filtered_buf7 */
    filtered_buf1 : u8[32],
    filtered_buf2 : u8[32],
    filtered_buf3 : u8[32],
    filtered_buf4 : u8[32],
    filtered_buf5 : u8[32],
    filtered_buf6 : u8[32],
    filtered_buf7 : u8[32],

    // Password Input
    password : u8[64] = PASSWORD_INITIAL,

    // Completion, History, Edit Callbacks
    /** Upstream: buf1, in the Completion, History, Edit Callbacks block; so are callback_buf2 and callback_buf3 */
    callback_buf1 : u8[64],
    callback_buf2 : u8[64],
    callback_buf3 : u8[64],
    edit_count    : i32,

    // Resize Callback
    /** Upstream: flags, in the Resize Callback block */
    resize_flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_None,
    /** Upstream: an ImVector<char>, its storage on the heap */
    my_str : u8[..],

    // Eliding, Alignment
    /** Upstream: buf1, in the Eliding, Alignment block */
    eliding_buf1 : u8[128] = ELIDING_PATH_INITIAL,
    /** Upstream: flags, in the Eliding, Alignment block */
    eliding_flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_ElideLeft,

    // Miscellaneous
    /** Upstream: buf1, in the Miscellaneous block */
    misc_buf1 : u8[16],
    /** Upstream: flags, in the Miscellaneous block */
    misc_flags : imgui.ImGuiInputTextFlags = imgui.ImGuiInputTextFlags_EscapeClearsAll,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_text_input_state :: fn(state : ptr[mut DemoWindowWidgetsTextInputState]) {
    array_free(&state.my_str)
}

// TextFilters, the Filtered Text Input block's local struct

/** Modify character input by altering 'data->Eventchar' (ImGuiInputTextFlags_CallbackCharFilter callback) */
text_filters_filter_casing_swap :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    // A character literal casts to u8 only, and EventChar is a u32 code point
    lower_a :: cast[u32](cast[u8]('a'))
    lower_z :: cast[u32](cast[u8]('z'))
    upper_a :: cast[u32](cast[u8]('A'))
    upper_z :: cast[u32](cast[u8]('Z'))
    if data.event_char >= lower_a && data.event_char <= lower_z {
        // Lowercase becomes uppercase
        data.event_char -= lower_a - upper_a
    }
    else if data.event_char >= upper_a && data.event_char <= upper_z {
        // Uppercase becomes lowercase
        data.event_char += lower_a - upper_a
    }
    return 0
}

/** Return 0 (pass) if the character is 'i' or 'm' or 'g' or 'u' or 'i', otherwise return 1 (filter out) */
text_filters_filter_im_gui_letters :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_char < 256 && strings.has_byte("imgui", cast[char](cast[u8](data.event_char))) {
        return 0
    }
    return 1
}

// Funcs, the Completion, History, Edit Callbacks block's local struct

text_input_funcs_my_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackCompletion {
        imgui.input_text_callback_data_insert_chars(data, data.cursor_pos, "..")
    }
    else if data.event_flag == imgui.ImGuiInputTextFlags_CallbackHistory {
        if data.event_key == imgui.ImGuiKey.UpArrow {
            imgui.input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
            imgui.input_text_callback_data_insert_chars(data, 0, "Pressed Up!")
            imgui.input_text_callback_data_select_all(data)
        }
        else if data.event_key == imgui.ImGuiKey.DownArrow {
            imgui.input_text_callback_data_delete_chars(data, 0, data.buf_text_len)
            imgui.input_text_callback_data_insert_chars(data, 0, "Pressed Down!")
            imgui.input_text_callback_data_select_all(data)
        }
    }
    else if data.event_flag == imgui.ImGuiInputTextFlags_CallbackEdit {
        // Toggle casing of first character
        if data.buf.count > 0 {
            c :: data.buf[0]
            if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') {
                /*
                 * Upstream writes data->Buf[0] ^= 32; the library's ImGuiInputTextCallbackData.buf is a u8[], not a
                 * mut u8[], so the write goes through its data pointer until that's fixed
                 */
                first :: cast[ptr[mut u8]](data.buf.data)
                first^ ~= 32
            }
        }
        data.buf_dirty = true

        // Increment a counter
        p_int :: cast[ptr[mut i32]](data.user_data)
        p_int^ = p_int^ + 1
    }
    return 0
}

// Funcs, the Resize Callback block's local struct

text_input_funcs_my_resize_callback :: fn(data : ptr[mut imgui.ImGuiInputTextCallbackData]) -> i32 {
    if data.event_flag == imgui.ImGuiInputTextFlags_CallbackResize {
        my_str :: cast[ptr[mut u8[..]]](data.user_data)
        assert(my_str.data == data.buf.data, "the buffer is my_str's")
        // NB: On resizing calls, generally data->BufSize == data->BufTextLen + 1
        array_resize(my_str, cast[usize](data.buf_size))
        data.buf = my_str^[..]
    }
    return 0
}

/*
 * Note: Because ImGui:: is a namespace you would typically add your own function into the namespace.
 * For example, you code may declare a function 'ImGui::InputText(const char* label, MyString* my_str)'
 */
text_input_funcs_my_input_text_multiline :: fn(
    g : ptr[mut imgui.ImGuiContext],
    label : string,
    my_str : ptr[mut u8[..]],
    size : imgui.ImVec2 = f32.[0, 0],
    flags : imgui.ImGuiInputTextFlags = 0
) -> bool {
    assert((flags & imgui.ImGuiInputTextFlags_CallbackResize) == 0, "the resize callback is this function's own")
    return imgui.input_text_multiline(
        g,
        label,
        my_str^[..],
        size,
        flags | imgui.ImGuiInputTextFlags_CallbackResize,
        text_input_funcs_my_resize_callback,
        my_str
    )
}

demo_window_widgets_text_input :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsTextInputState]
) {
    /*
     * To wire InputText() with std::string or any other custom string type,
     * see the "Text Input > Resize Callback" section of this demo, and the misc/cpp/imgui_stdlib.h file.
     */
    if imgui.tree_node(g, "Text Input") {
        imgui_demo_marker(g, 4075, "Widgets/Text Input")
        if imgui.tree_node(g, "Multi-line Text Input") {
            imgui_demo_marker(g, 4078, "Widgets/Text Input/Multi-line Text Input")
            /*
             * WE ARE USING A FIXED-SIZE BUFFER FOR SIMPLICITY HERE.
             * If you want to use InputText() with std::string or any custom dynamic string type:
             * - For std::string: use the wrapper in misc/cpp/imgui_stdlib.h/.cpp
             * - Otherwise, see the 'Dear ImGui Demo->Widgets->Text Input->Resize Callback' for using
             *   ImGuiInputTextFlags_CallbackResize.
             */
            help_marker(
                g,
                "You can use the ImGuiInputTextFlags_CallbackResize facility if you need to wire InputTextMultiline() to a dynamic string type. See misc/cpp/imgui_stdlib.h for an example. (This is not demonstrated in imgui_demo.cpp because we don't want to include <string> in here)"
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_ReadOnly",
                &state.multiline_flags,
                imgui.ImGuiInputTextFlags_ReadOnly
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_WordWrap",
                &state.multiline_flags,
                imgui.ImGuiInputTextFlags_WordWrap
            )
            imgui.same_line(g)
            help_marker(g, "Feature is currently in Beta. Please read comments in imgui.h")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_AllowTabInput",
                &state.multiline_flags,
                imgui.ImGuiInputTextFlags_AllowTabInput
            )
            imgui.same_line(g)
            help_marker(
                g,
                "When _AllowTabInput is set, passing through the widget with Tabbing doesn't automatically activate it, in order to also cycling through subsequent widgets."
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_CtrlEnterForNewLine",
                &state.multiline_flags,
                imgui.ImGuiInputTextFlags_CtrlEnterForNewLine
            )
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text_multiline(
                    g,
                    "##source",
                    state.text[..],
                    f32.[-imgui.FLT_MIN, imgui.get_text_line_height(g) * 16],
                    state.multiline_flags
                )
            }
            else {
                imgui.text_disabled(g, "(InputTextMultiline isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Filtered Text Input") {
            imgui_demo_marker(g, 4109, "Widgets/Text Input/Filtered Text Input")
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "default", state.filtered_buf1[..])
                _ = imgui.input_text(g, "decimal", state.filtered_buf2[..], imgui.ImGuiInputTextFlags_CharsDecimal)
                _ = imgui.input_text(
                    g,
                    "hexadecimal",
                    state.filtered_buf3[..],
                    imgui.ImGuiInputTextFlags_CharsHexadecimal | imgui.ImGuiInputTextFlags_CharsUppercase
                )
                _ = imgui.input_text(g, "uppercase", state.filtered_buf4[..], imgui.ImGuiInputTextFlags_CharsUppercase)
                _ = imgui.input_text(g, "no blank", state.filtered_buf5[..], imgui.ImGuiInputTextFlags_CharsNoBlank)
                // Use CharFilter callback to replace characters.
                _ = imgui.input_text(
                    g,
                    "casing swap",
                    state.filtered_buf6[..],
                    imgui.ImGuiInputTextFlags_CallbackCharFilter,
                    text_filters_filter_casing_swap
                )
                // Use CharFilter callback to disable some characters.
                _ = imgui.input_text(
                    g,
                    "\"imgui\"",
                    state.filtered_buf7[..],
                    imgui.ImGuiInputTextFlags_CallbackCharFilter,
                    text_filters_filter_im_gui_letters
                )
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Password Input") {
            imgui_demo_marker(g, 4141, "Widgets/Text Input/Password input")
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "password", state.password[..], imgui.ImGuiInputTextFlags_Password)
                imgui.same_line(g)
                help_marker(g, "Display all characters as '*'.\nDisable clipboard cut and copy.\nDisable logging.\n")
                _ = imgui.input_text_with_hint(
                    g,
                    "password (w/ hint)",
                    "<password>",
                    state.password[..],
                    imgui.ImGuiInputTextFlags_Password
                )
                _ = imgui.input_text(g, "password (clear)", state.password[..])
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Completion, History, Edit Callbacks") {
            imgui_demo_marker(g, 4152, "Widgets/Text Input/Completion, History, Edit Callbacks")
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(
                    g,
                    "Completion",
                    state.callback_buf1[..],
                    imgui.ImGuiInputTextFlags_CallbackCompletion,
                    text_input_funcs_my_callback
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Here we append \"..\" each time Tab is pressed. "
                        + "See 'Examples>Console' for a more meaningful demonstration of using this callback."
                )

                _ = imgui.input_text(
                    g,
                    "History",
                    state.callback_buf2[..],
                    imgui.ImGuiInputTextFlags_CallbackHistory,
                    text_input_funcs_my_callback
                )
                imgui.same_line(g)
                help_marker(
                    g,
                    "Here we replace and select text each time Up/Down are pressed. "
                        + "See 'Examples>Console' for a more meaningful demonstration of using this callback."
                )

                _ = imgui.input_text(
                    g,
                    "Edit",
                    state.callback_buf3[..],
                    imgui.ImGuiInputTextFlags_CallbackEdit,
                    text_input_funcs_my_callback,
                    &state.edit_count
                )
                imgui.same_line(g)
                help_marker(g, "Here we toggle the casing of the first character on every edit + count edits.")
                imgui.same_line(g)
                imgui.text(g, "(%)", state.edit_count)
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }

            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Resize Callback") {
            imgui_demo_marker(g, 4214, "Widgets/Text Input/Resize Callback")
            /*
             * To wire InputText() with std::string or any other custom string type,
             * you can use the ImGuiInputTextFlags_CallbackResize flag + create a custom ImGui::InputText() wrapper
             * using your preferred type. See misc/cpp/imgui_stdlib.h for an implementation of this using std::string.
             */
            help_marker(
                g,
                "Using ImGuiInputTextFlags_CallbackResize to wire your custom string type to InputText().\n\n"
                    + "See misc/cpp/imgui_stdlib.h for an implementation of this for std::string."
            )

            /*
             * For this demo we are using ImVector as a string container.
             * Note that because we need to store a terminating zero character, our size/capacity are 1 more
             * than usually reported by a typical string class.
             */
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_WordWrap",
                &state.resize_flags,
                imgui.ImGuiInputTextFlags_WordWrap
            )

            if state.my_str.count == 0 {
                array_add(&state.my_str, 0)
            }
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = text_input_funcs_my_input_text_multiline(
                    g,
                    "##MyStr",
                    &state.my_str,
                    f32.[-imgui.FLT_MIN, imgui.get_text_line_height(g) * 16],
                    state.resize_flags
                )
            }
            else {
                imgui.text_disabled(g, "(InputTextMultiline isn't ported yet)")
            }
            imgui.text(g, "Data: %\nSize: %\nCapacity: %", state.my_str.data, state.my_str.count, state.my_str.capacity)
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Eliding, Alignment") {
            imgui_demo_marker(g, 4260, "Widgets/Text Input/Eliding, Alignment")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_ElideLeft",
                &state.eliding_flags,
                imgui.ImGuiInputTextFlags_ElideLeft
            )
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "Path", state.eliding_buf1[..], state.eliding_flags)
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Miscellaneous") {
            imgui_demo_marker(g, 4270, "Widgets/Text Input/Miscellaneous")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_EscapeClearsAll",
                &state.misc_flags,
                imgui.ImGuiInputTextFlags_EscapeClearsAll
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_ReadOnly",
                &state.misc_flags,
                imgui.ImGuiInputTextFlags_ReadOnly
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiInputTextFlags_NoUndoRedo",
                &state.misc_flags,
                imgui.ImGuiInputTextFlags_NoUndoRedo
            )
            // Until Widgets: InputText is ported
            if imgui.WIDGETS_INPUT_TEXT_PORTED {
                _ = imgui.input_text(g, "Hello", state.misc_buf1[..], state.misc_flags)
            }
            else {
                imgui.text_disabled(g, "(InputText isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        imgui.tree_pop(g)
    }
}
