package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiStorage
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_STORAGE_PORTED :: false

// [SECTION] ImGuiStorage

// std::lower_bound but without the bullshit
im_lower_bound :: fn(
    in_begin : ptr[mut ImGuiStoragePair],
    in_end : ptr[mut ImGuiStoragePair],
    key : ImGuiID
) -> ptr[mut ImGuiStoragePair]? {
    not_ported("ImLowerBound isn't ported")
}

pair_comparer_by_id :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    not_ported("PairComparerByID isn't ported")
}

/*
 * For quicker full rebuild of a storage (instead of an incremental one), you may add all your contents and then sort
 * once.
 */
storage_build_sort_by_key :: fn(storage : ptr[mut ImGuiStorage]) {
    not_ported("ImGuiStorage::BuildSortByKey isn't ported")
}

storage_get_int :: fn(storage : ptr[ImGuiStorage], key : ImGuiID, default_val : i32 = 0) -> i32 {
    not_ported("ImGuiStorage::GetInt isn't ported")
}

storage_get_bool :: fn(storage : ptr[ImGuiStorage], key : ImGuiID, default_val : bool = false) -> bool {
    not_ported("ImGuiStorage::GetBool isn't ported")
}

storage_get_float :: fn(storage : ptr[ImGuiStorage], key : ImGuiID, default_val : f32 = 0.0) -> f32 {
    not_ported("ImGuiStorage::GetFloat isn't ported")
}

/** default_val is NULL */
storage_get_void_ptr :: fn(storage : ptr[ImGuiStorage], key : ImGuiID) -> rawptr {
    not_ported("ImGuiStorage::GetVoidPtr isn't ported")
}

/*
 * References are only valid until a new value is added to the storage. Calling a Set***() function or a Get***Ref()
 * function invalidates the pointer.
 */
storage_get_int_ref :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, default_val : i32 = 0) -> ptr[mut i32]? {
    not_ported("ImGuiStorage::GetIntRef isn't ported")
}

storage_get_bool_ref :: fn(
    storage : ptr[mut ImGuiStorage],
    key : ImGuiID,
    default_val : bool = false
) -> ptr[mut bool]? {
    not_ported("ImGuiStorage::GetBoolRef isn't ported")
}

storage_get_float_ref :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, default_val : f32 = 0.0) -> ptr[mut f32]? {
    not_ported("ImGuiStorage::GetFloatRef isn't ported")
}

storage_get_void_ptr_ref :: fn(
    storage : ptr[mut ImGuiStorage],
    key : ImGuiID,
    default_val : rawptr = null
) -> ptr[mut rawptr]? {
    not_ported("ImGuiStorage::GetVoidPtrRef isn't ported")
}

/*
 * FIXME-OPT: Need a way to reuse the result of lower_bound when doing GetInt()/SetInt() - not too bad because it only
 * happens on explicit interaction (maximum one a frame)
 */
storage_set_int :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : i32) {
    not_ported("ImGuiStorage::SetInt isn't ported")
}

storage_set_bool :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : bool) {
    not_ported("ImGuiStorage::SetBool isn't ported")
}

storage_set_float :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : f32) {
    not_ported("ImGuiStorage::SetFloat isn't ported")
}

storage_set_void_ptr :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : rawptr) {
    not_ported("ImGuiStorage::SetVoidPtr isn't ported")
}

storage_set_all_int :: fn(storage : ptr[mut ImGuiStorage], val : i32) {
    not_ported("ImGuiStorage::SetAllInt isn't ported")
}
