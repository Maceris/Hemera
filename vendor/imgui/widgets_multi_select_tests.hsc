package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import testing from "std:testing"

/*
 * Tests of imgui_widgets.cpp's Widgets: Multi-Select support, Box-Select support, Typing-Select support and
 * Multi-Select helpers, upstream's behavior as the expectation: a click, Ctrl+click and Shift+click over a list of
 * selectables, select all, box-select by dragging, typing-select finding an item, and ImGuiSelectionBasicStorage
 * applying requests. Each runs frames of test_fixtures.hsc's UiFixture; the mouse is set directly and keys go
 * through the input queue.
 */

/** The selectables' labels, which typing-select searches. */
MS_ITEM_NAMES :: string.["Apple", "Apricot", "Banana", "Blueberry", "Cherry", "Coconut", "Date", "Fig"]

MS_ITEMS_COUNT :: 8

/** What a multi-select frame saw: each item's rectangle and the last selection's requests. */
MultiSelectFrame :: struct {
    rects : ImRect[MS_ITEMS_COUNT],
    /** How many requests begin_multi_select gave, and end_multi_select. */
    begin_requests : usize,
    end_requests : usize,
    /** The items typing-select picked, or -1. */
    typing_match : i32 = -1,
}

/** The name of item n, for typing_select_find_match. */
ms_item_name :: fn(user_data : rawptr, n : i32) -> string {
    return MS_ITEM_NAMES[min(cast[usize](max(n, 0)), MS_ITEM_NAMES.count - 1)]
}

/**
 * A frame of a window "W" at (20, 20), 300 by 300, holding a multi-select of MS_ITEMS_COUNT selectables over
 * selection, the requests applied as upstream's demo applies them.
 *
 * @param typing Whether to ask typing-select for a match too, as the demo's typing-select list does.
 */
run_multi_select_frame :: fn(
    g : ptr[mut ImGuiContext],
    mouse : ImVec2,
    down : bool,
    selection : ptr[mut ImGuiSelectionBasicStorage],
    flags : ImGuiMultiSelectFlags,
    typing : bool = false
) -> MultiSelectFrame {
    g.io.mouse_pos = mouse
    g.io.mouse_down[0] = down
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 300])
    _ = begin(g, "W")
    seen := MultiSelectFrame.{}
    ms_io := begin_multi_select(g, flags, selection.size, MS_ITEMS_COUNT) or_else intrinsics.trap()
    seen.begin_requests = ms_io.requests.count
    selection_basic_storage_apply_requests(g, selection, ms_io)
    if typing {
        req :: get_typing_select_request(g, ImGuiTypingSelectFlags_AllowSingleCharMode)
        seen.typing_match = typing_select_find_match(g, req, MS_ITEMS_COUNT, ms_item_name, null, -1)
    }
    for n in 0..<MS_ITEMS_COUNT {
        set_next_item_selection_user_data(g, cast[ImGuiSelectionUserData](n))
        _ = selectable(g, MS_ITEM_NAMES[n], selection_basic_storage_contains(selection, cast[ImGuiID](n)))
        seen.rects[n] = g.last_item_data.rect
    }
    ms_io = end_multi_select(g) or_else intrinsics.trap()
    seen.end_requests = ms_io.requests.count
    selection_basic_storage_apply_requests(g, selection, ms_io)
    end(g)
    render(g)
    return seen
}

/** The middle of a rectangle, floored to a whole pixel. */
ms_middle :: fn(r : ImRect) -> ImVec2 {
    return f32.[im_floor((r.min.x + r.max.x) * 0.5), im_floor((r.min.y + r.max.y) * 0.5)]
}

/** Whether exactly the items whose bit is set in mask are selected. */
selection_is :: fn(selection : ptr[ImGuiSelectionBasicStorage], mask : u32) -> bool {
    count : i32 = 0
    for n in 0..<MS_ITEMS_COUNT {
        want :: (mask & (1 << cast[u32](n))) != 0
        if selection_basic_storage_contains(selection, cast[ImGuiID](n)) != want {
            return false
        }
        if want {
            count += 1
        }
    }
    return selection.size == count
}

/** A click on item n: a frame with the button down over it, then one with it up. */
ms_click :: fn(
    g : ptr[mut ImGuiContext],
    seen : ptr[MultiSelectFrame],
    n : usize,
    selection : ptr[mut ImGuiSelectionBasicStorage],
    flags : ImGuiMultiSelectFlags
) {
    at :: ms_middle(seen.rects[min(n, MS_ITEMS_COUNT - 1)])
    _ = run_multi_select_frame(g, at, true, selection, flags)
    _ = run_multi_select_frame(g, at, false, selection, flags)
}

/** A key held down or let go, through the queue, and a frame for it. */
ms_key :: fn(
    g : ptr[mut ImGuiContext],
    key : ImGuiKey,
    down : bool,
    selection : ptr[mut ImGuiSelectionBasicStorage],
    flags : ImGuiMultiSelectFlags
) {
    io_add_key_event(&g.io, key, down)
    _ = run_multi_select_frame(g, NOWHERE, false, selection, flags)
}

multi_select_click_ctrl_click_and_shift_click #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_mac_osx_behaviors = false
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    flags :: ImGuiMultiSelectFlags_None
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    testing.expect(t, selection_is(&selection, 0), "nothing selected at first")
    /*
     * The window appearing asks navigation for its first item, which lands the next frame, and landing on an item
     * selects it as navigating to it does (NavJustMovedToId, even for an init)
     */
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    testing.expect(t, selection_is(&selection, 1), "navigation's init selects item 0")
    seen :: run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    testing.expect_eq(t, seen.begin_requests, cast[usize](0), "no requests without input")
    testing.expect_eq(t, seen.end_requests, cast[usize](0), "nor at the end")

    // A click selects the item alone
    ms_click(g, &seen, 1, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 1), "a click selects item 1")
    ms_click(g, &seen, 3, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 3), "another click selects item 3 alone")

    // Ctrl+click adds an item, and a second Ctrl+click on it takes it away
    ms_key(g, cast[ImGuiKey](ImGuiMod_Ctrl), true, &selection, flags)
    ms_click(g, &seen, 5, &selection, flags)
    testing.expect(t, selection_is(&selection, (1 << 3) | (1 << 5)), "Ctrl+click adds item 5")
    ms_click(g, &seen, 3, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 5), "Ctrl+click on item 3 unselects it")
    ms_key(g, cast[ImGuiKey](ImGuiMod_Ctrl), false, &selection, flags)

    // Shift+click selects the range from the last click, both ways
    ms_click(g, &seen, 2, &selection, flags)
    ms_key(g, cast[ImGuiKey](ImGuiMod_Shift), true, &selection, flags)
    ms_click(g, &seen, 5, &selection, flags)
    testing.expect(t, selection_is(&selection, 0b111100), "Shift+click selects items 2 to 5")
    ms_click(g, &seen, 0, &selection, flags)
    testing.expect(t, selection_is(&selection, 0b111), "Shift+click above selects items 0 to 2")
    ms_key(g, cast[ImGuiKey](ImGuiMod_Shift), false, &selection, flags)

    // A plain click on a selected item clears the rest, on release (it may start a drag)
    at :: ms_middle(seen.rects[1])
    _ = run_multi_select_frame(g, at, true, &selection, flags)
    testing.expect(t, selection_is(&selection, 0b111), "pressing a selected item keeps the selection")
    _ = run_multi_select_frame(g, at, false, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 1), "releasing selects it alone")
    return .Ok
}

multi_select_single_select_keeps_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_mac_osx_behaviors = false
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    flags :: ImGuiMultiSelectFlags_SingleSelect
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    seen :: run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    ms_click(g, &seen, 2, &selection, flags)
    ms_key(g, cast[ImGuiKey](ImGuiMod_Ctrl), true, &selection, flags)
    ms_click(g, &seen, 4, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 4), "Ctrl+click still selects one item")
    ms_key(g, cast[ImGuiKey](ImGuiMod_Ctrl), false, &selection, flags)
    ms_key(g, cast[ImGuiKey](ImGuiMod_Shift), true, &selection, flags)
    ms_click(g, &seen, 6, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 6), "and so does Shift+click")
    return .Ok
}

multi_select_ctrl_a_selects_all_and_escape_clears #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_mac_osx_behaviors = false
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    flags :: ImGuiMultiSelectFlags_ClearOnEscape
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    seen :: run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    // A click focuses the window, whose focus scope is the multi-select's
    ms_click(g, &seen, 0, &selection, flags)
    testing.expect(t, selection_is(&selection, 1), "the click selects item 0")

    ms_key(g, cast[ImGuiKey](ImGuiMod_Ctrl), true, &selection, flags)
    io_add_key_event(&g.io, .A, true)
    pressed :: run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    testing.expect_eq(t, pressed.begin_requests, cast[usize](1), "Ctrl+A is a request from begin_multi_select")
    testing.expect(t, selection_is(&selection, 0xFF), "which selects every item")
    ms_key(g, .A, false, &selection, flags)
    ms_key(g, cast[ImGuiKey](ImGuiMod_Ctrl), false, &selection, flags)

    ms_key(g, .Escape, true, &selection, flags)
    testing.expect(t, selection_is(&selection, 0), "Escape clears the selection")
    ms_key(g, .Escape, false, &selection, flags)
    return .Ok
}

multi_select_box_select_by_dragging #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_mac_osx_behaviors = false
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    flags :: ImGuiMultiSelectFlags_BoxSelect1d
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    seen :: run_multi_select_frame(g, NOWHERE, false, &selection, flags)

    // Pressing item 1 selects it, and dragging down past the threshold starts a box-select that takes in items 2-4
    start :: ms_middle(seen.rects[1])
    _ = run_multi_select_frame(g, start, true, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 1), "pressing item 1 selects it")
    testing.expect(t, g.box_select_state.is_starting, "and considers a box-select")
    end_at :: ms_middle(seen.rects[4])
    _ = run_multi_select_frame(g, end_at, true, &selection, flags)
    testing.expect(t, g.box_select_state.is_active, "dragging starts it")
    _ = run_multi_select_frame(g, end_at, true, &selection, flags)
    testing.expect(t, selection_is(&selection, 0b11110), "items 1 to 4 are in the box")

    // Dragging back up takes items out of it
    back :: ms_middle(seen.rects[2])
    _ = run_multi_select_frame(g, back, true, &selection, flags)
    _ = run_multi_select_frame(g, back, true, &selection, flags)
    testing.expect(t, selection_is(&selection, 0b110), "items 3 and 4 leave it")
    _ = run_multi_select_frame(g, back, false, &selection, flags)
    _ = run_multi_select_frame(g, back, false, &selection, flags)
    testing.expect(t, !g.box_select_state.is_active, "letting go ends it")
    testing.expect(t, selection_is(&selection, 0b110), "keeping the selection")
    return .Ok
}

multi_select_box_select_from_the_void_clears_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_mac_osx_behaviors = false
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    flags :: ImGuiMultiSelectFlags_BoxSelect2d | ImGuiMultiSelectFlags_ClearOnClickVoid
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    seen :: run_multi_select_frame(g, NOWHERE, false, &selection, flags)
    ms_click(g, &seen, 6, &selection, flags)
    testing.expect(t, selection_is(&selection, 1 << 6), "item 6 selected")

    // Selectables span the window's width: the void is below the last one
    void_at :: f32.[seen.rects[0].min.x + 10, seen.rects[MS_ITEMS_COUNT - 1].max.y + 40]
    _ = run_multi_select_frame(g, void_at, true, &selection, flags)
    testing.expect(t, g.box_select_state.is_starting, "pressing the void considers a box-select")
    to :: ms_middle(seen.rects[5])
    _ = run_multi_select_frame(g, to, true, &selection, flags)
    _ = run_multi_select_frame(g, to, true, &selection, flags)
    testing.expect(t, selection_is(&selection, 0b11100000), "the box clears item 6's selection and takes in 5 to 7")
    _ = run_multi_select_frame(g, to, false, &selection, flags)

    // A click in the void, without a drag, clears
    _ = run_multi_select_frame(g, void_at, true, &selection, flags)
    _ = run_multi_select_frame(g, void_at, false, &selection, flags)
    testing.expect(t, selection_is(&selection, 0), "a click in the void clears the selection")
    return .Ok
}

typing_select_finds_an_item #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    flags :: ImGuiMultiSelectFlags_None
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    seen := run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    testing.expect_eq(t, seen.typing_match, -1, "nothing typed, no match")

    // "Bl" picks Blueberry, the best leading match
    io_add_input_character(&g.io, cast[u32]('B'))
    io_add_input_character(&g.io, cast[u32]('l'))
    seen = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    testing.expect_eq(t, seen.typing_match, 3, "\"Bl\" finds Blueberry")
    testing.expect_eq(t, g.typing_select_state.request.search_buffer, "Bl", "the request has what was typed")
    seen = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    testing.expect_eq(t, seen.typing_match, -1, "only once: the next frame has no new request")

    // "a" goes on to "Bla": case aside, nothing matches more than "Bl", so Blueberry still
    io_add_input_character(&g.io, cast[u32]('A'))
    seen = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    testing.expect_eq(t, seen.typing_match, 3, "\"BlA\" keeps the longest match")

    // Escape clears the buffer, and "c" alone is single-character mode: the first item starting so
    io_add_key_event(&g.io, .Escape, true)
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    io_add_key_event(&g.io, .Escape, false)
    _ = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    io_add_input_character(&g.io, cast[u32]('c'))
    seen = run_multi_select_frame(g, NOWHERE, false, &selection, flags, typing = true)
    testing.expect_eq(t, seen.typing_match, 4, "\"c\" finds Cherry")
    testing.expect(t, g.typing_select_state.request.single_char_mode, "in single-character mode")
    return .Ok
}

typing_select_single_char_goes_to_the_next_match #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    req := ImGuiTypingSelectRequest.{
        flags = ImGuiTypingSelectFlags_AllowSingleCharMode,
        search_buffer = "aa",
        search_buffer_len = 2,
        select_request = true,
        single_char_mode = true,
        single_char_size = 1,
    }
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    testing.expect_eq(t, typing_select_find_match(g, &req, MS_ITEMS_COUNT, ms_item_name, null, -1), 0, "first A")
    testing.expect_eq(t, typing_select_find_match(g, &req, MS_ITEMS_COUNT, ms_item_name, null, 0), 1, "then the next")
    testing.expect_eq(t, typing_select_find_match(g, &req, MS_ITEMS_COUNT, ms_item_name, null, 1), 0, "wrapping")
    testing.expect_eq(t, typing_select_find_match(g, null, MS_ITEMS_COUNT, ms_item_name, null, 1), -1, "none")
    testing.expect_eq(t, im_strimatchlen("baN", "Banana"), 3, "case-insensitive")
    testing.expect_eq(t, im_strimatchlen("Bananas", "Banana"), 6, "to the shorter's end")
    return .Ok
}

selection_basic_storage_applies_requests #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    selection := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&selection.storage.data)
    io := ImGuiMultiSelectIO.{items_count = 6}
    defer runtime.array_free(&io.requests)
    add :: fn(
        io : ptr[mut ImGuiMultiSelectIO],
        type_ : ImGuiSelectionRequestType,
        selected : bool,
        first : i64,
        last : i64
    ) {
        runtime.array_add(
            &io.requests,
            ImGuiSelectionRequest.{
                type_ = type_,
                selected = selected,
                range_direction = 1,
                range_first_item = first,
                range_last_item = last,
            }
        )
    }

    add(&io, .SetAll, true, -1, -1)
    selection_basic_storage_apply_requests(g, &selection, &io)
    testing.expect_eq(t, selection.size, 6, "SetAll selects every item")
    runtime.array_reset(&io.requests)
    add(&io, .SetRange, false, 1, 3)
    selection_basic_storage_apply_requests(g, &selection, &io)
    testing.expect(t, selection_is(&selection, 0b110001), "SetRange unselects 1 to 3")
    runtime.array_reset(&io.requests)
    add(&io, .SetAll, false, -1, -1)
    add(&io, .SetRange, true, 4, 4)
    add(&io, .SetRange, true, 2, 2)
    selection_basic_storage_apply_requests(g, &selection, &io)
    testing.expect(t, selection_is(&selection, 0b10100), "a clear, then 4 and 2")

    // Iterating gives the IDs; with preserve_order, in the order they were selected
    selection.preserve_order = true
    it : rawptr = null
    id : ImGuiID = 0
    testing.expect(t, selection_basic_storage_get_next_selected_item(&selection, &it, &id), "a first item")
    testing.expect_eq(t, id, cast[ImGuiID](4), "4, selected first")
    testing.expect(t, selection_basic_storage_get_next_selected_item(&selection, &it, &id), "a second item")
    testing.expect_eq(t, id, cast[ImGuiID](2), "then 2")
    testing.expect(t, !selection_basic_storage_get_next_selected_item(&selection, &it, &id), "and no more")
    testing.expect(t, selection_basic_storage_contains(&selection, 2), "still sorted by key for lookups after")

    // Swap and Clear
    other := ImGuiSelectionBasicStorage.{}
    defer runtime.array_free(&other.storage.data)
    selection_basic_storage_swap(&selection, &other)
    testing.expect(t, selection.size == 0 && other.size == 2, "swapped")
    selection_basic_storage_clear(g, &other)
    testing.expect(t, other.size == 0 && !selection_basic_storage_contains(&other, 4), "cleared")
    return .Ok
}

/** The flags an external storage's adapter writes into. */
ExternalFlags :: struct {
    selected : bool[6],
}

external_set :: fn(self : ptr[mut ImGuiSelectionExternalStorage], idx : i32, selected : bool) {
    flags :: cast[ptr[mut ExternalFlags]](self.user_data)
    flags.selected[min(cast[usize](max(idx, 0)), 5)] = selected
}

selection_external_storage_applies_requests #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    flags :: new(ExternalFlags)
    defer free(flags)
    storage := ImGuiSelectionExternalStorage.{user_data = flags, adapter_set_item_selected = external_set}
    io := ImGuiMultiSelectIO.{items_count = 6}
    defer runtime.array_free(&io.requests)
    runtime.array_add(&io.requests, ImGuiSelectionRequest.{type_ = .SetAll, selected = true})
    runtime.array_add(
        &io.requests,
        ImGuiSelectionRequest.{type_ = .SetRange, selected = false, range_first_item = 2, range_last_item = 4}
    )
    selection_external_storage_apply_requests(g, &storage, &io)
    expected :: bool.[true, true, false, false, false, true]
    for want, n in expected {
        testing.expect_eq(t, flags.selected[n], want, "SetAll, then 2 to 4 unselected")
    }
    return .Ok
}
