package imgui_demo

import runtime from "base:runtime"
import imgui from "vendor:imgui"

/*
 * Ported from Dear ImGui's imgui_demo.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_demo.cpp's section DemoWindowWidgetsSelectionAndMultiSelect().
 */

/** Whether all of this section is ported. */
DEMO_WINDOW_WIDGETS_SELECTION_AND_MULTI_SELECT_PORTED :: true

/*
 * The port's own: whether what the multi-select demos call in the library is ported, BeginMultiSelect,
 * ImGuiSelectionBasicStorage's methods and the box-select BeginMultiSelect does. The demos gate on it until then.
 */
SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED :: imgui.WIDGETS_MULTI_SELECT_PORTED
    && imgui.WIDGETS_MULTI_SELECT_HELPERS_PORTED
    && imgui.WIDGETS_BOX_SELECT_PORTED

/** The port's own: whether the tables the demos lay out in are ported (BeginTable, its rows, columns and headers). */
SELECTION_AND_MULTI_SELECT_TABLES_PORTED :: imgui.TABLES_MAIN_PORTED
    && imgui.TABLES_ROWS_PORTED
    && imgui.TABLES_COLUMN_CHANGES_PORTED
    && imgui.TABLES_HEADERS_PORTED

// [SECTION] DemoWindowWidgetsSelectionAndMultiSelect()

ExampleNames :: string.[
    "Artichoke",
    "Arugula",
    "Asparagus",
    "Avocado",
    "Bamboo Shoots",
    "Bean Sprouts",
    "Beans",
    "Beet",
    "Belgian Endive",
    "Bell Pepper",
    "Bitter Gourd",
    "Bok Choy",
    "Broccoli",
    "Brussels Sprouts",
    "Burdock Root",
    "Cabbage",
    "Calabash",
    "Capers",
    "Carrot",
    "Cassava",
    "Cauliflower",
    "Celery",
    "Celery Root",
    "Celcuce",
    "Chayote",
    "Chinese Broccoli",
    "Corn",
    "Cucumber"
]

/** The port's own: ExampleNames[n % IM_COUNTOF(ExampleNames)], any n. */
example_name_of :: fn(n : u64) -> string {
    // Bounds: n % count is always one of them
    i :: min(cast[usize](n % cast[u64](ExampleNames.count)), ExampleNames.count - 1)
    return ExampleNames[i]
}

/*
 * Extra functions to add deletion support to ImGuiSelectionBasicStorage
 *
 * Upstream derives it from ImGuiSelectionBasicStorage; Hemera has no inheritance, so the storage is its first field,
 * `base`, and what upstream calls on the selection itself is called on it.
 */
ExampleSelectionWithDeletion :: struct {
    base : imgui.ImGuiSelectionBasicStorage,
}

/*
 * Find which item should be Focused after deletion.
 * Call _before_ item submission. Return an index in the before-deletion item list, your item loop should call
 * SetKeyboardFocusHere() on it. The subsequent ApplyDeletionPostLoop() code will use it to apply Selection.
 * - We cannot provide this logic in core Dear ImGui because we don't have access to selection data.
 * - We don't actually manipulate the ImVector<> here, only in ApplyDeletionPostLoop(), but using similar API for
 *   consistency and flexibility.
 * - Important: Deletion only works if the underlying ImGuiID for your items are stable: aka not depend on their index,
 *   but on e.g. item id/ptr.
 * FIXME-MULTISELECT: Doesn't take account of the possibility focus target will be moved during deletion. Need refocus
 * or scroll offset.
 */
example_selection_with_deletion_apply_deletion_pre_loop :: fn(
    selection : ptr[mut ExampleSelectionWithDeletion],
    ms_io : ptr[mut imgui.ImGuiMultiSelectIO],
    items_count : i32
) -> i32 {
    if selection.base.size == 0 {
        return -1
    }

    /*
     * If focused item is not selected...
     * Index of currently focused item
     */
    focused_idx :: cast[i32](ms_io.nav_id_item)
    // This is merely a shortcut, == Contains(adapter->IndexToStorage(items, focused_idx))
    if ms_io.nav_id_selected == false {
        /*
         * Request to recover RangeSrc from NavId next frame. Would be ok to reset even when NavIdSelected==true, but it
         * would take an extra frame to recover RangeSrc when deleting a selected item.
         */
        ms_io.range_src_reset = true
        // Request to focus same item after deletion.
        return focused_idx
    }

    // If focused item is selected: land on first unselected item after focused item.
    idx := focused_idx + 1
    loop {
        if !imgui.selection_basic_storage_contains(
            &selection.base,
            imgui.selection_basic_storage_get_storage_id_from_index(&selection.base, idx)
        ) {
            return idx
        }
        idx += 1
    }
    while idx < items_count

    // If focused item is selected: otherwise return last unselected item before focused item.
    idx = min(focused_idx, items_count) - 1
    loop {
        if !imgui.selection_basic_storage_contains(
            &selection.base,
            imgui.selection_basic_storage_get_storage_id_from_index(&selection.base, idx)
        ) {
            return idx
        }
        idx -= 1
    }
    while idx >= 0

    return -1
}

/*
 * Rewrite item list (delete items) + update selection.
 * - Call after EndMultiSelect()
 * - We cannot provide this logic in core Dear ImGui because we don't have access to your items, nor to selection data.
 */
example_selection_with_deletion_apply_deletion_post_loop :: fn[ITEM_TYPE](
    g : ptr[mut imgui.ImGuiContext],
    selection : ptr[mut ExampleSelectionWithDeletion],
    ms_io : ptr[mut imgui.ImGuiMultiSelectIO],
    items : ptr[mut ITEM_TYPE[..]],
    item_curr_idx_to_select : i32
) {
    /*
     * Rewrite item list (delete items) + convert old selection index (before deletion) to new selection index (after
     * selection). If NavId was not part of selection, we will stay on same item.
     */
    new_items : ITEM_TYPE[..]
    array_reserve(&new_items, items.count - min(cast[usize](max(selection.base.size, 0)), items.count))
    item_next_idx_to_select : i32 = -1
    for idx in 0..<items.count {
        if !imgui.selection_basic_storage_contains(
            &selection.base,
            imgui.selection_basic_storage_get_storage_id_from_index(&selection.base, cast[i32](idx))
        ) {
            // Bounds: nothing changes the items in the loop, which the checks can't see past the calls
            if idx < items.count {
                array_add(&new_items, items^[idx])
            }
        }
        if item_curr_idx_to_select == cast[i32](idx) {
            item_next_idx_to_select = cast[i32](new_items.count) - 1
        }
    }
    // items.swap(new_items), the old items freed as new_items' destructor would
    old_items := items^
    items^ = new_items
    array_free(&old_items)

    // Update selection
    imgui.selection_basic_storage_clear(g, &selection.base)
    if item_next_idx_to_select != -1 && ms_io.nav_id_selected {
        imgui.selection_basic_storage_set_item_selected(
            &selection.base,
            imgui.selection_basic_storage_get_storage_id_from_index(&selection.base, item_next_idx_to_select),
            true
        )
    }
}

/** The port's own: an item list of the dual list box, as upstream's ImVector<ImGuiID>. */
ExampleDualListBoxItems :: alias imgui.ImGuiID[..]

/** Example: Implement dual list box storage and interface */
ExampleDualListBox :: struct {
    /** ID is index into ExampleName[] */
    items : ExampleDualListBoxItems[2],
    /** Store ExampleItemId into selection */
    selections : imgui.ImGuiSelectionBasicStorage[2],
    opt_keep_sorted : bool = true,
}

/** The port's own: ~ExampleDualListBox, freeing its items and selections. */
free_example_dual_list_box :: fn(dlb : ptr[mut ExampleDualListBox]) {
    for side in 0..<dlb.items.count {
        array_free(&dlb.items[side])
        array_free(&dlb.selections[side].storage.data)
    }
}

example_dual_list_box_move_all :: fn(
    g : ptr[mut imgui.ImGuiContext],
    dlb : ptr[mut ExampleDualListBox],
    src : usize,
    dst : usize
) {
    assert((src == 0 && dst == 1) || (src == 1 && dst == 0), "the sides are 0 and 1")
    // Bounds: the assert above, which the checks can't see
    if src >= 2 || dst >= 2 {
        return void
    }
    for item_id in dlb.items[src] {
        array_add(&dlb.items[dst], item_id)
    }
    array_resize(&dlb.items[src], 0)
    example_dual_list_box_sort_items(dlb, dst)
    imgui.selection_basic_storage_swap(&dlb.selections[src], &dlb.selections[dst])
    imgui.selection_basic_storage_clear(g, &dlb.selections[src])
}

example_dual_list_box_move_selected :: fn(
    g : ptr[mut imgui.ImGuiContext],
    dlb : ptr[mut ExampleDualListBox],
    src : usize,
    dst : usize
) {
    // Bounds: the sides are 0 and 1, which the checks can't see
    if src >= 2 || dst >= 2 {
        return void
    }
    src_n : usize = 0
    loop {
        src_items :: dlb.items[src]
        // Bounds: the loop's condition, which the checks don't carry into the body
        if src_n >= src_items.count {
            break
        }
        item_id :: src_items[src_n]
        if !imgui.selection_basic_storage_contains(&dlb.selections[src], item_id) {
            src_n += 1
            continue
        }
        // FIXME-OPT: Could be implemented more optimally (rebuild src items and swap)
        array_remove(&dlb.items[src], src_n)
        array_add(&dlb.items[dst], item_id)
    }
    while src_n < dlb.items[src].count
    if dlb.opt_keep_sorted {
        example_dual_list_box_sort_items(dlb, dst)
    }
    imgui.selection_basic_storage_swap(&dlb.selections[src], &dlb.selections[dst])
    imgui.selection_basic_storage_clear(g, &dlb.selections[src])
}

/*
 * Upstream's lambda for the dual list box's AdapterIndexToStorageId: UserData points at the side's items, and an
 * item's ID is the item.
 */
example_dual_list_box_index_to_storage_id :: fn(
    self : ptr[mut imgui.ImGuiSelectionBasicStorage],
    idx : i32
) -> imgui.ImGuiID {
    return cast[ptr[imgui.ImGuiID]](self.user_data + cast[usize](idx) * size_of(imgui.ImGuiID))^
}

example_dual_list_box_apply_selection_requests :: fn(
    g : ptr[mut imgui.ImGuiContext],
    dlb : ptr[mut ExampleDualListBox],
    ms_io : ptr[mut imgui.ImGuiMultiSelectIO],
    side : usize
) {
    // Bounds: the sides are 0 and 1, which the checks can't see
    if side >= 2 {
        return void
    }
    // In this example we store item id in selection (instead of item index)
    items :: dlb.items[side]
    dlb.selections[side].user_data = if items.count > 0 { cast[rawptr](&items[0]) } else { null }
    dlb.selections[side].adapter_index_to_storage_id = example_dual_list_box_index_to_storage_id
    imgui.selection_basic_storage_apply_requests(g, &dlb.selections[side], ms_io)
}

example_dual_list_box_compare_items_by_value :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    a :: cast[ptr[i32]](lhs)
    b :: cast[ptr[i32]](rhs)
    return a^ - b^
}

example_dual_list_box_sort_items :: fn(dlb : ptr[mut ExampleDualListBox], n : usize) {
    // Bounds: the sides are 0 and 1, which the checks can't see
    if n >= 2 || dlb.items[n].count == 0 {
        return void
    }
    imgui.im_qsort(
        cast[mut rawptr](&dlb.items[n][0]),
        dlb.items[n].count,
        size_of(imgui.ImGuiID),
        example_dual_list_box_compare_items_by_value
    )
}

example_dual_list_box_show :: fn(g : ptr[mut imgui.ImGuiContext], dlb : ptr[mut ExampleDualListBox]) {
    // if (ImGui::Checkbox("Sorted", &OptKeepSorted) && OptKeepSorted) { SortItems(0); SortItems(1); }
    if imgui.begin_table(g, "split", 3, imgui.ImGuiTableFlags_None, f32.[0, 0], 0.0) {
        // Left side
        imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch, 0.0, 0)
        // Buttons
        imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthFixed, 0.0, 0)
        // Right side
        imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch, 0.0, 0)
        imgui.table_next_row(g, 0, 0.0)

        request_move_selected : i32 = -1
        request_move_all : i32 = -1
        child_height_0 : f32 = 0.0
        for side in 0..<dlb.items.count {
            /*
             * FIXME-MULTISELECT: Dual List Box: Add context menus
             * FIXME-NAV: Using ImGuiWindowFlags_NavFlattened exhibit many issues.
             */
            items :: &dlb.items[side]
            selection :: &dlb.selections[side]

            _ = imgui.table_set_column_index(g, if side == 0 { 0 } else { 2 })
            imgui.text(g, "% (%)", if side == 0 { "Available" } else { "Basket" }, items.count)

            // Submit scrolling range to avoid glitches on moving/deletion
            items_height :: imgui.get_text_line_height_with_spacing(g)
            imgui.set_next_window_content_size(g, f32.[0.0, cast[f32](items.count) * items_height])

            child_visible := false
            if side == 0 {
                // Left child is resizable
                imgui.set_next_window_size_constraints(
                    g,
                    f32.[0.0, imgui.get_frame_height_with_spacing(g) * 4],
                    f32.[imgui.FLT_MAX, imgui.FLT_MAX]
                )
                child_visible = imgui.begin_child(
                    g,
                    "0",
                    f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
                    imgui.ImGuiChildFlags_FrameStyle | imgui.ImGuiChildFlags_ResizeY
                )
                child_height_0 = imgui.get_window_size(g).y
            }
            else {
                // Right child use same height as left one
                child_visible = imgui.begin_child(
                    g,
                    "1",
                    f32.[-imgui.FLT_MIN, child_height_0],
                    imgui.ImGuiChildFlags_FrameStyle
                )
            }
            if child_visible {
                flags :: imgui.ImGuiMultiSelectFlags_BoxSelect1d
                match imgui.begin_multi_select(g, flags, selection.size, cast[i32](items.count)) {
                    case Some(ms_io) => example_dual_list_box_apply_selection_requests(g, dlb, ms_io, side)
                    case None => {}
                }

                for item_n in 0..<items.count {
                    // Bounds: nothing changes the items in the loop, which the checks can't see past the calls
                    if item_n >= items.count {
                        break
                    }
                    item_id :: items^[item_n]
                    item_is_selected :: imgui.selection_basic_storage_contains(selection, item_id)
                    imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](item_n))
                    _ = imgui.selectable(
                        g,
                        example_name_of(cast[u64](item_id)),
                        item_is_selected,
                        imgui.ImGuiSelectableFlags_AllowDoubleClick
                    )
                    if imgui.is_item_focused(g) {
                        // FIXME-MULTISELECT: Dual List Box: Transfer focus
                        if imgui.is_key_pressed(g, imgui.ImGuiKey.Enter)
                            || imgui.is_key_pressed(g, imgui.ImGuiKey.KeypadEnter) {
                            request_move_selected = cast[i32](side)
                        }
                        // FIXME-MULTISELECT: Double-click on multi-selection?
                        if imgui.is_mouse_double_clicked(g, .Left) {
                            request_move_selected = cast[i32](side)
                        }
                    }
                }

                match imgui.end_multi_select(g) {
                    case Some(ms_io) => example_dual_list_box_apply_selection_requests(g, dlb, ms_io, side)
                    case None => {}
                }
            }
            imgui.end_child(g)
        }

        // Buttons columns
        _ = imgui.table_set_column_index(g, 1)
        imgui.new_line(g)
        /*
         * ImVec2 button_sz = { ImGui::CalcTextSize(">>").x + ImGui::GetStyle().FramePadding.x * 2.0f,
         * ImGui::GetFrameHeight() + padding.y * 2.0f };
         */
        button_sz :: f32.[imgui.get_frame_height(g), imgui.get_frame_height(g)]

        // (Using BeginDisabled()/EndDisabled() works but feels distracting given how it is currently visualized)
        if imgui.button(g, ">>", button_sz) {
            request_move_all = 0
        }
        if imgui.button(g, ">", button_sz) {
            request_move_selected = 0
        }
        if imgui.button(g, "<", button_sz) {
            request_move_selected = 1
        }
        if imgui.button(g, "<<", button_sz) {
            request_move_all = 1
        }

        // Process requests
        if request_move_all != -1 {
            example_dual_list_box_move_all(g, dlb, cast[usize](request_move_all), cast[usize](request_move_all ~ 1))
        }
        if request_move_selected != -1 {
            example_dual_list_box_move_selected(
                g,
                dlb,
                cast[usize](request_move_selected),
                cast[usize](request_move_selected ~ 1)
            )
        }

        /*
         * FIXME-MULTISELECT: Support action from outside
         *
         * if (OptKeepSorted == false)
         * {
         *     ImGui::NewLine();
         *     if (ImGui::ArrowButton("MoveUp", ImGuiDir_Up)) {}
         *     if (ImGui::ArrowButton("MoveDown", ImGuiDir_Down)) {}
         * }
         */

        imgui.end_table(g)
    }
}

/** Upstream's local enum WidgetType in the "Multi-Select (advanced)" demo, named for the section here. */
SelectionAndMultiSelectWidgetType :: enum {
    Selectable,
    TreeNode,
}

/** DemoWindowWidgetsSelectionAndMultiSelect's statics. */
DemoWindowWidgetsSelectionAndMultiSelectState :: struct {
    // Single-Select
    /** Upstream: selected, in the "Single-Select" block */
    single_selected : i32 = -1,

    // Multi-Select (manual/simplified, without BeginMultiSelect)
    /** Upstream: selection, in the "Multi-Select (manual/simplified, ...)" block */
    manual_selection : bool[5],

    // Multi-Select
    /** Upstream: selection, in the "Multi-Select" block */
    multi_selection : imgui.ImGuiSelectionBasicStorage,

    // Multi-Select (with clipper)
    /** Upstream: selection, in the "Multi-Select (with clipper)" block */
    clipper_selection : imgui.ImGuiSelectionBasicStorage,

    // Multi-Select (with deletion)
    /*
     * Upstream: items, in the "Multi-Select (with deletion)" block. On the heap, made the first time the demo is shown,
     * since its selection's UserData points at it and the state may be anywhere (README, Writing the Code).
     */
    deletion_items : ptr[mut imgui.ImGuiID[..]]?,
    /** Upstream: selection, in the "Multi-Select (with deletion)" block */
    deletion_selection : ExampleSelectionWithDeletion,
    /** Upstream: items_next_id, in the "Multi-Select (with deletion)" block */
    deletion_items_next_id : imgui.ImGuiID,

    // Multi-Select (dual list box)
    dlb : ExampleDualListBox,

    // Multi-Select (in a table)
    /** Upstream: selection, in the "Multi-Select (in a table)" block */
    table_selection : imgui.ImGuiSelectionBasicStorage,

    // Multi-Select (checkboxes)
    /*
     * Upstream: items, in the "Multi-Select (checkboxes)" block, all false. On the heap, made the first time the demo
     * is shown, since the ImGuiSelectionExternalStorage handed to ApplyRequests points at it and the state may be
     * anywhere.
     */
    checkbox_items : ptr[mut bool[20]]?,
    /** Upstream: flags, in the "Multi-Select (checkboxes)" block */
    checkbox_flags : imgui.ImGuiMultiSelectFlags = imgui.ImGuiMultiSelectFlags_NoAutoSelect
        | imgui.ImGuiMultiSelectFlags_NoAutoClear
        | imgui.ImGuiMultiSelectFlags_ClearOnEscape,

    // Multi-Select (multiple scopes)
    selections_data : imgui.ImGuiSelectionBasicStorage[3],
    /** Upstream: flags, in the "Multi-Select (multiple scopes)" block. | ImGuiMultiSelectFlags_ClearOnClickVoid; */
    scopes_flags : imgui.ImGuiMultiSelectFlags = imgui.ImGuiMultiSelectFlags_ScopeRect
        | imgui.ImGuiMultiSelectFlags_ClearOnEscape,

    // Multi-Select (trees)
    /** Upstream: selection, in the "Multi-Select (trees)" block */
    tree_selection : imgui.ImGuiSelectionBasicStorage,

    // Multi-Select (advanced)
    use_clipper       : bool = true,
    use_deletion      : bool = true,
    use_drag_drop     : bool = true,
    show_in_table     : bool = false,
    show_color_button : bool = true,
    /** Upstream: flags, in the "Multi-Select (advanced)" block */
    advanced_flags : imgui.ImGuiMultiSelectFlags = imgui.ImGuiMultiSelectFlags_ClearOnEscape
        | imgui.ImGuiMultiSelectFlags_BoxSelect1d,
    widget_type : SelectionAndMultiSelectWidgetType = .Selectable,
    /** Upstream: items, in the "Multi-Select (advanced)" block */
    advanced_items : i32[..],
    /** Upstream: items_next_id, in the "Multi-Select (advanced)" block */
    advanced_items_next_id : i32,
    /** Upstream: selection, in the "Multi-Select (advanced)" block */
    advanced_selection : ExampleSelectionWithDeletion,
    /** Queue deletion triggered from context menu */
    request_deletion_from_menu : bool,
}

/** Frees what the state holds on the heap. */
free_demo_window_widgets_selection_and_multi_select_state :: fn(
    state : ptr[mut DemoWindowWidgetsSelectionAndMultiSelectState]
) {
    array_free(&state.multi_selection.storage.data)
    array_free(&state.clipper_selection.storage.data)
    match state.deletion_items {
        case Some(items) => {
            array_free(items)
            free(items)
        }
        case None => {}
    }
    state.deletion_items = null
    array_free(&state.deletion_selection.base.storage.data)
    match state.checkbox_items {
        case Some(items) => free(items)
        case None => {}
    }
    state.checkbox_items = null
    free_example_dual_list_box(&state.dlb)
    array_free(&state.table_selection.storage.data)
    for i in 0..<3 {
        array_free(&state.selections_data[i].storage.data)
    }
    array_free(&state.tree_selection.storage.data)
    array_free(&state.advanced_items)
    array_free(&state.advanced_selection.base.storage.data)
}

/*
 * Upstream's lambda for the "Multi-Select (with deletion)" demo's AdapterIndexToStorageId: UserData points at the
 * items. Index -> ID
 */
selection_and_multi_select_deletion_index_to_storage_id :: fn(
    self : ptr[mut imgui.ImGuiSelectionBasicStorage],
    idx : i32
) -> imgui.ImGuiID {
    p_items :: cast[ptr[imgui.ImGuiID[..]]](self.user_data)
    index :: cast[usize](idx)
    // Bounds: the selection only asks for the index of an item it was given, which the checks can't see
    if index >= p_items.count {
        return 0
    }
    return p_items^[index]
}

/*
 * Upstream's lambda for the "Multi-Select (checkboxes)" demo's AdapterSetItemSelected: UserData points at the
 * checkboxes' bools.
 */
selection_and_multi_select_checkbox_set_item_selected :: fn(
    self : ptr[mut imgui.ImGuiSelectionExternalStorage],
    n : i32,
    selected : bool
) {
    array :: cast[ptr[mut bool]](self.user_data + cast[usize](n) * size_of(bool))
    array^ = selected
}

/*
 * The port's own: the checkboxes of "Multi-Select (checkboxes)" inside its child window, upstream's code in place,
 * apart since its items are on the heap.
 */
selection_and_multi_select_checkbox_list :: fn(
    g : ptr[mut imgui.ImGuiContext],
    flags : imgui.ImGuiMultiSelectFlags,
    items #escaping : ptr[mut bool[20]]
) {
    storage_wrapper := imgui.ImGuiSelectionExternalStorage.{}
    storage_wrapper.user_data = cast[rawptr](items)
    storage_wrapper.adapter_set_item_selected = selection_and_multi_select_checkbox_set_item_selected
    match imgui.begin_multi_select(g, flags, -1, cast[i32](items.count)) {
        case Some(ms_io) => imgui.selection_external_storage_apply_requests(g, &storage_wrapper, ms_io)
        case None => {}
    }
    for n in 0..<20 {
        buf : u8[32]
        label :: format_to_buffer(buf[..], "Item %", n)
        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
        _ = imgui.checkbox(g, label, &items[n])
    }
    match imgui.end_multi_select(g) {
        case Some(ms_io) => imgui.selection_external_storage_apply_requests(g, &storage_wrapper, ms_io)
        case None => {}
    }
}

/*
 * ExampleTreeFuncs: upstream's local struct of static functions for the "Multi-Select (trees)" demo, each a function
 * named for it here.
 */

example_tree_funcs_draw_node :: fn(
    g : ptr[mut imgui.ImGuiContext],
    node : ptr[mut ExampleTreeNode],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage]
) {
    tree_node_flags := imgui.ImGuiTreeNodeFlags_SpanAvailWidth
        | imgui.ImGuiTreeNodeFlags_OpenOnArrow
        | imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
    // Enable pressing left to jump to parent
    tree_node_flags |= imgui.ImGuiTreeNodeFlags_NavLeftJumpsToParent
    if node.childs.count == 0 {
        tree_node_flags |= imgui.ImGuiTreeNodeFlags_Bullet | imgui.ImGuiTreeNodeFlags_Leaf
    }
    if imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](node.uid)) {
        tree_node_flags |= imgui.ImGuiTreeNodeFlags_Selected
    }

    /*
     * Using SetNextItemStorageID() to specify storage id, so we can easily peek into
     * the storage holding open/close stage, using our TreeNodeGetOpen/TreeNodeSetOpen() functions.
     */
    imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](cast[uintptr](node)))
    imgui.set_next_item_storage_id(g, cast[imgui.ImGuiID](node.uid))
    if imgui.tree_node_ex(g, text_of_buffer(node.name[..]), tree_node_flags) {
        for child in node.childs {
            example_tree_funcs_draw_node(g, child, selection)
        }
        imgui.tree_pop(g)
    }
    else if imgui.is_item_toggled_open(g) {
        _ = example_tree_funcs_tree_close_and_unselect_child_nodes(g, node, selection)
    }
}

/*
 * When closing a node: 1) close and unselect all child nodes, 2) select parent if any child was selected.
 * FIXME: This is currently handled by user logic but I'm hoping to eventually provide tree node
 * features to do this automatically, e.g. a ImGuiTreeNodeFlags_AutoCloseChildNodes etc.
 */
example_tree_funcs_tree_close_and_unselect_child_nodes :: fn(
    g : ptr[mut imgui.ImGuiContext],
    node : ptr[mut ExampleTreeNode],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage],
    depth : i32 = 0
) -> i32 {
    // Recursive close (the test for depth == 0 is because we call this on a node that was just closed!)
    unselected_count : i32 = if imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](node.uid)) {
        1
    }
    else {
        0
    }
    if depth == 0 || imgui.tree_node_get_open(g, cast[imgui.ImGuiID](node.uid), 0) {
        for child in node.childs {
            unselected_count += example_tree_funcs_tree_close_and_unselect_child_nodes(g, child, selection, depth + 1)
        }
        imgui.tree_node_set_open(g, cast[imgui.ImGuiID](node.uid), false)
    }

    // Select root node if any of its child was selected, otherwise unselect
    imgui.selection_basic_storage_set_item_selected(
        selection,
        cast[imgui.ImGuiID](node.uid),
        depth == 0 && unselected_count > 0
    )
    return unselected_count
}

/** Apply multi-selection requests */
example_tree_funcs_apply_selection_requests :: fn(
    g : ptr[mut imgui.ImGuiContext],
    ms_io : ptr[mut imgui.ImGuiMultiSelectIO],
    tree : ptr[mut ExampleTreeNode],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage]
) {
    for req in ms_io.requests {
        if req.type_ == .SetAll {
            if req.selected {
                example_tree_funcs_tree_set_all_in_open_nodes(g, tree, selection, req.selected)
            }
            else {
                imgui.selection_basic_storage_clear(g, selection)
            }
        }
        else if req.type_ == .SetRange {
            first_node :: cast[ptr[mut ExampleTreeNode]](cast[uintptr](req.range_first_item))
            last_node :: cast[ptr[mut ExampleTreeNode]](cast[uintptr](req.range_last_item))
            node : ptr[mut ExampleTreeNode]? = first_node
            loop {
                match node {
                    case Some(n) => {
                        imgui.selection_basic_storage_set_item_selected(
                            selection,
                            cast[imgui.ImGuiID](n.uid),
                            req.selected
                        )
                        node = example_tree_funcs_tree_get_next_node_in_visible_order(g, n, last_node)
                    }
                    case None => break
                }
            }
        }
    }
}

example_tree_funcs_tree_set_all_in_open_nodes :: fn(
    g : ptr[mut imgui.ImGuiContext],
    node : ptr[mut ExampleTreeNode],
    selection : ptr[mut imgui.ImGuiSelectionBasicStorage],
    selected : bool
) {
    // Root node isn't visible nor selectable in our scheme
    if node.parent != null {
        imgui.selection_basic_storage_set_item_selected(selection, cast[imgui.ImGuiID](node.uid), selected)
    }
    if node.parent == null || imgui.tree_node_get_open(g, cast[imgui.ImGuiID](node.uid), 0) {
        for child in node.childs {
            example_tree_funcs_tree_set_all_in_open_nodes(g, child, selection, selected)
        }
    }
}

/*
 * Interpolate in *user-visible order* AND only *over opened nodes*.
 * If you have a sequential mapping table (e.g. generated after a filter/search pass) this would be simpler.
 * Here the tricks are that:
 * - we store/maintain ExampleTreeNode::IndexInParent which allows implementing a linear iterator easily, without
 *   searches, without recursion. this could be replaced by a search in parent, aka 'int index_in_parent =
 *   curr_node->Parent->Childs.find_index(curr_node)' which would only be called when crossing from child to a parent,
 *   aka not too much.
 * - we call SetNextItemStorageID() before our TreeNode() calls with an ID which doesn't relate to UI stack,
 *   making it easier to call TreeNodeGetOpen()/TreeNodeSetOpen() from any location.
 */
example_tree_funcs_tree_get_next_node_in_visible_order :: fn(
    g : ptr[mut imgui.ImGuiContext],
    curr_node_in : ptr[mut ExampleTreeNode],
    last_node : ptr[mut ExampleTreeNode]
) -> ptr[mut ExampleTreeNode]? {
    curr_node := curr_node_in
    // Reached last node
    if curr_node == last_node {
        return null
    }

    // Recurse into childs. Query storage to tell if the node is open.
    if curr_node.childs.count > 0 && imgui.tree_node_get_open(g, cast[imgui.ImGuiID](curr_node.uid), 0) {
        return curr_node.childs[0]
    }

    // Next sibling, then into our own parent
    loop {
        match curr_node.parent {
            case Some(parent) => {
                next :: cast[usize](curr_node.index_in_parent + 1)
                if next < parent.childs.count {
                    return parent.childs[next]
                }
                curr_node = parent
            }
            case None => return null
        }
    }
}

demo_window_widgets_selection_and_multi_select :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsSelectionAndMultiSelectState],
    demo_data : ptr[mut ImGuiDemoWindowData]
) {
    if imgui.tree_node(g, "Selection State & Multi-Select") {
        imgui_demo_marker(g, 3010, "Widgets/Selection State & Multi-Select")
        help_marker(
            g,
            "Selections can be built using Selectable(), TreeNode() or other widgets. Selection state is owned by application code/data."
        )

        imgui.bullet_text(g, "Wiki page:")
        imgui.same_line(g)
        _ = imgui.text_link_open_url(g, "imgui/wiki/Multi-Select", "https://github.com/ocornut/imgui/wiki/Multi-Select")

        // Without any fancy API: manage single-selection yourself.
        if imgui.tree_node(g, "Single-Select") {
            imgui_demo_marker(g, 3020, "Widgets/Selection State/Single-Select")
            for n in 0..<5 {
                buf : u8[32]
                label :: format_to_buffer(buf[..], "Object %", n)
                if imgui.selectable(g, label, state.single_selected == cast[i32](n)) {
                    state.single_selected = cast[i32](n)
                }
            }
            imgui.tree_pop(g)
        }

        /*
         * Demonstrate implementation a most-basic form of multi-selection manually
         * This doesn't support the Shift modifier which requires BeginMultiSelect()!
         */
        if imgui.tree_node(g, "Multi-Select (manual/simplified, without BeginMultiSelect)") {
            imgui_demo_marker(
                g,
                3036,
                "Widgets/Selection State/Multi-Select (manual/simplified, without BeginMultiSelect)"
            )
            help_marker(g, "Hold Ctrl and Click to select multiple items.")
            for n in 0..<5 {
                buf : u8[32]
                label :: format_to_buffer(buf[..], "Object %", n)
                if imgui.selectable(g, label, state.manual_selection[n]) {
                    // Clear selection when Ctrl is not held
                    if !imgui.get_io(g).key_ctrl {
                        state.manual_selection = bool.[false, false, false, false, false]
                    }
                    // Toggle current item
                    state.manual_selection[n] = !state.manual_selection[n]
                }
            }
            imgui.tree_pop(g)
        }

        /*
         * Demonstrate handling proper multi-selection using the BeginMultiSelect/EndMultiSelect API.
         * Shift+Click w/ Ctrl and other standard features are supported.
         * We use the ImGuiSelectionBasicStorage helper which you may freely reimplement.
         */
        if imgui.tree_node(g, "Multi-Select") {
            imgui_demo_marker(g, 3058, "Widgets/Selection State/Multi-Select")
            imgui.text(g, "Supported features:")
            imgui.bullet_text(g, "Keyboard navigation (arrows, page up/down, home/end, space).")
            imgui.bullet_text(g, "Ctrl modifier to preserve and toggle selection.")
            imgui.bullet_text(g, "Shift modifier for range selection.")
            imgui.bullet_text(g, "Ctrl+A to select all.")
            imgui.bullet_text(g, "Escape to clear selection.")
            imgui.bullet_text(g, "Click and drag to box-select.")
            imgui.text(g, "Tip: Use 'Demo->Tools->Debug Log->Selection' to see selection requests as they happen.")

            // Until Widgets: Multi-Select, its helpers and Box-Select are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
                // Use default selection.Adapter: Pass index to SetNextItemSelectionUserData(), store index in Selection
                ITEMS_COUNT :: 50
                selection :: &state.multi_selection
                imgui.text(g, "Selection: %/%", selection.size, ITEMS_COUNT)

                // The BeginChild() has no purpose for selection logic, other that offering a scrolling region.
                if imgui.begin_child(
                    g,
                    "##Basket",
                    f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
                    imgui.ImGuiChildFlags_FrameStyle | imgui.ImGuiChildFlags_ResizeY
                ) {
                    flags :: imgui.ImGuiMultiSelectFlags_ClearOnEscape | imgui.ImGuiMultiSelectFlags_BoxSelect1d
                    match imgui.begin_multi_select(g, flags, selection.size, ITEMS_COUNT) {
                        case Some(ms_io) => imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                        case None => {}
                    }

                    for n in 0..<ITEMS_COUNT {
                        buf : u8[64]
                        label :: format_to_buffer(buf[..], "Object %{05}: %", n, example_name_of(cast[u64](n)))
                        item_is_selected :: imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](n))
                        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
                        _ = imgui.selectable(g, label, item_is_selected)
                    }

                    match imgui.end_multi_select(g) {
                        case Some(ms_io) => imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                        case None => {}
                    }
                }
                imgui.end_child(g)
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        // Demonstrate using the clipper with BeginMultiSelect()/EndMultiSelect()
        if imgui.tree_node(g, "Multi-Select (with clipper)") {
            imgui_demo_marker(g, 3099, "Widgets/Selection State/Multi-Select (with clipper)")
            // Use default selection.Adapter: Pass index to SetNextItemSelectionUserData(), store index in Selection
            selection :: &state.clipper_selection

            imgui.text(g, "Added features:")
            imgui.bullet_text(g, "Using ImGuiListClipper.")

            ITEMS_COUNT :: 10000
            imgui.text(g, "Selection: %/%", selection.size, ITEMS_COUNT)
            // Until Widgets: Multi-Select, its helpers and Box-Select are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
                if imgui.begin_child(
                    g,
                    "##Basket",
                    f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
                    imgui.ImGuiChildFlags_FrameStyle | imgui.ImGuiChildFlags_ResizeY
                ) {
                    flags :: imgui.ImGuiMultiSelectFlags_ClearOnEscape | imgui.ImGuiMultiSelectFlags_BoxSelect1d
                    range_src_item : imgui.ImGuiSelectionUserData = -1
                    match imgui.begin_multi_select(g, flags, selection.size, ITEMS_COUNT) {
                        case Some(ms_io) => {
                            imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                            range_src_item = ms_io.range_src_item
                        }
                        case None => {}
                    }

                    clipper := imgui.ImGuiListClipper.{}
                    imgui.list_clipper_begin(g, &clipper, ITEMS_COUNT)
                    if range_src_item != -1 {
                        // Ensure RangeSrc item is not clipped.
                        imgui.list_clipper_include_item_by_index(&clipper, cast[i32](range_src_item))
                    }
                    loop {
                        for n in clipper.display_start..<clipper.display_end {
                            buf : u8[64]
                            label :: format_to_buffer(buf[..], "Object %{05}: %", n, example_name_of(cast[u64](n)))
                            item_is_selected :: imgui.selection_basic_storage_contains(
                                selection,
                                cast[imgui.ImGuiID](n)
                            )
                            imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
                            _ = imgui.selectable(g, label, item_is_selected)
                        }
                    }
                    while imgui.list_clipper_step(g, &clipper)
                    imgui.free_list_clipper(g, &clipper)

                    match imgui.end_multi_select(g) {
                        case Some(ms_io) => imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                        case None => {}
                    }
                }
                imgui.end_child(g)
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        /*
         * Demonstrate dynamic item list + deletion support using the BeginMultiSelect/EndMultiSelect API.
         * In order to support Deletion without any glitches you need to:
         * - (1) If items are submitted in their own scrolling area, submit contents size SetNextWindowContentSize()
         *   ahead of time to prevent one-frame readjustment of scrolling.
         * - (2) Items need to have persistent ID Stack identifiers = IDs need to not depend on their index.
         *   PushID(index) = KO. PushID(item_id) = OK. This is in order to focus items reliably after a selection.
         * - (3) BeginXXXX process
         * - (4) Focus process
         * - (5) EndXXXX process
         */
        if imgui.tree_node(g, "Multi-Select (with deletion)") {
            imgui_demo_marker(g, 3146, "Widgets/Selection State/Multi-Select (with deletion)")
            // Until Widgets: Multi-Select, its helpers and Box-Select are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
                selection_and_multi_select_with_deletion(g, state)
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        // Implement a Dual List Box (#6648)
        if imgui.tree_node(g, "Multi-Select (dual list box)") {
            imgui_demo_marker(g, 3207, "Widgets/Selection State/Multi-Select (dual list box)")
            // Init default state
            dlb :: &state.dlb
            if dlb.items[0].count == 0 && dlb.items[1].count == 0 {
                for item_id in 0..<ExampleNames.count {
                    array_add(&dlb.items[0], cast[imgui.ImGuiID](item_id))
                }
            }

            /*
             * Show
             * Until Widgets: Multi-Select, its helpers, Box-Select and Tables are ported
             */
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED && SELECTION_AND_MULTI_SELECT_TABLES_PORTED {
                example_dual_list_box_show(g, dlb)
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect and BeginTable aren't ported yet)")
            }

            imgui.tree_pop(g)
        }

        // Demonstrate using the clipper with BeginMultiSelect()/EndMultiSelect()
        if imgui.tree_node(g, "Multi-Select (in a table)") {
            imgui_demo_marker(g, 3223, "Widgets/Selection State/Multi-Select (in a table)")
            selection :: &state.table_selection

            ITEMS_COUNT :: 10000
            imgui.text(g, "Selection: %/%", selection.size, ITEMS_COUNT)
            // Until Widgets: Multi-Select, its helpers, Box-Select and Tables are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED && SELECTION_AND_MULTI_SELECT_TABLES_PORTED {
                if imgui.begin_table(
                    g,
                    "##Basket",
                    2,
                    imgui.ImGuiTableFlags_ScrollY | imgui.ImGuiTableFlags_RowBg | imgui.ImGuiTableFlags_BordersOuter,
                    f32.[0.0, imgui.get_font_size(g) * 20],
                    0.0
                ) {
                    imgui.table_setup_column(g, "Object", 0, 0.0, 0)
                    imgui.table_setup_column(g, "Action", 0, 0.0, 0)
                    imgui.table_setup_scroll_freeze(g, 0, 1)
                    imgui.table_headers_row(g)

                    flags :: imgui.ImGuiMultiSelectFlags_ClearOnEscape | imgui.ImGuiMultiSelectFlags_BoxSelect1d
                    range_src_item : imgui.ImGuiSelectionUserData = -1
                    match imgui.begin_multi_select(g, flags, selection.size, ITEMS_COUNT) {
                        case Some(ms_io) => {
                            imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                            range_src_item = ms_io.range_src_item
                        }
                        case None => {}
                    }

                    clipper := imgui.ImGuiListClipper.{}
                    imgui.list_clipper_begin(g, &clipper, ITEMS_COUNT)
                    if range_src_item != -1 {
                        // Ensure RangeSrc item is not clipped.
                        imgui.list_clipper_include_item_by_index(&clipper, cast[i32](range_src_item))
                    }
                    loop {
                        for n in clipper.display_start..<clipper.display_end {
                            imgui.table_next_row(g, 0, 0.0)
                            _ = imgui.table_next_column(g)
                            imgui.push_id_int(g, n)
                            buf : u8[64]
                            label :: format_to_buffer(buf[..], "Object %{05}: %", n, example_name_of(cast[u64](n)))
                            item_is_selected :: imgui.selection_basic_storage_contains(
                                selection,
                                cast[imgui.ImGuiID](n)
                            )
                            imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
                            _ = imgui.selectable(
                                g,
                                label,
                                item_is_selected,
                                imgui.ImGuiSelectableFlags_SpanAllColumns | imgui.ImGuiSelectableFlags_AllowOverlap
                            )
                            _ = imgui.table_next_column(g)
                            _ = imgui.small_button(g, "hello")
                            imgui.pop_id(g)
                        }
                    }
                    while imgui.list_clipper_step(g, &clipper)
                    imgui.free_list_clipper(g, &clipper)

                    match imgui.end_multi_select(g) {
                        case Some(ms_io) => imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                        case None => {}
                    }
                    imgui.end_table(g)
                }
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect and BeginTable aren't ported yet)")
            }
            imgui.tree_pop(g)
        }

        if imgui.tree_node(g, "Multi-Select (checkboxes)") {
            imgui_demo_marker(g, 3270, "Widgets/Selection State/Multi-Select (checkboxes)")
            imgui.text(g, "In a list of checkboxes (not selectable):")
            imgui.bullet_text(g, "Using _NoAutoSelect + _NoAutoClear flags.")
            imgui.bullet_text(g, "Shift+Click to check multiple boxes.")
            imgui.bullet_text(g, "Shift+Keyboard to copy current value to other boxes.")

            /*
             * If you have an array of checkboxes, you may want to use NoAutoSelect + NoAutoClear and the
             * ImGuiSelectionExternalStorage helper.
             */
            _ = imgui.checkbox_flags(
                g,
                "ImGuiMultiSelectFlags_NoAutoSelect",
                &state.checkbox_flags,
                imgui.ImGuiMultiSelectFlags_NoAutoSelect
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiMultiSelectFlags_NoAutoClear",
                &state.checkbox_flags,
                imgui.ImGuiMultiSelectFlags_NoAutoClear
            )
            // Cannot use ImGuiMultiSelectFlags_BoxSelect1d as checkboxes are varying width.
            _ = imgui.checkbox_flags(
                g,
                "ImGuiMultiSelectFlags_BoxSelect2d",
                &state.checkbox_flags,
                imgui.ImGuiMultiSelectFlags_BoxSelect2d
            )

            // Until Widgets: Multi-Select, its helpers and Box-Select are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
                if imgui.begin_child(
                    g,
                    "##Basket",
                    f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
                    imgui.ImGuiChildFlags_Borders | imgui.ImGuiChildFlags_ResizeY
                ) {
                    if state.checkbox_items == null {
                        state.checkbox_items = new(bool[20])
                    }
                    match state.checkbox_items {
                        case Some(items) => selection_and_multi_select_checkbox_list(g, state.checkbox_flags, items)
                        case None => {}
                    }
                }
                imgui.end_child(g)
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
            }

            imgui.tree_pop(g)
        }

        // Demonstrate individual selection scopes in same window
        if imgui.tree_node(g, "Multi-Select (multiple scopes)") {
            imgui_demo_marker(g, 3308, "Widgets/Selection State/Multi-Select (multiple scopes)")
            // Use default select: Pass index to SetNextItemSelectionUserData(), store index in Selection
            SCOPES_COUNT :: 3
            // Per scope
            ITEMS_COUNT :: 8

            // Use ImGuiMultiSelectFlags_ScopeRect to not affect other selections in same window.
            flags :: &state.scopes_flags
            if imgui.checkbox_flags(
                g,
                "ImGuiMultiSelectFlags_ScopeWindow",
                flags,
                imgui.ImGuiMultiSelectFlags_ScopeWindow
            )
                && (flags^ & imgui.ImGuiMultiSelectFlags_ScopeWindow) != 0 {
                flags^ &= ~imgui.ImGuiMultiSelectFlags_ScopeRect
            }
            if imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_ScopeRect", flags, imgui.ImGuiMultiSelectFlags_ScopeRect)
                && (flags^ & imgui.ImGuiMultiSelectFlags_ScopeRect) != 0 {
                flags^ &= ~imgui.ImGuiMultiSelectFlags_ScopeWindow
            }
            _ = imgui.checkbox_flags(
                g,
                "ImGuiMultiSelectFlags_ClearOnClickVoid",
                flags,
                imgui.ImGuiMultiSelectFlags_ClearOnClickVoid
            )
            _ = imgui.checkbox_flags(
                g,
                "ImGuiMultiSelectFlags_BoxSelect1d",
                flags,
                imgui.ImGuiMultiSelectFlags_BoxSelect1d
            )

            // Until Widgets: Multi-Select, its helpers and Box-Select are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
                for selection_scope_n in 0..<SCOPES_COUNT {
                    imgui.push_id_int(g, cast[i32](selection_scope_n))
                    selection :: &state.selections_data[selection_scope_n]
                    match imgui.begin_multi_select(g, flags^, selection.size, ITEMS_COUNT) {
                        case Some(ms_io) => imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                        case None => {}
                    }

                    imgui.separator_text(g, "Selection scope")
                    imgui.text(g, "Selection size: %/%", selection.size, ITEMS_COUNT)

                    for n in 0..<ITEMS_COUNT {
                        buf : u8[64]
                        label :: format_to_buffer(buf[..], "Object %{05}: %", n, example_name_of(cast[u64](n)))
                        item_is_selected :: imgui.selection_basic_storage_contains(selection, cast[imgui.ImGuiID](n))
                        imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
                        _ = imgui.selectable(g, label, item_is_selected)
                    }

                    // Apply multi-select requests
                    match imgui.end_multi_select(g) {
                        case Some(ms_io) => imgui.selection_basic_storage_apply_requests(g, selection, ms_io)
                        case None => {}
                    }
                    imgui.pop_id(g)
                }
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
            }
            imgui.tree_pop(g)
        }

        // See ShowExampleAppAssetsBrowser()
        if imgui.tree_node(g, "Multi-Select (tiled assets browser)") {
            _ = imgui.checkbox(g, "Assets Browser", &demo_data.show_app_assets_browser)
            imgui.text(g, "(also access from 'Examples->Assets Browser' in menu)")
            imgui.tree_pop(g)
        }

        /*
         * Demonstrate supporting multiple-selection in a tree.
         * - We don't use linear indices for selection user data, but our ExampleTreeNode* pointer directly!
         *   This showcases how SetNextItemSelectionUserData() never assumes indices!
         * - The difficulty here is to "interpolate" from RangeSrcItem to RangeDstItem in the SetAll/SetRange request.
         *   We want this interpolation to match what the user sees: in visible order, skipping closed nodes.
         *   This is implemented by our TreeGetNextNodeInVisibleOrder() user-space helper.
         * - Important: In a real codebase aiming to implement full-featured selectable tree with custom filtering, you
         *   are more likely to build an array mapping sequential indices to visible tree nodes, since your
         *   filtering/search + clipping process will benefit from it. Having this will make this interpolation much
         *   easier.
         * - Consider this a prototype: we are working toward simplifying some of it.
         */
        if imgui.tree_node(g, "Multi-Select (trees)") {
            imgui_demo_marker(g, 3370, "Widgets/Selection State/Multi-Select (trees)")
            help_marker(
                g,
                "This is rather advanced and experimental. If you are getting started with multi-select, "
                    + "please don't start by looking at how to use it for a tree!\n\n"
                    + "Future versions will try to simplify and formalize some of this."
            )

            selection :: &state.tree_selection
            if demo_data.demo_tree == null {
                // Create tree once
                demo_data.demo_tree = example_tree_create_demo_tree()
            }
            imgui.text(g, "Selection size: %", selection.size)

            // Until Widgets: Multi-Select, its helpers and Box-Select are ported
            if SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
                if imgui.begin_child(
                    g,
                    "##Tree",
                    f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
                    imgui.ImGuiChildFlags_FrameStyle | imgui.ImGuiChildFlags_ResizeY
                ) {
                    match demo_data.demo_tree {
                        case Some(tree) => {
                            ms_flags :: imgui.ImGuiMultiSelectFlags_ClearOnEscape
                                | imgui.ImGuiMultiSelectFlags_BoxSelect2d
                            match imgui.begin_multi_select(g, ms_flags, selection.size, -1) {
                                case Some(
                                    ms_io
                                ) => example_tree_funcs_apply_selection_requests(g, ms_io, tree, selection)
                                case None => {}
                            }
                            for node in tree.childs {
                                example_tree_funcs_draw_node(g, node, selection)
                            }
                            match imgui.end_multi_select(g) {
                                case Some(
                                    ms_io
                                ) => example_tree_funcs_apply_selection_requests(g, ms_io, tree, selection)
                                case None => {}
                            }
                        }
                        case None => {}
                    }
                }
                imgui.end_child(g)
            }
            else {
                imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
            }

            imgui.tree_pop(g)
        }

        /*
         * Advanced demonstration of BeginMultiSelect()
         * - Showcase clipping.
         * - Showcase deletion.
         * - Showcase basic drag and drop.
         * - Showcase TreeNode variant (note that tree node don't expand in the demo: supporting expanding tree nodes +
         *   clipping a separate thing).
         * - Showcase using inside a table.
         */
        // ImGui::SetNextItemOpen(true, ImGuiCond_Once);
        if imgui.tree_node(g, "Multi-Select (advanced)") {
            imgui_demo_marker(g, 3513, "Widgets/Selection State/Multi-Select (advanced)")
            selection_and_multi_select_advanced(g, state)
            imgui.tree_pop(g)
        }
        imgui.tree_pop(g)
    }
}

/*
 * The port's own: the inside of the "Multi-Select (with deletion)" tree node, upstream's code in place, apart so the
 * gate around it stays readable.
 */
selection_and_multi_select_with_deletion :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsSelectionAndMultiSelectState]
) {
    /*
     * Storing items data separately from selection data.
     * (you may decide to store selection data inside your item (aka intrusive storage) if you don't need multiple views
     * over same items) Use a custom selection.Adapter: store item identifier in Selection (instead of index)
     */
    if state.deletion_items == null {
        state.deletion_items = new(imgui.ImGuiID[..])
    }
    items :: state.deletion_items or_return void
    selection :: &state.deletion_selection
    selection.base.user_data = cast[rawptr](items)
    // Index -> ID
    selection.base.adapter_index_to_storage_id = selection_and_multi_select_deletion_index_to_storage_id

    imgui.text(g, "Added features:")
    imgui.bullet_text(g, "Dynamic list with Delete key support.")
    imgui.text(g, "Selection size: %/%", selection.base.size, items.count)

    // Initialize default list with 50 items + button to add/remove items.
    if state.deletion_items_next_id == 0 {
        for n in 0..<50 {
            array_add(items, state.deletion_items_next_id)
            state.deletion_items_next_id += 1
        }
    }
    if imgui.small_button(g, "Add 20 items") {
        for n in 0..<20 {
            array_add(items, state.deletion_items_next_id)
            state.deletion_items_next_id += 1
        }
    }
    imgui.same_line(g)
    if imgui.small_button(g, "Remove 20 items") {
        for n in 0..<min(cast[usize](20), items.count) {
            imgui.selection_basic_storage_set_item_selected(&selection.base, runtime.peek(items^[..]), false)
            _ = runtime.pop(items)
        }
    }

    // (1) Extra to support deletion: Submit scrolling range to avoid glitches on deletion
    items_height :: imgui.get_text_line_height_with_spacing(g)
    imgui.set_next_window_content_size(g, f32.[0.0, cast[f32](items.count) * items_height])

    if imgui.begin_child(
        g,
        "##Basket",
        f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
        imgui.ImGuiChildFlags_FrameStyle | imgui.ImGuiChildFlags_ResizeY
    ) {
        flags :: imgui.ImGuiMultiSelectFlags_ClearOnEscape | imgui.ImGuiMultiSelectFlags_BoxSelect1d
        want_delete := false
        item_curr_idx_to_focus : i32 = -1
        match imgui.begin_multi_select(g, flags, selection.base.size, cast[i32](items.count)) {
            case Some(ms_io) => {
                imgui.selection_basic_storage_apply_requests(g, &selection.base, ms_io)

                want_delete = imgui.shortcut(
                    g,
                    cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.Delete),
                    imgui.ImGuiInputFlags_Repeat
                )
                    && (selection.base.size > 0)
                item_curr_idx_to_focus = if want_delete {
                    example_selection_with_deletion_apply_deletion_pre_loop(selection, ms_io, cast[i32](items.count))
                }
                else {
                    -1
                }
            }
            case None => {}
        }

        for n in 0..<items.count {
            // Bounds: nothing changes the items in the loop, which the checks can't see past the calls
            if n >= items.count {
                break
            }
            item_id :: items^[n]
            buf : u8[64]
            label :: format_to_buffer(buf[..], "Object %{05}: %", item_id, example_name_of(cast[u64](item_id)))

            item_is_selected :: imgui.selection_basic_storage_contains(&selection.base, item_id)
            imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
            _ = imgui.selectable(g, label, item_is_selected)
            if item_curr_idx_to_focus == cast[i32](n) {
                imgui.set_keyboard_focus_here(g, -1)
            }
        }

        // Apply multi-select requests
        match imgui.end_multi_select(g) {
            case Some(ms_io) => {
                imgui.selection_basic_storage_apply_requests(g, &selection.base, ms_io)
                if want_delete {
                    example_selection_with_deletion_apply_deletion_post_loop(
                        g,
                        selection,
                        ms_io,
                        items,
                        item_curr_idx_to_focus
                    )
                }
            }
            case None => {}
        }
    }
    imgui.end_child(g)
}

/*
 * The port's own: the inside of the "Multi-Select (advanced)" tree node, upstream's code in place, apart so its gates
 * stay readable.
 */
selection_and_multi_select_advanced :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoWindowWidgetsSelectionAndMultiSelectState]
) {
    // Options
    flags :: &state.advanced_flags

    if imgui.tree_node(g, "Options") {
        if imgui.radio_button_bool(g, "Selectables", state.widget_type == .Selectable) {
            state.widget_type = .Selectable
        }
        imgui.same_line(g)
        if imgui.radio_button_bool(g, "Tree nodes", state.widget_type == .TreeNode) {
            state.widget_type = .TreeNode
        }
        imgui.same_line(g)
        help_marker(
            g,
            "TreeNode() is technically supported but... using this correctly is more complicated (you need some sort of linear/random access to your tree, which is suited to advanced trees setups already implementing filters and clipper. We will work toward simplifying and demoing this.\n\nFor now the tree demo is actually a little bit meaningless because it is an empty tree with only root nodes."
        )
        _ = imgui.checkbox(g, "Enable clipper", &state.use_clipper)
        _ = imgui.checkbox(g, "Enable deletion", &state.use_deletion)
        _ = imgui.checkbox(g, "Enable drag & drop", &state.use_drag_drop)
        _ = imgui.checkbox(g, "Show in a table", &state.show_in_table)
        _ = imgui.checkbox(g, "Show color button", &state.show_color_button)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_SingleSelect",
            flags,
            imgui.ImGuiMultiSelectFlags_SingleSelect
        )
        _ = imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_NoSelectAll", flags, imgui.ImGuiMultiSelectFlags_NoSelectAll)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_NoRangeSelect",
            flags,
            imgui.ImGuiMultiSelectFlags_NoRangeSelect
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_NoAutoSelect",
            flags,
            imgui.ImGuiMultiSelectFlags_NoAutoSelect
        )
        _ = imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_NoAutoClear", flags, imgui.ImGuiMultiSelectFlags_NoAutoClear)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_NoAutoClearOnReselect",
            flags,
            imgui.ImGuiMultiSelectFlags_NoAutoClearOnReselect
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_NoSelectOnRightClick",
            flags,
            imgui.ImGuiMultiSelectFlags_NoSelectOnRightClick
        )
        _ = imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_BoxSelect1d", flags, imgui.ImGuiMultiSelectFlags_BoxSelect1d)
        _ = imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_BoxSelect2d", flags, imgui.ImGuiMultiSelectFlags_BoxSelect2d)
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_BoxSelectNoScroll",
            flags,
            imgui.ImGuiMultiSelectFlags_BoxSelectNoScroll
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_ClearOnEscape",
            flags,
            imgui.ImGuiMultiSelectFlags_ClearOnEscape
        )
        _ = imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_ClearOnClickVoid",
            flags,
            imgui.ImGuiMultiSelectFlags_ClearOnClickVoid
        )
        if imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_ScopeWindow", flags, imgui.ImGuiMultiSelectFlags_ScopeWindow)
            && (flags^ & imgui.ImGuiMultiSelectFlags_ScopeWindow) != 0 {
            flags^ &= ~imgui.ImGuiMultiSelectFlags_ScopeRect
        }
        if imgui.checkbox_flags(g, "ImGuiMultiSelectFlags_ScopeRect", flags, imgui.ImGuiMultiSelectFlags_ScopeRect)
            && (flags^ & imgui.ImGuiMultiSelectFlags_ScopeRect) != 0 {
            flags^ &= ~imgui.ImGuiMultiSelectFlags_ScopeWindow
        }
        if imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_SelectOnAuto",
            flags,
            imgui.ImGuiMultiSelectFlags_SelectOnAuto
        ) {
            flags^ &= ~(imgui.ImGuiMultiSelectFlags_SelectOnMask_ ~ imgui.ImGuiMultiSelectFlags_SelectOnAuto)
        }
        imgui.same_line(g)
        help_marker(
            g,
            "Apply selection on mouse down when clicking on unselected item, on mouse up when clicking on selected item. (Default)"
        )
        if imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_SelectOnClickAlways",
            flags,
            imgui.ImGuiMultiSelectFlags_SelectOnClickAlways
        ) {
            flags^ &= ~(imgui.ImGuiMultiSelectFlags_SelectOnMask_ ~ imgui.ImGuiMultiSelectFlags_SelectOnClickAlways)
        }
        imgui.same_line(g)
        help_marker(
            g,
            "Prevents Drag and Drop from being used on multi-selection, but allows e.g. BoxSelect to always reselect even when clicking inside an existing selection. (Excel style behavior)"
        )
        if imgui.checkbox_flags(
            g,
            "ImGuiMultiSelectFlags_SelectOnClickRelease",
            flags,
            imgui.ImGuiMultiSelectFlags_SelectOnClickRelease
        ) {
            flags^ &= ~(imgui.ImGuiMultiSelectFlags_SelectOnMask_ ~ imgui.ImGuiMultiSelectFlags_SelectOnClickRelease)
        }
        imgui.same_line(g)
        help_marker(g, "Allow dragging an unselected item without altering selection.")
        imgui.tree_pop(g)
    }

    /*
     * Initialize default list with 1000 items.
     * Use default selection.Adapter: Pass index to SetNextItemSelectionUserData(), store index in Selection
     */
    items :: &state.advanced_items
    if state.advanced_items_next_id == 0 {
        for n in 0..<1000 {
            array_add(items, state.advanced_items_next_id)
            state.advanced_items_next_id += 1
        }
    }
    selection :: &state.advanced_selection

    imgui.text(g, "Selection size: %/%", selection.base.size, items.count)

    // Until Widgets: Multi-Select, its helpers and Box-Select are ported
    if !SELECTION_AND_MULTI_SELECT_LIBRARY_PORTED {
        imgui.text_disabled(g, "(BeginMultiSelect isn't ported yet)")
        return void
    }

    // Until Tables are ported, shown without the table
    show_in_table :: state.show_in_table && SELECTION_AND_MULTI_SELECT_TABLES_PORTED
    // Until Drag and Drop is ported, there's none
    use_drag_drop :: state.use_drag_drop && imgui.IMGUI_DRAG_AND_DROP_PORTED

    items_height :: if state.widget_type == .TreeNode {
        imgui.get_text_line_height(g)
    }
    else {
        imgui.get_text_line_height_with_spacing(g)
    }
    imgui.set_next_window_content_size(g, f32.[0.0, cast[f32](items.count) * items_height])
    if imgui.begin_child(
        g,
        "##Basket",
        f32.[-imgui.FLT_MIN, imgui.get_font_size(g) * 20],
        imgui.ImGuiChildFlags_FrameStyle | imgui.ImGuiChildFlags_ResizeY
    ) {
        color_button_sz :: f32.[imgui.get_font_size(g), imgui.get_font_size(g)]
        if state.widget_type == .TreeNode {
            imgui.push_style_var_y(g, .ItemSpacing, 0.0)
        }

        want_delete := false
        item_curr_idx_to_focus : i32 = -1
        range_src_item : imgui.ImGuiSelectionUserData = -1
        match imgui.begin_multi_select(g, flags^, selection.base.size, cast[i32](items.count)) {
            case Some(ms_io) => {
                imgui.selection_basic_storage_apply_requests(g, &selection.base, ms_io)

                want_delete = (imgui.shortcut(
                    g,
                    cast[imgui.ImGuiKeyChord](imgui.ImGuiKey.Delete),
                    imgui.ImGuiInputFlags_Repeat
                )
                    && (selection.base.size > 0))
                    || state.request_deletion_from_menu
                item_curr_idx_to_focus = if want_delete {
                    example_selection_with_deletion_apply_deletion_pre_loop(selection, ms_io, cast[i32](items.count))
                }
                else {
                    -1
                }
                range_src_item = ms_io.range_src_item
            }
            case None => {}
        }
        state.request_deletion_from_menu = false

        if show_in_table {
            if state.widget_type == .TreeNode {
                imgui.push_style_var(g, .CellPadding, f32.[0.0, 0.0])
            }
            _ = imgui.begin_table(
                g,
                "##Split",
                2,
                imgui.ImGuiTableFlags_Resizable
                    | imgui.ImGuiTableFlags_NoSavedSettings
                    | imgui.ImGuiTableFlags_NoPadOuterX,
                f32.[0, 0],
                0.0
            )
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch, 0.70, 0)
            imgui.table_setup_column(g, "", imgui.ImGuiTableColumnFlags_WidthStretch, 0.30, 0)
            // ImGui::PushStyleVarY(ImGuiStyleVar_ItemSpacing, 0.0f);
        }

        clipper := imgui.ImGuiListClipper.{}
        if state.use_clipper {
            imgui.list_clipper_begin(g, &clipper, cast[i32](items.count))
            if item_curr_idx_to_focus != -1 {
                // Ensure focused item is not clipped.
                imgui.list_clipper_include_item_by_index(&clipper, item_curr_idx_to_focus)
            }
            if range_src_item != -1 {
                // Ensure RangeSrc item is not clipped.
                imgui.list_clipper_include_item_by_index(&clipper, cast[i32](range_src_item))
            }
        }

        loop {
            if state.use_clipper && !imgui.list_clipper_step(g, &clipper) {
                break
            }
            item_begin :: if state.use_clipper { clipper.display_start } else { 0 }
            item_end :: if state.use_clipper { clipper.display_end } else { cast[i32](items.count) }
            for n in item_begin..<item_end {
                if show_in_table {
                    _ = imgui.table_next_column(g)
                }

                // Bounds: the clipper's range is within the items, which the checks can't see
                index :: cast[usize](n)
                if index >= items.count {
                    break
                }
                item_id :: items^[index]
                item_category :: example_name_of(cast[u64](item_id))
                buf : u8[64]
                label := format_to_buffer(buf[..], "Object %{05}: %", item_id, item_category)

                /*
                 * IMPORTANT: for deletion refocus to work we need object ID to be stable,
                 * aka not depend on their index in the list. Here we use our persistent item_id
                 * instead of index to build a unique ID that will persist.
                 * (If we used PushID(index) instead, focus wouldn't be restored correctly after deletion).
                 */
                imgui.push_id_int(g, item_id)

                /*
                 * Emit a color button, to test that Shift+LeftArrow landing on an item that is not part
                 * of the selection scope doesn't erroneously alter our selection.
                 */
                if state.show_color_button {
                    dummy_col :: (cast[u32](n) * 0xC250B74B) | imgui.IM_COL32_A_MASK
                    _ = imgui.color_button(
                        g,
                        "##",
                        imgui.color_convert_u32_to_float4(dummy_col),
                        imgui.ImGuiColorEditFlags_NoTooltip,
                        color_button_sz
                    )
                    imgui.same_line(g)
                }

                // Submit item
                item_is_selected :: imgui.selection_basic_storage_contains(&selection.base, cast[imgui.ImGuiID](n))
                item_is_open := false
                imgui.set_next_item_selection_user_data(g, cast[imgui.ImGuiSelectionUserData](n))
                if state.widget_type == .Selectable {
                    _ = imgui.selectable(g, label, item_is_selected, imgui.ImGuiSelectableFlags_None)
                }
                else if state.widget_type == .TreeNode {
                    tree_node_flags := imgui.ImGuiTreeNodeFlags_SpanAvailWidth
                        | imgui.ImGuiTreeNodeFlags_OpenOnArrow
                        | imgui.ImGuiTreeNodeFlags_OpenOnDoubleClick
                    if item_is_selected {
                        tree_node_flags |= imgui.ImGuiTreeNodeFlags_Selected
                    }
                    item_is_open = imgui.tree_node_ex(g, label, tree_node_flags)
                }

                // Focus (for after deletion)
                if item_curr_idx_to_focus == n {
                    imgui.set_keyboard_focus_here(g, -1)
                }

                // Drag and Drop
                if use_drag_drop && imgui.begin_drag_drop_source(g, 0) {
                    /*
                     * Create payload with full selection OR single unselected item.
                     * (the later is only possible when using ImGuiMultiSelectFlags_SelectOnClickRelease)
                     */
                    if imgui.get_drag_drop_payload(g) == null {
                        payload_items : i32[..]
                        defer array_free(&payload_items)
                        it : rawptr = null
                        id : imgui.ImGuiID = 0
                        if !item_is_selected {
                            array_add(&payload_items, item_id)
                        }
                        else {
                            loop {
                                array_add(&payload_items, cast[i32](id))
                            }
                            while imgui.selection_basic_storage_get_next_selected_item(&selection.base, &it, &id)
                        }
                        _ = imgui.set_drag_drop_payload(
                            g,
                            "MULTISELECT_DEMO_ITEMS",
                            if payload_items.count > 0 { cast[rawptr](&payload_items[0]) } else { null },
                            payload_items.count * size_of(i32),
                            .None
                        )
                    }

                    // Display payload content in tooltip
                    match imgui.get_drag_drop_payload(g) {
                        case Some(payload) => {
                            payload_count :: payload.data_size / cast[i32](size_of(i32))
                            if payload_count == 1 {
                                payload_item :: cast[ptr[i32]](payload.data)^
                                imgui.text(g, "Object %{05}: %", payload_item, example_name_of(cast[u64](payload_item)))
                            }
                            else {
                                imgui.text(g, "Dragging % objects", payload_count)
                            }
                        }
                        case None => {}
                    }

                    imgui.end_drag_drop_source(g)
                }

                if state.widget_type == .TreeNode && item_is_open {
                    imgui.tree_pop(g)
                }

                // Right-click: context menu
                if imgui.begin_popup_context_item(g) {
                    imgui.begin_disabled(g, !state.use_deletion || selection.base.size == 0)
                    label = format_to_buffer(buf[..], "Delete % item(s)###DeleteSelected", selection.base.size)
                    if imgui.selectable(g, label) {
                        state.request_deletion_from_menu = true
                    }
                    imgui.end_disabled(g)
                    _ = imgui.selectable(g, "Close")
                    imgui.end_popup(g)
                }

                // Demo content within a table
                if show_in_table {
                    _ = imgui.table_next_column(g)
                    imgui.set_next_item_width(g, -imgui.FLT_MIN)
                    imgui.push_style_var(g, .FramePadding, f32.[0, 0])
                    // Until Widgets: InputText is ported
                    if imgui.WIDGETS_INPUT_TEXT_PORTED {
                        /*
                         * Upstream hands InputText the constant name itself, read-only; a copy here, since a string
                         * can't be written through
                         */
                        category_buf : u8[32]
                        category :: format_to_buffer(category_buf[..], "%", item_category)
                        _ = imgui.input_text(
                            g,
                            "##NoLabel",
                            category_buf[0..<min(category.count, category_buf.count)],
                            imgui.ImGuiInputTextFlags_ReadOnly
                        )
                    }
                    else {
                        imgui.text_unformatted(g, item_category)
                    }
                    imgui.pop_style_var(g)
                }

                imgui.pop_id(g)
            }
            if !state.use_clipper {
                break
            }
        }
        if state.use_clipper {
            imgui.free_list_clipper(g, &clipper)
        }

        if show_in_table {
            imgui.end_table(g)
            if state.widget_type == .TreeNode {
                imgui.pop_style_var(g)
            }
        }

        // Apply multi-select requests
        match imgui.end_multi_select(g) {
            case Some(ms_io) => {
                imgui.selection_basic_storage_apply_requests(g, &selection.base, ms_io)
                if want_delete {
                    example_selection_with_deletion_apply_deletion_post_loop(
                        g,
                        selection,
                        ms_io,
                        items,
                        item_curr_idx_to_focus
                    )
                }
            }
            case None => {}
        }

        if state.widget_type == .TreeNode {
            imgui.pop_style_var(g)
        }
    }
    imgui.end_child(g)
}
