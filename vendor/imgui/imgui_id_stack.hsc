package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ID STACK.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_ID_STACK_PORTED :: true

// [SECTION] ID STACK

/*
 * This is one of the very rare legacy case where we use ImGuiWindow methods,
 * it should ideally be flattened at some point but it's been used a lots by widgets.
 */
/**
 * ImGuiWindow::GetID: a string's ID, hashed with the window's ID stack's top as the seed.
 *
 * @param window The window, whose ID stack isn't empty (Begin pushes its ID).
 * @param str The string; a "###" in it starts the hash again from the seed, as im_hash_str does.
 * @return The ID; g.debug_hook_id_info_id matching it calls the ID stack tool's hook.
 */
window_get_id :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], str : string) -> ImGuiID {
    seed :: runtime.peek(window.id_stack[..])
    id :: im_hash_str(str, seed)
    if g.debug_hook_id_info_id == id {
        bytes :: string_bytes(str)
        debug_hook_id_info(g, id, .String, cast[rawptr](bytes.data), cast[rawptr](bytes.data) + bytes.count)
    }
    return id
}

/** The bytes in a pointer, which window_get_id_ptr hashes, as upstream's sizeof(void*). */
POINTER_SIZE :: size_of(rawptr)

/**
 * ImGuiWindow::GetID(const void*): a pointer's ID, its address hashed with the window's ID stack's top as the seed.
 *
 * @param window The window, whose ID stack isn't empty.
 * @param ptr The pointer, only its address is read; may be null.
 */
window_get_id_ptr :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], ptr : rawptr) -> ImGuiID {
    seed :: runtime.peek(window.id_stack[..])
    bytes :: bit_cast[u8[POINTER_SIZE]](ptr)
    id :: im_hash_data(bytes[..], seed)
    if g.debug_hook_id_info_id == id {
        debug_hook_id_info(g, id, .Pointer, ptr, null)
    }
    return id
}

/**
 * ImGuiWindow::GetID(int): an integer's ID, its 4 bytes hashed with the window's ID stack's top as the seed.
 *
 * @param window The window, whose ID stack isn't empty.
 */
window_get_id_int :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], n : i32) -> ImGuiID {
    seed :: runtime.peek(window.id_stack[..])
    bytes :: bit_cast[u8[4]](n)
    id :: im_hash_data(bytes[..], seed)
    if g.debug_hook_id_info_id == id {
        debug_hook_id_info(g, id, .S32, cast[rawptr](cast[uintptr](cast[int](n))), null)
    }
    return id
}

/*
 * This is only used in rare/specific situations to manufacture an ID out of nowhere.
 * FIXME: Consider instead storing last non-zero ID + count of successive zero-ID, and combine those?
 */
/** ImGuiWindow::GetIDFromPos: an ID from a position, relative to the window, hashed with the ID stack's top. */
window_get_id_from_pos :: fn(window : ptr[mut ImGuiWindow], p_abs : ImVec2) -> ImGuiID {
    seed :: runtime.peek(window.id_stack[..])
    p_rel :: window_pos_abs_to_rel(window, p_abs)
    bytes :: bit_cast[u8[8]](p_rel)
    id :: im_hash_data(bytes[..], seed)
    return id
}

// "
/** ImGuiWindow::GetIDFromRectangle: an ID from a rectangle, relative to the window, hashed with the ID stack's top. */
window_get_id_from_rectangle :: fn(window : ptr[mut ImGuiWindow], r_abs : ImRect) -> ImGuiID {
    seed :: runtime.peek(window.id_stack[..])
    r_rel :: window_rect_abs_to_rel(window, r_abs)
    bytes :: bit_cast[u8[16]](r_rel)
    id :: im_hash_data(bytes[..], seed)
    return id
}

/** PushID: a string's ID pushed on the current window's ID stack, the seed of the IDs after it until PopID. */
push_id :: fn(g : ptr[mut ImGuiContext], str_id : string) {
    window :: current_window_must(g)
    id :: window_get_id(g, window, str_id)
    array_add(&window.id_stack, id)
}

/** PushID(const void*): a pointer's ID pushed on the current window's ID stack. */
push_id_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr) {
    window :: current_window_must(g)
    id :: window_get_id_ptr(g, window, ptr_id)
    array_add(&window.id_stack, id)
}

/** PushID(int): an integer's ID pushed on the current window's ID stack. */
push_id_int :: fn(g : ptr[mut ImGuiContext], int_id : i32) {
    window :: current_window_must(g)
    id :: window_get_id_int(g, window, int_id)
    array_add(&window.id_stack, id)
}

// Push a given id value ignoring the ID stack as a seed.
/** PushOverrideID: an ID pushed on the current window's ID stack as it is, not hashed with the stack's top. */
push_override_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    window :: current_window_must(g)
    if g.debug_hook_id_info_id == id {
        debug_hook_id_info(g, id, .ID, null, null)
    }
    array_add(&window.id_stack, id)
}

/*
 * Helper to avoid a common series of PushOverrideID -> GetID() -> PopID() call
 * (note that when using this pattern, ID Stack Tool will tend to not display the intermediate stack level.
 * for that to work we would need to do PushOverrideID() -> ItemAdd() -> PopID() which would alter widget code a little
 * more)
 */
/** GetIDWithSeed: a string's ID hashed with the seed given, not the ID stack's top. */
get_id_with_seed :: fn(g : ptr[mut ImGuiContext], str : string, seed : ImGuiID) -> ImGuiID {
    id :: im_hash_str(str, seed)
    if g.debug_hook_id_info_id == id {
        bytes :: string_bytes(str)
        debug_hook_id_info(g, id, .String, cast[rawptr](bytes.data), cast[rawptr](bytes.data) + bytes.count)
    }
    return id
}

/** GetIDWithSeed(int, seed): an integer's ID hashed with the seed given, not the ID stack's top. */
get_id_with_seed_int :: fn(g : ptr[mut ImGuiContext], n : i32, seed : ImGuiID) -> ImGuiID {
    bytes :: bit_cast[u8[4]](n)
    id :: im_hash_data(bytes[..], seed)
    if g.debug_hook_id_info_id == id {
        debug_hook_id_info(g, id, .S32, cast[rawptr](cast[uintptr](cast[int](n))), null)
    }
    return id
}

/** PopID: the current window's ID stack's top taken off; an error (ErrorLog) when only the window's own ID is left. */
pop_id :: fn(g : ptr[mut ImGuiContext]) {
    window :: current_window_must(g)
    if !(window.id_stack.count > 1) {
        if error_log(g, "Calling PopID() too many times!") {
            assert(false, "Calling PopID() too many times!")
        }
        return void
    }
    _ = runtime.pop(&window.id_stack)
}

/** GetID: a string's ID in the current window, as the next item labelled with it would have. */
get_id :: fn(g : ptr[mut ImGuiContext], str_id : string) -> ImGuiID {
    window :: current_window_must(g)
    return window_get_id(g, window, str_id)
}

/** GetID(const void*): a pointer's ID in the current window. */
get_id_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr) -> ImGuiID {
    window :: current_window_must(g)
    return window_get_id_ptr(g, window, ptr_id)
}

/** GetID(int): an integer's ID in the current window. */
get_id_int :: fn(g : ptr[mut ImGuiContext], int_id : i32) -> ImGuiID {
    window :: current_window_must(g)
    return window_get_id_int(g, window, int_id)
}
