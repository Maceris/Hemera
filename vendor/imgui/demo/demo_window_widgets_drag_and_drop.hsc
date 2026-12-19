package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsDragAndDrop().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_DRAG_AND_DROP_PORTED :: true

// [SECTION] DemoWindowWidgetsDragAndDrop()

/** DemoWindowWidgetsDragAndDrop's statics. */
DemoWindowWidgetsDragAndDropState :: struct {
    col1       : f32[3]       = f32.[1.0, 0.0, 0.2],
    col2       : f32[4]       = f32.[0.4, 0.7, 0.0, 0.5],
    mode       : i32,
    names      : string[9]    = string.[
        "Bobby",
        "Beatrice",
        "Betty",
        "Brianna",
        "Barry",
        "Bernard",
        "Bibi",
        "Blaine",
        "Bryn"
    ],
    item_names : string[5]    = string.["Item One", "Item Two", "Item Three", "Item Four", "Item Five"],
    col4       : imgui.ImVec4 = f32.[1.0, 0.0, 0.2, 1.0],
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_drag_and_drop_state :: fn(state : ptr[mut DemoWindowWidgetsDragAndDropState]) {}

demo_window_widgets_drag_and_drop :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsDragAndDropState]
) {
    if imgui.tree_node(g, "Drag and Drop") {
        imgui_demo_marker(g, 1725, "Widgets/Drag and Drop")
        if imgui.tree_node(g, "Drag and drop in standard widgets") {
            imgui_demo_marker(g, 1728, "Widgets/Drag and Drop/Standard widgets")
            /*
             * ColorEdit widgets automatically act as drag source and drag target.
             * They are using standardized payload strings IMGUI_PAYLOAD_TYPE_COLOR_3F and IMGUI_PAYLOAD_TYPE_COLOR_4F
             * to allow your own widgets to use colors in their drag and drop interaction.
             * Also see 'Demo->Widgets->Color/Picker Widgets->Palette' demo.
             */
            help_marker(g, "You can drag from the color squares.")
            _ = imgui.color_edit3(g, "color 1", &state.col1)
            _ = imgui.color_edit4(g, "color 2", &state.col2)
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Drag and drop to copy/swap items") {
            imgui_demo_marker(g, 1743, "Widgets/Drag and Drop/Copy-swap items")
            // enum Mode
            Mode_Copy : i32 : 0
            Mode_Move : i32 : 1
            Mode_Swap : i32 : 2
            if imgui.radio_button_bool(g, "Copy", state.mode == Mode_Copy) {
                state.mode = Mode_Copy
            }
            imgui.same_line(g)
            if imgui.radio_button_bool(g, "Move", state.mode == Mode_Move) {
                state.mode = Mode_Move
            }
            imgui.same_line(g)
            if imgui.radio_button_bool(g, "Swap", state.mode == Mode_Swap) {
                state.mode = Mode_Swap
            }
            names :: &state.names
            sz :: imgui.get_frame_height(g) * 3.0
            for n in 0..<names.count {
                imgui.push_id_int(g, cast[i32](n))
                if (n % 3) != 0 {
                    imgui.same_line(g)
                }
                _ = imgui.button(g, names[n], f32.[sz, sz])

                /*
                 * Our buttons are both drag sources and drag targets here!
                 * Until DRAG AND DROP is ported
                 */
                if imgui.IMGUI_DRAG_AND_DROP_PORTED {
                    if imgui.begin_drag_drop_source(g, imgui.ImGuiDragDropFlags_None) {
                        // Set payload to carry the index of our item (could be anything)
                        payload_n_out := cast[i32](n)
                        _ = imgui.set_drag_drop_payload(g, "DND_DEMO_CELL", &payload_n_out, size_of(i32), .None)

                        /*
                         * Display preview (could be anything, e.g. when dragging an image we could decide to display
                         * the filename and a small preview of the image, etc.)
                         */
                        if state.mode == Mode_Copy {
                            imgui.text(g, "Copy %", names[n])
                        }
                        if state.mode == Mode_Move {
                            imgui.text(g, "Move %", names[n])
                        }
                        if state.mode == Mode_Swap {
                            imgui.text(g, "Swap %", names[n])
                        }
                        imgui.end_drag_drop_source(g)
                    }
                    if imgui.begin_drag_drop_target(g) {
                        match imgui.accept_drag_drop_payload(g, "DND_DEMO_CELL", 0) {
                            case Some(payload) => {
                                assert(payload.data_size == cast[i32](size_of(i32)), "the payload is an int")
                                payload_n :: cast[usize](cast[ptr[i32]](payload.data)^)
                                // Bounds: the payload is one of the cells' indices, which the checks can't see
                                if payload_n < names.count {
                                    if state.mode == Mode_Copy {
                                        names[n] = names[payload_n]
                                    }
                                    if state.mode == Mode_Move {
                                        names[n] = names[payload_n]
                                        names[payload_n] = ""
                                    }
                                    if state.mode == Mode_Swap {
                                        tmp :: names[n]
                                        names[n] = names[payload_n]
                                        names[payload_n] = tmp
                                    }
                                }
                            }
                            case None => {}
                        }
                        imgui.end_drag_drop_target(g)
                    }
                }
                imgui.pop_id(g)
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Drag to reorder items (simple)") {
            imgui_demo_marker(g, 1812, "Widgets/Drag and Drop/Drag to reorder items (simple)")
            /*
             * FIXME: there is temporary (usually single-frame) ID Conflict during reordering as a same item may be
             * submitting twice. This code was always slightly faulty but in a way which was not easily noticeable.
             * Until we fix this, enable ImGuiItemFlags_AllowDuplicateId to disable detecting the issue.
             */
            imgui.push_item_flag(g, imgui.ImGuiItemFlags_AllowDuplicateId, true)

            // Simple reordering
            help_marker(
                g,
                "We don't use the drag and drop api at all here! "
                    + "Instead we query when the item is held but not hovered, and order items accordingly."
            )
            item_names :: &state.item_names
            for n in 0..<item_names.count {
                item :: item_names[n]
                _ = imgui.selectable(g, item)

                if imgui.is_item_active(g) && !imgui.is_item_hovered(g) {
                    n_next :: cast[i64](n) + (if imgui.get_mouse_drag_delta(g, .Left).y < 0.0 { -1 } else { 1 })
                    if n_next >= 0 && n_next < cast[i64](item_names.count) {
                        item_names[n] = item_names[cast[usize](n_next)]
                        item_names[cast[usize](n_next)] = item
                        imgui.reset_mouse_drag_delta(g)
                    }
                }
            }

            imgui.pop_item_flag(g)
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Tooltip at target location") {
            imgui_demo_marker(g, 1846, "Widgets/Drag and Drop/Tooltip at target location")
            for n in 0..<2 {
                // Drop targets
                _ = imgui.button(g, if n != 0 { "drop here##1" } else { "drop here##0" })
                // Until DRAG AND DROP is ported
                if imgui.IMGUI_DRAG_AND_DROP_PORTED {
                    if imgui.begin_drag_drop_target(g) {
                        drop_target_flags :: imgui.ImGuiDragDropFlags_AcceptBeforeDelivery
                            | imgui.ImGuiDragDropFlags_AcceptNoPreviewTooltip
                        match imgui.accept_drag_drop_payload(g, imgui.IMGUI_PAYLOAD_TYPE_COLOR_4F, drop_target_flags) {
                            case Some(payload) => {
                                imgui.set_mouse_cursor(g, imgui.ImGuiMouseCursor.NotAllowed)
                                imgui.set_tooltip(g, "Cannot drop here!")
                            }
                            case None => {}
                        }
                        imgui.end_drag_drop_target(g)
                    }
                }

                // Drop source
                if n == 0 {
                    _ = imgui.color_button(g, "drag me", state.col4)
                }
            }
            imgui.tree_pop(g)
        }

        imgui.tree_pop(g)
    }
}
