package imgui

import testing from "std:testing"

/*
 * Tests of the Tab Bars and Tab Items sections, upstream's behavior as the expectation: a window's tab bar driven by
 * the mouse through frames of test_fixtures.hsc's UiFixture.
 */

TAB_COUNT :: 8

/** A tab bar's state across frames, and what the last frame did. */
TabState :: struct {
    flags : ImGuiTabBarFlags = ImGuiTabBarFlags_Reorderable,
    /** How many tabs are submitted, and each one's p_open */
    count : usize = 3,
    open : bool[TAB_COUNT] = bool.[true, true, true, true, true, true, true, true],
    /** Whether the tabs have a close button */
    closable : bool = true,
    /** The tab begin_tab_item returned true for in the last frame, -1 for none */
    selected : i32 = -1,
    /** Where each tab was, in the last frame it was submitted */
    rects : ImRect[TAB_COUNT],
    tab_bar : ptr[mut ImGuiTabBar]?,
}

TAB_LABELS :: string.["Apple", "Banana", "Cherry", "Damson", "Elderberry", "Fig", "Grape", "Huckleberry"]

/** A frame of a window "Tabs" 300 wide, with a tab bar "TB" of state.count tabs. */
run_tab_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut TabState], mouse : ImVec2, down : bool) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "Tabs")
    state.selected = -1
    if begin_tab_bar(g, "TB", state.flags) {
        state.tab_bar = g.current_tab_bar
        for n in 0..<min(state.count, TAB_COUNT) {
            if !state.open[n] {
                continue
            }
            p_open : ptr[mut bool]? = if state.closable { &state.open[n] } else { null }
            visible :: begin_tab_item(g, TAB_LABELS[n], p_open)
            state.rects[n] = g.last_item_data.rect
            if visible {
                state.selected = cast[i32](n)
                text(g, TAB_LABELS[n])
                end_tab_item(g)
            }
        }
        end_tab_bar(g)
    }
    end(g)
    render(g)
}

/** A click: the mouse moved there, pressed in a frame, let go in the next. */
click_tab_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut TabState], at : ImVec2) {
    run_tab_frame(g, state, at, false)
    run_tab_frame(g, state, at, true)
    run_tab_frame(g, state, at, false)
}

/** The middle of a rectangle, on a whole pixel. */
tab_middle :: fn(r : ImRect) -> ImVec2 {
    return f32.[im_floor((r.min.x + r.max.x) * 0.5), im_floor((r.min.y + r.max.y) * 0.5)]
}

/** A tab bar's tab names, in its order, joined by spaces, into storage. */
tab_order :: fn(tab_bar : ptr[mut ImGuiTabBar], storage : mut u8[]) -> string {
    at : usize = 0
    for i in 0..<tab_bar.tabs.count {
        name :: string_bytes(tab_bar_get_tab_name(tab_bar, &tab_bar.tabs[i]))
        if i > 0 && at < storage.count {
            storage[at] = 0x20
            at += 1
        }
        for b in name {
            if at < storage.count {
                storage[at] = b
                at += 1
            }
        }
    }
    return string_of_bytes(storage[0..<at])
}

a_click_switches_tabs #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TabState.{}
    run_tab_frame(g, &state, NOWHERE, false)
    run_tab_frame(g, &state, NOWHERE, false)
    testing.expect_eq(t, state.selected, 0, "the first tab selected at first")
    testing.expect(t, state.rects[0].max.x <= state.rects[1].min.x, "Apple, then Banana to its right")
    testing.expect_eq(t, state.rects[0].min.y, state.rects[1].min.y, "on one line")

    click_tab_frame(g, &state, tab_middle(state.rects[2]))
    run_tab_frame(g, &state, NOWHERE, false)
    testing.expect_eq(t, state.selected, 2, "a click selects Cherry")
    tab_bar :: state.tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "the tab bar exists")
        }
    cherry :: tab_bar_find_tab_by_order(tab_bar, 2) or_else compute[ptr[mut ImGuiTabItem]] {
            return testing.require(t, false, "three tabs")
        }
    testing.expect_eq(t, tab_bar.selected_tab_id, cherry.id, "and the tab bar says so")
    testing.expect(t, is_tab_bar(tab_bar_find_by_id(g, tab_bar.id), tab_bar), "found by its ID")

    click_tab_frame(g, &state, tab_middle(state.rects[0]))
    run_tab_frame(g, &state, NOWHERE, false)
    testing.expect_eq(t, state.selected, 0, "and back to Apple")
    return .Ok
}

the_close_button_closes_a_tab #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TabState.{}
    run_tab_frame(g, &state, NOWHERE, false)
    run_tab_frame(g, &state, NOWHERE, false)
    click_tab_frame(g, &state, tab_middle(state.rects[1]))
    testing.expect_eq(t, state.selected, 1, "Banana selected")

    // The selected tab's close button is at its right, a font size square inside its frame padding
    bb :: state.rects[1]
    button_size :: g.font_size
    button :: f32.[
        bb.max.x - g.style.frame_padding.x - button_size * 0.5,
        bb.min.y + g.style.frame_padding.y + button_size * 0.5
    ]
    click_tab_frame(g, &state, f32.[im_floor(button.x), im_floor(button.y)])
    testing.expect(t, !state.open[1], "its close button clears its p_open")
    run_tab_frame(g, &state, NOWHERE, false)
    run_tab_frame(g, &state, NOWHERE, false)
    tab_bar :: state.tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "the tab bar exists")
        }
    storage : u8[64]
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Apple Cherry", "the closed tab gone from the bar")
    testing.expect(t, state.selected == 0 || state.selected == 2, "another tab selected")

    // Without p_open: no close button, so a click there only selects
    state.closable = false
    state.open[1] = true
    run_tab_frame(g, &state, NOWHERE, false)
    run_tab_frame(g, &state, NOWHERE, false)
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Apple Cherry Banana", "a reopened tab goes last")
    banana :: state.rects[1]
    click_tab_frame(g, &state, f32.[im_floor(banana.max.x - g.style.frame_padding.x - 2), im_floor(button.y)])
    testing.expect(t, state.open[1], "no close button with a null p_open")
    testing.expect_eq(t, state.selected, 1, "so the click selects it")
    return .Ok
}

dragging_a_tab_reorders_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TabState.{}
    run_tab_frame(g, &state, NOWHERE, false)
    run_tab_frame(g, &state, NOWHERE, false)
    tab_bar :: state.tab_bar or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "the tab bar exists")
        }
    storage : u8[64]
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Apple Banana Cherry", "submission order at first")

    // Press on Apple, and drag it right past Banana's middle, a few pixels a frame
    from :: tab_middle(state.rects[0])
    to :: tab_middle(state.rects[1]) + f32.[10, 0]
    run_tab_frame(g, &state, from, false)
    run_tab_frame(g, &state, from, true)
    x := from.x
    loop {
        x = min(x + 8, to.x)
        run_tab_frame(g, &state, f32.[x, from.y], true)
    }
    while x < to.x
    run_tab_frame(g, &state, to, true)
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Banana Apple Cherry", "Apple moved after Banana")
    run_tab_frame(g, &state, to, false)
    run_tab_frame(g, &state, NOWHERE, false)
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Banana Apple Cherry", "and stays there")
    testing.expect(t, state.rects[1].max.x <= state.rects[0].min.x, "drawn in its new place")
    testing.expect_eq(t, state.selected, 0, "still the selected tab")

    // Turning Reorderable off puts the tabs back in submission order, and then a drag doesn't move a tab
    state.flags = ImGuiTabBarFlags_None
    run_tab_frame(g, &state, NOWHERE, false)
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Apple Banana Cherry", "back in submission order")
    from2 :: tab_middle(state.rects[1])
    run_tab_frame(g, &state, from2, false)
    run_tab_frame(g, &state, from2, true)
    x = from2.x
    loop {
        x += 8
        run_tab_frame(g, &state, f32.[x, from2.y], true)
    }
    while x < to.x + 60
    run_tab_frame(g, &state, f32.[x, from2.y], false)
    testing.expect_eq(t, tab_order(tab_bar, storage[..]), "Apple Banana Cherry", "no reordering")
    return .Ok
}

/** A tab bar of all TAB_COUNT tabs with a fitting policy, run a few frames: too wide to fit in the window. */
run_fitting :: fn(
    g : ptr[mut ImGuiContext],
    state : ptr[mut TabState],
    policy : ImGuiTabBarFlags
) -> ptr[mut ImGuiTabBar]? {
    state.flags = policy
    state.count = TAB_COUNT
    state.closable = false
    for frame in 0..<4 {
        run_tab_frame(g, state, NOWHERE, false)
    }
    return state.tab_bar
}

shrink_fits_every_tab_in_the_bar #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TabState.{}
    tab_bar :: run_fitting(g, &state, ImGuiTabBarFlags_FittingPolicyShrink) or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "the tab bar exists")
        }
    bar_width :: rect_get_width(&tab_bar.bar_rect)
    testing.expect(t, tab_bar.width_all_tabs_ideal > bar_width, "too wide at their ideal widths")
    // Within a pixel: the shrunk widths are truncated, the spacing between them isn't
    testing.expect(t, tab_bar.width_all_tabs <= bar_width + 1, "shrunk to fit")
    last :: state.rects[TAB_COUNT - 1]
    testing.expect(t, last.max.x <= tab_bar.bar_rect.max.x + 1, "the last tab inside the bar")
    shrunk_any := false
    for n in 0..<TAB_COUNT {
        testing.expect(t, rect_get_width(&state.rects[n]) >= 1, "each tab at least a pixel wide")
        if rect_get_width(&state.rects[n]) < tab_item_calc_size(g, TAB_LABELS[n], false).x - 0.5 {
            shrunk_any = true
        }
    }
    testing.expect(t, shrunk_any, "narrower than their ideal widths")
    testing.expect_eq(t, tab_bar.scrolling_target, 0, "nothing to scroll")
    return .Ok
}

scroll_keeps_widths_and_scrolls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TabState.{}
    tab_bar :: run_fitting(g, &state, ImGuiTabBarFlags_FittingPolicyScroll) or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "the tab bar exists")
        }
    for n in 0..<TAB_COUNT {
        testing.expect_eq(
            t,
            rect_get_width(&state.rects[n]),
            im_trunc(tab_item_calc_size(g, TAB_LABELS[n], false).x),
            "each tab at its ideal width"
        )
    }
    testing.expect(t, tab_bar.width_all_tabs > rect_get_width(&tab_bar.bar_rect), "wider than the bar")

    // Selecting the last tab scrolls it into view
    state.open[TAB_COUNT - 1] = true
    last_tab :: tab_bar_find_tab_by_order(tab_bar, TAB_COUNT - 1) or_else compute[ptr[mut ImGuiTabItem]] {
            return testing.require(t, false, "every tab in the bar")
        }
    tab_bar.next_selected_tab_id = last_tab.id
    for frame in 0..<60 {
        run_tab_frame(g, &state, NOWHERE, false)
    }
    testing.expect_eq(t, state.selected, cast[i32](TAB_COUNT - 1), "the last tab selected")
    testing.expect(t, tab_bar.scrolling_target > 0, "scrolled")
    testing.expect_eq(t, tab_bar.scrolling_anim, tab_bar.scrolling_target, "the scrolling done")
    last :: state.rects[TAB_COUNT - 1]
    testing.expect(t, last.max.x <= tab_bar.bar_rect.max.x + 0.5, "the last tab in view")
    return .Ok
}

mixed_shrinks_to_a_minimum_then_scrolls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := TabState.{}
    // Below the labels' widths, though not so far that they'd all fit (the default, 80, is wider than most)
    g.style.tab_min_width_shrink = 40
    tab_bar :: run_fitting(g, &state, ImGuiTabBarFlags_FittingPolicyMixed) or_else compute[ptr[mut ImGuiTabBar]] {
            return testing.require(t, false, "the tab bar exists")
        }
    for n in 0..<TAB_COUNT {
        ideal :: tab_item_calc_size(g, TAB_LABELS[n], false).x
        testing.expect(
            t,
            rect_get_width(&state.rects[n]) >= min(ideal, g.style.tab_min_width_shrink) - 1,
            "no tab shrunk below the minimum"
        )
    }
    testing.expect(t, tab_bar.width_all_tabs < tab_bar.width_all_tabs_ideal, "shrunk some")
    testing.expect(t, tab_bar.width_all_tabs > rect_get_width(&tab_bar.bar_rect), "and still wider than the bar")
    return .Ok
}
