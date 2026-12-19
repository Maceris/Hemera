package imgui

import testing from "std:testing"

/*
 * Tests of the MenuItem, BeginMenu, EndMenu section, upstream's behavior as the expectation: a window's menu bar
 * driven by the mouse through frames of test_fixtures.hsc's UiFixture.
 */

/** A menu bar's state across frames, and what the last frame did. */
MenuState :: struct {
    checked : bool,
    enabled_edit : bool = true,
    /** Whether each menu was open, and each item chosen, in the last frame */
    file_open     : bool,
    edit_open     : bool,
    recent_open   : bool,
    new_chosen    : bool,
    check_chosen  : bool,
    recent_chosen : bool,
    undo_chosen   : bool,
    /** Where the items were, in the last frame each was submitted */
    file_rect        : ImRect,
    edit_rect        : ImRect,
    new_rect         : ImRect,
    check_rect       : ImRect,
    recent_rect      : ImRect,
    recent_item_rect : ImRect,
    /** The bar's menus' IDs */
    file_id : ImGuiID,
    edit_id : ImGuiID,
    /** The File menu's columns, as its last frame left them */
    file_columns : ImGuiMenuColumns,
}

/** A frame of a window "Menus" with a menu bar of File (New, Check, Recent > a.txt) and Edit (Undo). */
run_menu_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut MenuState], mouse : ImVec2, down : bool) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[20, 20], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "Menus", null, ImGuiWindowFlags_MenuBar)
    state.file_open = false
    state.edit_open = false
    state.recent_open = false
    state.new_chosen = false
    state.check_chosen = false
    state.recent_chosen = false
    state.undo_chosen = false
    if begin_menu_bar(g) {
        state.file_open = begin_menu(g, "File")
        state.file_rect = g.last_item_data.rect
        state.file_id = g.last_item_data.id
        if state.file_open {
            state.new_chosen = menu_item(g, "New", "Ctrl+N")
            state.new_rect = g.last_item_data.rect
            state.check_chosen = menu_item_bool_ptr(g, "Check", "", &state.checked)
            state.check_rect = g.last_item_data.rect
            state.recent_open = begin_menu(g, "Recent")
            state.recent_rect = g.last_item_data.rect
            if state.recent_open {
                state.recent_chosen = menu_item(g, "a.txt")
                state.recent_item_rect = g.last_item_data.rect
                end_menu(g)
            }
            state.file_columns = current_window_must(g).dc.menu_columns
            end_menu(g)
        }
        state.edit_open = begin_menu(g, "Edit", state.enabled_edit)
        state.edit_rect = g.last_item_data.rect
        state.edit_id = g.last_item_data.id
        if state.edit_open {
            state.undo_chosen = menu_item(g, "Undo")
            end_menu(g)
        }
        end_menu_bar(g)
    }
    end(g)
    render(g)
}

/** A click: the mouse moved there, pressed in a frame, let go in the next. */
click_menu_frame :: fn(g : ptr[mut ImGuiContext], state : ptr[mut MenuState], at : ImVec2) {
    run_menu_frame(g, state, at, false)
    run_menu_frame(g, state, at, true)
    run_menu_frame(g, state, at, false)
}

/** The middle of a rectangle, on a whole pixel, as the mouse's position is floored. */
middle_of :: fn(r : ImRect) -> ImVec2 {
    return f32.[im_floor((r.min.x + r.max.x) * 0.5), im_floor((r.min.y + r.max.y) * 0.5)]
}

/** The menu popup window of a depth, "###Menu_00" and on, if it's open: begun this frame. */
menu_window_at :: fn(g : ptr[mut ImGuiContext], depth : i32) -> ptr[mut ImGuiWindow]? {
    name :: if depth == 0 { "###Menu_00" } else { "###Menu_01" }
    match find_window_by_name(g, name) {
        case Some(window) => {
            if window.active {
                return window
            }
        }
        case None => {}
    }
    return null
}

menu_bar_opens_by_click_then_by_hover #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := MenuState.{}
    run_menu_frame(g, &state, NOWHERE, false)
    run_menu_frame(g, &state, NOWHERE, false)
    testing.expect(t, !state.file_open && !state.edit_open, "closed at first")
    window :: find_window_by_name(g, "Menus") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    bar :: window_menu_bar_rect(window)
    testing.expect(
        t,
        rect_contains_rect(&bar, state.file_rect) && rect_contains_rect(&bar, state.edit_rect),
        "both menus in the menu bar"
    )
    testing.expect(t, state.file_rect.max.x <= state.edit_rect.min.x, "File, then Edit to its right")

    // Hovering a menu bar's menu doesn't open it while no menu of the bar is open
    run_menu_frame(g, &state, middle_of(state.file_rect), false)
    run_menu_frame(g, &state, middle_of(state.file_rect), false)
    testing.expect(t, !state.file_open, "hovering alone doesn't open it")

    // A click opens it, focused, below the menu bar
    click_menu_frame(g, &state, middle_of(state.file_rect))
    testing.expect(t, state.file_open, "a click opens File")
    popup :: menu_window_at(g, 0) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "its popup is begun")
        }
    testing.expect(t, is_window(g.nav_window, popup), "the popup is focused")
    testing.expect(t, popup.pos.y >= bar.max.y - 1, "below the menu bar")
    testing.expect_eq(t, g.open_popup_stack.count, 1, "one popup open")

    // Then hovering another menu of the bar opens it instead
    run_menu_frame(g, &state, middle_of(state.edit_rect), false)
    run_menu_frame(g, &state, middle_of(state.edit_rect), false)
    testing.expect(t, state.edit_open, "hovering Edit opens it")
    testing.expect(t, !state.file_open, "and File closed")
    testing.expect_eq(t, g.open_popup_stack.count, 1, "still one popup open")

    // Clicking an open menu of the bar again closes it
    click_menu_frame(g, &state, middle_of(state.edit_rect))
    run_menu_frame(g, &state, middle_of(state.edit_rect), false)
    testing.expect(t, !state.edit_open, "a second click closes Edit")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "no popup open")
    return .Ok
}

menu_items_choose_check_and_close #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := MenuState.{}
    run_menu_frame(g, &state, NOWHERE, false)
    run_menu_frame(g, &state, NOWHERE, false)
    click_menu_frame(g, &state, middle_of(state.file_rect))
    run_menu_frame(g, &state, middle_of(state.file_rect), false)
    testing.expect(t, state.file_open, "File open")

    // The columns: the label, then the shortcut, then the check mark, each after the last
    columns :: state.file_columns
    testing.expect_eq(t, columns.offset_label, 0, "no icon: the label first")
    testing.expect(t, columns.offset_shortcut > columns.offset_label, "the shortcut after the label")
    testing.expect(t, columns.offset_mark > columns.offset_shortcut, "the mark after the shortcut")
    testing.expect_eq(
        t,
        columns.offset_mark - columns.offset_shortcut,
        cast[u16](calc_text_size(g, "Ctrl+N").x) + columns.spacing,
        "the shortcut's column as wide as its text, then the spacing"
    )
    testing.expect_eq(
        t,
        columns.total_width,
        cast[u32](columns.offset_mark) + cast[u32](im_trunc(g.font_size * 1.20)),
        "and the mark's as wide as a check mark"
    )
    testing.expect(t, rect_get_width(&state.new_rect) >= cast[f32](columns.total_width), "an item spans the columns")

    // Choosing Check toggles its bool and closes the menus
    click_menu_frame(g, &state, middle_of(state.check_rect))
    testing.expect(t, state.checked, "Check chosen checks it")
    run_menu_frame(g, &state, NOWHERE, false)
    testing.expect(t, !state.file_open, "and the menu closed")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "no popup open")

    // Again: unchecked
    click_menu_frame(g, &state, middle_of(state.file_rect))
    run_menu_frame(g, &state, middle_of(state.file_rect), false)
    click_menu_frame(g, &state, middle_of(state.check_rect))
    testing.expect(t, !state.checked, "chosen again unchecks it")

    // New, by a release over it
    click_menu_frame(g, &state, middle_of(state.file_rect))
    run_menu_frame(g, &state, middle_of(state.file_rect), false)
    run_menu_frame(g, &state, middle_of(state.new_rect), false)
    run_menu_frame(g, &state, middle_of(state.new_rect), true)
    testing.expect(t, !state.new_chosen, "not chosen on the press")
    run_menu_frame(g, &state, middle_of(state.new_rect), false)
    testing.expect(t, state.new_chosen, "chosen on the release")
    return .Ok
}

nested_menu_opens_by_hover #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := MenuState.{}
    run_menu_frame(g, &state, NOWHERE, false)
    run_menu_frame(g, &state, NOWHERE, false)
    click_menu_frame(g, &state, middle_of(state.file_rect))
    run_menu_frame(g, &state, middle_of(state.file_rect), false)

    // Hovering Recent opens it, to the right of File's popup
    run_menu_frame(g, &state, middle_of(state.recent_rect), false)
    run_menu_frame(g, &state, middle_of(state.recent_rect), false)
    testing.expect(t, state.recent_open, "hovering Recent opens it")
    file_popup :: menu_window_at(g, 0) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "File's popup is begun")
        }
    recent_popup :: menu_window_at(g, 1) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "Recent's popup is begun")
        }
    testing.expect(t, (recent_popup.flags & ImGuiWindowFlags_ChildWindow) != 0, "a sub-menu is a child window")
    testing.expect(t, is_window(recent_popup.parent_window, file_popup), "of File's popup")
    testing.expect(t, recent_popup.pos.x > file_popup.pos.x, "to its right")
    testing.expect_eq(t, g.open_popup_stack.count, 2, "two popups open")

    /*
     * Clicking the open sub-menu keeps it open, every frame: the press's set_focus_id focuses File's popup first, so
     * its focus_window doesn't close Recent
     */
    run_menu_frame(g, &state, middle_of(state.recent_rect), true)
    testing.expect(t, state.recent_open, "Recent stays open on the press")
    run_menu_frame(g, &state, middle_of(state.recent_rect), false)
    testing.expect(t, state.recent_open, "and on the release")
    testing.expect_eq(t, g.open_popup_stack.count, 2, "still two popups open")

    // Hovering another item of File's popup closes it
    run_menu_frame(g, &state, middle_of(state.new_rect), false)
    run_menu_frame(g, &state, middle_of(state.new_rect), false)
    testing.expect(t, !state.recent_open, "hovering New closes Recent")
    testing.expect(t, state.file_open, "File stays open")

    // Choosing the nested item closes them all
    run_menu_frame(g, &state, middle_of(state.recent_rect), false)
    run_menu_frame(g, &state, middle_of(state.recent_rect), false)
    testing.expect(t, state.recent_open, "Recent open again")
    run_menu_frame(g, &state, middle_of(state.recent_item_rect), false)
    click_menu_frame(g, &state, middle_of(state.recent_item_rect))
    testing.expect(t, state.recent_chosen, "a.txt chosen")
    run_menu_frame(g, &state, NOWHERE, false)
    testing.expect(t, !state.file_open && !state.recent_open, "and every menu closed")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "no popup open")
    return .Ok
}

disabled_menu_doesnt_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    state := MenuState.{enabled_edit = false}
    run_menu_frame(g, &state, NOWHERE, false)
    run_menu_frame(g, &state, NOWHERE, false)
    click_menu_frame(g, &state, middle_of(state.edit_rect))
    run_menu_frame(g, &state, middle_of(state.edit_rect), false)
    testing.expect(t, !state.edit_open, "a disabled menu doesn't open")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "no popup open")

    // An open menu closes when it becomes disabled
    state.enabled_edit = true
    click_menu_frame(g, &state, middle_of(state.edit_rect))
    testing.expect(t, state.edit_open, "open once enabled")
    state.enabled_edit = false
    run_menu_frame(g, &state, middle_of(state.edit_rect), false)
    run_menu_frame(g, &state, middle_of(state.edit_rect), false)
    testing.expect(t, !state.edit_open, "closed once disabled")
    testing.expect_eq(t, g.open_popup_stack.count, 0, "no popup open")
    return .Ok
}

menu_columns_widen_and_lock_in #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    columns := ImGuiMenuColumns.{}
    menu_columns_update(&columns, 8, true)
    w0 :: menu_columns_decl_columns(&columns, 0, 40, 30, 12)
    testing.expect_eq(t, w0, 40 + 8 + 30 + 8 + 12, "the columns in use, with spacing between")
    w1 :: menu_columns_decl_columns(&columns, 0, 60, 0, 12)
    testing.expect_eq(t, w1, 60 + 8 + 30 + 8 + 12, "each column as wide as its widest")
    menu_columns_update(&columns, 8, false)
    testing.expect_eq(t, columns.offset_label, 0, "no icon: the label at 0")
    testing.expect_eq(t, columns.offset_shortcut, 68, "the shortcut after the widest label")
    testing.expect_eq(t, columns.offset_mark, 106, "the mark after the shortcut")
    testing.expect_eq(t, columns.total_width, 118, "the total locked in")
    testing.expect_eq(t, menu_columns_decl_columns(&columns, 0, 10, 0, 12), 118, "last frame's total holds")
    menu_columns_update(&columns, 8, true)
    testing.expect_eq(t, columns.total_width, 0, "a reappearing window forgets its widths")
    return .Ok
}

main_menu_bar_spans_the_top_and_takes_it_from_the_work_area #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    open := false
    for frame in 0..<3 {
        io_add_mouse_pos_event(&g.io, NOWHERE.x, NOWHERE.y)
        new_frame(g)
        if begin_main_menu_bar(g) {
            open = begin_menu(g, "File")
            if open {
                end_menu(g)
            }
            end_main_menu_bar(g)
        }
        end_frame(g)
        render(g)
    }
    testing.expect(t, !open, "File closed")
    bar :: find_window_by_name(g, "##MainMenuBar") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the main menu bar's window exists")
        }
    testing.expect_eq(t, bar.pos, f32.[0, 0], "at the top left")
    testing.expect_eq(t, bar.size, f32.[640, get_frame_height(g)], "as wide as the display, a frame high")
    viewport :: get_main_viewport(g) or_else compute[ptr[mut ImGuiViewport]] {
            return testing.require(t, false, "a main viewport")
        }
    testing.expect_eq(t, viewport.work_pos, f32.[0, get_frame_height(g)], "the work area starts below it")
    testing.expect_eq(t, viewport.work_size, f32.[640, 480 - get_frame_height(g)], "and is that much shorter")
    return .Ok
}

/** A frame with a key going down, one with it going up, and one more; a modifier key goes with its ImGuiMod_ key. */
menu_key_press :: fn(g : ptr[mut ImGuiContext], state : ptr[mut MenuState], key : ImGuiKey, mod_key : ImGuiKey) {
    if mod_key != .None {
        io_add_key_event(&g.io, mod_key, true)
    }
    io_add_key_event(&g.io, key, true)
    run_menu_frame(g, state, NOWHERE, false)
    if mod_key != .None {
        io_add_key_event(&g.io, mod_key, false)
    }
    io_add_key_event(&g.io, key, false)
    run_menu_frame(g, state, NOWHERE, false)
    // What the press asked for (a nav init, a wrapped move) is resolved in a later frame
    run_menu_frame(g, state, NOWHERE, false)
}

alt_enters_the_menu_bar_and_arrows_move_along_it #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.config_flags |= ImGuiConfigFlags_NavEnableKeyboard
    g.io.config_mac_osx_behaviors = false
    state := MenuState.{}
    for frame in 0..<3 {
        run_menu_frame(g, &state, NOWHERE, false)
    }
    testing.expect_eq(t, g.nav_layer, ImGuiNavLayer.Main, "the main layer at first")
    menu_key_press(g, &state, .LeftAlt, cast[ImGuiKey](ImGuiMod_Alt))
    testing.expect_eq(t, g.nav_layer, ImGuiNavLayer.Menu, "Alt goes to the menu layer")
    testing.expect_eq(t, g.nav_id, state.file_id, "onto File")
    menu_key_press(g, &state, .RightArrow, .None)
    testing.expect_eq(t, g.nav_id, state.edit_id, "Right moves to Edit")
    menu_key_press(g, &state, .RightArrow, .None)
    testing.expect_eq(t, g.nav_id, state.file_id, "and wraps around to File")
    menu_key_press(g, &state, .DownArrow, .None)
    testing.expect(t, state.file_open, "Down opens File")
    menu_key_press(g, &state, .Escape, .None)
    testing.expect(t, !state.file_open, "Escape closes it")
    return .Ok
}
