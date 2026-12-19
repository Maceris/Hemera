package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ID STACK
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_ID_STACK_PORTED :: false

// [SECTION] ID STACK

/** ImGuiWindow::GetID: a label's ID, within the window's ID stack. */
window_get_id :: fn(window : ptr[ImGuiWindow], label : string) -> ImGuiID {
    count :: window.id_stack.count
    seed :: if count > 0 { window.id_stack[count - 1] } else { cast[ImGuiID](0) }
    return im_hash_str(label, seed)
}

window_get_id_ptr :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], ptr : rawptr) -> ImGuiID {
    not_ported("ImGuiWindow::GetID isn't ported")
}

window_get_id_int :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow], n : i32) -> ImGuiID {
    not_ported("ImGuiWindow::GetID isn't ported")
}

/*
 * This is only used in rare/specific situations to manufacture an ID out of nowhere.
 * FIXME: Consider instead storing last non-zero ID + count of successive zero-ID, and combine those?
 */
window_get_id_from_pos :: fn(window : ptr[mut ImGuiWindow], p_abs : ImVec2) -> ImGuiID {
    not_ported("ImGuiWindow::GetIDFromPos isn't ported")
}

// "
window_get_id_from_rectangle :: fn(window : ptr[mut ImGuiWindow], r_abs : ImRect) -> ImGuiID {
    not_ported("ImGuiWindow::GetIDFromRectangle isn't ported")
}

/** PushID: IDs from here hashed within a label's. */
push_id :: fn(g : ptr[mut ImGuiContext], label : string) {
    window :: get_current_window(g)
    array_add(&window.id_stack, window_get_id(window, label))
}

push_id_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr) {
    not_ported("PushID isn't ported")
}

push_id_int :: fn(g : ptr[mut ImGuiContext], int_id : i32) {
    not_ported("PushID isn't ported")
}

// Push a given id value ignoring the ID stack as a seed.
push_override_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    not_ported("PushOverrideID isn't ported")
}

/*
 * Helper to avoid a common series of PushOverrideID -> GetID() -> PopID() call
 * (note that when using this pattern, ID Stack Tool will tend to not display the intermediate stack level.
 * for that to work we would need to do PushOverrideID() -> ItemAdd() -> PopID() which would alter widget code a little
 * more)
 */
get_id_with_seed :: fn(g : ptr[mut ImGuiContext], str : string, seed : ImGuiID) -> ImGuiID {
    not_ported("GetIDWithSeed isn't ported")
}

get_id_with_seed_int :: fn(g : ptr[mut ImGuiContext], n : i32, seed : ImGuiID) -> ImGuiID {
    not_ported("GetIDWithSeed isn't ported")
}

/** PopID. */
pop_id :: fn(g : ptr[mut ImGuiContext]) {
    _ = runtime.pop(&get_current_window(g).id_stack)
}

get_id :: fn(g : ptr[mut ImGuiContext], str_id : string) -> ImGuiID {
    not_ported("GetID isn't ported")
}

get_id_ptr :: fn(g : ptr[mut ImGuiContext], ptr_id : rawptr) -> ImGuiID {
    not_ported("GetID isn't ported")
}

get_id_int :: fn(g : ptr[mut ImGuiContext], int_id : i32) -> ImGuiID {
    not_ported("GetID isn't ported")
}
