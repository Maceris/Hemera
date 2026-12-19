package imgui

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section SETTINGS. io.ini_filename of "" is upstream's NULL: no .ini file is loaded or saved.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_SETTINGS_PORTED :: true

// [SECTION] SETTINGS

/*
 * - UpdateSettings() [Internal]
 * - MarkIniSettingsDirty() [Internal]
 * - FindSettingsHandler() [Internal]
 * - ClearIniSettings() [Internal]
 * - LoadIniSettingsFromDisk()
 * - LoadIniSettingsFromMemory()
 * - SaveIniSettingsToDisk()
 * - SaveIniSettingsToMemory()
 *
 * - CreateNewWindowSettings() [Internal]
 * - FindWindowSettingsByID() [Internal]
 * - FindWindowSettingsByWindow() [Internal]
 * - ClearWindowSettings() [Internal]
 * - WindowSettingsHandler_***() [Internal]
 */

// Called by NewFrame()
update_settings :: fn(g : ptr[mut ImGuiContext]) {
    // Load settings on first frame (if not explicitly loaded manually before)
    if !g.settings_loaded {
        assert(chunk_stream_empty(&g.settings_windows), "UpdateSettings: window settings before they're loaded")
        if g.io.ini_filename != "" {
            load_ini_settings_from_disk(g, g.io.ini_filename)
        }
        g.settings_loaded = true
    }

    // Save settings (with a delay after the last modification, so we don't spam disk too much)
    if g.settings_dirty_timer > 0.0 {
        g.settings_dirty_timer -= g.io.delta_time
        if g.settings_dirty_timer <= 0.0 {
            if g.io.ini_filename != "" {
                save_ini_settings_to_disk(g, g.io.ini_filename)
            }
            else {
                /*
                 * Let user know they can call SaveIniSettingsToMemory(). user will need to clear
                 * io.WantSaveIniSettings themselves.
                 */
                g.io.want_save_ini_settings = true
            }
            g.settings_dirty_timer = 0.0
        }
    }
}

mark_ini_settings_dirty_none :: fn(g : ptr[mut ImGuiContext]) {
    if g.settings_dirty_timer <= 0.0 {
        g.settings_dirty_timer = g.io.ini_saving_rate
    }
}

mark_ini_settings_dirty :: fn(g : ptr[mut ImGuiContext], window : ptr[mut ImGuiWindow]) {
    if (window.flags & ImGuiWindowFlags_NoSavedSettings) == 0 {
        if g.settings_dirty_timer <= 0.0 {
            g.settings_dirty_timer = g.io.ini_saving_rate
        }
    }
}

/** Add a handler, copied into the context; its type_name mustn't be one already added. */
add_settings_handler :: fn(g : ptr[mut ImGuiContext], handler : ptr[ImGuiSettingsHandler]) {
    assert(find_settings_handler(g, handler.type_name) == null, "AddSettingsHandler: a handler of that type already")
    array_add(&g.settings_handlers, handler^)
}

remove_settings_handler :: fn(g : ptr[mut ImGuiContext], type_name : string) {
    type_hash :: im_hash_str(type_name, 0)
    for i in 0..<g.settings_handlers.count {
        if g.settings_handlers[i].type_hash == type_hash {
            runtime.array_remove(&g.settings_handlers, i)
            return void
        }
    }
}

/**
 * @return The handler of a type, in g.settings_handlers, good until a handler is added or removed; null when there's
 *     none.
 */
find_settings_handler :: fn(g : ptr[mut ImGuiContext], type_name : string) -> ptr[mut ImGuiSettingsHandler]? {
    type_hash :: im_hash_str(type_name, 0)
    for i in 0..<g.settings_handlers.count {
        // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
        if i >= g.settings_handlers.count {
            break
        }
        handler :: &g.settings_handlers[i]
        if handler.type_hash == type_hash {
            return handler
        }
    }
    return null
}

// Clear all settings (windows, tables, docking etc.)
clear_ini_settings :: fn(g : ptr[mut ImGuiContext]) {
    text_buffer_clear(g, &g.settings_ini_data)
    for i in 0..<g.settings_handlers.count {
        // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
        if i >= g.settings_handlers.count {
            break
        }
        handler :: &g.settings_handlers[i]
        match handler.clear_all_fn {
            case Some(clear_all_fn) => clear_all_fn(g, handler)
            case None => {}
        }
    }
}

cleanup_ini_settings :: fn(g : ptr[mut ImGuiContext], args : ptr[mut ImGuiSettingsCleanupArgs]) {
    if args.discard_all {
        for i in 0..<g.settings_handlers.count {
            // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
            if i >= g.settings_handlers.count {
                break
            }
            handler :: &g.settings_handlers[i]
            if args.type_hash_filter == 0 || handler.type_hash == args.type_hash_filter {
                match handler.clear_all_fn {
                    case Some(clear_all_fn) => clear_all_fn(g, handler)
                    case None => {}
                }
            }
        }
    }
    if g.platform_io.platform_session_date != 0 && args.discard_older_than_months != 0 {
        discard_older_than_date_p := make_packed_date(g.platform_io.platform_session_date)
        packed_date_subtract_months(&discard_older_than_date_p, args.discard_older_than_months)
        args.discard_older_than_date = packed_date_unpack(&discard_older_than_date_p)
    }
    for i in 0..<g.settings_handlers.count {
        // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
        if i >= g.settings_handlers.count {
            break
        }
        handler :: &g.settings_handlers[i]
        if args.type_hash_filter == 0 || handler.type_hash == args.type_hash_filter {
            match handler.cleanup_fn {
                case Some(cleanup_fn) => cleanup_fn(g, handler, args)
                case None => {}
            }
        }
    }
}

/** @param ini_filename The .ini file's path, as im_file_open takes it; nothing's loaded when it can't be read. */
load_ini_settings_from_disk :: fn(g : ptr[mut ImGuiContext], ini_filename : string) {
    file_data_size : usize = 0
    file_data :: im_file_load_to_memory(g, ini_filename, "rb", &file_data_size)
    if file_data == null {
        return void
    }
    if file_data_size > 0 {
        load_ini_settings_from_memory(g, string_of(cast[ptr[u8]](file_data), file_data_size), file_data_size)
    }
    free_array(view_of(cast[ptr[mut u8]](file_data), file_data_size))
}

/*
 * Zero-tolerance, no error reporting, cheap .ini parsing
 * Set ini_size==0 to let us use strlen(ini_data). Do not call this function with a 0 if your buffer is actually empty!
 */
/**
 * @param ini_data The .ini text.
 * @param ini_size How many bytes of ini_data to read, at most its count; 0 for all of it up to its first zero byte, as
 *     strlen reads it.
 */
load_ini_settings_from_memory :: fn(g : ptr[mut ImGuiContext], ini_data : string, ini_size : usize = 0) {
    assert(g.initialized, "LoadIniSettingsFromMemory: the context isn't initialized")
    /*
     * IM_ASSERT(!g.WithinFrameScope && "Cannot be called between NewFrame() and EndFrame()");
     * IM_ASSERT(g.SettingsLoaded == false && g.FrameCount == 0);
     */

    /*
     * For user convenience, we allow passing a non zero-terminated string (hence the ini_size parameter).
     * Upstream writes zero terminators within a writable copy; here each line and name is a part of the text, so the
     * copy is only kept, as upstream's is, to be browsed in Metrics.
     */
    size :: if ini_size == 0 { text_before_zero(string_bytes(ini_data)).count } else { ini_size }
    ini :: ini_data[0..<min(size, ini_data.count)]
    text_buffer_resize(g, &g.settings_ini_data, 0)
    text_buffer_append(&g.settings_ini_data, ini)
    buf_end :: ini.count

    /*
     * Call pre-read handlers
     * Some types will clear their data (e.g. dock information) some types will allow merge/override (window)
     */
    for i in 0..<g.settings_handlers.count {
        // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
        if i >= g.settings_handlers.count {
            break
        }
        handler :: &g.settings_handlers[i]
        match handler.read_init_fn {
            case Some(read_init_fn) => read_init_fn(g, handler)
            case None => {}
        }
    }

    entry_data : rawptr = null
    entry_handler : ptr[mut ImGuiSettingsHandler]? = null

    line : usize = 0
    loop {
        // Skip new lines markers, then find end of the line
        loop {
            line += 1
        }
        while str_char_at(ini, line) == '\n' || str_char_at(ini, line) == '\r'
        line_end := min(line, buf_end)
        loop {
            line_end += 1
        }
        while line_end < buf_end && ini[line_end] != '\n' && ini[line_end] != '\r'
        text :: ini[min(line, line_end)..<line_end]
        next :: line_end + 1
        if str_char_at(text, 0) == ';' {
            line = next
            continue
        }
        // Upstream's line_end > line: the '[' and the ']' are two bytes
        if text.count >= 2 && text[0] == '[' && text[text.count - 1] == ']' {
            /*
             * Parse "[Type][Name]". Note that 'Name' can itself contains [] characters, which is acceptable with the
             * current format and parsing code.
             */
            inside :: text[1..<text.count - 1]
            name_start := inside[inside.count..]
            type_end :: im_strchr_range(inside, ']')
            found := false
            match type_end {
                case Some(after_type) => {
                    match im_strchr_range(after_type[min(cast[usize](1), after_type.count)..], '[') {
                        case Some(it) => {
                            name_start = it
                            found = true
                        }
                        case None => {}
                    }
                }
                case None => {}
            }
            if !found {
                line = next
                continue
            }
            type_start :: inside[0..<inside.count - min((type_end or_else inside[inside.count..]).count, inside.count)]
            // Skip second '['
            name :: name_start[min(cast[usize](1), name_start.count)..]
            entry_handler = find_settings_handler(g, type_start)
            entry_data = null
            match entry_handler {
                case Some(handler) => {
                    match handler.read_open_fn {
                        case Some(read_open_fn) => entry_data = read_open_fn(g, handler, name)
                        case None => {}
                    }
                }
                case None => {}
            }
        }
        else if entry_handler != null && entry_data != null {
            // Let type handler parse the line
            handler :: entry_handler or_else intrinsics.trap()
            match handler.read_line_fn {
                case Some(read_line_fn) => read_line_fn(g, handler, entry_data, text)
                case None => {}
            }
        }
        line = next
    }
    while line < buf_end
    g.settings_loaded = true

    // Call post-read handlers
    cleanup_args := ImGuiSettingsCleanupArgs.{}
    if g.io.config_ini_settings_auto_discard_months > 0 {
        cleanup_args.discard_older_than_months = g.io.config_ini_settings_auto_discard_months
        cleanup_ini_settings(g, &cleanup_args)
    }
    for i in 0..<g.settings_handlers.count {
        // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
        if i >= g.settings_handlers.count {
            break
        }
        handler :: &g.settings_handlers[i]
        match handler.apply_all_fn {
            case Some(apply_all_fn) => apply_all_fn(g, handler)
            case None => {}
        }
    }
}

/** @param ini_filename The .ini file's path, as im_file_open takes it; "" saves nothing. */
save_ini_settings_to_disk :: fn(g : ptr[mut ImGuiContext], ini_filename : string) {
    g.settings_dirty_timer = 0.0
    if ini_filename == "" {
        return void
    }

    ini_data_size : usize = 0
    ini_data :: save_ini_settings_to_memory(g, &ini_data_size)
    f :: im_file_open(ini_filename, "wt") or_return void
    _ = im_file_write(cast[rawptr](ini_data.data), 1, cast[u64](ini_data_size), f)
    _ = im_file_close(f)
}

/*
 * Call registered handlers (e.g. SettingsHandlerWindow_WriteAll() + custom handlers) to write their stuff into a text
 * buffer
 */
/**
 * @param out_size Set to the text's count, when it's given.
 * @return The .ini text, the context's, good until settings are next saved or loaded.
 */
save_ini_settings_to_memory :: fn(g : ptr[mut ImGuiContext], out_size : ptr[mut usize]? = null) -> string {
    g.settings_dirty_timer = 0.0
    text_buffer_resize(g, &g.settings_ini_data, 0)
    for i in 0..<g.settings_handlers.count {
        // Bounds: a handler's function may add or remove handlers, which the checks can't rule out
        if i >= g.settings_handlers.count {
            break
        }
        handler :: &g.settings_handlers[i]
        match handler.write_all_fn {
            case Some(write_all_fn) => write_all_fn(g, handler, &g.settings_ini_data)
            case None => {}
        }
    }
    match out_size {
        case Some(it) => it^ = cast[usize](text_buffer_size(&g.settings_ini_data))
        case None => {}
    }
    return text_buffer_c_str(&g.settings_ini_data)
}

/**
 * @return The new settings, in g.settings_windows, good until settings are next created or cleared.
 */
create_new_window_settings :: fn(g : ptr[mut ImGuiContext], name_in : string) -> ptr[mut ImGuiWindowSettings] {
    name := name_in
    // Preserve the full string when ConfigDebugVerboseIniSettings is set to make .ini inspection easier.
    if !g.io.config_debug_ini_settings {
        name = im_hash_skip_uncontributing_prefix(name)
    }
    name_len :: name.count

    // Allocate chunk
    chunk_size :: size_of(ImGuiWindowSettings) + name_len + 1
    settings :: chunk_stream_alloc_chunk(&g.settings_windows, chunk_size)
    settings^ = ImGuiWindowSettings.{}
    settings.id = im_hash_str(name, 0)
    // Store with zero terminator
    name_at :: cast[mut rawptr](cast[usize](settings) + size_of(ImGuiWindowSettings))
    if name_len != 0 {
        intrinsics.mem_copy(name_at, cast[rawptr](name.data), name_len)
    }
    cast[ptr[mut u8]](cast[mut rawptr](cast[usize](name_at) + name_len))^ = 0

    return settings
}

/*
 * We don't provide a FindWindowSettingsByName() because Docking system doesn't always hold on names.
 * This is called once per window .ini entry + once per newly instantiated window.
 */
/** @return The settings of that ID not marked for deletion, in g.settings_windows; null when there are none. */
find_window_settings_by_id :: fn(g : ptr[mut ImGuiContext], id : ImGuiID) -> ptr[mut ImGuiWindowSettings]? {
    settings := chunk_stream_begin(&g.settings_windows)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        if it.id == id && !it.want_delete {
            return it
        }
        settings = chunk_stream_next_chunk(&g.settings_windows, it)
    }
    return null
}

// This is faster if you are holding on a Window already as we don't need to perform a search.
find_window_settings_by_window :: fn(
    g : ptr[mut ImGuiContext],
    window : ptr[mut ImGuiWindow]
) -> ptr[mut ImGuiWindowSettings]? {
    if window.settings_offset != -1 {
        return chunk_stream_ptr_from_offset(&g.settings_windows, window.settings_offset)
    }
    return find_window_settings_by_id(g, window.id)
}

/*
 * This will revert window to its initial state, including enabling the ImGuiCond_FirstUseEver/ImGuiCond_Once conditions
 * once more.
 */
clear_window_settings :: fn(g : ptr[mut ImGuiContext], name : string) {
    // IMGUI_DEBUG_LOG("ClearWindowSettings('%s')\n", name);
    window :: find_window_by_name(g, name)
    match window {
        case Some(it) => {
            it.flags |= ImGuiWindowFlags_NoSavedSettings
            init_or_load_window_settings(g, it, null)
            if it.dock_id != 0 {
                dock_context_process_undock_window(g, it, true)
            }
        }
        case None => {}
    }
    settings :: match window {
        case Some(it) => find_window_settings_by_window(g, it)
        case None => find_window_settings_by_id(g, im_hash_str(name, 0))
    }
    match settings {
        case Some(it) => it.want_delete = true
        case None => {}
    }
}

window_settings_handler_clear_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    for window in g.windows {
        window.settings_offset = -1
    }
    chunk_stream_clear(g, &g.settings_windows)
}

window_settings_handler_cleanup :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    args : ptr[mut ImGuiSettingsCleanupArgs]
) {
    settings := chunk_stream_begin(&g.settings_windows)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        is_valid :: packed_date_is_valid(&it.last_used_date)
        if (args.discard_older_than_date != 0 && packed_date_unpack(&it.last_used_date) < args.discard_older_than_date)
            || (args.discard_when_missing_date && !is_valid) {
            it.want_delete = true
        }
        if args.set_current_session_date_to_all || (args.set_current_session_date_when_missing_date && !is_valid) {
            it.last_used_date = g.session_date
        }
        settings = chunk_stream_next_chunk(&g.settings_windows, it)
    }
}

window_settings_handler_read_open :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    name : string
) -> rawptr {
    id :: im_hash_str(name, 0)
    settings :: match find_window_settings_by_id(g, id) {
        case Some(it) => {
            // Clear existing if recycling previous entry
            it^ = ImGuiWindowSettings.{}
            it
        }
        case None => create_new_window_settings(g, name)
    }
    settings.id = id
    settings.want_apply = true
    return cast[rawptr](settings)
}

window_settings_handler_read_line :: fn(
    g : ptr[mut ImGuiContext],
    a1 : ptr[mut ImGuiSettingsHandler],
    entry : rawptr,
    line : string
) {
    settings :: cast[ptr[mut ImGuiWindowSettings]](cast[mut rawptr](entry))
    x : i64 = 0
    y : i64 = 0
    i : i64 = 0
    u1 : i64 = 0
    if settings_scan(line, "Pos=", 0, &x, ",", 0, &y) == 2 {
        settings.pos = i16.[cast[i16](x), cast[i16](y)]
    }
    else if settings_scan(line, "Size=", 0, &x, ",", 0, &y) == 2 {
        settings.size = i16.[cast[i16](x), cast[i16](y)]
    }
    else if settings_scan(line, "ViewportId=0x", 16, &u1) == 1 {
        /*
         * Upstream reads "%08X", at most 8 digits: past 8 (which no .ini written here has) it keeps the first 8, and
         * this the low 32 bits
         */
        settings.viewport_id = cast[u32](u1)
    }
    else if settings_scan(line, "ViewportPos=", 0, &x, ",", 0, &y) == 2 {
        settings.viewport_pos = i16.[cast[i16](x), cast[i16](y)]
    }
    else if settings_scan(line, "Collapsed=", 10, &i) == 1 {
        settings.collapsed = i != 0
    }
    else if settings_scan(line, "IsChild=", 10, &i) == 1 {
        settings.is_child = i != 0
    }
    else if settings_scan(line, "LastUsed=", 10, &i) == 1 {
        settings.last_used_date = make_packed_date(cast[i32](i))
    }
    else if settings_scan(line, "DockId=0x", 16, &u1, ",", 10, &i) == 2 {
        settings.dock_id = cast[u32](u1)
        settings.dock_order = cast[i16](i)
    }
    else if settings_scan(line, "DockId=0x", 16, &u1) == 1 {
        settings.dock_id = cast[u32](u1)
        settings.dock_order = -1
    }
    else if settings_scan(line, "ClassId=0x", 16, &u1) == 1 {
        settings.class_id = cast[u32](u1)
    }
}

/**
 * What upstream's sscanf does for the window settings' lines: a text, an integer, and optionally a second text and
 * integer, each integer after blanks, as scanf's "%i" (base 0), "%d" (10) and "%X" (16) read one. The port's own.
 *
 * @param line The line.
 * @param prefix The text the line starts with.
 * @param base1 The first integer's base: 10 or 16, or 0 for scanf's "%i", which reads "0x" as hexadecimal and a
 *     leading "0" as octal.
 * @param out1 Set to the first integer, wrapped to 64 bits, when it's read.
 * @param separator The text after the first integer; "" with no second integer.
 * @param base2 The second integer's base, as base1.
 * @param out2 Set to the second integer when it's read; null with no second integer.
 * @return How many integers were read, as sscanf's: 0 when the line doesn't start with prefix.
 */
settings_scan :: fn(
    line : string,
    prefix : string,
    base1 : u64,
    out1 : ptr[mut i64],
    separator : string = "",
    base2 : u64 = 0,
    out2 : ptr[mut i64]? = null
) -> i32 {
    if line.count < prefix.count || line[0..<prefix.count] != prefix {
        return 0
    }
    read1 :: settings_scan_integer(line[prefix.count..], base1, out1)
    if read1 == 0 {
        return 0
    }
    p2 :: out2 or_return 1
    rest :: line[min(prefix.count + read1, line.count)..]
    if rest.count < separator.count || rest[0..<separator.count] != separator {
        return 1
    }
    if settings_scan_integer(rest[separator.count..], base2, p2) == 0 {
        return 1
    }
    return 2
}

/**
 * An integer read from the start of a text, after blanks, as scanf reads one. The port's own.
 *
 * @param s The text.
 * @param base_in 10 or 16, or 0 to tell it from the digits as "%i" does; 16 takes a "0x" before the digits, as "%X".
 * @param out Set to the integer, wrapped to 64 bits, when it's read.
 * @return How many bytes of s were read, to the integer's end; 0 when there were no digits to read.
 */
settings_scan_integer :: fn(s : string, base_in : u64, out : ptr[mut i64]) -> usize {
    at : usize = 0
    loop {
        at += 1
    }
    while str_char_at(s, at) == ' ' || str_char_at(s, at) == '\t'
    negative := false
    if str_char_at(s, at) == '+' || str_char_at(s, at) == '-' {
        negative = str_char_at(s, at) == '-'
        at += 1
    }
    base := base_in
    has_hex_prefix :: str_char_at(s, at) == '0'
        && (str_char_at(s, at + 1) == 'x' || str_char_at(s, at + 1) == 'X')
        && scan_digit_value(str_char_at(s, at + 2)) < 16
    if (base == 0 || base == 16) && has_hex_prefix {
        base = 16
        at += 2
    }
    else if base == 0 {
        base = if str_char_at(s, at) == '0' { 8 } else { 10 }
    }
    if scan_digit_value(str_char_at(s, at)) >= base {
        return 0
    }
    value : u64 = 0
    loop {
        value = value * base + scan_digit_value(str_char_at(s, at))
        at += 1
    }
    while scan_digit_value(str_char_at(s, at)) < base
    if negative {
        value = 0 - value
    }
    out^ = cast[i64](value)
    return at
}

// Apply to existing windows (if any)
window_settings_handler_apply_all :: fn(g : ptr[mut ImGuiContext], a1 : ptr[mut ImGuiSettingsHandler]) {
    settings := chunk_stream_begin(&g.settings_windows)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        if it.want_apply {
            match find_window_by_id(g, it.id) {
                case Some(window) => apply_window_settings(g, window, it)
                case None => {}
            }
            it.want_apply = false
        }
        settings = chunk_stream_next_chunk(&g.settings_windows, it)
    }
}

window_settings_handler_write_all :: fn(
    g : ptr[mut ImGuiContext],
    handler : ptr[mut ImGuiSettingsHandler],
    buf : ptr[mut ImGuiTextBuffer]
) {
    /*
     * Gather data from windows that were active during this session
     * (if a window wasn't opened in this session we preserve its settings)
     */
    for window in g.windows {
        if (window.flags & ImGuiWindowFlags_NoSavedSettings) != 0 {
            continue
        }

        settings :: find_window_settings_by_window(g, window) or_else compute[ptr[mut ImGuiWindowSettings]] {
                created :: create_new_window_settings(g, window_name(window))
                created.last_used_date = g.session_date
                window.settings_offset = chunk_stream_offset_from_ptr(&g.settings_windows, created)
                give created
            }
        assert(settings.id == window.id, "WindowSettingsHandler_WriteAll: settings of another window")
        settings.pos = vec2ih_of(window.pos - window.viewport_pos)
        settings.size = vec2ih_of(window.size_full)
        settings.viewport_id = window.viewport_id
        settings.viewport_pos = vec2ih_of(window.viewport_pos)
        match window.dock_node {
            case Some(dock_node) => {
                assert(dock_node.id == window.dock_id, "WindowSettingsHandler_WriteAll: dock node and dock_id differ")
            }
            case None => {}
        }
        settings.dock_id = window.dock_id
        settings.class_id = window.window_class.class_id
        settings.dock_order = window.dock_order
        settings.collapsed = window.collapsed
        // Cannot rely on ImGuiWindowFlags_ChildWindow here as docked windows have this set.
        settings.is_child = window.root_window != window
        settings.want_delete = false
        settings.last_used_date = g.session_date
    }

    /*
     * Write to text buffer
     * ballpark reserve
     */
    text_buffer_reserve(g, buf, text_buffer_size(buf) + chunk_stream_size(&g.settings_windows) * 6)
    settings := chunk_stream_begin(&g.settings_windows)
    loop {
        it :: match settings {
            case Some(p) => p
            case None => break
        }
        settings = chunk_stream_next_chunk(&g.settings_windows, it)
        if it.want_delete {
            continue
        }
        settings_name :: window_settings_get_name(it)
        // [Window][name]
        text_buffer_appendf(buf, "[%][%]\n", handler.type_name, settings_name)
        if it.is_child {
            text_buffer_appendf(buf, "IsChild=1\n")
            text_buffer_appendf(buf, "Size=%,%\n", it.size.x, it.size.y)
        }
        else {
            if it.viewport_id != 0 && it.viewport_id != IMGUI_VIEWPORT_DEFAULT_ID {
                text_buffer_appendf(buf, "ViewportPos=%,%\n", it.viewport_pos.x, it.viewport_pos.y)
                text_buffer_appendf(buf, "ViewportId=0x%{08X}\n", it.viewport_id)
            }
            if it.pos.x != 0 || it.pos.y != 0 || it.viewport_id == IMGUI_VIEWPORT_DEFAULT_ID {
                text_buffer_appendf(buf, "Pos=%,%\n", it.pos.x, it.pos.y)
            }
            if it.size.x != 0 || it.size.y != 0 {
                text_buffer_appendf(buf, "Size=%,%\n", it.size.x, it.size.y)
            }
            text_buffer_appendf(buf, "Collapsed=%\n", if it.collapsed { 1 } else { 0 })
            if it.dock_id != 0 {
                /*
                 * buf->appendf("TabId=0x%08X\n", ImHashStr("#TAB", 4, settings->ID)); // window->TabId: this is not
                 * read back but writing it makes "debugging" the .ini data easier.
                 */
                if it.dock_order == -1 {
                    text_buffer_appendf(buf, "DockId=0x%{08X}\n", it.dock_id)
                }
                else {
                    text_buffer_appendf(buf, "DockId=0x%{08X},%\n", it.dock_id, it.dock_order)
                }
                if it.class_id != 0 {
                    text_buffer_appendf(buf, "ClassId=0x%{08X}\n", it.class_id)
                }
            }
        }
        if g.io.config_ini_settings_save_last_used_date {
            last_used_date :: packed_date_unpack(&it.last_used_date)
            if last_used_date != 0 {
                text_buffer_appendf(buf, "LastUsed=%{08}\n", last_used_date)
            }
        }
        text_buffer_append(buf, "\n")
    }
}

/** ImVec2ih(const ImVec2&): each coordinate cast to a short, toward zero. */
vec2ih_of :: fn(v : ImVec2) -> ImVec2ih {
    return i16.[cast[i16](v.x), cast[i16](v.y)]
}
