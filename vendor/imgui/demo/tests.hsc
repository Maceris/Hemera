package imgui_demo

import intrinsics from "base:intrinsics"
import strings from "std:strings"
import testing from "std:testing"
import imgui from "vendor:imgui"

/*
 * The demo's tests: show_demo_window run for frames with its headers open, and then with everything in it open, so
 * every section that's ported runs and none reaches a stub of the library's (which would end the test binary).
 */

SANS :: #file_data("../../../apps/compiler/test/back_end/fonts/NotoSans-Regular.ttf")

/** The demo window's collapsing headers, by their labels. */
HEADERS :: string.[
    "Help",
    "Configuration",
    "Window options",
    "Widgets",
    "Layout & Scrolling",
    "Popups & Modal windows",
    TABLES_HEADER,
    "Inputs & Focus"
]

/** The Tables demo's collapsing header. */
TABLES_HEADER :: "Tables & Columns"

/** The legacy Columns demo's tree node, the last of the Tables demo's, outside its "Tables" ID scope. */
LEGACY_COLUMNS_NODE :: "Legacy Columns API"

/** What the open hook does, kept in g.test_engine. */
Opener :: struct {
    /** Open everything openable, not only the headers. */
    everything : bool,
    /** How many items it opened this frame. */
    opened : i32,
    /** How many items it opened in all. */
    total_opened : i32,
    /** The labels of the headers it saw this run. */
    headers_seen : bool[HEADERS.count],
    /** Open only the Tables demo: its header, and everything under its "Tables" ID or the legacy Columns node. */
    tables_only : bool,
    /** The ID the Tables demo pushes ("Tables"), once its header is seen; 0 before. */
    tables_scope : imgui.ImGuiID,
    /** The legacy Columns demo's tree node's ID, which it pushes when open, once seen; 0 before. */
    columns_scope : imgui.ImGuiID,
}

/*
 * Whether an openable item is the Tables demo's, for an Opener with tables_only: its header, the legacy Columns node,
 * or an item under either's ID. Records the scopes as their items are seen.
 */
in_tables_demo :: fn(
    g : ptr[mut imgui.ImGuiContext],
    opener : ptr[mut Opener],
    id : imgui.ImGuiID,
    label : string
) -> bool {
    if strings.equal(label, TABLES_HEADER) {
        // The hook runs as the header is added, so the ID stack's top is the seed PushID("Tables") hashes with next
        opener.tables_scope = imgui.get_id(g, "Tables")
        return true
    }
    if strings.equal(label, LEGACY_COLUMNS_NODE) {
        opener.columns_scope = id
        return true
    }
    window :: g.current_window or_return false
    for scope in window.id_stack {
        if scope != 0 && (scope == opener.tables_scope || scope == opener.columns_scope) {
            return true
        }
    }
    return false
}

/** A context with Noto Sans at 16 pixels, set up as a backend with RendererHasTextures sets it up. */
new_demo_context :: fn() -> ptr[mut imgui.ImGuiContext] {
    g :: imgui.create_context()
    g.io.display_size = f32.[1280, 1024]
    g.io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures
    // No .ini file: the tests leave nothing behind
    g.io.ini_filename = ""
    atlas :: g.io.fonts or_else compute[ptr[mut imgui.ImFontAtlas]] {
            assert(false, "the context has an atlas")
            intrinsics.trap()
        }
    cfg := imgui.ImFontConfig.{}
    cfg.font_data_owned_by_atlas = false
    _ = imgui.font_atlas_add_font_from_memory_ttf(atlas, SANS[0..<SANS.count], 16, &cfg)
    return g
}

/** ImGuiTestEngineHook_ItemInfo: opens each closed header, or each closed openable item, for the next frame. */
open_hook :: fn(
    g : ptr[mut imgui.ImGuiContext],
    id : imgui.ImGuiID,
    label : string,
    flags : imgui.ImGuiItemStatusFlags
) {
    opener :: cast[ptr[mut Opener]](g.test_engine)
    if (flags & imgui.ImGuiItemStatusFlags_Openable) == 0 {
        return void
    }
    is_header := false
    for i in 0..<HEADERS.count {
        if strings.equal(label, HEADERS[i]) {
            is_header = true
            opener.headers_seen[i] = true
        }
    }
    if opener.tables_only {
        if !in_tables_demo(g, opener, id, label) {
            return void
        }
    }
    else if !is_header && !opener.everything {
        return void
    }
    /*
     * A menu is openable too, and reports itself closed until it's clicked or hovered: what's stored open already
     * and still reports closed isn't a tree node, so it's left alone
     */
    if (flags & imgui.ImGuiItemStatusFlags_Opened) == 0
        && !imgui.tree_node_get_open(g, id, imgui.ImGuiTreeNodeFlags_None) {
        imgui.tree_node_set_open(g, id, true)
        opener.opened += 1
        opener.total_opened += 1
    }
}

/** One frame of the demo window, its window open. */
demo_frame :: fn(g : ptr[mut imgui.ImGuiContext], state : ptr[mut DemoState], open : ptr[mut bool]) {
    g.io.delta_time = 1.0 / 60.0
    imgui.new_frame(g)
    show_demo_window(g, state, open)
    imgui.render(g)
}

/** Frames of the demo with `opener` opening what it's asked to, until nothing new opens; returns the frames run. */
run_opening :: fn(
    g : ptr[mut imgui.ImGuiContext],
    state : ptr[mut DemoState],
    opener #escaping : ptr[mut Opener]
) -> i32 {
    g.test_engine = opener
    g.test_engine_hooks.item_info = open_hook
    g.test_engine_hook_items = true
    open := true
    frames : i32 = 0
    quiet_frames := 0
    // A node opened shows its children the frame after, so stop after two frames opening nothing
    loop {
        opener.opened = 0
        demo_frame(g, state, &open)
        frames += 1
        if opener.opened == 0 {
            quiet_frames += 1
        }
        else {
            quiet_frames = 0
        }
    }
    while quiet_frames < 2 && frames < 200
    g.test_engine_hook_items = false
    g.test_engine_hooks.item_info = null
    g.test_engine = null
    return frames
}

show_demo_window_runs_closed #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_demo_context()
    defer imgui.destroy_context(g)
    state := DemoState.{}
    defer free_demo_state(&state)
    open := true
    for frame in 0..<3 {
        demo_frame(g, &state, &open)
    }
    window :: imgui.find_window_by_name(g, "Dear ImGui Demo") or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the demo window was begun")
        }
    testing.expect(t, window.active, "it's shown")
    testing.expect(t, open, "and still open")
    return .Ok
}

/** Sets every "Examples" menu item's flag in the demo's data, the main menu bar's included. */
open_every_example_app :: fn(state : ptr[mut DemoState]) {
    demo_data :: &state.show_demo_window.demo_data
    demo_data.show_main_menu_bar = true
    demo_data.show_app_assets_browser = true
    demo_data.show_app_console = true
    demo_data.show_app_custom_rendering = true
    demo_data.show_app_documents = true
    demo_data.show_app_dock_space = true
    demo_data.show_app_image_viewer = true
    demo_data.show_app_log = true
    demo_data.show_app_layout = true
    demo_data.show_app_property_editor = true
    demo_data.show_app_simple_overlay = true
    demo_data.show_app_auto_resize = true
    demo_data.show_app_constrained_resize = true
    demo_data.show_app_fullscreen = true
    demo_data.show_app_long_text = true
    demo_data.show_app_window_titles = true
}

/** The windows of the example apps that are ported, by name. */
EXAMPLE_APP_WINDOWS :: string.[
    "##MainMenuBar",
    "Example: Documents",
    "Example: Assets Browser",
    "Example: Console",
    "Example: Custom rendering",
    "Example: Image Viewer",
    "Example: Log",
    "Example: Property editor",
    "Example: Simple layout",
    "Example: Simple overlay",
    "Example: Auto-resizing window",
    "Example: Constrained Resize",
    "Example: Fullscreen window",
    "Example: Long text display",
    "Same title as another window##1",
    "Same title as another window##2"
]

show_demo_window_runs_with_every_example_app_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_demo_context()
    defer imgui.destroy_context(g)
    state := DemoState.{}
    defer free_demo_state(&state)
    open_every_example_app(&state)
    open := true
    for frame in 0..<3 {
        demo_frame(g, &state, &open)
    }
    for name in EXAMPLE_APP_WINDOWS {
        found :: imgui.find_window_by_name(g, name) != null
        testing.expect(
            t,
            found,
            strings.format("the % window was begun", name) or_else "an example app's window was begun"
        )
    }
    // Every app is still open: none closed itself
    demo_data :: &state.show_demo_window.demo_data
    testing.expect(t, demo_data.show_app_console && demo_data.show_app_log, "the apps stay open")
    return .Ok
}

show_demo_window_runs_with_each_header_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_demo_context()
    defer imgui.destroy_context(g)
    state := DemoState.{}
    defer free_demo_state(&state)
    opener := new(Opener)
    defer free(opener)
    frames :: run_opening(g, &state, opener)
    testing.expect(t, frames < 200, "the headers stop opening")
    for i in 0..<HEADERS.count {
        seen :: opener.headers_seen[i]
        testing.expect(t, seen, strings.format("the % header is shown", HEADERS[i]) or_else "a header is shown")
    }
    // A few more frames with them open
    open := true
    for frame in 0..<3 {
        demo_frame(g, &state, &open)
    }
    return .Ok
}

show_demo_window_runs_with_everything_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_demo_context()
    defer imgui.destroy_context(g)
    state := DemoState.{}
    defer free_demo_state(&state)
    opener := new(Opener)
    defer free(opener)
    opener.everything = true
    frames :: run_opening(g, &state, opener)
    testing.expect(t, frames < 200, "the tree nodes stop opening")
    testing.expect(
        t,
        opener.total_opened > 100,
        strings.format("it opened % tree nodes, the demo's and their children", opener.total_opened)
            or_else "it opened the tree nodes"
    )
    open := true
    for frame in 0..<3 {
        demo_frame(g, &state, &open)
    }
    return .Ok
}

show_demo_window_runs_with_every_table_open #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_demo_context()
    defer imgui.destroy_context(g)
    state := DemoState.{}
    defer free_demo_state(&state)
    opener := new(Opener)
    defer free(opener)
    opener.tables_only = true
    frames :: run_opening(g, &state, opener)
    testing.expect(t, frames < 200, "the table sections stop opening")
    testing.expect(t, opener.tables_scope != 0, "the Tables & Columns header is shown")
    testing.expect(t, opener.columns_scope != 0, "and the legacy Columns node in it")
    /*
     * 24 table sections, the Advanced options' 8 and one of Angled headers', the Tree view's folders, and the legacy
     * Columns' 6 and their trees
     */
    testing.expect(
        t,
        opener.total_opened > 40,
        strings.format("it opened % tree nodes in the Tables demo", opener.total_opened)
            or_else "it opened the Tables demo's tree nodes"
    )
    // A frame with every table section open, and a few more
    open := true
    for frame in 0..<3 {
        demo_frame(g, &state, &open)
    }
    return .Ok
}

/** The style editor's tabs, by their labels. */
STYLE_EDITOR_TABS :: string.["Sizes", "Colors", "Fonts", "Rendering"]

about_window_and_style_editor_run #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    g :: new_demo_context()
    defer imgui.destroy_context(g)
    state := DemoState.{}
    defer free_demo_state(&state)
    demo_data :: &state.show_demo_window.demo_data
    demo_data.show_about = true
    demo_data.show_style_editor = true
    state.show_about_window.show_config_info = true
    open := true
    for frame in 0..<3 {
        demo_frame(g, &state, &open)
    }
    about :: imgui.find_window_by_name(g, "About Dear ImGui") or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the about window was begun")
        }
    testing.expect(t, about.active, "the about window is shown")
    testing.expect(t, demo_data.show_about && demo_data.show_style_editor, "both stay open")

    // With no reference given, the editor saves the style it first saw as its own
    editor_state :: &state.show_style_editor
    testing.expect(t, !editor_state.init, "the editor's first call is done")
    style :: imgui.get_style(g)
    text_color :: style.colors[cast[usize](imgui.ImGuiCol.Text)]
    saved_text_color :: editor_state.ref_saved_style.colors[cast[usize](imgui.ImGuiCol.Text)]
    testing.expect(t, same_color(text_color, saved_text_color), "its reference is the style it started with")

    // Each tab of the editor, selected in turn
    editor :: imgui.find_window_by_name(g, "Dear ImGui Style Editor") or_else compute[ptr[mut imgui.ImGuiWindow]] {
            return testing.require(t, false, "the style editor's window was begun")
        }
    tab_bar :: imgui.tab_bar_find_by_id(g, imgui.window_get_id(g, editor, "##tabs"))
        or_else compute[ptr[mut imgui.ImGuiTabBar]] {
            return testing.require(t, false, "the style editor's tab bar was begun")
        }
    for name in STYLE_EDITOR_TABS {
        // A tab's ID is its label's under the tab bar's, as TabBarCalcTabID gives it inside the tab bar
        tab_id :: imgui.im_hash_str(name, tab_bar.id)
        tab :: imgui.tab_bar_find_tab_by_id(tab_bar, tab_id) or_else compute[ptr[mut imgui.ImGuiTabItem]] {
                return testing.require(t, false, strings.format("the % tab is there", name) or_else "a tab is there")
            }
        imgui.tab_bar_queue_focus(tab_bar, tab)
        for frame in 0..<2 {
            demo_frame(g, &state, &open)
        }
        testing.expect(
            t,
            tab_bar.selected_tab_id == tab_id,
            strings.format("the % tab is selected", name) or_else "a tab is selected"
        )
    }
    return .Ok
}

same_color_compares_bits #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(t, same_color(f32.[0.5, 0.25, 1, 1], f32.[0.5, 0.25, 1, 1]), "the same color is the same")
    testing.expect(t, !same_color(f32.[0.5, 0.25, 1, 1], f32.[0.5, 0.25, 1, 0.99]), "another alpha differs")
    // As memcmp does
    testing.expect(t, !same_color(f32.[0.0, 0, 0, 0], f32.[-0.0, 0, 0, 0]), "-0 differs from 0")
    return .Ok
}

get_tree_lines_flags_name_names_each_option #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect(
        t,
        strings.equal(get_tree_lines_flags_name(imgui.ImGuiTreeNodeFlags_DrawLinesFull), "DrawLinesFull"),
        "Full"
    )
    testing.expect(
        t,
        strings.equal(get_tree_lines_flags_name(imgui.ImGuiTreeNodeFlags_DrawLinesToNodes), "DrawLinesToNodes"),
        "ToNodes"
    )
    testing.expect(
        t,
        strings.equal(get_tree_lines_flags_name(imgui.ImGuiTreeNodeFlags_DrawLinesNone), "DrawLinesNone"),
        "None"
    )
    testing.expect(
        t,
        strings.equal(get_tree_lines_flags_name(imgui.ImGuiTreeNodeFlags_Leaf), ""),
        "anything else is \"\""
    )
    return .Ok
}
