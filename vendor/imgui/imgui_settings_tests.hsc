package imgui

import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"

/*
 * Tests of the SETTINGS section, upstream's behavior as the expectation: .ini text written from windows, read back
 * into another context, and the parsing of what upstream's sscanf reads.
 */

/** A frame with windows "A" and "B" set where asked the first time they appear, "B" collapsed when asked. */
settings_frame :: fn(g : ptr[mut ImGuiContext], collapse_b : bool = false) {
    g.io.mouse_pos = NOWHERE
    new_frame(g)
    set_next_window_pos(g, f32.[30, 40], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[200, 100], ImGuiCond.FirstUseEver)
    _ = begin(g, "A")
    text_unformatted(g, "A's text")
    end(g)
    set_next_window_pos(g, f32.[300, 50], ImGuiCond.FirstUseEver)
    set_next_window_size(g, f32.[120, 80], ImGuiCond.FirstUseEver)
    if collapse_b {
        set_next_window_collapsed(g, true, ImGuiCond.Always)
    }
    _ = begin(g, "B###WindowB")
    end(g)
    render(g)
}

/** The .ini text upstream writes for settings_frame's windows, after the implicit "Debug##Default" one. */
SETTINGS_EXPECTED :: "[Window][Debug##Default]\nPos=60,60\nSize=400,400\nCollapsed=0\n\n"
    + "[Window][A]\nPos=30,40\nSize=200,100\nCollapsed=0\n\n"
    + "[Window][WindowB]\nPos=300,50\nSize=120,80\nCollapsed=0\n\n"

writes_the_windows_places_and_sizes_as_ini_text #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    settings_frame(g)
    settings_frame(g)
    ini_size : usize = 0
    ini :: save_ini_settings_to_memory(g, &ini_size)
    testing.expect_eq(
        t,
        ini,
        SETTINGS_EXPECTED,
        "a [Window][name] entry for each, the name after any ### (upstream's ImHashSkipUncontributingPrefix)"
    )
    testing.expect_eq(t, ini_size, ini.count, "its size given back")
    testing.expect(t, g.settings_dirty_timer == 0, "saving leaves nothing to save")
    return .Ok
}

round_trips_window_settings_through_another_context #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    first :: new_ui()
    settings_frame(first.g, true)
    settings_frame(first.g, true)
    // Moved and resized after they appeared
    window_a :: find_window_by_name(first.g, "A") or_else compute[ptr[mut ImGuiWindow]] {
            free_ui(first)
            return testing.require(t, false, "window A")
        }
    set_window_pos_window(first.g, window_a, f32.[55, 66])
    set_window_size_window(first.g, window_a, f32.[210, 150])
    testing.expect(t, first.g.settings_dirty_timer > 0, "moving a window marks the settings dirty")
    settings_frame(first.g, true)
    saved :: strings.clone(save_ini_settings_to_memory(first.g)) or_else compute[string] {
            free_ui(first)
            return testing.require(t, false, "a copy of the text")
        }
    defer free_string(saved)
    free_ui(first)
    testing.expect(t, strings.contains(saved, "[Window][A]\nPos=55,66\nSize=210,150\nCollapsed=0\n"), "A as moved")
    testing.expect(t, strings.contains(saved, "[Window][WindowB]\nPos=300,50\nSize=120,80\nCollapsed=1\n"), "B")

    second :: new_ui()
    defer free_ui(second)
    g :: second.g
    load_ini_settings_from_memory(g, saved)
    testing.expect(t, g.settings_loaded, "loading marks the settings loaded")
    settings :: find_window_settings_by_id(g, im_hash_str("A", 0)) or_else compute[ptr[mut ImGuiWindowSettings]] {
            return testing.require(t, false, "A's settings read")
        }
    testing.expect(t, settings.pos.x == 55 && settings.pos.y == 66, "its position")
    testing.expect(t, settings.size.x == 210 && settings.size.y == 150, "its size")
    testing.expect_eq(t, window_settings_get_name(settings), "A", "its name kept")

    settings_frame(g)
    a :: find_window_by_name(g, "A") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "window A")
        }
    testing.expect(t, a.pos.x == 55 && a.pos.y == 66, "the window starts where it was, FirstUseEver ignored")
    testing.expect(t, a.size_full.x == 210 && a.size_full.y == 150, "at its size")
    b :: find_window_by_name(g, "B###WindowB") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "window B")
        }
    testing.expect(t, b.collapsed, "B collapsed as it was")
    settings_frame(g, true)
    testing.expect_eq(t, save_ini_settings_to_memory(g), saved, "and saving again writes the same text")
    return .Ok
}

loading_into_a_running_context_moves_its_windows #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    settings_frame(g)
    settings_frame(g)
    load_ini_settings_from_memory(g, "[Window][A]\nPos=10,20\nSize=90,70\n")
    a :: find_window_by_name(g, "A") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "window A")
        }
    testing.expect(t, a.pos.x == 10 && a.pos.y == 20, "the existing window is moved by ApplyAll")
    testing.expect(t, a.size_full.x == 90 && a.size_full.y == 70, "and resized")
    settings :: find_window_settings_by_window(g, a) or_else compute[ptr[mut ImGuiWindowSettings]] {
            return testing.require(t, false, "A's settings")
        }
    testing.expect(t, !settings.want_apply, "applied once")
    return .Ok
}

reads_lines_as_upstreams_sscanf_does #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    ini :: "; a comment\r\n[Window][Name [with] brackets]\r\nPos=0x10,-5\r\nSize=010, 20\r\nCollapsed=1\r\n"
        + "DockId=0x0000ABCD,2\r\nClassId=0x12\r\nViewportId=0x11111111\r\nViewportPos=3,4\r\nLastUsed=20260115\r\n"
        + "Unknown=1\r\n[Unknown][X]\r\nPos=1,1\r\n[Window][Second]\nDockId=0x5\nIsChild=1\n[Bad\n[NoName]\n"
    load_ini_settings_from_memory(g, ini)
    first :: find_window_settings_by_id(g, im_hash_str("Name [with] brackets", 0))
        or_else compute[ptr[mut ImGuiWindowSettings]] {
            return testing.require(t, false, "a name with brackets in it is read whole")
        }
    testing.expect(t, first.pos.x == 16 && first.pos.y == -5, "%i reads 0x as hexadecimal, and a sign")
    testing.expect(t, first.size.x == 8 && first.size.y == 20, "a leading 0 as octal, and blanks before a number")
    testing.expect(t, first.collapsed, "Collapsed")
    testing.expect(t, first.dock_id == 0xABCD && first.dock_order == 2, "DockId with an order")
    testing.expect_eq(t, first.class_id, cast[u32](0x12), "ClassId")
    testing.expect_eq(t, first.viewport_id, cast[u32](0x11111111), "ViewportId")
    testing.expect(t, first.viewport_pos.x == 3 && first.viewport_pos.y == 4, "ViewportPos")
    testing.expect_eq(t, packed_date_unpack(&first.last_used_date), 20260115, "LastUsed")
    testing.expect_eq(t, window_settings_get_name(first), "Name [with] brackets", "the name kept")

    second :: find_window_settings_by_id(g, im_hash_str("Second", 0)) or_else compute[ptr[mut ImGuiWindowSettings]] {
            return testing.require(t, false, "the second entry")
        }
    testing.expect(t, second.dock_id == 5 && second.dock_order == -1, "DockId without an order")
    testing.expect(t, second.is_child, "IsChild")
    testing.expect(t, find_window_settings_by_id(g, im_hash_str("X", 0)) == null, "an unknown type's entry skipped")
    testing.expect_eq(t, text_buffer_c_str(&g.settings_ini_data), ini, "the text kept, as upstream keeps it")
    return .Ok
}

ini_size_reads_only_the_start #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    ini :: "[Window][A]\nPos=1,2\n[Window][B]\nPos=3,4\n"
    load_ini_settings_from_memory(g, ini, 20)
    testing.expect(t, find_window_settings_by_id(g, im_hash_str("A", 0)) != null, "the first entry read")
    testing.expect(t, find_window_settings_by_id(g, im_hash_str("B", 0)) == null, "but nothing past ini_size")
    return .Ok
}

clear_window_settings_forgets_a_window #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    settings_frame(g)
    _ = save_ini_settings_to_memory(g)
    clear_window_settings(g, "A")
    a :: find_window_by_name(g, "A") or_else compute[ptr[mut ImGuiWindow]] {
            return testing.require(t, false, "window A")
        }
    testing.expect(t, (a.flags & ImGuiWindowFlags_NoSavedSettings) != 0, "the window saves no settings from now")
    testing.expect(t, a.pos.x == 60 && a.pos.y == 60, "and is back where a new window goes")
    ini :: save_ini_settings_to_memory(g)
    testing.expect(t, !strings.contains(ini, "[Window][A]"), "its entry is gone")
    testing.expect(t, strings.contains(ini, "[Window][WindowB]"), "the others kept")

    clear_ini_settings(g)
    testing.expect(t, chunk_stream_empty(&g.settings_windows), "clear_ini_settings drops every window's settings")
    testing.expect_eq(t, g.settings_handlers.count, 3, "and keeps the handlers")
    testing.expect(t, find_settings_handler(g, "Window") != null, "the window handler")
    testing.expect(t, find_settings_handler(g, "Table") != null, "the table handler")
    testing.expect(t, find_settings_handler(g, "Docking") != null, "and the docking handler")
    return .Ok
}

saving_after_a_change_waits_for_the_saving_rate #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    g.io.ini_saving_rate = 0.05
    settings_frame(g)
    testing.expect(t, g.settings_loaded, "the first frame loads the settings, from nothing without a file")
    mark_ini_settings_dirty_none(g)
    testing.expect(t, g.settings_dirty_timer > 0, "a change starts the timer")
    settings_frame(g)
    testing.expect(t, !g.io.want_save_ini_settings, "not saved before the rate's time passes")
    settings_frame(g)
    settings_frame(g)
    settings_frame(g)
    testing.expect(t, g.io.want_save_ini_settings, "then, without a file, the application is asked to save")
    testing.expect(t, g.settings_dirty_timer == 0, "and the timer stopped")
    return .Ok
}

saves_to_and_loads_from_a_file #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    path :: "imgui_settings_tests.ini"
    first :: new_ui()
    settings_frame(first.g)
    settings_frame(first.g)
    save_ini_settings_to_disk(first.g, path)
    expected :: strings.clone(save_ini_settings_to_memory(first.g)) or_else compute[string] {
            free_ui(first)
            return testing.require(t, false, "a copy of the text")
        }
    defer free_string(expected)
    free_ui(first)
    defer {
        _ = os.delete_file(path)
    }

    second :: new_ui()
    defer free_ui(second)
    load_ini_settings_from_disk(second.g, path)
    testing.expect_eq(t, text_buffer_c_str(&second.g.settings_ini_data), expected, "the file holds the text")
    testing.expect(t, find_window_settings_by_id(second.g, im_hash_str("A", 0)) != null, "read back")
    load_ini_settings_from_disk(second.g, "imgui_settings_tests_missing.ini")
    testing.expect(
        t,
        find_window_settings_by_id(second.g, im_hash_str("A", 0)) != null,
        "a missing file changes nothing"
    )
    return .Ok
}

settings_handlers_are_added_found_and_removed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    ui :: new_ui()
    defer free_ui(ui)
    g :: ui.g
    handler := ImGuiSettingsHandler.{type_name = "Mine", type_hash = im_hash_str("Mine", 0)}
    handler.write_all_fn = settings_tests_write_mine
    add_settings_handler(g, &handler)
    found :: find_settings_handler(g, "Mine") or_else compute[ptr[mut ImGuiSettingsHandler]] {
            return testing.require(t, false, "found by its type")
        }
    testing.expect_eq(t, found.type_name, "Mine", "the handler added")
    testing.expect(t, strings.contains(save_ini_settings_to_memory(g), "[Mine][Data]\nX=1\n"), "and it writes")
    remove_settings_handler(g, "Mine")
    testing.expect(t, find_settings_handler(g, "Mine") == null, "removed")
    return .Ok
}

settings_tests_write_mine :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    text_buffer_appendf(buf, "[%][Data]\nX=1\n\n", handler.type_name)
}
