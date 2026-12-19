package imgui

/*
 * The port's own, for the time between waves: upstream's ButtonBehavior signature (out-pointers and flags) over the
 * spike's button_behavior, so TreeNodeBehavior, Selectable and PlotEx call it as upstream does. When Widgets: Main's
 * ButtonBehavior lands, rename the calls to button_behavior (grep button_behavior_flags) and delete this file.
 */

/**
 * ButtonBehavior(bb, id, out_hovered, out_held, flags), over the spike's: only ImGuiButtonFlags_PressedOnClick is
 * told apart (pressed on the click itself); every other flag presses on release, as the spike does.
 *
 * @param out_hovered Set to whether it's hovered; null to leave out.
 * @param out_held Set to whether it's held; null to leave out.
 * @return Whether it was pressed this frame.
 */
button_behavior_flags :: fn(
    g : ptr[mut ImGuiContext],
    bb : ImRect,
    id : ImGuiID,
    out_hovered : ptr[mut bool]?,
    out_held : ptr[mut bool]?,
    flags : ImGuiButtonFlags = 0
) -> bool {
    state :: button_behavior(g, bb, id)
    match out_hovered {
        case Some(h) => {
            h^ = state.hovered
        }
        case None => {}
    }
    match out_held {
        case Some(h) => {
            h^ = state.held
        }
        case None => {}
    }
    if (flags & ImGuiButtonFlags_PressedOnClick) != 0 {
        return state.hovered && g.io.mouse_clicked[0]
    }
    return state.pressed
}
