package imgui

import runtime from "base:runtime"

/*
 * Ported from Dear ImGui's imgui.cpp, Copyright (c) 2014-2026 Omar Cornut, under the MIT license in LICENSE.txt.
 *
 * imgui.cpp's section INITIALIZATION, SHUTDOWN
 * : its functions, stubs until they're ported.
 */

/** Whether all of this section is ported, so the suite's tests that need it run. */
IMGUI_INITIALIZATION_PORTED :: false

// [SECTION] INITIALIZATION, SHUTDOWN

/*
 * Internal state access - if you want to share Dear ImGui state between modules (e.g. DLL) or allocate it yourself
 * Note that we still point to some static data and members (such as GFontAtlas), so the state instance you end up using
 * will point to the static data within its module
 */
get_current_context :: fn(g : ptr[mut ImGuiContext]) -> ptr[mut ImGuiContext]? {
    not_ported("GetCurrentContext isn't ported")
}

set_current_context :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("SetCurrentContext isn't ported")
}

set_allocator_functions :: fn(alloc_func : rawptr, free_func : rawptr, user_data : rawptr) {
    not_ported("SetAllocatorFunctions isn't ported")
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
    not_ported("GetAllocatorFunctions isn't ported")
}

/**
 * CreateContext, on the heap: its style dark, its font the atlas's.
 *
 * @param atlas Built by font_atlas_build; the caller keeps it for as long as the context is used.
 * @return The context; destroy_context gives it back.
 */
create_context :: fn(atlas #escaping : ptr[ImFontAtlas]) -> ptr[mut ImGuiContext] {
    g :: new(ImGuiContext)
    g.atlas = atlas
    g.font_size = atlas.font_size
    g.style = make_style()
    g.draw_list_shared_data = new(ImDrawListSharedData)
    g.draw_list_shared_data^ = make_draw_list_shared_data()
    g.io.ctx = g
    g.input_text_state.ctx = g
    g.input_text_state.stb = new(ImStbTexteditState)

    // Create default viewport, as upstream's Initialize does
    viewport :: new(ImGuiViewportP)
    viewport.id = IMGUI_VIEWPORT_DEFAULT_ID
    viewport.idx = 0
    viewport.platform_window_created = true
    viewport.flags = ImGuiViewportFlags_OwnedByApp
    array_add(&g.viewports, viewport)
    return g
}

/** DestroyContext: its windows and their lists, then it. */
destroy_context :: fn(g : ptr[mut ImGuiContext]) {
    for window in g.windows {
        free_window(g, window)
    }
    runtime.array_free(&g.windows)
    runtime.array_free(&g.windows_temp_sort_buffer)
    runtime.array_free(&g.current_window_stack)
    runtime.array_free(&g.windows_by_id.data)
    runtime.array_free(&g.item_flags_stack)
    runtime.array_free(&g.focus_scope_stack)
    runtime.array_free(&g.style_var_stack)
    runtime.array_free(&g.color_stack)
    for viewport in g.viewports {
        free(viewport)
    }
    runtime.array_free(&g.viewports)
    runtime.array_free(&g.windows_focus_order)
    runtime.array_free(&g.input_events_queue)
    runtime.array_free(&g.input_events_trail)
    runtime.array_free(&g.keys_routing_table.entries)
    runtime.array_free(&g.keys_routing_table.entries_next)
    runtime.array_free(&g.nav_focus_route)
    runtime.array_free(input_queue_characters_of(&g.io))
    runtime.array_free(&g.draw_data.cmd_lists)
    free_draw_list_shared_data(g.draw_list_shared_data)
    free(g.draw_list_shared_data)
    free(g.input_text_state.stb)
    free(g)
}

initialize :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("Initialize isn't ported")
}

// This function is merely here to free heap allocations.
shutdown :: fn(g : ptr[mut ImGuiContext]) {
    not_ported("Shutdown isn't ported")
}

/*
 * When using multiple context it can be helpful to give name a name.
 * (A) Will be visible in debugger, (B) Will be included in all IMGUI_DEBUG_LOG() calls, (C) Should be <= 15 characters
 * long.
 */
set_context_name :: fn(g : ptr[mut ImGuiContext], name : string) {
    not_ported("SetContextName isn't ported")
}

// No specific ordering/dependency support, will see as needed
add_context_hook :: fn(g : ptr[mut ImGuiContext], hook : ptr[ImGuiContextHook]) -> ImGuiID {
    not_ported("AddContextHook isn't ported")
}

// Deferred removal, avoiding issue with changing vector while iterating it
remove_context_hook :: fn(g : ptr[mut ImGuiContext], hook_id : ImGuiID) {
    not_ported("RemoveContextHook isn't ported")
}

/*
 * Call context hooks (used by e.g. test engine)
 * We assume a small number of hooks so all stored in same array
 * Iterate by index: a callback may add a hook, which reallocates the array. Hooks added here are called from the next
 * call.
 */
call_context_hooks :: fn(g : ptr[mut ImGuiContext], hook_type : ImGuiContextHookType) {
    not_ported("CallContextHooks isn't ported")
}
