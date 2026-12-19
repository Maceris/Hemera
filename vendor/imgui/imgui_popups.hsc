package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section POPUPS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_POPUPS_PORTED :: false

// [SECTION] POPUPS

// Supported flags: ImGuiPopupFlags_AnyPopupId, ImGuiPopupFlags_AnyPopupLevel
is_popup_open_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("IsPopupOpen isn't ported")
}

is_popup_open :: fn(g : ptr[mut ImGuiContext], str_id : string, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("IsPopupOpen isn't ported")
}

// Also see FindBlockingModal(NULL)
get_top_most_popup_modal :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    not_ported("GetTopMostPopupModal isn't ported")
}

// See Demo->Stacked Modal to confirm what this is for.
get_top_most_and_visible_popup_modal :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiWindow]? {
    not_ported("GetTopMostAndVisiblePopupModal isn't ported")
}

/*
 * When a modal popup is open, newly created windows that want focus (i.e. are not popups and do not specify
 * ImGuiWindowFlags_NoFocusOnAppearing) should be positioned behind that modal window, unless the window was created
 * inside the modal begin-stack. In case of multiple stacked modals newly created window honors begin stack order and
 * does not go below its own modal parent.
 * - WindowA            // FindBlockingModal() returns Modal1
 * - WindowB          //                  .. returns Modal1
 * - Modal1           //                  .. returns Modal2
 * - WindowC       //                  .. returns Modal2
 * - WindowD   //                  .. returns Modal2
 * - Modal2    //                  .. returns Modal2
 * - WindowE //                  .. returns NULL
 * Notes:
 * - FindBlockingModal(NULL) == NULL is generally equivalent to GetTopMostPopupModal() == NULL.
 * Only difference is here we check for ->Active/WasActive but it may be unnecessary.
 */
find_blocking_modal :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]?) -> ptr[mut ImGuiWindow]? {
    not_ported("FindBlockingModal isn't ported")
}

open_popup :: fn(g : ptr[mut ImGuiContext], str_id : string, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("OpenPopup isn't ported")
}

open_popup_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("OpenPopup isn't ported")
}

/*
 * Mark popup as open (toggle toward open state).
 * - Return true when the popup is toggled open, which allows you to capture local state if needed.
 * You may also call IsWindowAppearing() inside the later BeginPopup() scope if you need to prepare/compute data for the
 * popup.
 * - Popups are closed when user click outside, or activate a pressable item, or CloseCurrentPopup() is called within a
 *   BeginPopup()/EndPopup() block.
 * - Popup identifiers are relative to the current ID-stack (so OpenPopup and BeginPopup needs to be at the same level).
 * - One open popup per level of the popup hierarchy (NB: when assigning we reset the Window member of ImGuiPopupRef to
 *   NULL).
 */
open_popup_ex :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("OpenPopupEx isn't ported")
}

/*
 * When popups are stacked, clicking on a lower level popups puts focus back to it and close popups above it.
 * This function closes any popups that are over 'ref_window'.
 */
close_popups_over_window :: fn(
    g : ptr[mut ImGuiContext],
    ref_window : ptr[mut ImGuiWindow]?,
    restore_focus_to_window_under_popup : bool
) {
    not_ported("ClosePopupsOverWindow isn't ported")
}

close_popups_except_modals :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ClosePopupsExceptModals isn't ported")
}

close_popup_to_level :: fn(g : ptr[mut ImGuiContext], remaining : i32, restore_focus_to_window_under_popup : bool) {
    not_ported("ClosePopupToLevel isn't ported")
}

// Close the popup we have begin-ed into.
close_current_popup :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("CloseCurrentPopup isn't ported")
}

// Attention! BeginPopup() adds default flags when calling BeginPopupEx()!
begin_popup_ex :: fn(g : ptr[mut ImGuiContext], id : ImGuiID, extra_window_flags : ImGuiWindowFlags) -> bool {
    not_ported("BeginPopupEx isn't ported")
}

begin_popup_menu_ex :: fn(
    g : ptr[mut ImGuiContext],
    id : ImGuiID,
    label : string,
    extra_window_flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginPopupMenuEx isn't ported")
}

begin_popup :: fn(g : ptr[mut ImGuiContext], str_id : string, flags : ImGuiWindowFlags) -> bool {
    not_ported("BeginPopup isn't ported")
}

/*
 * If 'p_open' is specified for a modal popup window, the popup will have a regular close button which will close the
 * popup. Note that popup visibility status is owned by Dear ImGui (and manipulated with e.g. OpenPopup).
 * - *p_open set back to false in BeginPopupModal() when popup is not open.
 * - if you set *p_open to false before calling BeginPopupModal(), it will close the popup.
 */
begin_popup_modal :: fn(
    g : ptr[mut ImGuiContext],
    name : string,
    p_open : ptr[mut bool],
    flags : ImGuiWindowFlags
) -> bool {
    not_ported("BeginPopupModal isn't ported")
}

end_popup :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndPopup isn't ported")
}

get_mouse_button_from_popup_flags :: fn(flags : ImGuiPopupFlags) -> ImGuiMouseButton {
    not_ported("GetMouseButtonFromPopupFlags isn't ported")
}

is_popup_open_request_for_item :: fn(g : ptr[mut ImGuiContext], popup_flags : ImGuiPopupFlags, id : ImGuiID) -> bool {
    not_ported("IsPopupOpenRequestForItem isn't ported")
}

is_popup_open_request_for_window :: fn(g : ptr[mut ImGuiContext], popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("IsPopupOpenRequestForWindow isn't ported")
}

/*
 * Helper to open a popup if mouse button is released over the item
 * - This is essentially the same as BeginPopupContextItem() but without the trailing BeginPopup()
 */
open_popup_on_item_click :: fn(g : ptr[mut ImGuiContext], str_id : string, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("OpenPopupOnItemClick isn't ported")
}

/*
 * This is a helper to handle the simplest case of associating one named popup to one given widget.
 * - To create a popup associated to the last item, you generally want to pass a NULL value to str_id.
 * - To create a popup with a specific identifier, pass it in str_id.
 * - This is useful when using BeginPopupContextItem() on an item which doesn't have an identifier, e.g. a Text() call.
 * - This is useful when multiple code locations may want to manipulate/open the same popup, given an explicit id.
 * - You may want to handle the whole on user side if you have specific needs (e.g. tweaking IsItemHovered()
 *   parameters).
 * This is essentially the same as:
 * id = str_id ? GetID(str_id) : GetItemID();
 * OpenPopupOnItemClick(str_id, ImGuiPopupFlags_MouseButtonRight);
 * return BeginPopup(id);
 * Which is essentially the same as:
 * id = str_id ? GetID(str_id) : GetItemID();
 * if (IsItemHovered() && IsMouseReleased(ImGuiMouseButton_Right))
 * OpenPopup(id);
 * return BeginPopup(id);
 * The main difference being that this is tweaked to avoid computing the ID twice.
 */
begin_popup_context_item :: fn(g : ptr[mut ImGuiContext], str_id : string, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("BeginPopupContextItem isn't ported")
}

begin_popup_context_window :: fn(g : ptr[mut ImGuiContext], str_id : string, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("BeginPopupContextWindow isn't ported")
}

begin_popup_context_void :: fn(g : ptr[mut ImGuiContext], str_id : string, popup_flags : ImGuiPopupFlags) -> bool {
    not_ported("BeginPopupContextVoid isn't ported")
}

/*
 * r_avoid = the rectangle to avoid (e.g. for tooltip it is a rectangle around the mouse cursor which we want to avoid.
 * for popups it's a small point around the cursor.) r_outer = the visible area rectangle, minus safe area padding. If
 * our popup size won't fit because of safe area padding we ignore it. (r_outer is usually equivalent to the viewport
 * rectangle minus padding, but when multi-viewports are enabled and monitor information are available, it may represent
 * the entire platform monitor from the frame of reference of the current viewport. this allows us to have
 * tooltips/popups displayed out of the parent viewport.)
 */
find_best_window_pos_for_popup_ex :: fn(
    ref_pos : ImVec2,
    size : ImVec2,
    last_dir : ptr[mut ImGuiDir],
    r_outer : ImRect,
    r_avoid : ImRect,
    policy : ImGuiPopupPositionPolicy
) -> ImVec2 {
    not_ported("FindBestWindowPosForPopupEx isn't ported")
}

// Note that this is used for popups, which can overlap the non work-area of individual viewports.
get_popup_allowed_extent_rect :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImRect {
    not_ported("GetPopupAllowedExtentRect isn't ported")
}

find_best_window_pos_for_popup :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> ImVec2 {
    not_ported("FindBestWindowPosForPopup isn't ported")
}
