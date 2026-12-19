package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section DRAG AND DROP
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_DRAG_AND_DROP_PORTED :: false

// [SECTION] DRAG AND DROP

is_drag_drop_active :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsDragDropActive isn't ported")
}

clear_drag_drop :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("ClearDragDrop isn't ported")
}

begin_tooltip_hidden :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginTooltipHidden isn't ported")
}

/*
 * When this returns true you need to: a) call SetDragDropPayload() exactly once, b) you may render the payload
 * visual/description, c) call EndDragDropSource() If the item has an identifier:
 * - This assume/require the item to be activated (typically via ButtonBehavior).
 * - Therefore if you want to use this with a mouse button other than left mouse button, it is up to the item itself to
 *   activate with another button.
 * - We then pull and use the mouse button that was used to activate the item and use it to carry on the drag.
 * If the item has no identifier:
 * - Currently always assume left mouse button.
 */
begin_drag_drop_source :: fn(g : ptr[mut ImGuiContext], flags : ImGuiDragDropFlags) -> bool {
    not_ported("BeginDragDropSource isn't ported")
}

end_drag_drop_source :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndDragDropSource isn't ported")
}

// Use 'cond' to choose to submit payload on drag start or every frame
set_drag_drop_payload :: fn(
    g : ptr[mut ImGuiContext],
    type_ : string,
    data : rawptr,
    data_size : usize,
    cond : ImGuiCond
) -> bool {
    not_ported("SetDragDropPayload isn't ported")
}

begin_drag_drop_target_custom :: fn(g : ptr[mut ImGuiContext], bb : ImRect, id : ImGuiID) -> bool {
    not_ported("BeginDragDropTargetCustom isn't ported")
}

/*
 * Typical usage would be:
 * if (!ImGui::IsWindowHovered(ImGuiHoveredFlags_AnyWindow | ImGuiHoveredFlags_AllowWhenBlockedByActiveItem))
 * if (ImGui::BeginDragDropTargetViewport(ImGui::GetMainViewport(), NULL))
 * But we are leaving the hover test to the caller for maximum flexibility.
 */
begin_drag_drop_target_viewport :: fn(
    g : ptr[mut ImGuiContext],
    viewport : ptr[mut ImGuiViewport],
    p_bb : ptr[ImRect]
) -> bool {
    not_ported("BeginDragDropTargetViewport isn't ported")
}

/*
 * We don't use BeginDragDropTargetCustom() and duplicate its code because:
 * 1) we use LastItemData's ImGuiItemStatusFlags_HoveredRect which handles items that push a temporarily clip rectangle
 * in their code. Calling BeginDragDropTargetCustom(LastItemRect) would not handle them. 2) and it's faster. as this
 * code may be very frequently called, we want to early out as fast as we can. Also note how the HoveredWindow test is
 * positioned differently in both functions (in both functions we optimize for the cheapest early out case)
 */
begin_drag_drop_target :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("BeginDragDropTarget isn't ported")
}

is_drag_drop_payload_being_accepted :: fn(g : ptr[mut ImGuiContext]) -> bool {
    not_ported("IsDragDropPayloadBeingAccepted isn't ported")
}

accept_drag_drop_payload :: fn(
    g : ptr[mut ImGuiContext],
    type_ : string,
    flags : ImGuiDragDropFlags
) -> ptr[ImGuiPayload]? {
    not_ported("AcceptDragDropPayload isn't ported")
}

// FIXME-STYLE FIXME-DRAGDROP: Settle on a proper default visuals for drop target.
render_drag_drop_target_rect_for_item :: fn(g : ptr[mut ImGuiContext], bb : ImRect) {
    not_ported("RenderDragDropTargetRectForItem isn't ported")
}

render_drag_drop_target_rect_for_viewport :: fn(g : ptr[mut ImGuiContext], viewport_id : ImGuiID, bb : ImRect) {
    not_ported("RenderDragDropTargetRectForViewport isn't ported")
}

render_drag_drop_target_rect_ex :: fn(
    g : ptr[mut ImGuiContext],
    draw_list : ptr[mut ImDrawList],
    bb : ImRect,
    rounding : f32
) {
    not_ported("RenderDragDropTargetRectEx isn't ported")
}

get_drag_drop_payload :: fn(g : ptr[mut ImGuiContext]) -> ptr[ImGuiPayload]? {
    not_ported("GetDragDropPayload isn't ported")
}

end_drag_drop_target :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("EndDragDropTarget isn't ported")
}
