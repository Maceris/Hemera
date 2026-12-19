package imgui

import testing from "std:testing"
import text_buffer from "std:text_buffer"

/*
 * Tests of CONTEXT, USER FACING STRUCTURES, INITIALIZATION and SHUTDOWN, of NewFrame, EndFrame and Render with the
 * MAIN CODE they call, and of the main viewport: upstream's behavior as the expectation. Most run frames of
 * test_fixtures.hsc's UiFixture.
 */

the_version_string_names_the_version #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    bytes : u8[64]
    expected := text_buffer.make(bytes[0..<bytes.count])
    text_buffer.append_format(&expected, "Dear ImGui % (%)", DEAR_IMGUI_VERSION, DEAR_IMGUI_VERSION_NUM)
    entry :: G_LOCALIZATION_ENTRIES_EN_US[0]
    testing.expect(t, entry.key == .VersionStr, "the version string comes first")
    testing.expect_eq(t, entry.text, text_buffer.as_string(&expected), "upstream's version and its number")
    return .Ok
}

/** A frame with nothing submitted to it: only the implicit "Debug##Default" window. */
run_empty_frame :: fn(g : ptr[mut ImGuiContext]) {
    g.io.mouse_pos = f32.[600, 400]
    new_frame(g)
    render(g)
}

a_context_without_an_atlas_makes_and_owns_one #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: create_context()
    defer destroy_context(g)
    fonts :: g.io.fonts or_else compute[ptr[mut ImFontAtlas]] {
            return testing.require(t, false, "the context made an atlas")
        }
    testing.expect(t, fonts.owner_context == g, "which it owns")
    testing.expect(t, g.initialized, "and it's initialized")
    if g.viewports.count != 1 {
        return testing.require(t, false, "with the main viewport")
    }
    first_viewport :: cast[ptr[mut ImGuiViewport]](g.viewports[0])
    testing.expect_eq(t, g.platform_io.viewports.count, 1, "the platform io lists it")
    testing.expect(t, get_main_viewport(g) == first_viewport, "as the main one")
    testing.expect_eq(t, get_version(), DEAR_IMGUI_VERSION, "upstream's version")
    testing.expect(t, get_io(g) == &g.io && get_platform_io(g) == &g.platform_io, "get_io and get_platform_io")
    return .Ok
}

a_context_over_a_shared_atlas_leaves_it_to_its_owner #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    atlas :: new(ImFontAtlas)
    atlas^ = make_font_atlas()
    defer {
        free_font_atlas(atlas)
        free(atlas)
    }
    g :: create_context(atlas)
    testing.expect(t, g.io.fonts == atlas, "the context uses the atlas it was given")
    testing.expect(t, atlas.owner_context == null, "without owning it")
    testing.expect(t, atlas.ref_count == 1 && g.font_atlases.count == 1, "registered with it")
    destroy_context(g)
    testing.expect(t, atlas.ref_count == 0, "and let go of when it's destroyed")
    return .Ok
}

set_context_name_keeps_15_bytes_and_a_zero #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    set_context_name(g, "Main")
    testing.expect(t, g.context_name[0] == 'M' && g.context_name[3] == 'n' && g.context_name[4] == 0, "a short name")
    set_context_name(g, "A name longer than sixteen bytes")
    testing.expect(t, g.context_name[14] == 't' && g.context_name[15] == 0, "a long one cut to 15 bytes")
    return .Ok
}

/** A hook's callback: one more call counted in the i32 its user data points at. */
count_hook_call :: fn(ctx : ptr[mut ImGuiContext], hook : ptr[mut ImGuiContextHook]) {
    count :: cast[ptr[mut i32]](hook.user_data)
    count^ += 1
}

context_hooks_are_called_until_removed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    counts :: new(i32[2])
    defer free(counts)
    pre := ImGuiContextHook.{type_ = .NewFramePre, callback = count_hook_call, user_data = cast[rawptr](&counts[0])}
    post := ImGuiContextHook.{type_ = .RenderPost, callback = count_hook_call, user_data = cast[rawptr](&counts[1])}
    pre_id :: add_context_hook(g, &pre)
    post_id :: add_context_hook(g, &post)
    testing.expect(t, pre_id != 0 && post_id != pre_id, "each hook gets its own ID")

    run_empty_frame(g)
    run_empty_frame(g)
    testing.expect(t, counts[0] == 2 && counts[1] == 2, "each called once a frame, at its point")

    remove_context_hook(g, pre_id)
    testing.expect_eq(t, g.hooks.count, 2, "a removed hook stays until the next frame")
    run_empty_frame(g)
    testing.expect(t, counts[0] == 2 && counts[1] == 3, "but isn't called again")
    testing.expect_eq(t, g.hooks.count, 1, "and is gone after new_frame")
    return .Ok
}

the_io_event_queue_takes_events_and_clears #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    io :: &g.io
    io_add_mouse_pos_event(io, 10.5, 20.5)
    testing.expect_eq(t, g.input_events_queue.count, 1, "a position")
    io_add_focus_event(io, false)
    testing.expect_eq(t, g.input_events_queue.count, 2, "a focus change")
    io_clear_events_queue(io)
    testing.expect_eq(t, g.input_events_queue.count, 0, "cleared")

    io_add_input_character(io, cast[u32]('x'))
    io_add_input_character(io, 0)
    testing.expect_eq(t, g.input_events_queue.count, 1, "a character; 0 isn't one")
    io_add_input_characters_utf8(io, "\u{e9}")
    testing.expect_eq(t, g.input_events_queue.count, 2, "UTF-8 decoded to characters")
    io_set_app_accepting_events(io, false)
    io_add_mouse_pos_event(io, 1, 2)
    testing.expect_eq(t, g.input_events_queue.count, 2, "no events while the application doesn't accept them")

    return .Ok
}

scale_all_sizes_scales_the_style #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    style := make_style()
    padding :: style.window_padding
    style_scale_all_sizes(&style, 2)
    testing.expect_eq(t, style.window_padding.x, im_trunc(padding.x * 2), "sizes doubled, truncated")
    testing.expect_eq(t, style.main_scale, 2, "and the scale kept")
    return .Ok
}

render_leaves_draw_data_until_the_next_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    testing.expect(t, get_draw_data(g) == null, "none before the first render")
    run_empty_frame(g)
    draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    testing.expect_eq(t, draw_data.cmd_lists.count, 0, "the unused implicit window isn't drawn")
    testing.expect(t, draw_data.display_size.x == 640 && draw_data.display_size.y == 480, "over the display")
    testing.expect_eq(t, draw_data.frame_count, 1, "of the first frame")
    testing.expect_eq(t, get_frame_count(g), 1, "one frame counted")
    testing.expect_eq(t, g.frame_count_ended, 1, "render ended it")
    main :: get_main_viewport(g) or_else compute[ptr[mut ImGuiViewport]] {
            return testing.require(t, false, "a main viewport")
        }
    testing.expect(t, main.size.x == 640 && main.size.y == 480, "the main viewport follows the display size")

    g.io.mouse_pos = f32.[600, 400]
    new_frame(g)
    testing.expect(t, get_draw_data(g) == null, "and none again in the next frame, until it renders")
    testing.expect(t, get_current_window_read(g) != null, "within which the implicit window is current")
    render(g)
    return .Ok
}

the_implicit_window_is_drawn_once_used #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame in 0..<2 {
        g.io.mouse_pos = f32.[600, 400]
        new_frame(g)
        text_unformatted(g, "into Debug##Default")
        render(g)
    }
    draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    testing.expect_eq(t, draw_data.cmd_lists.count, 1, "the implicit window, written to")
    return .Ok
}

background_and_foreground_lists_go_behind_and_in_front #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    for frame in 0..<2 {
        _ = run_frame(g, f32.[600, 400], false)
    }
    g.io.mouse_pos = f32.[600, 400]
    new_frame(g)
    background :: get_background_draw_list(g, null) or_else compute[ptr[mut ImDrawList]] {
            return testing.require(t, false, "a background list")
        }
    foreground :: get_foreground_draw_list(g, null) or_else compute[ptr[mut ImDrawList]] {
            return testing.require(t, false, "a foreground list")
        }
    draw_list_add_rect_filled(background, f32.[0, 0], f32.[10, 10], IM_COL32_WHITE)
    draw_list_add_rect_filled(foreground, f32.[0, 0], f32.[10, 10], IM_COL32_WHITE)
    _ = begin(g, "Spike")
    end(g)
    render(g)
    draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    if draw_data.cmd_lists.count != 3 {
        return testing.require(t, false, "background, window, foreground")
    }
    first :: draw_data.cmd_lists[0]
    last :: draw_data.cmd_lists[2]
    testing.expect(t, first == background, "the background first")
    testing.expect(t, last == foreground, "the foreground last")
    total_vtx : usize = 0
    for list in draw_data.cmd_lists {
        total_vtx += list.vtx_buffer.count
    }
    testing.expect_eq(t, cast[i32](total_vtx), draw_data.total_vtx_count, "the vertices counted")
    return .Ok
}

a_click_on_a_window_focuses_it_and_the_void_unfocuses #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    away :: f32.[600, 400]
    _ = run_frame(g, away, false)
    _ = run_frame(g, away, false)
    window :: find_window_by_id(g, im_hash_str("Spike", 0)) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    // The title bar's middle, away from its buttons and the resize grips
    inside :: window.pos + f32.[window.size.x * 0.5, window.title_bar_height * 0.5]

    _ = run_frame(g, inside, false)
    testing.expect(t, g.hovered_window == window, "hovered")
    testing.expect(t, g.io.want_capture_mouse, "the mouse is the UI's")
    _ = run_frame(g, inside, true)
    testing.expect(t, g.nav_window == window, "a click in it focuses it")
    testing.expect_eq(t, g.active_id, window.move_id, "and starts moving it")
    _ = run_frame(g, inside, false)
    testing.expect_eq(t, g.active_id, 0, "let go, it's released")
    _ = run_frame(g, away, false)
    testing.expect(t, g.hovered_window == null && !g.io.want_capture_mouse, "off it, nothing's hovered")
    _ = run_frame(g, away, true)
    testing.expect(t, g.nav_window == null, "and a click in the void unfocuses")
    return .Ok
}

unused_windows_are_compacted_and_awoken #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    _ = run_frame(g, f32.[600, 400], false)
    _ = run_frame(g, f32.[600, 400], false)
    window :: find_window_by_id(g, im_hash_str("Spike", 0)) or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "the window exists")
        }
    // A negative timer compacts every window at once, as io.config_memory_compact_timer says
    g.io.config_memory_compact_timer = -1
    run_empty_frame(g)
    testing.expect(t, window.memory_compacted, "compacted")

    testing.expect_eq(t, window.draw_list.vtx_buffer.capacity, 0, "its draw list given back")
    testing.expect(t, window.memory_draw_list_vtx_capacity > 0, "and its size remembered")
    _ = run_frame(g, f32.[600, 400], false)
    testing.expect(t, !window.memory_compacted, "Begun again, it's awoken")
    draw_data :: get_draw_data(g) or_else compute[ptr[mut ImDrawData]] {
            return testing.require(t, false, "render left draw data")
        }
    testing.expect_eq(t, draw_data.cmd_lists.count, 1, "and drawn")
    return .Ok
}

a_shortcuts_activation_lasts_one_frame #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    run_empty_frame(g)
    // As ItemHandleShortcut() leaves it, for NavUpdate to clear at the next frame
    g.nav_activate_id = 1234
    g.nav_activate_down_id = 1234
    g.nav_activate_pressed_id = 1234
    g.nav_activate_flags = ImGuiActivateFlags_FromShortcut
    run_empty_frame(g)
    testing.expect(
        t,
        g.nav_activate_id == 0 && g.nav_activate_down_id == 0 && g.nav_activate_pressed_id == 0,
        "cleared by the next new_frame"
    )
    testing.expect_eq(t, g.nav_activate_flags, ImGuiActivateFlags_None, "with its flags")
    return .Ok
}

background_and_foreground_lists_join_the_shared_data #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.mouse_pos = f32.[600, 400]
    new_frame(g)
    background :: get_background_draw_list(g, get_main_viewport(g)) or_else compute[ptr[mut ImDrawList]] {
            return testing.require(t, false, "a background list")
        }
    foreground :: get_foreground_draw_list(g, get_main_viewport(g)) or_else compute[ptr[mut ImDrawList]] {
            return testing.require(t, false, "a foreground list")
        }
    found := 0
    for draw_list in g.draw_list_shared_data.draw_lists {
        if draw_list == background || draw_list == foreground {
            found += 1
        }
    }
    testing.expect_eq(t, found, 2, "both are in the shared data's list, so texture swaps reach them")
    render(g)
    return .Ok
}

a_software_mouse_cursor_is_drawn_in_front #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.mouse_draw_cursor = true
    g.io.mouse_pos = f32.[100, 100]
    new_frame(g)
    render(g)
    foreground :: get_foreground_draw_list(g, get_main_viewport(g)) or_else compute[ptr[mut ImDrawList]] {
            return testing.require(t, false, "the cursor made a foreground list")
        }
    // Its shadow twice, its border and its fill: four images of four vertices each
    testing.expect_eq(t, foreground.vtx_buffer.count, 16, "the arrow's four images")
    return .Ok
}
