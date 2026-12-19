package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section ITEM SUBMISSION
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_ITEM_SUBMISSION_PORTED :: false

// [SECTION] ITEM SUBMISSION

/*
 * Code not using ItemAdd() may need to call this manually otherwise ActiveId will be cleared. In IMGUI_VERSION_NUM <
 * 18717 this was called by GetID().
 */
/** KeepAliveID: an active ID's item was seen this frame. */
keep_alive_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) {
    if g.active_id == id {
        g.active_id_is_alive = id
    }
}

/** ItemAdd: an item's rectangle and ID recorded; false when it's clipped, and needn't be drawn. */
item_add :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    window :: get_current_window(g)
    g.last_item_data = ImGuiLastItemData.{id = id, rect = bb}
    if id != 0 {
        keep_alive_id(g, id)
    }
    if !rect_overlaps(bb, window.clip_rect) {
        if id == 0 || (id != g.active_id && id != g.active_id_previous_frame) {
            return false
        }
    }
    return true
}
