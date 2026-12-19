package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ImGuiStorage
 * Helper: Key->value storage
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_STORAGE_PORTED :: true

// [SECTION] ImGuiStorage

/**
 * ImLowerBound: std::lower_bound but without the bullshit. Upstream's takes and gives pointers; the port's gives the
 * index, as it has no pointer arithmetic.
 *
 * @param data The pairs, sorted by key.
 * @return The index of the first pair whose key isn't less than key, from 0 to data.count: data.count when every key
 *     is less.
 */
im_lower_bound :: fn(data : ImGuiStoragePair[], key : ImGuiID) -> usize {
    in_p : usize = 0
    count := data.count
    loop {
        count2 :: count >> 1
        mid :: in_p + count2
        // Bounds: in_p + count is at most data.count throughout, which the checks don't carry
        if mid >= data.count {
            return data.count
        }
        if data[mid].key < key {
            in_p = mid + 1
            count -= count2 + 1
        }
        else {
            count = count2
        }
    }
    while count > 0
    return min(in_p, data.count)
}

/*
 * We can't just do a subtraction because qsort uses signed integers and subtracting our ID doesn't play well with
 * that.
 */
pair_comparer_by_id :: fn(lhs : rawptr, rhs : rawptr) -> i32 {
    lhs_v :: cast[ptr[ImGuiStoragePair]](lhs).key
    rhs_v :: cast[ptr[ImGuiStoragePair]](rhs).key
    return if lhs_v > rhs_v { 1 } else if lhs_v < rhs_v { -1 } else { 0 }
}

/*
 * For quicker full rebuild of a storage (instead of an incremental one), you may add all your contents and then sort
 * once.
 */
storage_build_sort_by_key :: fn(storage : ptr[mut ImGuiStorage]) {
    im_qsort(
        cast[mut rawptr](runtime.resizable(&storage.data).data),
        storage.data.count,
        size_of(ImGuiStoragePair),
        pair_comparer_by_id
    )
}

storage_get_int :: fn(storage : ptr[ImGuiStorage], key : ImGuiID, default_val : i32 = 0) -> i32 {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        return default_val
    }
    return storage.data[it].val_i
}

storage_get_bool :: fn(storage : ptr[ImGuiStorage], key : ImGuiID, default_val : bool = false) -> bool {
    return storage_get_int(storage, key, if default_val { 1 } else { 0 }) != 0
}

storage_get_float :: fn(storage : ptr[ImGuiStorage], key : ImGuiID, default_val : f32 = 0.0) -> f32 {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        return default_val
    }
    return storage.data[it].val_f
}

/** default_val is NULL */
storage_get_void_ptr :: fn(storage : ptr[ImGuiStorage], key : ImGuiID) -> rawptr {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        return null
    }
    return storage.data[it].val_p
}

/*
 * References are only valid until a new value is added to the storage. Calling a Set***() function or a Get***Ref()
 * function invalidates the pointer.
 */
/** ImGuiStorage::GetIntRef: key's int, added with default_val where it isn't there. Never null, as upstream's. */
storage_get_int_ref :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, default_val : i32 = 0) -> ptr[mut i32] {
    return &storage_find_or_insert(storage, key, ImGuiStoragePairUnion.{val_i = default_val}).val_i
}

/** Upstream's bool* over the int's first byte, as here: a little-endian target's lowest. */
storage_get_bool_ref :: fn(
    storage : ptr[mut ImGuiStorage],
    key : ImGuiID,
    default_val : bool = false
) -> ptr[mut bool] {
    p :: storage_get_int_ref(storage, key, if default_val { 1 } else { 0 })
    return cast[ptr[mut bool]](cast[mut rawptr](p))
}

storage_get_float_ref :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, default_val : f32 = 0.0) -> ptr[mut f32] {
    return &storage_find_or_insert(storage, key, ImGuiStoragePairUnion.{val_f = default_val}).val_f
}

storage_get_void_ptr_ref :: fn(
    storage : ptr[mut ImGuiStorage],
    key : ImGuiID,
    default_val #escaping : rawptr = null
) -> ptr[mut rawptr] {
    return &storage_find_or_insert(storage, key, ImGuiStoragePairUnion.{val_p = default_val}).val_p
}

/**
 * Key's pair, inserted with value where it isn't there yet: upstream's
 * `if (it == end || it->key != key) it = Data.insert(it, ...)`. The port's own.
 *
 * @return The pair, good until the storage next changes.
 */
storage_find_or_insert :: fn(
    storage : ptr[mut ImGuiStorage],
    key : ImGuiID,
    value #escaping : ImGuiStoragePairUnion
) -> ptr[mut ImGuiStoragePair] {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        array_insert(&storage.data, it, ImGuiStoragePair.{key = key, union_ = value})
    }
    // Bounds: the pair is there now, found or inserted
    if it >= storage.data.count {
        runtime.assert(false, "ImGuiStorage: the pair wasn't inserted")
        intrinsics.trap()
    }
    return &storage.data[it]
}

/*
 * FIXME-OPT: Need a way to reuse the result of lower_bound when doing GetInt()/SetInt() - not too bad because it only
 * happens on explicit interaction (maximum one a frame)
 */
storage_set_int :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : i32) {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        array_insert(&storage.data, it, ImGuiStoragePair.{key = key, union_ = ImGuiStoragePairUnion.{val_i = val}})
    }
    else {
        storage.data[it].val_i = val
    }
}

storage_set_bool :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : bool) {
    storage_set_int(storage, key, if val { 1 } else { 0 })
}

storage_set_float :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val : f32) {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        array_insert(&storage.data, it, ImGuiStoragePair.{key = key, union_ = ImGuiStoragePairUnion.{val_f = val}})
    }
    else {
        storage.data[it].val_f = val
    }
}

storage_set_void_ptr :: fn(storage : ptr[mut ImGuiStorage], key : ImGuiID, val #escaping : rawptr) {
    it :: im_lower_bound(storage.data, key)
    if it >= storage.data.count || storage.data[it].key != key {
        array_insert(&storage.data, it, ImGuiStoragePair.{key = key, union_ = ImGuiStoragePairUnion.{val_p = val}})
    }
    else {
        storage.data[it].val_p = val
    }
}

storage_set_all_int :: fn(storage : ptr[mut ImGuiStorage], val : i32) {
    for &pair in storage.data {
        pair.val_i = val
    }
}
