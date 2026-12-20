package imgui

import math from "std:math"
import testing from "std:testing"

/*
 * Tests of imgui_metrics.hsc, the METRICS/DEBUGGER WINDOW section up to the DebugNode* functions, upstream's behavior
 * as the expectation: style color flashing, debug breaks, the debug text formats, and frames of the metrics window and
 * its helpers through test_fixtures.hsc's UiFixture.
 */

/** A metrics tree node opened ahead of the frame, by its label, as a click on it would leave it. */
metrics_open_node :: fn(g : ptr[mut ImGuiContext], label : string) {
    match find_window_by_name(g, "Dear ImGui Metrics/Debugger") {
        case Some(window) => storage_set_int(&window.state_storage, im_hash_str(label, window.id), 1)
        case None => {}
    }
}

/** A metrics tree node inside another opened ahead of the frame, by their labels. */
metrics_open_node_in :: fn(g : ptr[mut ImGuiContext], parent_label : string, label : string) {
    match find_window_by_name(g, "Dear ImGui Metrics/Debugger") {
        case Some(
            window
        ) => storage_set_int(&window.state_storage, im_hash_str(label, im_hash_str(parent_label, window.id)), 1)
        case None => {}
    }
}

/** A frame of the metrics window, and a window "Other" with a table in it beside it. */
run_metrics_frame :: fn(g : ptr[mut ImGuiContext], open : ptr[mut bool]) {
    new_frame(g)
    set_next_window_pos(g, f32.[400, 20], ImGuiCond.FirstUseEver)
    _ = begin(g, "Other")
    if begin_table(g, "T", 2) {
        _ = table_next_column(g)
        text(g, "a")
        _ = table_next_column(g)
        text(g, "b")
        end_table(g)
    }
    end(g)
    set_next_window_pos(g, f32.[10, 10], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[380, 460], ImGuiCond.FirstUseEver)
    show_metrics_window(g, open)
    render(g)
}

debug_flash_style_color_flashes_then_puts_the_color_back #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    original : ImVec4 : f32.[0.25, 0.5, 0.75, 0.5]
    g.style.colors[cast[usize](ImGuiCol.Button)] = original
    testing.expect_eq(t, g.debug_flash_style_color_idx, cast[ImGuiCol](ImGuiCol_COUNT), "nothing flashes at first")

    debug_flash_style_color(g, ImGuiCol.Button)
    testing.expect_eq(t, g.debug_flash_style_color_idx, ImGuiCol.Button, "the button color flashes")
    _ = expect_near(t, g.debug_flash_style_color_time, 0.5, "for half a second")
    testing.expect_eq(t, g.debug_flash_style_color_backup, original, "its color kept")

    // PushStyleColor() leaves the flashing color alone
    push_style_color(g, ImGuiCol.Button, f32.[1, 0, 0, 1])
    testing.expect_eq(t, g.style.colors[cast[usize](ImGuiCol.Button)], original, "a push doesn't change it")
    pop_style_color(g)

    // Steps that add up exactly, to end on 0.0
    g.io.delta_time = 0.125
    update_debug_tool_flash_style_color(g)
    r : f32 = 0.0
    gg : f32 = 0.0
    b : f32 = 0.0
    color_convert_hsv_to_rgb(math.cos(cast[f32](0.5 * 6.0)) * 0.5 + 0.5, 0.5, 0.5, &r, &gg, &b)
    flashed :: g.style.colors[cast[usize](ImGuiCol.Button)]
    _ = expect_near(t, flashed.x, r, "red from the hue of the time left")
    _ = expect_near(t, flashed.y, gg, "green from the hue of the time left")
    _ = expect_near(t, flashed.z, b, "blue from the hue of the time left")
    _ = expect_near(t, flashed.w, 1.0, "opaque")
    _ = expect_near(t, g.debug_flash_style_color_time, 0.375, "the time counted down")

    update_debug_tool_flash_style_color(g)
    update_debug_tool_flash_style_color(g)
    testing.expect_eq(t, g.debug_flash_style_color_idx, ImGuiCol.Button, "still flashing with time left")
    update_debug_tool_flash_style_color(g)
    testing.expect_eq(t, g.style.colors[cast[usize](ImGuiCol.Button)], original, "the color put back")
    testing.expect_eq(t, g.debug_flash_style_color_idx, cast[ImGuiCol](ImGuiCol_COUNT), "nothing flashes after")
    return .Ok
}

debug_flash_style_color_stops_the_one_before #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    text_color :: g.style.colors[cast[usize](ImGuiCol.Text)]
    debug_flash_style_color(g, ImGuiCol.Text)
    g.io.delta_time = 0.1
    update_debug_tool_flash_style_color(g)
    testing.expect(t, g.style.colors[cast[usize](ImGuiCol.Text)] != text_color, "the text color flashes")
    debug_flash_style_color(g, ImGuiCol.Button)
    testing.expect_eq(t, g.style.colors[cast[usize](ImGuiCol.Text)], text_color, "the text color put back")
    testing.expect_eq(t, g.debug_flash_style_color_idx, ImGuiCol.Button, "the button color flashes now")
    return .Ok
}

debug_break_clear_data_clears_the_breaks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_helpers_context()
    defer free_helpers_context(g)
    g.debug_break_in_window = 0x11
    g.debug_break_in_table = 0x22
    g.debug_break_in_shortcut_routing = cast[ImGuiKeyChord](ImGuiKey.A) | ImGuiMod_Ctrl
    debug_break_clear_data(g)
    testing.expect_eq(t, g.debug_break_in_window, 0, "no window break")
    testing.expect_eq(t, g.debug_break_in_table, 0, "no table break")
    testing.expect_eq(t, g.debug_break_in_shortcut_routing, 0, "no shortcut routing break")
    return .Ok
}

format_texture_ref_for_debug_display_writes_its_ids #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    buf : u8[30]
    by_id :: ImTextureRef.{tex_data = null, tex_id = 0x1A2B}
    testing.expect_eq(t, format_texture_ref_for_debug_display(buf[..], by_id), "0x1A2B", "an ID alone")

    tex :: new(ImTextureData)
    defer free(tex)
    tex.unique_id = 7
    tex.tex_id = 0xFF
    testing.expect_eq(
        t,
        format_texture_ref_for_debug_display(buf[..], texture_data_get_tex_ref(tex)),
        "#007: 0xFF",
        "a texture's unique ID, then its texture ID"
    )

    small : u8[8]
    testing.expect_eq(
        t,
        format_texture_ref_for_debug_display(small[..], texture_data_get_tex_ref(tex)),
        "#007: 0x",
        "cut to the buffer"
    )
    testing.expect_eq(t, debug_texture_id_to_u64(0x123456789A), 0x123456789A, "a texture ID is its own number")
    return .Ok
}

viewport_comparer_puts_the_last_focused_first #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    a :: new(ImGuiViewportP)
    defer free(a)
    b :: new(ImGuiViewportP)
    defer free(b)
    c :: new(ImGuiViewportP)
    defer free(c)
    a.last_focused_stamp_count = 3
    b.last_focused_stamp_count = 9
    c.last_focused_stamp_count = 5
    viewports : ptr[mut ImGuiViewportP][..]
    defer array_free(&viewports)
    array_add(&viewports, a)
    array_add(&viewports, b)
    array_add(&viewports, c)
    im_qsort(
        cast[mut rawptr](viewports.data),
        viewports.count,
        size_of(ptr[mut ImGuiViewportP]),
        viewport_comparer_by_last_focused_stamp_count
    )
    testing.expect_eq(t, viewports.count, 3, "three viewports")
    for viewport, n in viewports {
        expected :: if n == 0 { b } else if n == 1 { c } else { a }
        testing.expect(t, viewport == expected, "front to back")
    }
    return .Ok
}

metrics_window_shows_the_context_and_its_tools #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    open := true
    run_metrics_frame(g, &open)
    window :: find_window_by_name(g, "Dear ImGui Metrics/Debugger") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the metrics window is made")
        }
    testing.expect(t, window.active, "it's shown")
    cfg :: &g.debug_metrics_config
    testing.expect_eq(t, cfg.show_windows_rects_type, WRT_WorkRect, "windows' rectangles default to WorkRect")
    testing.expect_eq(t, cfg.show_tables_rects_type, TRT_WorkRect, "tables' rectangles default to WorkRect")

    // The nodes the other sections' tools show, opened as a click would, and the tools' overlays on
    metrics_open_node(g, "Tools")
    metrics_open_node(g, "Popups")
    metrics_open_node(g, "Tables")
    // The InputText node and the Inputs node locate items on hover, a debug tool
    if IMGUI_DEBUG_TOOLS_PORTED {
        metrics_open_node(g, "InputText")
        metrics_open_node(g, "Inputs")
        metrics_open_node(g, "Internal state")
    }
    metrics_open_node(g, "TypingSelect")
    metrics_open_node(g, "MultiSelect")
    metrics_open_node(g, "Settings")
    metrics_open_node(g, "Memory allocations")
    cfg.show_windows_rects = true
    cfg.show_windows_begin_order = true
    cfg.show_tables_rects = true
    cfg.show_text_encoding_viewer = true
    g.metrics_window_statics.text_encoding_buf[0] = 0x41
    g.debug_break_in_window = 0x1234
    run_metrics_frame(g, &open)
    run_metrics_frame(g, &open)
    testing.expect_eq(t, g.debug_break_in_window, 0, "the window's debug break cleared after a frame")
    testing.expect(t, window.active, "still shown")

    // The tables' rectangles in the "Other" window's foreground, every column's
    table :: pool_try_get_map_data(&g.tables, 0) or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table is made")
        }
    testing.expect_eq(t, table.columns_count, 2, "two columns")
    cfg.show_tables_rects_type = TRT_ColumnsRect
    run_metrics_frame(g, &open)
    testing.expect(t, window.active, "shown with the column rectangles too")
    return .Ok
}

metrics_window_shows_its_settings_highlighted_by_date #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    open := true
    g.platform_io.platform_session_date = 20260315
    run_metrics_frame(g, &open)
    metrics_open_node(g, "Settings")
    g.debug_metrics_config.settings_highlight_old_entries = true
    g.debug_metrics_config.settings_discard_months = 3
    run_metrics_frame(g, &open)
    testing.expect_eq(t, g.color_stack.count, 0, "the highlight's colors popped")
    return .Ok
}

debug_render_keyboard_preview_takes_the_board_size #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    new_frame(g)
    set_next_window_pos(g, f32.[10, 10])
    set_next_window_size(g, f32.[400, 300])
    _ = begin(g, "K")
    start :: get_cursor_screen_pos(g)
    debug_render_keyboard_preview(g, get_window_draw_list(g))
    r :: g.last_item_data.rect
    end(g)
    render(g)
    scale :: get_font_size(g) / 13.0
    step :: 35.0 * scale - 1.0
    _ = expect_near(t, r.min.x, start.x, "from the cursor")
    _ = expect_near(t, r.max.x - r.min.x, 3 * step + 2 * 9.0 * scale + 10.0, "three keys and two row offsets wide")
    _ = expect_near(t, r.max.y - r.min.y, 3 * step + 10.0, "three rows high")
    return .Ok
}

debug_text_encoding_shows_a_row_for_each_character #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    new_frame(g)
    set_next_window_pos(g, f32.[10, 10])
    set_next_window_size(g, f32.[400, 300])
    _ = begin(g, "E")
    // An ASCII letter, a 2-byte and a 3-byte character, and what follows a 0 left out
    debug_text_encoding(g, "a\u{e9}\u{20ac}\u{0}b")
    end(g)
    render(g)
    table :: pool_try_get_map_data(&g.tables, 0) or_else compute[ptr[mut ImGuiTable]] {
            return testing.require(t, false, "the table is made")
        }
    rows :: table.current_row
    columns :: table.columns_count
    testing.expect_eq(t, columns, 4, "offset, bytes, glyph and code point")
    testing.expect_eq(t, rows, 3, "the header row, then a row for each of the three characters")
    return .Ok
}

/** A frame of a window "B" with a debug break button "Break" at its cursor; whether it was pressed, and its rect. */
run_debug_break_frame :: fn(g : ptr[mut ImGuiContext], mouse : ImVec2, down : bool) -> (pressed : bool, rect : ImRect) {
    io_add_mouse_pos_event(&g.io, mouse.x, mouse.y)
    io_add_mouse_button_event(&g.io, 0, down)
    new_frame(g)
    set_next_window_pos(g, f32.[10, 10])
    set_next_window_size(g, f32.[300, 200])
    _ = begin(g, "B")
    pressed :: debug_break_button(g, "Break", "in a test")
    rect :: g.last_item_data.rect
    end(g)
    render(g)
    return pressed, rect
}

debug_break_button_presses_without_taking_the_active_id #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _, rect :: run_debug_break_frame(g, f32.[0, 0], false)
    middle :: f32.[im_floor((rect.min.x + rect.max.x) * 0.5), im_floor((rect.min.y + rect.max.y) * 0.5)]
    hovered_pressed, _ :: run_debug_break_frame(g, middle, false)
    testing.expect(t, !hovered_pressed, "hovering doesn't press it")

    clicked, _ :: run_debug_break_frame(g, middle, true)
    testing.expect(t, clicked, "a click presses it")
    testing.expect_eq(t, g.active_id, 0, "without taking the active ID")
    _, _ :: run_debug_break_frame(g, middle, false)

    io_add_key_event(&g.io, ImGuiKey.Pause, true)
    paused, _ :: run_debug_break_frame(g, middle, false)
    testing.expect(t, paused, "Pause presses it while it's hovered")
    io_add_key_event(&g.io, ImGuiKey.Pause, false)
    _, _ :: run_debug_break_frame(g, middle, false)

    // The mouse moved away first: a key and a move queued together reach the frames one after the other
    _, _ :: run_debug_break_frame(g, f32.[350, 250], false)
    io_add_key_event(&g.io, ImGuiKey.Pause, true)
    away, _ :: run_debug_break_frame(g, f32.[350, 250], false)
    testing.expect(t, !away, "Pause doesn't press it while it isn't hovered")
    return .Ok
}

metrics_window_shows_windows_draw_lists_and_viewports #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    open := true
    run_metrics_frame(g, &open)
    metrics_open_node(g, "Windows")
    metrics_open_node_in(g, "Windows", "By submission order (begin stack)")
    metrics_open_node(g, "DrawLists")
    metrics_open_node(g, "Viewports")
    metrics_open_node_in(g, "Viewports", "Monitors")
    metrics_open_node_in(g, "Viewports", "Inferred Z order (front-to-back)")
    metrics_open_node(g, "Docking")
    run_metrics_frame(g, &open)
    run_metrics_frame(g, &open)
    window :: find_window_by_name(g, "Dear ImGui Metrics/Debugger") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the metrics window is made")
        }
    testing.expect(t, window.active, "it's shown")
    testing.expect_eq(
        t,
        g.metrics_window_statics.viewports.count,
        g.viewports.count,
        "the inferred Z order lists every viewport"
    )
    return .Ok
}

show_font_atlas_lists_the_fonts_and_textures #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    atlas :: g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
            return testing.require(t, false, "the context has an atlas")
        }
    for frame in 0..<2 {
        new_frame(g)
        set_next_window_pos(g, f32.[10, 10])
        set_next_window_size(g, f32.[400, 400])
        _ = begin(g, "F")
        if frame == 1 {
            // The rects index opened, as a click would
            window :: get_current_window(g)
            storage_set_int(&window.state_storage, im_hash_str("Rects Index", window.id), 1)
        }
        show_font_atlas(g, atlas)
        end(g)
        render(g)
    }
    testing.expect(t, g.debug_metrics_config.show_font_preview, "the font preview on by default")
    testing.expect_eq(t, g.style_var_stack.count, 0, "the image border size popped")
    return .Ok
}
