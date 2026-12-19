package imgui

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section WINDOW FOCUS
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_WINDOW_FOCUS_PORTED :: false

// [SECTION] WINDOW FOCUS

set_window_focus :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetWindowFocus isn't ported")
}

set_window_focus_str :: fn(g : ptr[mut ImGuiContext], name : string) {
    not_ported("SetWindowFocus isn't ported")
}

set_next_window_focus :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetNextWindowFocus isn't ported")
}

// Similar to IsWindowHovered()
is_window_focused :: fn(g : ptr[mut ImGuiContext], flags : ImGuiFocusedFlags) -> bool {
    not_ported("IsWindowFocused isn't ported")
}

find_window_focus_index :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> i32 {
    not_ported("FindWindowFocusIndex isn't ported")
}

update_window_in_focus_order_list :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    just_created : bool,
    new_flags : ImGuiWindowFlags
) {
    not_ported("UpdateWindowInFocusOrderList isn't ported")
}

bring_window_to_focus_front :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("BringWindowToFocusFront isn't ported")
}

/*
 * Note technically focus related but rather adjacent and close to BringWindowToFocusFront()
 * FIXME-FOCUS: Could opt-in/opt-out enable modal check like in FocusWindow().
 */
bring_window_to_display_front :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("BringWindowToDisplayFront isn't ported")
}

bring_window_to_display_back :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    not_ported("BringWindowToDisplayBack isn't ported")
}

bring_window_to_display_behind :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow],
    behind_window : ptr[mut ImGuiWindow]
) {
    not_ported("BringWindowToDisplayBehind isn't ported")
}

find_window_display_index :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) -> i32 {
    not_ported("FindWindowDisplayIndex isn't ported")
}

// Moving window to front of display and set focus (which happens to be back of our sorted list)
/** FocusWindow: a window to the front, and the one keyboard input would go to. */
focus_window :: fn(g : ptr[mut ImGuiContext], window #escaping : ptr[mut ImGuiWindow]) {
    g.nav_window = window
    for i in 0..<g.windows.count {
        if g.windows[i] == window {
            // To the back of the list, the front of the display
            at := i
            loop {
                if at + 1 < g.windows.count {
                    g.windows[at] = g.windows[at + 1]
                }
                at += 1
            }
            while at + 1 < g.windows.count
            g.windows[g.windows.count - 1] = window
            return void
        }
    }
}

focus_top_most_window_under_one :: fn(
    g : ptr[mut ImGuiContext],
    under_this_window : ptr[mut ImGuiWindow],
    ignore_window : ptr[mut ImGuiWindow],
    filter_viewport : ptr[mut ImGuiViewport],
    flags : ImGuiFocusRequestFlags
) {
    not_ported("FocusTopMostWindowUnderOne isn't ported")
}
