package imgui_demo

import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section Example App: Property Editor / ShowExampleAppPropertyEditor().
 */

/** Whether all of this section is ported. */
DEMO_EXAMPLE_APP_PROPERTY_EDITOR_PORTED :: true

/*
 * [SECTION] Example App: Property Editor / ShowExampleAppPropertyEditor()
 * Some of the interactions are a bit lack-luster:
 * - We would want pressing validating or leaving the filter to somehow restore focus.
 * - We may want more advanced filtering (child nodes) and clipper support: both will need extra work.
 * - We would want to customize some keyboard interactions to easily keyboard navigate between the tree and the
 *   properties.
 */

ExampleAppPropertyEditor :: struct {
    /** Its items are on the heap, freed with the editor. */
    filter : imgui.ImGuiTextFilter,
    /** A node of the demo data's tree, which outlives the editor's use of it. */
    selected_node : ptr[mut ExampleTreeNode]?,
    use_clipper : bool,
}

/** Frees what the editor holds on the heap. */
free_example_app_property_editor :: fn(property_editor : ptr[mut ExampleAppPropertyEditor]) {
    array_free(&property_editor.filter.items)
    property_editor^ = .{}
}

example_app_property_editor_draw :: fn(
    g : ptr[mut imgui.ImGuiContext],
    property_editor : ptr[mut ExampleAppPropertyEditor],
    root_node : ptr[mut ExampleTreeNode]
) {
    imgui_demo_marker(g, 9959, "Examples/Property editor")

    /*
     * Left side: draw tree
     * - Currently using a table to benefit from RowBg feature
     * - Our tree node are all of equal height, facilitating the use of a clipper.
     */
    if imgui.begin_child(
        g,
        "##tree",
        f32.[300, 0],
        imgui.ImGuiChildFlags_ResizeX | imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_NavFlattened
    ) {
        imgui.push_item_flag(g, imgui.ImGuiItemFlags_NoNavDefaultFocus, true)
        _ = imgui.checkbox(g, "Use Clipper", &property_editor.use_clipper)
        imgui.same_line(g)
        imgui.text(g, "(% root nodes)", root_node.childs.count)
        imgui.set_next_item_width(g, -imgui.FLT_MIN)
        imgui.set_next_item_shortcut(
            g,
            imgui.ImGuiMod_Ctrl | cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.F),
            imgui.ImGuiInputFlags_Tooltip
        )
        if imgui.input_text_with_hint(
            g,
            "##Filter",
            "incl -excl",
            property_editor.filter.input_buf[..],
            imgui.ImGuiInputTextFlags_EscapeClearsAll
        ) {
            imgui.text_filter_build(&property_editor.filter)
        }
        imgui.pop_item_flag(g)

        // Until Tables are ported
        if imgui.TABLES_MAIN_PORTED
            && imgui.TABLES_ROWS_PORTED
            && imgui.TABLES_COLUMN_CHANGES_PORTED
            && imgui.begin_table(g, "##list", 1, imgui.ImGuiTableFlags_RowBg) {
            if property_editor.use_clipper {
                example_app_property_editor_draw_clipped_tree(g, property_editor, root_node)
            }
            else {
                example_app_property_editor_draw_tree(g, property_editor, root_node)
            }
            imgui.end_table(g)
        }
    }
    imgui.end_child(g)

    // Right side: draw properties
    imgui.same_line(g)

    // Lock X position
    imgui.begin_group(g)
    match property_editor.selected_node {
        case Some(node) => {
            imgui.text(g, "%", imgui.text_before_zero(node.name[..]))
            imgui.text_disabled(g, "UID: 0x%{08X}", cast[u32](node.uid))
            imgui.separator(g)
            // Until Tables are ported
            if imgui.TABLES_MAIN_PORTED
                && imgui.TABLES_ROWS_PORTED
                && imgui.TABLES_COLUMN_CHANGES_PORTED
                && imgui.begin_table(
                    g,
                    "##properties",
                    2,
                    imgui.ImGuiTableFlags_Resizable | imgui.ImGuiTableFlags_ScrollY
                ) {
                // Push object ID after we entered the table, so table is shared for all objects
                imgui.push_id_int(g, node.uid)
                imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed)
                // Default twice larger
                imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch, 2.0)
                if node.has_data {
                    /*
                     * In a typical application, the structure description would be derived from a data-driven system.
                     * - We try to mimic this with our ExampleMemberInfo structure and the ExampleTreeNodeMemberInfos[]
                     *   array.
                     * - Limits and some details are hard-coded to simplify the demo.
                     */
                    for field_desc in ExampleTreeNodeMemberInfos {
                        imgui.table_next_row(g)
                        imgui.push_id(g, field_desc.name)
                        _ = imgui.table_next_column(g)
                        imgui.align_text_to_frame_padding(g)
                        imgui.text_unformatted(g, field_desc.name)
                        _ = imgui.table_next_column(g)
                        field_ptr :: cast[mut rawptr](cast[uintptr](node) + cast[uintptr](field_desc.offset))
                        match field_desc.data_type {
                            case .Bool => {
                                assert(field_desc.data_count == 1, "a bool member is one value")
                                _ = imgui.checkbox(g, "##Editor", cast[ptr[mut bool]](field_ptr))
                            }
                            case .S32 => {
                                v_min := min_value(i32)
                                v_max := max_value(i32)
                                imgui.set_next_item_width(g, -imgui.FLT_MIN)
                                _ = imgui.drag_scalar_n(
                                    g,
                                    "##Editor",
                                    field_desc.data_type,
                                    field_ptr,
                                    field_desc.data_count,
                                    1.0,
                                    cast[rawptr](&v_min),
                                    cast[rawptr](&v_max)
                                )
                            }
                            case .Float => {
                                v_min : f32 = 0.0
                                v_max : f32 = 1.0
                                imgui.set_next_item_width(g, -imgui.FLT_MIN)
                                _ = imgui.slider_scalar_n(
                                    g,
                                    "##Editor",
                                    field_desc.data_type,
                                    field_ptr,
                                    field_desc.data_count,
                                    cast[rawptr](&v_min),
                                    cast[rawptr](&v_max)
                                )
                            }
                            case .String => {
                                _ = imgui.input_text(g, "##Editor", cast[ptr[mut u8[28]]](field_ptr)^[..])
                            }
                            case _ => {}
                        }
                        imgui.pop_id(g)
                    }
                }
                imgui.pop_id(g)
                imgui.end_table(g)
            }
        }
        case None => {}
    }
    imgui.end_group(g)
}

/*
 * Custom search filter
 * - Here we apply on root node only.
 * - This does a case insensitive stristr which is pretty heavy. In a real large-scale app you would likely store a
 *   filtered list which in turns would be trivial to linearize.
 */
example_app_property_editor_is_node_passing_filter :: fn(
    property_editor : ptr[ExampleAppPropertyEditor],
    node : ptr[ExampleTreeNode]
) -> bool {
    match node.parent {
        case Some(parent) => if parent.parent != null {
            return true
        }
        // Upstream reads node->Parent unchecked: only the root has none, and it's never asked
        case None => {}
    }
    return imgui.text_filter_pass_filter(&property_editor.filter, imgui.text_before_zero(node.name[..]))
}

/*
 * Basic version, recursive. This is how you would generally draw a tree.
 * - Simple but going to be noticeably costly if you have a large number of nodes as DrawTreeNode() is called for all
 *   of them.
 * - On my desktop PC (2020), for 10K nodes in an optimized build this takes ~1.2 ms
 * - Unlike arrays or grids which are very easy to clip, trees are currently more difficult to clip.
 */
example_app_property_editor_draw_tree :: fn(
    g : ptr[mut imgui.ImGuiContext],
    property_editor : ptr[mut ExampleAppPropertyEditor],
    node : ptr[mut ExampleTreeNode]
) {
    for child in node.childs {
        if example_app_property_editor_is_node_passing_filter(property_editor, child)
            && example_app_property_editor_draw_tree_node(g, property_editor, child) {
            example_app_property_editor_draw_tree(g, property_editor, child)
            imgui.tree_pop(g)
        }
    }
}

/*
 * More advanced version. Use an alternative clipping technique: fast-forwarding through non-visible chunks.
 * - On my desktop PC (2020), for 10K nodes in an optimized build this takes ~0.1 ms
 *   (in ExampleTree_CreateDemoTree(), change 'int ROOT_ITEMS_COUNT = 10000' to try with this amount of root nodes).
 * - 1. Use clipper with indeterminate count (items_count = INT_MAX): we need to call SeekCursorForItem() at the end
 *   once we know the count.
 * - 2. Use SetNextItemStorageID() to specify ID used for open/close storage, making it easy to call TreeNodeGetOpen()
 *   on any arbitrary node.
 * - 3. Linearize tree during traversal: our tree data structure makes it easy to access siblings and parents.
 * - Unlike clipping for a regular array or grid which may be done using random access limited to visible areas,
 *   this technique requires traversing most accessible nodes. This could be made more optimal with extra work,
 *   but this is a decent simplicity<>speed trade-off.
 * See https://github.com/ocornut/imgui/issues/3823 for discussions about this.
 */
example_app_property_editor_draw_clipped_tree :: fn(
    g : ptr[mut imgui.ImGuiContext],
    property_editor : ptr[mut ExampleAppPropertyEditor],
    root_node : ptr[mut ExampleTreeNode]
) {
    // First node
    if root_node.childs.count == 0 {
        // Upstream reads Childs[0] unchecked: the demo's tree always has root nodes
        return void
    }
    node : ptr[mut ExampleTreeNode]? = root_node.childs[0]
    clipper := imgui.ImGuiListClipper.{}
    imgui.list_clipper_begin(g, &clipper, max_value(i32))
    loop {
        loop {
            match node {
                case Some(
                    n
                ) => node = example_app_property_editor_draw_clipped_tree_node_and_advance_to_next(
                    g,
                    property_editor,
                    &clipper,
                    n
                )
                case None => {}
            }
        }
        while clipper.user_index < clipper.display_end && node != null
    }
    while imgui.list_clipper_step(g, &clipper)

    /*
     * Keep going to count nodes and submit final count so we have a reliable scrollbar.
     * - One could consider caching this value and only refreshing it occasionally e.g. window is focused and an action
     *   occurs.
     * - Incorrect but cheap approximation would be to use 'clipper_current_idx = IM_MAX(clipper_current_idx,
     *   root_node->Childs.Size)' instead.
     * - If either of those is implemented, the general cost will approach zero when scrolling is at the top of the
     *   tree.
     */
    loop {
        match node {
            case Some(
                n
            ) => node = example_app_property_editor_draw_clipped_tree_node_and_advance_to_next(
                g,
                property_editor,
                &clipper,
                n
            )
            case None => {}
        }
    }
    while node != null
    /*
     * <-- Cheap approximation instead of while() loop above.
     * clipper.UserIndex = IM_MAX(clipper.UserIndex, root_node->Childs.Size);
     */
    imgui.list_clipper_seek_cursor_for_item(g, &clipper, clipper.user_index)
    imgui.free_list_clipper(g, &clipper)
}

example_app_property_editor_draw_clipped_tree_node_and_advance_to_next :: fn(
    g : ptr[mut imgui.ImGuiContext],
    property_editor : ptr[mut ExampleAppPropertyEditor],
    clipper : ptr[mut imgui.ImGuiListClipper],
    node_in #escaping : ptr[mut ExampleTreeNode]
) -> ptr[mut ExampleTreeNode]? {
    if example_app_property_editor_is_node_passing_filter(property_editor, node_in) {
        // Draw node if within visible range
        is_open := false
        if clipper.user_index >= clipper.display_start && clipper.user_index < clipper.display_end {
            is_open = example_app_property_editor_draw_tree_node(g, property_editor, node_in)
        }
        else {
            is_open = node_in.childs.count > 0 && imgui.tree_node_get_open(g, cast[imgui.ImGuiID](node_in.uid))
            if is_open {
                imgui.tree_push(g, imgui.text_before_zero(node_in.name[..]))
            }
        }
        clipper.user_index += 1

        // Next node: recurse into childs
        if is_open && node_in.childs.count > 0 {
            return node_in.childs[0]
        }
    }

    // Next node: next sibling, otherwise move back to parent
    node : ptr[mut ExampleTreeNode]? = node_in
    loop {
        match node {
            case Some(n) => {
                parent :: n.parent or_else compute[ptr[mut ExampleTreeNode]] {
                        // Upstream reads node->Parent unchecked: only the root has none, and it's never visited
                        return null
                    }
                next_index :: cast[usize](n.index_in_parent + 1)
                if next_index < parent.childs.count {
                    return parent.childs[next_index]
                }
                node = parent
                if parent.parent == null {
                    break
                }
                imgui.tree_pop(g)
            }
            case None => break
        }
    }
    while node != null
    return null
}

/*
 * To support nodes with the same name we incorporate node->UID into the item ID.
 * (this would more naturally be done using PushID(node->UID) + TreeNodeEx(node->Name, tree_flags),
 *   but it would require in DrawClippedTreeNodeAndAdvanceToNext() to add PushID() before TreePush(), and PopID() after
 *   TreePop(),
 *   so instead we use TreeNodeEx(node->UID, tree_flags, "%s", node->Name) here)
 */
example_app_property_editor_draw_tree_node :: fn(
    g : ptr[mut imgui.ImGuiContext],
    property_editor : ptr[mut ExampleAppPropertyEditor],
    node #escaping : ptr[mut ExampleTreeNode]
) -> bool {
    imgui.table_next_row(g)
    _ = imgui.table_next_column(g)
    tree_flags := imgui.ImGuiTreeNodeFlags_None
    // Standard opening mode as we are likely to want to add selection afterwards
    tree_flags |= imgui.ImGuiTreeNodeFlags_OpenOnArrow | imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
    // Left arrow support
    tree_flags |= imgui.ImGuiTreeNodeFlags_NavLeftJumpsToParent
    // Span full width for easier mouse reach
    tree_flags |= imgui.ImGuiTreeNodeFlags_SpanFullWidth
    // Always draw hierarchy outlines
    tree_flags |= imgui.ImGuiTreeNodeFlags_DrawLinesToNodes
    if property_editor.selected_node == node {
        // Draw selection highlight
        tree_flags |= imgui.ImGuiTreeNodeFlags_Selected
    }
    if node.childs.count == 0 {
        // Use _NoTreePushOnOpen + set is_open=false to avoid unnecessarily push/pop on leaves.
        tree_flags |= imgui.ImGuiTreeNodeFlags_Leaf
            | imgui.ImGuiTreeNodeFlags_Bullet
            | imgui.ImGuiTreeNodeFlags_NoTreePushOnOpen
    }
    if node.data_my_bool == false {
        imgui.push_style_color(
            g,
            imgui.ImGuiCol.Text,
            imgui.get_style(g).colors[cast[usize](imgui.ImGuiCol.TextDisabled)]
        )
    }
    // Use node->UID as storage id
    imgui.set_next_item_storage_id(g, cast[imgui.ImGuiID](node.uid))
    is_open := imgui.tree_node_ex_ptr(
        g,
        cast[rawptr](cast[uintptr](node.uid)),
        tree_flags,
        "%",
        imgui.text_before_zero(node.name[..])
    )
    if node.childs.count == 0 {
        is_open = false
    }
    if node.data_my_bool == false {
        imgui.pop_style_color(g)
    }
    if imgui.is_item_focused(g) {
        property_editor.selected_node = node
    }
    return is_open
}

// Demonstrate creating a simple property editor.
show_example_app_property_editor :: fn(
    g : ptr[mut imgui.ImGuiContext],
    property_editor : ptr[mut ExampleAppPropertyEditor],
    p_open : ptr[mut bool],
    demo_data : ptr[mut ImGuiDemoWindowData]
) {
    imgui.set_next_window_size(g, f32.[430, 450], imgui.ImGuiCond.FirstUseEver)
    if !imgui.begin(g, "Example: Property editor", p_open) {
        imgui.end(g)
        return void
    }

    imgui_demo_marker(g, 10182, "Examples/Property Editor")
    demo_tree :: demo_data.demo_tree or_else example_tree_create_demo_tree()
    demo_data.demo_tree = demo_tree
    example_app_property_editor_draw(g, property_editor, demo_tree)

    imgui.end(g)
}
