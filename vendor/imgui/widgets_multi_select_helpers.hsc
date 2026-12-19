package imgui

/*
 * Ported from Dear ImGui's imgui_widgets.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in
 * LICENSE.txt.
 *
 * imgui_widgets.cpp's section Widgets: Multi-Select helpers
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
WIDGETS_MULTI_SELECT_HELPERS_PORTED :: false

// [SECTION] Widgets: Multi-Select helpers

/** Clear selection */
selection_basic_storage_clear :: fn(
    g : ptr[mut ImGuiContext],
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage]
) {
    not_ported("ImGuiSelectionBasicStorage::Clear isn't ported")
}

/** Swap two selections */
selection_basic_storage_swap :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    r : ptr[mut ImGuiSelectionBasicStorage]
) {
    not_ported("ImGuiSelectionBasicStorage::Swap isn't ported")
}

/** Query if an item id is in selection. */
selection_basic_storage_contains :: fn(
    selection_basic_storage : ptr[ImGuiSelectionBasicStorage],
    id : ImGuiID
) -> bool {
    not_ported("ImGuiSelectionBasicStorage::Contains isn't ported")
}

pair_comparer_by_value_int :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("PairComparerByValueInt isn't ported")
}

/*
 * GetNextSelectedItem() is an abstraction allowing us to change our underlying actual storage system without impacting
 * user. (e.g. store unselected vs compact down, compact down on demand, use raw ImVector<ImGuiID> instead of
 * ImGuiStorage...)
 */
/** Iterate selection with 'void* it = NULL; ImGuiID id; while (selection.GetNextSelectedItem(&it, &id)) { ... }' */
selection_basic_storage_get_next_selected_item :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    opaque_it : ptr[mut rawptr],
    out_id : ptr[mut ImGuiID]
) -> bool {
    not_ported("ImGuiSelectionBasicStorage::GetNextSelectedItem isn't ported")
}

/** Add/remove an item from selection (generally done by ApplyRequests() function) */
selection_basic_storage_set_item_selected :: fn(
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    id : ImGuiID,
    selected : bool
) {
    not_ported("ImGuiSelectionBasicStorage::SetItemSelected isn't ported")
}

// Optimized for batch edits (with same value of 'selected')
im_gui_selection_basic_storage_batch_set_item_selected :: fn(
    selection : ptr[mut ImGuiSelectionBasicStorage],
    id : ImGuiID,
    selected : bool,
    size_before_amends : i32,
    selection_order : i32
) {
    not_ported("ImGuiSelectionBasicStorage_BatchSetItemSelected isn't ported")
}

im_gui_selection_basic_storage_batch_finish :: fn(
    selection : ptr[mut ImGuiSelectionBasicStorage],
    selected : bool,
    size_before_amends : i32
) {
    not_ported("ImGuiSelectionBasicStorage_BatchFinish isn't ported")
}

/*
 * Apply requests coming from BeginMultiSelect() and EndMultiSelect().
 * - Enable 'Demo->Tools->Debug Log->Selection' to see selection requests as they happen.
 * - Honoring SetRange requests requires that you can iterate/interpolate between RangeFirstItem and RangeLastItem.
 * - In this demo we often submit indices to SetNextItemSelectionUserData() + store the same indices in persistent
 *   selection.
 * - Your code may do differently. If you store pointers or object IDs in ImGuiSelectionUserData you may need to perform
 * a lookup in order to have some way to iterate/interpolate between two items.
 * - A full-featured application is likely to allow search/filtering which is likely to lead to using indices
 * and constructing a view index <> object id/ptr data structure anyway.
 * WHEN YOUR APPLICATION SETTLES ON A CHOICE, YOU WILL PROBABLY PREFER TO GET RID OF THIS UNNECESSARY
 * 'ImGuiSelectionBasicStorage' INDIRECTION LOGIC. Notice that with the simplest adapter (using indices everywhere), all
 * functions return their parameters. The simplest implementation (using indices everywhere) would look like:
 * for (ImGuiSelectionRequest& req : ms_io->Requests)
 * {
 * if (req.Type == ImGuiSelectionRequestType_SetAll)    { Clear(); if (req.Selected) { for (int n = 0; n < items_count;
 * n++) { SetItemSelected(n, true); } } if (req.Type == ImGuiSelectionRequestType_SetRange)  { for (int n =
 * (int)ms_io->RangeFirstItem; n <= (int)ms_io->RangeLastItem; n++) { SetItemSelected(n, ms_io->Selected); } } }
 */
/**
 * Apply selection requests coming from BeginMultiSelect() and EndMultiSelect() functions. It uses 'items_count' passed
 * to BeginMultiSelect()
 */
selection_basic_storage_apply_requests :: fn(
    g : ptr[mut ImGuiContext],
    selection_basic_storage : ptr[mut ImGuiSelectionBasicStorage],
    ms_io : ptr[mut ImGuiMultiSelectIO]
) {
    not_ported("ImGuiSelectionBasicStorage::ApplyRequests isn't ported")
}

/*
 * Apply requests coming from BeginMultiSelect() and EndMultiSelect().
 * We also pull 'ms_io->ItemsCount' as passed for BeginMultiSelect() for consistency with ImGuiSelectionBasicStorage
 * This makes no assumption about underlying storage.
 */
/** Apply selection requests by using AdapterSetItemSelected() calls */
selection_external_storage_apply_requests :: fn(
    g : ptr[mut ImGuiContext],
    selection_external_storage : ptr[mut ImGuiSelectionExternalStorage],
    ms_io : ptr[mut ImGuiMultiSelectIO]
) {
    not_ported("ImGuiSelectionExternalStorage::ApplyRequests isn't ported")
}
