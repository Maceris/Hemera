package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section INITIALIZATION, SHUTDOWN, with what ImGuiContext's constructor does beyond setting the fields'
 * defaults, which internal.hsc gives them.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_INITIALIZATION_PORTED :: true

// [SECTION] INITIALIZATION, SHUTDOWN

/*
 * Internal state access - if you want to share Dear ImGui state between modules (e.g. DLL) or allocate it yourself
 * Note that we still point to some static data and members (such as GFontAtlas), so the state instance you end up using
 * will point to the static data within its module
 */
/*
 * Upstream: GetCurrentContext gives GImGui, the context the other functions use. The port has no current context:
 * every function is given the one it uses, so this gives back the one it's given.
 */
/** GetCurrentContext: the context given, which every function is given in place of a current one. */
get_current_context :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiContext]? {
    return g
}

/*
 * Upstream: SetCurrentContext sets GImGui, the context the other functions use. The port has no current context, so
 * there's nothing to set: each function is given the context it uses.
 */
/** SetCurrentContext: nothing, as every function is given its context in place of a current one. */
set_current_context :: fn(g : ptr[mut ImGuiContext]) {}

/*
 * Upstream: SetAllocatorFunctions and GetAllocatorFunctions set and get the allocator IM_ALLOC uses. The port
 * allocates from Hemera's context allocator, which a caller changes through context as for any other code, so they
 * aren't ported.
 */
set_allocator_functions :: fn(alloc_func : rawptr, free_func : rawptr, user_data : rawptr) {
    not_ported("SetAllocatorFunctions isn't ported: allocations come from Hemera's context allocator")
}

/*
 * This is provided to facilitate copying allocators from one static/DLL boundary to another (e.g. retrieve default
 * allocator of your executable address space)
 */
get_allocator_functions :: fn(
    p_alloc_func : ptr[mut rawptr],
    p_free_func : ptr[mut rawptr],
    p_user_data : ptr[mut rawptr]
) {
    not_ported("GetAllocatorFunctions isn't ported: allocations come from Hemera's context allocator")
}

/*
 * Upstream: CreateContext makes the new context the current one when there was none, and SetCurrentContext then
 * picks it. The port has no current context: the caller passes the context it gets back to every function.
 */
/**
 * CreateContext: a context, initialized: its style dark, its main viewport made.
 *
 * @param shared_font_atlas An atlas to share with other contexts, which the caller keeps for as long as they're used;
 *     null for a new one, which the context owns and destroy_context frees.
 * @return The context, on the heap; destroy_context gives it back.
 */
create_context :: fn(shared_font_atlas #escaping : ptr[mut ImFontAtlas]? = null) -> ptr[mut ImGuiContext] {
    ctx :: new(ImGuiContext)
    construct_context(ctx, shared_font_atlas)
    initialize(ctx)
    return ctx
}

/*
 * Upstream: DestroyContext(NULL) destroys the current context. The port has no current context, so the one to destroy
 * is always given.
 */
/** DestroyContext: a context shut down and freed, with the atlas it owns. */
destroy_context :: fn(ctx : ptr[mut ImGuiContext]) {
    shutdown(ctx)
    free_draw_list_shared_data(ctx.draw_list_shared_data)
    free(ctx.draw_list_shared_data)
    free(ctx.input_text_state.stb)
    free(ctx)
}

/*
 * IMPORTANT: interactive elements requires a fixed ###xxx suffix, it must be same in ALL languages to allow for
 * automation.
 */
/** GLocalizationEntriesEnUS: the English text of each localized string. */
G_LOCALIZATION_ENTRIES_EN_US :: ImGuiLocEntry.[
    /*
     * "Dear ImGui " IMGUI_VERSION " (" IM_STRINGIFY(IMGUI_VERSION_NUM) ")". Hemera: + joins only strings, so the
     * number is written out; frame_tests.hsc checks it's DEAR_IMGUI_VERSION_NUM.
     */
    ImGuiLocEntry.{.VersionStr, "Dear ImGui " + DEAR_IMGUI_VERSION + " (19312)"},
    ImGuiLocEntry.{.TableSizeOne, "Size column to fit###SizeOne"},
    ImGuiLocEntry.{.TableSizeAllFit, "Size all columns to fit###SizeAll"},
    ImGuiLocEntry.{.TableSizeAllDefault, "Size all columns to auto###SizeAll"},
    ImGuiLocEntry.{.TableReset, "Reset"},
    // { ImGuiLocKey_TableResetAll,        "Reset to default###ResetAll"           },
    ImGuiLocEntry.{.TableResetOrder, "Reset order###ResetOrder"},
    ImGuiLocEntry.{.TableResetVisibility, "Reset visibility###ResetVisibility"},
    ImGuiLocEntry.{.TableResetSizing, "Reset sizing###ResetSizing"},
    ImGuiLocEntry.{.WindowingMainMenuBar, "(Main menu bar)"},
    ImGuiLocEntry.{.WindowingPopup, "(Popup)"},
    ImGuiLocEntry.{.WindowingUntitled, "(Untitled)"},
    ImGuiLocEntry.{.OpenLink_s, "Open '%'"},
    ImGuiLocEntry.{.CopyLink, "Copy Link###CopyLink"},
    ImGuiLocEntry.{.DockingHideTabBar, "Hide tab bar###HideTabBar"},
    ImGuiLocEntry.{.DockingHoldShiftToDock, "Hold SHIFT to enable Docking window."},
    ImGuiLocEntry.{.DockingDragToUndockOrMoveNode, "Click and drag to move or undock whole node."}
]

/*
 * Upstream's ImGuiContext(ImFontAtlas*) constructor, past the fields it gives values that are their defaults here.
 * Upstream: the constructor is the port's own function, as Hemera has no constructors.
 */
/**
 * ImGuiContext(shared_font_atlas): what a new context needs beyond its fields' defaults: the back pointers to it, its
 * atlas, its style.
 *
 * @param ctx A context just made, its fields at their defaults; on the heap, where the back pointers lead.
 * @param shared_font_atlas As create_context's.
 */
construct_context :: fn(ctx #escaping : ptr[mut ImGuiContext], shared_font_atlas #escaping : ptr[mut ImFontAtlas]?) {
    ctx.io.ctx = ctx
    ctx.input_text_state.ctx = ctx
    // Upstream: ImGuiInputTextState's constructor makes Stb, as ImGuiStyle's sets the style: here, the context's does
    ctx.input_text_state.stb = new(ImStbTexteditState)
    ctx.style = make_style()
    // ImDrawListSharedData's constructor; the context holds it on the heap (its field says why)
    ctx.draw_list_shared_data = new(ImDrawListSharedData)
    ctx.draw_list_shared_data^ = make_draw_list_shared_data()

    atlas :: shared_font_atlas or_else compute[ptr[mut ImFontAtlas]] {
            owned :: new(ImFontAtlas)
            owned^ = make_font_atlas()
            owned.owner_context = ctx
            give owned
        }
    ctx.io.fonts = atlas

    ctx.debug_flash_style_color_idx = cast[ImGuiCol](ImGuiCol_COUNT)
}

/** Initialize: the settings handlers, the localized text and the main viewport set up; called by create_context. */
initialize :: fn(g : ptr[mut ImGuiContext]) {
    assert(!g.initialized && !g.settings_loaded, "ImGui: a context initialized twice")

    // Add .ini handle for ImGuiWindow and ImGuiTable types
    ini_handler := ImGuiSettingsHandler.{}
    ini_handler.type_name = "Window"
    ini_handler.type_hash = im_hash_str("Window", 0)
    ini_handler.clear_all_fn = window_settings_handler_clear_all
    ini_handler.cleanup_fn = window_settings_handler_cleanup
    ini_handler.read_open_fn = window_settings_handler_read_open
    ini_handler.read_line_fn = window_settings_handler_read_line
    ini_handler.apply_all_fn = window_settings_handler_apply_all
    ini_handler.write_all_fn = window_settings_handler_write_all
    add_settings_handler(g, &ini_handler)
    // Until TABLES' settings are ported
    if TABLES_SETTINGS_PORTED {
        table_settings_add_settings_handler(g)
    }

    // Setup default localization table
    localize_register_entries(g, G_LOCALIZATION_ENTRIES_EN_US)

    /*
     * Setup default ImGuiPlatformIO clipboard/IME handlers.
     * Until PLATFORM DEPENDENT HELPERS is ported
     */
    if IMGUI_PLATFORM_HELPERS_PORTED {
        initialize_default_platform_handlers(&g.platform_io)
    }

    /*
     * Setup session starting date
     * Upstream: platform_io.platform_session_date is left 0, as upstream leaves it with IMGUI_DISABLE_TIME_FUNCTIONS,
     * until the port has the local date.
     */

    // Create default viewport
    viewport :: new(ImGuiViewportP)
    viewport.id = IMGUI_VIEWPORT_DEFAULT_ID
    viewport.idx = 0
    viewport.platform_window_created = true
    viewport.flags = ImGuiViewportFlags_OwnedByApp
    array_add(&g.viewports, viewport)
    runtime.array_resize(&g.temp_buffer, 1024 * 3 + 1)
    g.viewport_created_count += 1
    array_add(&g.platform_io.viewports, cast[ptr[mut ImGuiViewport]](viewport))

    // Build KeysMayBeCharInput[] lookup table (1 bit per named key)
    for value in ImGuiKey_NamedKey_BEGIN..<ImGuiKey_NamedKey_END {
        key :: cast[ImGuiKey](value)
        if (key >= .Key0 && key <= .Key9)
            || (key >= .A && key <= .Z)
            || (key >= .Keypad0 && key <= .Keypad9)
            || key == .Tab
            || key == .Space
            || key == .Apostrophe
            || key == .Comma
            || key == .Minus
            || key == .Period
            || key == .Slash
            || key == .Semicolon
            || key == .Equal
            || key == .LeftBracket
            || key == .RightBracket
            || key == .GraveAccent
            || key == .KeypadDecimal
            || key == .KeypadDivide
            || key == .KeypadMultiply
            || key == .KeypadSubtract
            || key == .KeypadAdd
            || key == .KeypadEqual {
            bit_array_set_bit(&g.keys_may_be_char_input, cast[i32](value))
        }
    }

    /*
     * Initialize Docking
     * Until DOCKING is ported
     */
    if IMGUI_DOCKING_PORTED {
        dock_context_initialize(g)
    }

    /*
     * Print a debug message when running with debug feature IMGUI_DEBUG_HIGHLIGHT_ALL_ID_CONFLICTS because it is very
     * slow. DO NOT COMMENT OUT THIS MESSAGE. IT IS DESIGNED TO REMIND YOU THAT IMGUI_DEBUG_HIGHLIGHT_ALL_ID_CONFLICTS
     * SHOULD ONLY BE TEMPORARILY ENABLED.
     * Upstream: the port has no IMGUI_DEBUG_HIGHLIGHT_ALL_ID_CONFLICTS, so no message.
     */

    /*
     * ImDrawList/ImFontAtlas are designed to function without ImGui, and 99% of it works without an ImGui context.
     * But this link allows us to facilitate/handle a few edge cases better.
     */
    atlas :: g.io.fonts
    g.draw_list_shared_data.context_ = g.io.ctx
    match atlas {
        case Some(it) => {
            register_font_atlas(g, it)
        }
        case None => {}
    }

    g.initialized = true
}

// This function is merely here to free heap allocations.
/** Shutdown: what the context holds freed, settings saved; called by destroy_context. */
shutdown :: fn(g : ptr[mut ImGuiContext]) {
    _ = im_assert_user_error(g, g.io.backend_platform_user_data == null, "Forgot to shutdown Platform backend?")
    _ = im_assert_user_error(g, g.io.backend_renderer_user_data == null, "Forgot to shutdown Renderer backend?")
    for viewport in g.viewports {
        _ = im_assert_user_error(
            g,
            viewport.renderer_user_data == null
                && viewport.platform_user_data == null
                && viewport.platform_handle == null,
            "Backend or app forgot to call DestroyPlatformWindows()?"
        )
    }

    /*
     * The fonts atlas can be used prior to calling NewFrame(), so we clear it even if g.Initialized is FALSE (which
     * would happen if we never called NewFrame)
     */
    /*
     * Upstream: a for over g.FontAtlases, which UnregisterFontAtlas erases from as it goes; here, the last one
     * unregistered until there are none, so none is skipped.
     */
    loop {
        atlas :: runtime.peek(g.font_atlases)
        unregister_font_atlas(g, atlas)
        if atlas.owner_context == g.io.ctx {
            assert(atlas.ref_count == 0, "Destroying context owning a ImFontAtlas which is still used elsewhere!")
            if atlas.ref_count == 0 {
                atlas.locked = false
                // Upstream: IM_DELETE(atlas)
                free_font_atlas(atlas)
                free(atlas)
            }
        }
    }
    while g.font_atlases.count > 0
    runtime.array_free(&g.font_atlases)
    runtime.array_free(&g.user_textures)
    runtime.array_free(&g.platform_io.textures)
    runtime.array_free(&g.draw_list_shared_data.temp_buffer)

    // Cleanup of other data are conditional on actually having initialized Dear ImGui.
    if !g.initialized {
        return void
    }

    /*
     * Save settings (unless we haven't attempted to load them: CreateContext/DestroyContext without a call to NewFrame
     * shouldn't save an empty file)
     */
    if g.settings_loaded && g.io.ini_filename != "" {
        save_ini_settings_to_disk(g, g.io.ini_filename)
    }

    /*
     * Shutdown extensions
     * Until DOCKING is ported
     */
    if IMGUI_DOCKING_PORTED {
        dock_context_shutdown(g)
    }

    call_context_hooks(g, .Shutdown)

    // Clear everything else
    for window in g.windows {
        free_window(g, window)
    }
    runtime.array_free(&g.windows)
    runtime.array_free(&g.windows_focus_order)
    runtime.array_free(&g.windows_temp_sort_buffer)
    g.current_window = null
    runtime.array_free(&g.current_window_stack)
    runtime.array_free(&g.windows_by_id.data)
    g.nav_window = null
    g.hovered_window = null
    g.hovered_window_under_moving_window = null
    g.active_id_window = null
    g.moving_window = null

    key_routing_table_clear(g, &g.keys_routing_table)

    runtime.array_free(&g.color_stack)
    runtime.array_free(&g.style_var_stack)
    runtime.array_free(&g.font_stack)
    runtime.array_free(&g.open_popup_stack)
    runtime.array_free(&g.begin_popup_stack)
    runtime.array_free(&g.tree_node_stack)

    g.current_viewport = null
    g.mouse_viewport = null
    g.mouse_last_hovered_viewport = null
    for viewport in g.viewports {
        free_viewport(viewport)
    }
    runtime.array_free(&g.viewports)

    // Upstream: ImPool::Clear runs each tab bar's destructor; here each alive one, found through the map, is freed
    for pair in g.tab_bars.map.data {
        if pair.val_i >= 0 && cast[usize](pair.val_i) < g.tab_bars.buf.count {
            free_tab_bar(pool_get_by_index(&g.tab_bars, pair.val_i))
        }
    }
    pool_clear(g, &g.tab_bars)
    runtime.array_free(&g.current_tab_bar_stack)

    runtime.array_free(&g.shrink_width_buffer)

    for &clipper_temp_data in g.clipper_temp_data {
        runtime.array_free(&clipper_temp_data.ranges)
    }
    runtime.array_free(&g.clipper_temp_data)

    // Upstream's ImPool::Clear runs ~ImGuiTable; a removed table was freed as it went, and a second free does nothing
    for &table in g.tables.buf {
        free_table(table)
    }
    pool_clear(g, &g.tables)
    for &table_temp_data in g.tables_temp_data {
        runtime.array_free(&table_temp_data.angled_headers_requests)
        runtime.array_free(&table_temp_data.reconcile_columns_requests)
        table_free_raw_data(table_temp_data.old_columns_raw_data)
        runtime.array_free(&table_temp_data.draw_splitter.channels)
    }
    runtime.array_free(&g.tables_temp_data)
    runtime.array_free(&g.draw_channels_temp_merge_buffer)

    pool_clear(g, &g.multi_select_storage)
    runtime.array_free(&g.multi_select_temp_data)

    runtime.array_free(&g.clipboard_handler_data)
    runtime.array_free(&g.menus_id_submitted_this_frame)
    input_text_state_clear_free_memory(&g.input_text_state)
    // Upstream's destructor frees these
    runtime.array_free(&g.input_text_state.callback_text_backup)
    runtime.array_free(&g.input_text_state.read_only_text)
    text_index_clear(g, &g.input_text_line_index)
    input_text_deactivated_state_clear_free_memory(&g.input_text_deactivated_state)

    chunk_stream_clear(g, &g.settings_windows)
    runtime.array_free(&g.settings_handlers)

    match g.log_file {
        case Some(log_file) => {
            // Upstream: the port has no stdout ImFileHandle, so every log file was opened and is closed
            _ = im_file_close(log_file)
            g.log_file = null
        }
        case None => {}
    }
    runtime.array_free(&g.log_buffer.buf)
    runtime.array_free(&g.debug_log_buf.buf)
    text_index_clear(g, &g.debug_log_index)

    // Upstream: ImGuiContext's and ImGuiIO's destructors free these
    runtime.array_free(&g.item_flags_stack)
    runtime.array_free(&g.group_stack)
    runtime.array_free(&g.focus_scope_stack)
    runtime.array_free(&g.drag_drop_payload_buf_heap)
    runtime.array_free(&g.tables_last_time_active)
    runtime.array_free(&g.user_textures)
    runtime.array_free(&g.input_events_queue)

    runtime.array_free(&g.input_events_trail)
    runtime.array_free(&g.nav_focus_route)
    runtime.array_free(&g.io.ctx.io.input_queue_characters)

    runtime.array_free(&g.platform_io.viewports)

    runtime.array_free(&g.hooks)
    runtime.array_free(&g.temp_buffer)

    g.initialized = false
}

/*
 * When using multiple context it can be helpful to give name a name.
 * (A) Will be visible in debugger, (B) Will be included in all IMGUI_DEBUG_LOG() calls, (C) Should be <= 15 characters
 * long.
 */
/**
 * SetContextName: a name for the context, for telling contexts apart.
 *
 * @param name Its first 15 bytes are kept, then a zero byte, as upstream's ImStrncpy keeps them.
 */
set_context_name :: fn(g : ptr[mut ImGuiContext], name : string) {
    bytes :: string_bytes(name)
    count :: min(bytes.count, g.context_name.count - 1)
    for i in 0..<g.context_name.count {
        g.context_name[i] = if i < count && i < bytes.count { bytes[i] } else { cast[u8](0) }
    }
}

// No specific ordering/dependency support, will see as needed
/**
 * AddContextHook: a callback the context calls at a point of each frame, until it's removed.
 *
 * @param hook Its callback, which mustn't be null, and its type; its hook_id must be 0. It's copied.
 * @return The hook's ID, for remove_context_hook; never 0.
 */
add_context_hook :: fn(g : ptr[mut ImGuiContext], hook : ptr[ImGuiContextHook]) -> ImGuiID {
    assert(
        hook.callback != null && hook.hook_id == 0 && hook.type_ != .PendingRemoval_,
        "ImGui: a context hook without a callback, already added, or of type PendingRemoval_"
    )
    added := hook^
    g.hook_id_next += 1
    added.hook_id = g.hook_id_next
    array_add(&g.hooks, added)
    return g.hook_id_next
}

// Deferred removal, avoiding issue with changing vector while iterating it
/**
 * RemoveContextHook: a hook marked to be removed, which new_frame does next; it isn't called from then on.
 *
 * @param hook_id What add_context_hook gave back; not 0. An ID no hook has is ignored.
 */
remove_context_hook :: fn(g : ptr[mut ImGuiContext], hook_id : ImGuiID) {
    assert(hook_id != 0, "ImGui: removing context hook 0")
    for &hook in g.hooks {
        if hook.hook_id == hook_id {
            hook.type_ = .PendingRemoval_
        }
    }
}

/*
 * Call context hooks (used by e.g. test engine)
 * We assume a small number of hooks so all stored in same array
 * Iterate by index: a callback may add a hook, which reallocates the array. Hooks added here are called from the next
 * call.
 */
/** CallContextHooks: the callback of each hook of a type, in the order they were added. */
call_context_hooks :: fn(g : ptr[mut ImGuiContext], hook_type : ImGuiContextHookType) {
    hooks_count :: g.hooks.count
    for n in 0..<hooks_count {
        // Bounds: hooks are only added during the loop, never removed, so the count only grows
        if n >= g.io.ctx.hooks.count {
            break
        }
        hook :: &g.io.ctx.hooks[n]
        if hook.type_ == hook_type {
            match hook.callback {
                case Some(callback) => {
                    callback(g, hook)
                }
                case None => {}
            }
        }
    }
}
