package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Multi-Select helpers
 * - ImGuiSelectionBasicStorage
 * - ImGuiSelectionExternalStorage
 *
 * ImGuiSelectionBasicStorage() and ImGuiSelectionExternalStorage() only set fields: their defaults (api.hsc).
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MULTI_SELECT_HELPERS_PORTED :: true

// [SECTION] Widgets: Multi-Select helpers

/** Clear selection */
selection_basic_storage_clear :: fn(
    g : ptr[mut ImGuiContext],
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage]
) {
    selection_basic_storage.size = 0
    // Always >0
    selection_basic_storage.selection_order = 1
    runtime.array_reset(&selection_basic_storage.storage.data)
}

/** Swap two selections */
selection_basic_storage_swap :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    r : ptr[mut ImGuiSelectionBasicStorage]
) {
    size :: selection_basic_storage.size
    selection_basic_storage.size = r.size
    r.size = size
    selection_order :: selection_basic_storage.selection_order
    selection_basic_storage.selection_order = r.selection_order
    r.selection_order = selection_order
    data :: selection_basic_storage.storage.data
    selection_basic_storage.storage.data = r.storage.data
    r.storage.data = data
}

/** Query if an item id is in selection. */
selection_basic_storage_contains :: fn(
    selection_basic_storage : ptr[ImGuiSelectionBasicStorage],
    id : ImGuiID
) -> bool {
    return storage_get_int(&selection_basic_storage.storage, id, 0) != 0
}

/** Orders two ImGuiStoragePair by their val_i: less than 0, 0 or more than 0, as qsort's comparers do. */
pair_comparer_by_value_int :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    lhs_v :: cast[ptr[ImGuiStoragePair]](lhs).val_i
    rhs_v :: cast[ptr[ImGuiStoragePair]](rhs).val_i
    return if lhs_v > rhs_v { +1 } else if lhs_v < rhs_v { -1 } else { 0 }
}

/*
 * GetNextSelectedItem() is an abstraction allowing us to change our underlying actual storage system without impacting
 * user. (e.g. store unselected vs compact down, compact down on demand, use raw ImVector<ImGuiID> instead of
 * ImGuiStorage...)
 */
/**
 * Iterate selection with 'void* it = NULL; ImGuiID id; while (selection.GetNextSelectedItem(&it, &id)) { ... }'
 *
 * @param opaque_it The iteration's state: null to start, then left as this sets it. Upstream keeps a pointer into the
 *     storage there; the port keeps the position after the item given, plus 1, so null is still the start.
 * @param out_id Set to the next selected item's ID, or 0 when there's none.
 * @return Whether there was a next item. With preserve_order, the items come in the order they were selected.
 */
selection_basic_storage_get_next_selected_item :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    opaque_it : ptr[mut rawptr],
    out_id : ptr[mut ImGuiID]
) -> bool {
    data :: &selection_basic_storage.storage.data
    it_end :: data.count
    if selection_basic_storage.preserve_order && opaque_it^ == null && it_end != 0 {
        // ~ImGuiStorage::BuildSortByValueInt()
        im_qsort(
            cast[mut rawptr](runtime.resizable(data).data),
            data.count,
            size_of(ImGuiStoragePair),
            pair_comparer_by_value_int
        )
    }
    it := if opaque_it^ == null { 0 } else { cast[usize](opaque_it^) - 1 }
    assert(it <= it_end, "an iterator of this selection")
    out_id^ = 0
    has_more := false
    loop {
        if it >= data.count {
            break
        }
        if data[it].val_i != 0 {
            has_more = true
            out_id^ = data[it].key
            break
        }
        it += 1
    }
    opaque_it^ = cast[mut rawptr](if has_more { it + 2 } else { it + 1 })
    if selection_basic_storage.preserve_order && !has_more {
        storage_build_sort_by_key(&selection_basic_storage.storage)
    }
    return has_more
}

/** Add/remove an item from selection (generally done by ApplyRequests() function) */
selection_basic_storage_set_item_selected :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    id : ImGuiID,
    selected : bool
) {
    p_int :: storage_get_int_ref(&selection_basic_storage.storage, id, 0)
    if selected && p_int^ == 0 {
        p_int^ = selection_basic_storage.selection_order
        selection_basic_storage.selection_order += 1
        selection_basic_storage.size += 1
    }
    else if !selected && p_int^ != 0 {
        p_int^ = 0
        selection_basic_storage.size -= 1
    }
}

// Optimized for batch edits (with same value of 'selected')
/**
 * ImGuiSelectionBasicStorage_BatchSetItemSelected: selects or unselects an item, looking it up in the first
 * size_before_amends pairs (the sorted ones) and adding a new one unsorted at the end, for
 * im_gui_selection_basic_storage_batch_finish to sort.
 */
im_gui_selection_basic_storage_batch_set_item_selected :: fn(
    selection : ptr[mut ImGuiSelectionBasicStorage],
    id : ImGuiID,
    selected : bool,
    size_before_amends : i32,
    selection_order : i32
) {
    storage :: &selection.storage
    sorted_count :: min(cast[usize](max(size_before_amends, 0)), storage.data.count)
    it :: im_lower_bound(storage.data[..<sorted_count], id)
    // Bounds: it is below sorted_count where is_contained, which is at most the count
    is_contained :: it < sorted_count && it < storage.data.count && storage.data[it].key == id
    if selected == (is_contained && it < storage.data.count && storage.data[it].val_i != 0) {
        return void
    }
    if selected && !is_contained {
        // Push unsorted at end of vector, will be sorted in SelectionMultiAmendsFinish()
        runtime.array_add(
            &storage.data,
            ImGuiStoragePair.{key = id, union_ = ImGuiStoragePairUnion.{val_i = selection_order}}
        )
    }
    else if is_contained && it < storage.data.count {
        // Modify in-place.
        storage.data[it].val_i = if selected { selection_order } else { 0 }
    }
    selection.size += if selected { +1 } else { -1 }
}

/** ImGuiSelectionBasicStorage_BatchFinish: sorts the pairs after a batch that selected some. */
im_gui_selection_basic_storage_batch_finish :: fn(
    selection : ptr[mut ImGuiSelectionBasicStorage],
    selected : bool,
    size_before_amends : i32
) {
    storage :: &selection.storage
    if selected && selection.size != size_before_amends {
        // When done selecting: sort everything
        storage_build_sort_by_key(storage)
    }
}

/*
 * Apply requests coming from BeginMultiSelect() and EndMultiSelect().
 * - Enable 'Demo->Tools->Debug Log->Selection' to see selection requests as they happen.
 * - Honoring SetRange requests requires that you can iterate/interpolate between RangeFirstItem and RangeLastItem.
 *   - In this demo we often submit indices to SetNextItemSelectionUserData() + store the same indices in persistent
 *     selection.
 *   - Your code may do differently. If you store pointers or object IDs in ImGuiSelectionUserData you may need to
 *     perform a lookup in order to have some way to iterate/interpolate between two items.
 * - A full-featured application is likely to allow search/filtering which is likely to lead to using indices
 *   and constructing a view index <> object id/ptr data structure anyway.
 * WHEN YOUR APPLICATION SETTLES ON A CHOICE, YOU WILL PROBABLY PREFER TO GET RID OF THIS UNNECESSARY
 * 'ImGuiSelectionBasicStorage' INDIRECTION LOGIC.
 * Notice that with the simplest adapter (using indices everywhere), all functions return their parameters.
 * The simplest implementation (using indices everywhere) would look like:
 *   for (ImGuiSelectionRequest& req : ms_io->Requests)
 *   {
 *      if (req.Type == ImGuiSelectionRequestType_SetAll)    { Clear(); if (req.Selected) { for (int n = 0; n < items_count; n++) { SetItemSelected(n, true); } }
 *      if (req.Type == ImGuiSelectionRequestType_SetRange)  { for (int n = (int)ms_io->RangeFirstItem; n <= (int)ms_io->RangeLastItem; n++) { SetItemSelected(n, ms_io->Selected); } }
 *   }
 */
/**
 * Apply selection requests coming from BeginMultiSelect() and EndMultiSelect() functions. It uses 'items_count' passed
 * to BeginMultiSelect()
 *
 * @param ms_io The requests; its items_count must not be -1.
 */
selection_basic_storage_apply_requests :: fn(
    g : ptr[mut ImGuiContext],
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    ms_io : ptr[mut ImGuiMultiSelectIO]
) {
    /*
     * For convenience we obtain ItemsCount as passed to BeginMultiSelect(), which is optional.
     * It makes sense when using ImGuiSelectionBasicStorage to simply pass your items count to BeginMultiSelect().
     * Other scheme may handle SetAll differently.
     */
    assert(ms_io.items_count != -1, "Missing value for items_count in BeginMultiSelect() call!")

    /*
     * This is optimized/specialized to cope with very large selections (e.g. 100k+ items)
     * - A simpler version could call SetItemSelected() directly instead of
     *   ImGuiSelectionBasicStorage_BatchSetItemSelected() + ImGuiSelectionBasicStorage_BatchFinish().
     * - Optimized select can append unsorted, then sort in a second pass. Optimized unselect can clear in-place then
     *   compact in a second pass.
     * - A more optimal version wouldn't even use ImGuiStorage but directly a ImVector<ImGuiID> to reduce bandwidth, but
     *   this is a reasonable trade-off to reuse code.
     * - There are many ways this could be better optimized. The worst-case scenario being: using BoxSelect2d in a grid,
     *   box-select scrolling down while wiggling left and right: it affects coarse clipping + can emit multiple
     *   SetRange with 1 item each.
     * FIXME-OPT: For each block of consecutive SetRange requests:
     * - add all requests to a sorted list, store ID, selected, offset in ImGuiStorage.
     * - rewrite sorted storage a single time.
     */
    for req in ms_io.requests {
        if req.type_ == .SetAll {
            selection_basic_storage_clear(g, selection_basic_storage)
            if req.selected {
                runtime.array_reserve(&selection_basic_storage.storage.data, cast[usize](max(ms_io.items_count, 0)))
                size_before_amends :: cast[i32](selection_basic_storage.storage.data.count)
                for idx in 0..<ms_io.items_count {
                    im_gui_selection_basic_storage_batch_set_item_selected(
                        selection_basic_storage,
                        selection_basic_storage_get_storage_id_from_index(selection_basic_storage, idx),
                        req.selected,
                        size_before_amends,
                        selection_basic_storage.selection_order
                    )
                    selection_basic_storage.selection_order += 1
                }
                im_gui_selection_basic_storage_batch_finish(selection_basic_storage, req.selected, size_before_amends)
            }
        }
        else if req.type_ == .SetRange {
            selection_changes :: cast[i32](req.range_last_item) - cast[i32](req.range_first_item) + 1
            /*
             * ImGuiContext& g = *GImGui; IMGUI_DEBUG_LOG_SELECTION("Req %d/%d: set %d to %d\n",
             * ms_io->Requests.index_from_ptr(&req), ms_io->Requests.Size, selection_changes, req.Selected);
             */
            if selection_changes == 1 || selection_changes < selection_basic_storage.size / 100 {
                /*
                 * Multiple sorted insertion + copy likely to be faster.
                 * Technically we could do a single copy with a little more work (sort sequential SetRange requests)
                 */
                for idx in cast[i32](req.range_first_item)..=cast[i32](req.range_last_item) {
                    selection_basic_storage_set_item_selected(
                        selection_basic_storage,
                        selection_basic_storage_get_storage_id_from_index(selection_basic_storage, idx),
                        req.selected
                    )
                }
            }
            else {
                /*
                 * Append insertion + single sort likely be faster.
                 * Use req.RangeDirection to set order field so that Shift+Clicking from 1 to 5 is different than
                 * Shift+Clicking from 5 to 1
                 */
                size_before_amends :: cast[i32](selection_basic_storage.storage.data.count)
                selection_order := selection_basic_storage.selection_order
                if req.range_direction < 0 {
                    selection_order += selection_changes - 1
                }
                for idx in cast[i32](req.range_first_item)..=cast[i32](req.range_last_item) {
                    im_gui_selection_basic_storage_batch_set_item_selected(
                        selection_basic_storage,
                        selection_basic_storage_get_storage_id_from_index(selection_basic_storage, idx),
                        req.selected,
                        size_before_amends,
                        selection_order
                    )
                    selection_order += cast[i32](req.range_direction)
                }
                if req.selected {
                    selection_basic_storage.selection_order += selection_changes
                }
                im_gui_selection_basic_storage_batch_finish(selection_basic_storage, req.selected, size_before_amends)
            }
        }
    }
}

/*
 * Apply requests coming from BeginMultiSelect() and EndMultiSelect().
 * We also pull 'ms_io->ItemsCount' as passed for BeginMultiSelect() for consistency with ImGuiSelectionBasicStorage
 * This makes no assumption about underlying storage.
 */
/**
 * Apply selection requests by using AdapterSetItemSelected() calls
 *
 * @param selection_external_storage Its adapter_set_item_selected must be set.
 * @param ms_io The requests; a SetAll goes over its items_count items.
 */
selection_external_storage_apply_requests :: fn(
    g : ptr[mut ImGuiContext],
    selection_external_storage : ptr[mut ImGuiSelectionExternalStorage],
    ms_io : ptr[mut ImGuiMultiSelectIO]
) {
    assert(selection_external_storage.adapter_set_item_selected != null, "AdapterSetItemSelected")
    adapter :: selection_external_storage.adapter_set_item_selected or_else intrinsics.trap()
    for req in ms_io.requests {
        if req.type_ == .SetAll {
            for idx in 0..<ms_io.items_count {
                adapter(selection_external_storage, idx, req.selected)
            }
        }
        if req.type_ == .SetRange {
            for idx in cast[i32](req.range_first_item)..=cast[i32](req.range_last_item) {
                adapter(selection_external_storage, idx, req.selected)
            }
        }
    }
}
