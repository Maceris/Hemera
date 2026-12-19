package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsTreeNodes().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_TREE_NODES_PORTED :: true

// [SECTION] DemoWindowWidgetsTreeNodes()

/** DemoWindowWidgetsTreeNodes's statics. */
DemoWindowWidgetsTreeNodesState :: struct {
    /** Upstream: base_flags, in the Hierarchy Lines block */
    hierarchy_base_flags : imgui.ImGuiTreeNodeFlags = imgui.ImGuiTreeNodeFlags_DrawLinesFull
        | imgui.ImGuiTreeNodeFlags_DefaultOpen,
    selection_mask : i32 = 0x00,
    /** Upstream: base_flags, in the Advanced block */
    advanced_base_flags : imgui.ImGuiTreeNodeFlags = imgui.ImGuiTreeNodeFlags_OpenOnArrow
        | imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
        | imgui.ImGuiTreeNodeFlags_SpanAvailWidth,
    align_label_with_current_x_position : bool = false,
    use_drag_and_drop : bool = false,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_tree_nodes_state :: fn(state : ptr[mut DemoWindowWidgetsTreeNodesState]) {}

/** The port's own: (void*)(intptr_t)n, an integer as a pointer ID. */
tree_nodes_ptr_id :: fn(n : i32) -> rawptr {
    return cast[rawptr](cast[usize](n))
}

demo_window_widgets_tree_nodes :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsTreeNodesState]
) {
    if imgui.tree_node(g, "Tree Nodes") {
        imgui_demo_marker(g, 4392, "Widgets/Tree Nodes")
        /*
         * See see "Examples -> Property Editor" (ShowExampleAppPropertyEditor() function) for a fancier, data-driven
         * tree.
         */
        if imgui.tree_node(g, "Basic Trees") {
            imgui_demo_marker(g, 4396, "Widgets/Tree Nodes/Basic Trees")
            for i in 0..<5 {
                /*
                 * Use SetNextItemOpen() so set the default state of a node to be open. We could
                 * also use TreeNodeEx() with the ImGuiTreeNodeFlags_DefaultOpen flag to achieve the same thing!
                 */
                if i == 0 {
                    imgui.set_next_item_open(g, true, imgui.ImGuiCond.Once)
                }

                /*
                 * Here we use PushID() to generate a unique base ID, and then the "" used as TreeNode id won't
                 * conflict. An alternative to using 'PushID() + TreeNode("", ...)' to generate a unique ID is to use
                 * 'TreeNode((void*)(intptr_t)i, ...)', aka generate a dummy pointer-sized value to be hashed. The demo
                 * below uses that technique. Both are fine.
                 */
                imgui.push_id_int(g, cast[i32](i))
                if imgui.tree_node_str(g, "", "Child %", i) {
                    imgui.text(g, "blah blah")
                    imgui.same_line(g)
                    if imgui.small_button(g, "button") {}
                    imgui.tree_pop(g)
                }
                imgui.pop_id(g)
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Hierarchy Lines") {
            imgui_demo_marker(g, 4422, "Widgets/Tree Nodes/Hierarchy Lines")
            help_marker(g, "Default option for DrawLinesXXX is stored in style.TreeLinesFlags")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_DrawLinesNone",
                &state.hierarchy_base_flags,
                imgui.ImGuiTreeNodeFlags_DrawLinesNone
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_DrawLinesFull",
                &state.hierarchy_base_flags,
                imgui.ImGuiTreeNodeFlags_DrawLinesFull
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_DrawLinesToNodes",
                &state.hierarchy_base_flags,
                imgui.ImGuiTreeNodeFlags_DrawLinesToNodes
            )

            if imgui.tree_node_ex(g, "Parent", state.hierarchy_base_flags) {
                if imgui.tree_node_ex(g, "Child 1", state.hierarchy_base_flags) {
                    _ = imgui.button(g, "Button for Child 1")
                    imgui.tree_pop(g)
                }
                if imgui.tree_node_ex(g, "Child 2", state.hierarchy_base_flags) {
                    _ = imgui.button(g, "Button for Child 2")
                    imgui.tree_pop(g)
                }
                imgui.text(g, "Remaining contents")
                imgui.text(g, "Remaining contents")
                imgui.tree_pop(g)
            }

            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Clipping Large Trees") {
            imgui_demo_marker(g, 4451, "Widgets/Tree Nodes/Clipping Large Trees")
            imgui.text_wrapped(
                g,
                "- Using ImGuiListClipper with trees is a less easy than on arrays or grids.\n"
                    + "- Refer to 'Demo->Examples->Property Editor' for an example of how to do that.\n"
                    + "- Discuss in #3823"
            )
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Selectable Nodes") {
            imgui_demo_marker(g, 4461, "Widgets/Tree Nodes/Selectable Nodes")
            help_marker(
                g,
                "Manually implemented selectable nodes.\n"
                    + "Click to select, Ctrl+Click to toggle, click on arrows or double-click to open.\n\n"
                    + "You may also use the multi-select API (see 'Demo->Widgets->Selection State & Multi-Select') for more advanced multi-selection features."
            )

            /*
             * Hold in 'selection_mask' a simple representation of what may be user-side selection state.
             * - You may retain selection state inside or outside your objects in whatever format you see fit.
             *   You may use ImGuiSelectionBasicStorage which is conceptually close to a set<> of identifiers.
             * - We record which node was clicked and then apply selection at the end of the loop.
             * - This is a manual and simplified reimplementation of multi-selection, which the full
             *   BeginMultiSelect() API implements better, but which is not trivial to wire for trees.
             */
            node_clicked_idx : i32 = -1
            for node_n in 0..<6 {
                /*
                 * Disable the default "open on single-click behavior" + set Selected flag according to our selection.
                 * To alter selection we use if 'IsItemClicked() && !IsItemToggledOpen()', so clicking on an arrow
                 * doesn't alter selection. In a BeginMultiSelect()/EndMultiSelect() we could use
                 * IsItemToggledSelection() but here we reimplement and use our own logic.
                 */
                flags := imgui.ImGuiTreeNodeFlags_OpenOnArrow
                    | imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
                    | imgui.ImGuiTreeNodeFlags_SpanAvailWidth
                if (state.selection_mask & (1 << cast[u32](node_n))) != 0 {
                    flags |= imgui.ImGuiTreeNodeFlags_Selected
                }

                is_open :: imgui.tree_node_ex_ptr(
                    g,
                    tree_nodes_ptr_id(cast[i32](node_n)),
                    flags,
                    "Selectable Node %",
                    node_n
                )
                if imgui.is_item_clicked(g) && !imgui.is_item_toggled_open(g) {
                    node_clicked_idx = cast[i32](node_n)
                }
                if is_open {
                    imgui.bullet_text(g, "<Node contents here>")
                    imgui.tree_pop(g)
                }
            }
            if node_clicked_idx != -1 {
                /*
                 * Update selection state (process outside of tree loop to avoid visual inconsistencies during the
                 * clicking frame)
                 */
                if imgui.get_io(g).key_ctrl {
                    // Ctrl+Click to toggle
                    state.selection_mask ~= (1 << cast[u32](node_clicked_idx))
                }
                else {
                    /*
                     * if (!(selection_mask & (1 << cast[u32](node_clicked_idx)))) // Depending on selection behavior
                     * you want, may want to preserve selection when clicking on item that is part of the selection
                     * Click to single-select
                     */
                    state.selection_mask = (1 << cast[u32](node_clicked_idx))
                }
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Advanced") {
            imgui_demo_marker(g, 4506, "Widgets/Tree Nodes/Advanced")
            base_flags :: &state.advanced_base_flags
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_OpenOnArrow",
                base_flags,
                imgui.ImGuiTreeNodeFlags_OpenOnArrow
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_OpenOnDoubleClick",
                base_flags,
                imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_SpanAvailWidth",
                base_flags,
                imgui.ImGuiTreeNodeFlags_SpanAvailWidth
            )
            imgui.same_line(g)
            help_marker(
                g,
                "Extend hit area to all available width instead of allowing more items to be laid out after the node."
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_SpanFullWidth",
                base_flags,
                imgui.ImGuiTreeNodeFlags_SpanFullWidth
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_SpanLabelWidth",
                base_flags,
                imgui.ImGuiTreeNodeFlags_SpanLabelWidth
            )
            imgui.same_line(g)
            help_marker(g, "Reduce hit area to the text label and a bit of margin.")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_SpanAllColumns",
                base_flags,
                imgui.ImGuiTreeNodeFlags_SpanAllColumns
            )
            imgui.same_line(g)
            help_marker(g, "For use in Tables only.")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_AllowOverlap",
                base_flags,
                imgui.ImGuiTreeNodeFlags_AllowOverlap
            )
            _ = imgui.checkbox_flags(g, "ImGuiTreeNodeFlags_Framed", base_flags, imgui.ImGuiTreeNodeFlags_Framed)
            imgui.same_line(g)
            help_marker(g, "Draw frame with background (e.g. for CollapsingHeader)")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_FramePadding",
                base_flags,
                imgui.ImGuiTreeNodeFlags_FramePadding
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_NavLeftJumpsToParent",
                base_flags,
                imgui.ImGuiTreeNodeFlags_NavLeftJumpsToParent
            )
            _ = imgui.checkbox_flags(g, "ImGuiTreeNodeFlags_Bullet", base_flags, imgui.ImGuiTreeNodeFlags_Bullet)

            help_marker(g, "Default option for DrawLinesXXX is stored in style.TreeLinesFlags")
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_DrawLinesNone",
                base_flags,
                imgui.ImGuiTreeNodeFlags_DrawLinesNone
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_DrawLinesFull",
                base_flags,
                imgui.ImGuiTreeNodeFlags_DrawLinesFull
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiTreeNodeFlags_DrawLinesToNodes",
                base_flags,
                imgui.ImGuiTreeNodeFlags_DrawLinesToNodes
            )

            _ = imgui.checkbox(g, "Align label with current X position", &state.align_label_with_current_x_position)
            _ = imgui.checkbox(g, "Make Tree Nodes as drag & drop sources", &state.use_drag_and_drop)
            if state.align_label_with_current_x_position {
                imgui.unindent(g, imgui.get_tree_node_to_label_spacing(g))
            }

            for node_n in 0..<6 {
                node_flags := base_flags^
                if node_n < 3 {
                    // Items 0..2 are Tree Node
                    is_open :: imgui.tree_node_ex_ptr(
                        g,
                        tree_nodes_ptr_id(cast[i32](node_n)),
                        node_flags,
                        "Selectable Node %",
                        node_n
                    )
                    // Until Drag and Drop is ported
                    if imgui.IMGUI_DRAG_AND_DROP_PORTED
                        && state.use_drag_and_drop
                        && imgui.begin_drag_drop_source(g, 0) {
                        _ = imgui.set_drag_drop_payload(g, "MY_TREENODE_PAYLOAD_TYPE", null, 0, imgui.ImGuiCond.None)
                        imgui.text(g, "This is a drag and drop source")
                        imgui.end_drag_drop_source(g)
                    }
                    if (base_flags^ & imgui.ImGuiTreeNodeFlags_SpanLabelWidth) != 0 {
                        imgui.same_line(g)
                        // Additional inline button to help demonstrate SpanLabelWidth.
                        _ = imgui.small_button(g, "more")
                    }
                    if is_open {
                        imgui.bullet_text(g, "Blah blah\nBlah Blah")
                        imgui.same_line(g)
                        _ = imgui.small_button(g, "Button")
                        imgui.tree_pop(g)
                    }
                }
                else {
                    /*
                     * Items 3..5 are Tree Leaves
                     * The only reason we use TreeNode at all is to allow selection of the leaf. Otherwise we can
                     * use BulletText() or advance the cursor by GetTreeNodeToLabelSpacing() and call Text().
                     */
                    // ImGuiTreeNodeFlags_Bullet
                    node_flags |= imgui.ImGuiTreeNodeFlags_Leaf | imgui.ImGuiTreeNodeFlags_NoTreePushOnOpen
                    _ = imgui.tree_node_ex_ptr(
                        g,
                        tree_nodes_ptr_id(cast[i32](node_n)),
                        node_flags,
                        "Selectable Leaf %",
                        node_n
                    )
                    // Until Drag and Drop is ported
                    if imgui.IMGUI_DRAG_AND_DROP_PORTED
                        && state.use_drag_and_drop
                        && imgui.begin_drag_drop_source(g, 0) {
                        _ = imgui.set_drag_drop_payload(g, "MY_TREENODE_PAYLOAD_TYPE", null, 0, imgui.ImGuiCond.None)
                        imgui.text(g, "This is a drag and drop source")
                        imgui.end_drag_drop_source(g)
                    }
                    if (base_flags^ & imgui.ImGuiTreeNodeFlags_SpanLabelWidth) != 0 {
                        imgui.same_line(g)
                        // Additional inline button to help demonstrate SpanLabelWidth.
                        _ = imgui.small_button(g, "more")
                    }
                }
            }
            if state.align_label_with_current_x_position {
                imgui.indent(g, imgui.get_tree_node_to_label_spacing(g))
            }
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }
}
