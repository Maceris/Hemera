package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Documents Handling / ShowExampleAppDocuments().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_DOCUMENTS_PORTED :: true

// [SECTION] Example App: Documents Handling / ShowExampleAppDocuments()

// Simplified structure to mimic a Document model
MyDocument :: struct {
    /** Document title, a C string: the text up to the first zero. */
    name : u8[32],
    /** Unique ID (necessary as we can change title) */
    uid : i32,
    /** Set when open (we keep an array of all available documents to simplify demo code!) */
    open : bool,
    /** Copy of Open from last update. */
    open_prev : bool,
    /** Set when the document has been modified */
    dirty : bool,
    /** An arbitrary variable associated to the document */
    color : imgui.ImVec4,
}

/** MyDocument(uid, name, open, color): `name` cut to fit. */
make_my_document :: fn(
    uid : i32,
    name : string,
    open : bool = true,
    color : imgui.ImVec4 = f32.[1.0, 1.0, 1.0, 1.0]
) -> MyDocument {
    doc : MyDocument
    doc.uid = uid
    _ = format_to_buffer(doc.name[..], "%", name)
    doc.open = open
    doc.open_prev = open
    doc.dirty = false
    doc.color = color
    return doc
}

my_document_do_open :: fn(doc : ptr[mut MyDocument]) {
    doc.open = true
}

my_document_do_force_close :: fn(doc : ptr[mut MyDocument]) {
    doc.open = false
    doc.dirty = false
}

my_document_do_save :: fn(doc : ptr[mut MyDocument]) {
    doc.dirty = false
}

/** The port's own: a document's name, its text before the zero. */
my_document_name :: fn(doc : ptr[MyDocument]) -> string {
    return imgui.text_before_zero(doc.name[..])
}

/*
 * Upstream's constructor runs before ShowExampleAppDocuments first uses it; here example_app_documents_init is it,
 * which the first use calls, and free_example_app_documents is its destructor.
 */
ExampleAppDocuments :: struct {
    /** On the heap, freed with the app; never resized after init, so close_queue and renaming_doc point into it. */
    documents : MyDocument[..],
    /** Documents of `documents`; the queue itself is on the heap, freed with the app. */
    close_queue : ptr[mut MyDocument][..],
    renaming_doc : ptr[mut MyDocument]?,
    renaming_started : bool,
    /** The port's own: whether example_app_documents_init ran, as upstream's constructor would have. */
    initialized : bool,
}

/** ExampleAppDocuments(): the app as upstream's constructor leaves it. */
example_app_documents_init :: fn(app : ptr[mut ExampleAppDocuments]) {
    array_add(&app.documents, make_my_document(0, "Lettuce", true, f32.[0.4, 0.8, 0.4, 1.0]))
    array_add(&app.documents, make_my_document(1, "Eggplant", true, f32.[0.8, 0.5, 1.0, 1.0]))
    array_add(&app.documents, make_my_document(2, "Carrot", true, f32.[1.0, 0.8, 0.5, 1.0]))
    array_add(&app.documents, make_my_document(3, "Tomato", false, f32.[1.0, 0.3, 0.4, 1.0]))
    array_add(&app.documents, make_my_document(4, "A Rather Long Title", false, f32.[0.4, 0.8, 0.8, 1.0]))
    array_add(&app.documents, make_my_document(5, "Some Document", false, f32.[0.8, 0.8, 1.0, 1.0]))
    app.initialized = true
}

/** Frees what the app holds on the heap; it can be used again after, as a new one. */
free_example_app_documents :: fn(app : ptr[mut ExampleAppDocuments]) {
    array_free(&app.documents)
    array_free(&app.close_queue)
    app^ = .{}
}

/** As we allow to change document name, we append a never-changing document ID so tabs are stable */
example_app_documents_get_tab_name :: fn(doc : ptr[MyDocument], out_buf : mut u8[]) -> string {
    return format_to_buffer(out_buf, "%###doc%", my_document_name(doc), doc.uid)
}

// Display placeholder contents for the Document
example_app_documents_display_doc_contents :: fn(
    g : ptr[mut imgui.ImGuiContext],
    app : ptr[mut ExampleAppDocuments],
    doc #escaping : ptr[mut MyDocument]
) {
    imgui.push_id_ptr(g, cast[rawptr](doc))
    imgui.text(g, "Document \"%\"", my_document_name(doc))
    imgui.push_style_color(g, imgui.ImGuiCol.Text, doc.color)
    imgui.text_wrapped(
        g,
        "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua."
    )
    imgui.pop_style_color(g)

    imgui.set_next_item_shortcut(
        g,
        imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.R),
        imgui.ImGuiInputFlags_Tooltip
    )
    if imgui.button(g, "Rename..") {
        app.renaming_doc = doc
        app.renaming_started = true
    }
    imgui.same_line(g)

    imgui.set_next_item_shortcut(
        g,
        imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.M),
        imgui.ImGuiInputFlags_Tooltip
    )
    if imgui.button(g, "Modify") {
        doc.dirty = true
    }

    imgui.same_line(g)
    imgui.set_next_item_shortcut(
        g,
        imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.S),
        imgui.ImGuiInputFlags_Tooltip
    )
    if imgui.button(g, "Save") {
        my_document_do_save(doc)
    }

    imgui.same_line(g)
    imgui.set_next_item_shortcut(
        g,
        imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.W),
        imgui.ImGuiInputFlags_Tooltip
    )
    if imgui.button(g, "Close") {
        array_add(&app.close_queue, doc)
    }
    // Useful to test drag and drop and hold-dragged-to-open-tab behavior.
    _ = imgui.color_edit3(g, "color", cast[ptr[mut f32[3]]](&doc.color))
    imgui.pop_id(g)
}

// Display context menu for the Document
example_app_documents_display_doc_context_menu :: fn(
    g : ptr[mut imgui.ImGuiContext],
    app : ptr[mut ExampleAppDocuments],
    doc #escaping : ptr[mut MyDocument]
) {
    if !imgui.begin_popup_context_item(g) {
        return void
    }

    buf : u8[256]
    label :: format_to_buffer(buf[..], "Save %", my_document_name(doc))
    if imgui.menu_item(g, label, "Ctrl+S", false, doc.open) {
        my_document_do_save(doc)
    }
    if imgui.menu_item(g, "Rename...", "Ctrl+R", false, doc.open) {
        app.renaming_doc = doc
    }
    if imgui.menu_item(g, "Close", "Ctrl+W", false, doc.open) {
        array_add(&app.close_queue, doc)
    }
    imgui.end_popup(g)
}

/*
 * [Optional] Notify the system of Tabs/Windows closure that happened outside the regular tab interface.
 * If a tab has been closed programmatically (aka closed from another source such as the Checkbox() in the demo,
 * as opposed to clicking on the regular tab closing button) and stops being submitted, it will take a frame for
 * the tab bar to notice its absence. During this frame there will be a gap in the tab bar, and if the tab that has
 * disappeared was the selected one, the tab bar will report no selected tab during the frame. This will effectively
 * give the impression of a flicker for one frame.
 * We call SetTabItemClosed() to manually notify the Tab Bar or Docking system of removed tabs to avoid this glitch.
 * Note that this is completely optional, and only affects tab bars with the ImGuiTabBarFlags_Reorderable flag.
 */
example_app_documents_notify_of_documents_closed_elsewhere :: fn(
    g : ptr[mut imgui.ImGuiContext],
    app : ptr[mut ExampleAppDocuments]
) {
    for &doc in app.documents {
        if !doc.open && doc.open_prev {
            imgui.set_tab_item_closed(g, my_document_name(doc))
        }
        doc.open_prev = doc.open
    }
}

// Options

// Create documents as local tabs into a local tab bar
Target_None : i32 : 0
Target_Tab : i32 : 1
// Create documents as regular windows, and create an embedded dockspace
Target_DockSpaceAndWindow : i32 : 2

/** ShowExampleAppDocuments's statics. */
ShowExampleAppDocumentsState :: struct {
    app : ExampleAppDocuments,
    /** Upstream: a Target, ShowExampleAppDocuments' local enum; an i32 here, as Combo takes an int* */
    opt_target : i32 = Target_Tab,
    opt_reorderable : bool = true,
    opt_fitting_flags : imgui.ImGuiTabBarFlags = imgui.ImGuiTabBarFlags_FittingPolicyDefault_,
}

/** Frees what the state holds on the heap. */
free_show_example_app_documents_state :: fn(state : ptr[mut ShowExampleAppDocumentsState]) {
    free_example_app_documents(&state.app)
}

show_example_app_documents :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut ShowExampleAppDocumentsState],
    p_open : ptr[mut bool]?
) {
    app :: &state.app
    // Upstream's static is constructed before its first use
    if !app.initialized {
        example_app_documents_init(app)
    }

    /*
     * When (opt_target == Target_DockSpaceAndWindow) there is the possibility that one of our child Document windows
     * (e.g. "Eggplant") that we emit gets docked into the same spot as the parent window ("Example: Documents").
     * This would create a problematic feedback loop because selecting the "Eggplant" tab would make the "Example:
     * Documents" tab not visible, which in turn would stop submitting the "Eggplant" window.
     * We avoid this problem by submitting our document windows even if our parent window is not currently visible.
     * Another solution may be to make the "Example: Documents" window use the ImGuiWindowFlags_NoDocking.
     */

    window_contents_visible :: imgui.begin(g, "Example: Documents", p_open, imgui.ImGuiWindowFlags_MenuBar)
    if !window_contents_visible && state.opt_target != Target_DockSpaceAndWindow {
        imgui.end(g)
        return void
    }
    imgui_demo_marker(g, 11277, "Examples/Documents")

    // Menu
    if imgui.begin_menu_bar(g) {
        if imgui.begin_menu(g, "File") {
            open_count : usize = 0
            for doc in app.documents {
                open_count += if doc.open { 1 } else { 0 }
            }

            if imgui.begin_menu(g, "Open", open_count < app.documents.count) {
                for &doc in app.documents {
                    if !doc.open && imgui.menu_item(g, my_document_name(doc)) {
                        my_document_do_open(doc)
                    }
                }
                imgui.end_menu(g)
            }
            if imgui.menu_item(g, "Close All Documents", "", false, open_count > 0) {
                for &doc in app.documents {
                    array_add(&app.close_queue, doc)
                }
            }
            if imgui.menu_item(g, "Exit") {
                match p_open {
                    case Some(open) => open^ = false
                    case None => {}
                }
            }
            imgui.end_menu(g)
        }
        imgui.end_menu_bar(g)
    }

    // [Debug] List documents with one checkbox for each
    for &doc, doc_n in app.documents {
        if doc_n > 0 {
            imgui.same_line(g)
        }
        imgui.push_id_ptr(g, cast[rawptr](doc))
        if imgui.checkbox(g, my_document_name(doc), &doc.open) {
            if !doc.open {
                my_document_do_force_close(doc)
            }
        }
        imgui.pop_id(g)
    }
    imgui.push_item_width(g, imgui.get_font_size(g) * 12)
    _ = imgui.combo(g, "Output", &state.opt_target, "None\0TabBar+Tabs\0DockSpace+Window\0")
    imgui.pop_item_width(g)
    redock_all := false
    if state.opt_target == Target_Tab {
        imgui.same_line(g)
        _ = imgui.checkbox(g, "Reorderable Tabs", &state.opt_reorderable)
    }
    if state.opt_target == Target_DockSpaceAndWindow {
        imgui.same_line(g)
        redock_all = imgui.button(g, "Redock all")
    }

    imgui.separator(g)

    /*
     * About the ImGuiWindowFlags_UnsavedDocument / ImGuiTabItemFlags_UnsavedDocument flags.
     * They have multiple effects:
     * - Display a dot next to the title.
     * - Tab is selected when clicking the X close button.
     * - Closure is not assumed (will wait for user to stop submitting the tab).
     *   Otherwise closure is assumed when pressing the X, so if you keep submitting the tab may reappear at end of tab
     *   bar.
     *   We need to assume closure by default otherwise waiting for "lack of submission" on the next frame would leave
     *   an empty hole for one-frame, both in the tab-bar and in tab-contents when closing a tab/window.
     *   The rarely used SetTabItemClosed() function is a way to notify of programmatic closure to avoid the one-frame
     *   hole.
     */

    // Tabs
    if state.opt_target == Target_Tab {
        tab_bar_flags := state.opt_fitting_flags
            | (if state.opt_reorderable { imgui.ImGuiTabBarFlags_Reorderable } else { imgui.ImGuiTabBarFlags_None })
        tab_bar_flags |= imgui.ImGuiTabBarFlags_DrawSelectedOverline
        if imgui.begin_tab_bar(g, "##tabs", tab_bar_flags) {
            if state.opt_reorderable {
                example_app_documents_notify_of_documents_closed_elsewhere(g, app)
            }

            /*
             * [DEBUG] Stress tests
             * [DEBUG] Automatically show/hide a tab. Test various interactions e.g. dragging with this on.
             * if ((ImGui::GetFrameCount() % 30) == 0) docs[1].Open ^= 1;
             * [DEBUG] Test SetTabItemSelected(), probably not very useful as-is anyway..
             * if (ImGui::GetIO().KeyCtrl) ImGui::SetTabItemSelected(docs[1].Name);
             */

            // Submit Tabs
            for &doc in app.documents {
                if !doc.open {
                    continue
                }

                // As we allow to change document name, we append a never-changing document id so tabs are stable
                doc_name_buf : u8[64]
                doc_name :: example_app_documents_get_tab_name(doc, doc_name_buf[..])
                tab_flags :: if doc.dirty {
                    imgui.ImGuiTabItemFlags_UnsavedDocument
                }
                else {
                    imgui.ImGuiTabItemFlags_None
                }
                visible :: imgui.begin_tab_item(g, doc_name, &doc.open, tab_flags)

                // Cancel attempt to close when unsaved add to save queue so we can display a popup.
                if !doc.open && doc.dirty {
                    doc.open = true
                    array_add(&app.close_queue, doc)
                }

                example_app_documents_display_doc_context_menu(g, app, doc)
                if visible {
                    example_app_documents_display_doc_contents(g, app, doc)
                    imgui.end_tab_item(g)
                }
            }

            imgui.end_tab_bar(g)
        }
    }
    else if state.opt_target == Target_DockSpaceAndWindow {
        if (imgui.get_io(g).config_flags & imgui.ImGuiConfigFlags_DockingEnable) != 0 {
            example_app_documents_notify_of_documents_closed_elsewhere(g, app)

            // Create a DockSpace node where any window can be docked
            dockspace_id :: imgui.get_id(g, "MyDockSpace")
            // Until Docking is ported
            if imgui.IMGUI_DOCKING_PORTED {
                // Upstream passes no window class (NULL), which the stub's signature can't take yet
                window_class := imgui.ImGuiWindowClass.{}
                _ = imgui.dock_space(g, dockspace_id, f32.[0, 0], imgui.ImGuiDockNodeFlags_None, &window_class)
            }

            // Create Windows
            for &doc, doc_n in app.documents {
                if !doc.open {
                    continue
                }

                imgui.set_next_window_dock_id(
                    g,
                    dockspace_id,
                    if redock_all { imgui.ImGuiCond.Always } else { imgui.ImGuiCond.FirstUseEver }
                )
                window_flags :: if doc.dirty {
                    imgui.ImGuiWindowFlags_UnsavedDocument
                }
                else {
                    imgui.ImGuiWindowFlags_None
                }
                visible :: imgui.begin(g, my_document_name(doc), &doc.open, window_flags)

                // Cancel attempt to close when unsaved add to save queue so we can display a popup.
                if !doc.open && doc.dirty {
                    doc.open = true
                    array_add(&app.close_queue, doc)
                }

                example_app_documents_display_doc_context_menu(g, app, doc)
                if visible {
                    example_app_documents_display_doc_contents(g, app, doc)
                }

                imgui.end(g)
            }
        }
        else {
            show_docking_disabled_message(g)
        }
    }

    // Early out other contents
    if !window_contents_visible {
        imgui.end(g)
        return void
    }

    // Display renaming UI
    match app.renaming_doc {
        case Some(renaming_doc) => {
            if app.renaming_started {
                imgui.open_popup(g, "Rename")
            }
            if imgui.begin_popup(g, "Rename") {
                imgui.set_next_item_width(g, imgui.get_font_size(g) * 30)
                if imgui.input_text(g, "###Name", renaming_doc.name[..], imgui.ImGuiInputTextFlags_EnterReturnsTrue) {
                    imgui.close_current_popup(g)
                    app.renaming_doc = null
                }
                if app.renaming_started {
                    imgui.set_keyboard_focus_here(g, -1)
                }
                imgui.end_popup(g)
            }
            else {
                app.renaming_doc = null
            }
            app.renaming_started = false
        }
        case None => {}
    }

    // Display closing confirmation UI
    if app.close_queue.count != 0 {
        close_queue_unsaved_documents := 0
        for doc in app.close_queue {
            if doc.dirty {
                close_queue_unsaved_documents += 1
            }
        }

        if close_queue_unsaved_documents == 0 {
            // Close documents when all are unsaved
            for doc in app.close_queue {
                my_document_do_force_close(doc)
            }
            array_resize(&app.close_queue, 0)
        }
        else {
            if !imgui.is_popup_open(g, "Save?") {
                imgui.open_popup(g, "Save?")
            }
            if imgui.begin_popup_modal(g, "Save?", null, imgui.ImGuiWindowFlags_AlwaysAutoResize) {
                imgui.text(g, "Save change to the following items?")
                item_height :: imgui.get_text_line_height_with_spacing(g)
                if imgui.begin_child_id(
                    g,
                    imgui.get_id(g, "frame"),
                    f32.[-imgui.FLT_MIN, 6.25 * item_height],
                    imgui.ImGuiChildFlags_FrameStyle
                ) {
                    for doc in app.close_queue {
                        if doc.dirty {
                            imgui.text(g, "%", my_document_name(doc))
                        }
                    }
                }
                imgui.end_child(g)

                button_size :: f32.[imgui.get_font_size(g) * 7.0, 0.0]
                if imgui.button(g, "Yes", button_size) {
                    for doc in app.close_queue {
                        if doc.dirty {
                            my_document_do_save(doc)
                        }
                        my_document_do_force_close(doc)
                    }
                    array_resize(&app.close_queue, 0)
                    imgui.close_current_popup(g)
                }
                imgui.same_line(g)
                if imgui.button(g, "No", button_size) {
                    for doc in app.close_queue {
                        my_document_do_force_close(doc)
                    }
                    array_resize(&app.close_queue, 0)
                    imgui.close_current_popup(g)
                }
                imgui.same_line(g)
                if imgui.button(g, "Cancel", button_size) {
                    array_resize(&app.close_queue, 0)
                    imgui.close_current_popup(g)
                }
                imgui.end_popup(g)
            }
        }
    }

    imgui.end(g)
}
