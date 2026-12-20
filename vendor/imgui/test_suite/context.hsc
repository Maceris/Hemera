package imgui_test_suite

import runtime from "base:runtime"
import io from "std:io"
import maps from "std:maps"
import os from "std:os"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import time from "std:time"
import imgui_demo from "vendor:imgui/demo"
import imgui from ".."

/*
 * The port's own test driver, standing in for imgui_test_engine (whose license isn't MIT: nothing of it is used). Its
 * API is the ImGuiTestContext methods the suite's tests call, named as the port names methods' calls are, snake case
 * with the context first, so a test ports line by line: ctx->ItemClick("Button") is item_click(ctx, "Button"). Where
 * upstream has overloads, the reference as a string keeps the bare name and the others get a suffix, as the README's
 * rules say: item_click_id(ctx, id), set_ref_window(ctx, window).
 *
 * A test drives frames itself: yield ends the open frame (render), starts the next (new_frame), and calls the test's
 * GUI function, so the test function runs in the middle of a frame, after its GUI and before it's rendered, and needs
 * no coroutine. Items are found through Dear ImGui's test engine hooks (g.test_engine_hooks), which record each item's
 * ID, rectangle and status as it's added.
 *
 * The driver is five files: this one has the tests, the hooks, the context, frames, references and checks;
 * context_items.hsc acts on windows, items, tables and dock nodes; context_input.hsc has the mouse, the platform
 * windows, the keyboard, typing, navigation and the clipboard; driver_viewports.hsc is the mock platform backend the
 * viewport tests run over; suite_helpers.hsc has what the suite's tests share that isn't a context method.
 *
 * References are paths of IDs separated by "/", hashed as push_id would: "Window/Item" from the reference set_ref set,
 * "//Window/Item" from nothing, "//$FOCUSED/Item" from the focused window, "/Item" from the reference's window (in the
 * GUI function, from the window it's submitting), "$$5" the integer 5 as push_id_int hashes it, "$$(ptr)0x1234" a
 * pointer as push_id_ptr hashes it, "\/" a slash inside a name, "\$" a dollar sign that starts no literal, and "**" +
 * "/Item" an item anywhere below the window (or ID) before the "**", child windows included.
 */

// [SECTION] Flags and settings

/** ImGuiTestFlags: how a test runs. */
ImGuiTestFlags :: distinct alias u32

ImGuiTestFlags_None : ImGuiTestFlags : 0

/** Don't run the GUI function on the warm-up frames before the test function: the first frame is frame 0. */
ImGuiTestFlags_NoGuiWarmUp : ImGuiTestFlags : 1 << 0

/** Don't end when the test function returns: run frames until finish is called. */
ImGuiTestFlags_NoAutoFinish : ImGuiTestFlags : 1 << 1

/** Don't warn about state the GUI function left unbalanced (Begin without End): the driver recovers it either way. */
ImGuiTestFlags_NoRecoveryWarnings : ImGuiTestFlags : 1 << 2

/**
 * Needs multiple viewports: run with the mock viewports (driver_viewports.hsc), as upstream's suite runs its viewport
 * tests with "-viewport-mock"; skipped while multiple viewports aren't ported (DRIVER_MOCK_VIEWPORTS).
 */
ImGuiTestFlags_RequireViewports : ImGuiTestFlags : 1 << 3

/**
 * The port's own: show upstream's suite app's own windows every frame, before the GUI function, as its app does
 * around every test (TestSuite_ShowUI, show_app_ui): the demo window, "Hello, world!" and "Another Window". Upstream
 * runs all its tests in one context with them there; here each test has a context of its own, and only the tests that
 * use them, the ones that drive the demo, have them, so the others' windows stay where they expect them.
 */
ImGuiTestFlags_ShowAppUi : ImGuiTestFlags : 1 << 4

/** ImGuiTestOpFlags: how an action on an item goes. */
ImGuiTestOpFlags :: distinct alias u32

ImGuiTestOpFlags_None : ImGuiTestOpFlags : 0

/** Don't record a failure when the item isn't found: the action is skipped, and ItemInfo gives an ID of 0. */
ImGuiTestOpFlags_NoError : ImGuiTestOpFlags : 1 << 0

/** Don't focus the item's window before moving to it, so popups over it stay open. */
ImGuiTestOpFlags_NoFocusWindow : ImGuiTestOpFlags : 1 << 1

/** Don't check, after moving the mouse to an item, that it's the hovered one. */
ImGuiTestOpFlags_NoCheckHoveredId : ImGuiTestOpFlags : 1 << 2

/** Don't uncollapse the window set_ref names. */
ImGuiTestOpFlags_NoAutoUncollapse : ImGuiTestOpFlags : 1 << 3

/** Don't run a frame after the action. */
ImGuiTestOpFlags_NoYield : ImGuiTestOpFlags : 1 << 4

/** Don't scroll the item into view first. */
ImGuiTestOpFlags_NoScroll : ImGuiTestOpFlags : 1 << 5

/** Move to the item's left edge, not its middle. */
ImGuiTestOpFlags_MoveToEdgeL : ImGuiTestOpFlags : 1 << 6

/** Move to the item's right edge. */
ImGuiTestOpFlags_MoveToEdgeR : ImGuiTestOpFlags : 1 << 7

/** Move to the item's top edge. */
ImGuiTestOpFlags_MoveToEdgeU : ImGuiTestOpFlags : 1 << 8

/** Move to the item's bottom edge. */
ImGuiTestOpFlags_MoveToEdgeD : ImGuiTestOpFlags : 1 << 9

/** Don't wait for a moving window to stop before acting. The driver never waits for one, so it changes nothing. */
ImGuiTestOpFlags_NoWaitWhenMoving : ImGuiTestOpFlags : 1 << 10

/** The GUI function's warm-up frames, numbered -2 and -1, before frame 0 and the test function. */
WARM_UP_FRAMES :: 2

/** How many frames a test's prior_gui_func runs, enough for a window it makes to be fitted and settle. */
PRIOR_GUI_FRAMES :: 2
/** Each frame's io.delta_time, in seconds, unless sleep_no_skip asks for another. */
FRAME_DELTA_TIME : f32 : 1.0 / 60.0

/** How many frames item_info waits for an item it hasn't seen yet. */
ITEM_WAIT_FRAMES :: 4

/** How many frames a NoAutoFinish test runs, past its test function, before it's failed for never calling finish. */
FINISH_WAIT_FRAMES :: 600

/** The display a test's context has, in pixels, as upstream's suite app has. */
DISPLAY_SIZE :: f32.[1280, 800]

/** The default font's size, in pixels: upstream's ProggyClean is 13. */
FONT_SIZE : f32 : 13

/**
 * Whether the demo window (imgui_demo.cpp) is ported, ShowDemoWindow and the sections the suite's tests that drive it
 * go through: a test with no GUI function of its own runs over it upstream (ImGuiTestFlags_ShowAppUi here). A test
 * reaching a part of the demo that isn't ported yet (its tables, the style editor, the example apps) says so in its
 * needs.
 */
DEMO_PORTED :: imgui_demo.DEMO_SHOW_DEMO_WINDOW_PORTED

/**
 * Whether the IO event queue the driver's mouse and keyboard go through is ported: the io_add_*_event functions, which
 * came with the inputs section.
 */
DRIVER_INPUT_PORTED :: imgui.IMGUI_INPUTS_PORTED

/** Whether keyboard and gamepad navigation, which nav_move_to and item_nav_activate go through, is ported. */
DRIVER_NAV_PORTED :: imgui.IMGUI_NAVIGATION_PORTED

/**
 * Whether docking (imgui.cpp's DOCKING section) is ported, which every docking action goes through: a test that docks,
 * or only submits a window with docking enabled (the driver's contexts have ImGuiConfigFlags_DockingEnable, as
 * upstream's suite app has), needs it.
 */
DRIVER_DOCKING_PORTED :: imgui.IMGUI_DOCKING_PORTED

/**
 * Whether a test with ImGuiTestFlags_RequireViewports can run over the mock viewports (driver_viewports.hsc): whether
 * multiple viewports are ported.
 */
DRIVER_MOCK_VIEWPORTS :: imgui.IMGUI_VIEWPORTS_PORTED

// [SECTION] Tests

/**
 * A GUI function or a test function. It returns an Outcome so that im_check's ? can end it as upstream's IM_CHECK
 * returns; a GUI function's failure is recorded and the frame goes on.
 */
ImGuiTestFunc :: alias fn(ctx : ptr[mut ImGuiTestContext]) -> testing.Outcome

/** ImGuiTest: a test as IM_REGISTER_TEST makes it, with what's set on it after. */
ImGuiTest :: struct {
    /** Upstream's category, like "window". */
    category : string,
    /** Upstream's name, like "window_empty". */
    name : string,
    flags : ImGuiTestFlags,
    /** Run every frame, after new_frame; null runs no GUI of the test's own. */
    gui_func : ImGuiTestFunc?,
    /** Run once, after the warm-up frames; null for a test that's only a GUI function. */
    test_func : ImGuiTestFunc?,
    /**
     * The port's own, not upstream's: what the suite's earlier tests leave in the one context upstream's engine runs
     * them all in, which a test relies on (a window they made, at a size they gave it). Run for PRIOR_GUI_FRAMES
     * frames before the warm-up frames, then a frame with no GUI, so what it made is left as an earlier test leaves
     * it: there, but not submitted. Null for none, which almost every test is: a context of its own starts empty.
     */
    prior_gui_func : ImGuiTestFunc?,
}

/**
 * ImGuiTestGenericItemStatus: how often each of an item's states held, over the frames it was queried in, for GUI
 * code to record after an item and the test function to check.
 */
ImGuiTestGenericItemStatus :: struct {
    ret_value              : i32,
    hovered                : i32,
    hovered_allow_disabled : i32,
    active                 : i32,
    focused                : i32,
    clicked                : i32,
    visible                : i32,
    edited                 : i32,
    activated              : i32,
    deactivated            : i32,
    deactivated_after_edit : i32,
}

/** ImGuiTestGenericItemStatus::Clear: every count back to 0. */
test_generic_item_status_clear :: fn(status : ptr[mut ImGuiTestGenericItemStatus]) {
    status^ = ImGuiTestGenericItemStatus.{}
}

/**
 * ImGuiTestGenericItemStatus::QueryInc: add the last item's states this frame to the counts.
 *
 * @param g The context, in a frame, after the item.
 * @param status The counts.
 * @param ret_val What the item's function returned, counted in ret_value.
 */
test_generic_item_status_query_inc :: fn(
    g : ptr[mut imgui.ImGuiContext],
    status : ptr[mut ImGuiTestGenericItemStatus],
    ret_val : bool
) {
    status.ret_value += count_of(ret_val)
    status.hovered += count_of(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_None))
    status.hovered_allow_disabled += count_of(imgui.is_item_hovered(g, imgui.ImGuiHoveredFlags_AllowWhenDisabled))
    status.active += count_of(imgui.is_item_active(g))
    status.focused += count_of(imgui.is_item_focused(g))
    status.clicked += count_of(imgui.is_item_clicked(g, .Left))
    status.visible += count_of(imgui.is_item_visible(g))
    status.edited += count_of(imgui.is_item_edited(g))
    status.activated += count_of(imgui.is_item_activated(g))
    status.deactivated += count_of(imgui.is_item_deactivated(g))
    status.deactivated_after_edit += count_of(imgui.is_item_deactivated_after_edit(g))
}

/**
 * ImGuiTestGenericItemStatus::QuerySet: the counts set to the last item's states this frame, as Clear then QueryInc.
 */
test_generic_item_status_query_set :: fn(
    g : ptr[mut imgui.ImGuiContext],
    status : ptr[mut ImGuiTestGenericItemStatus],
    ret_val : bool
) {
    test_generic_item_status_clear(status)
    test_generic_item_status_query_inc(g, status, ret_val)
}

/** ImGuiTestGenericItemStatus::Draw(): show the counts, a line of text each, in the current window. */
test_generic_item_status_draw :: fn(g : ptr[mut imgui.ImGuiContext], status : ptr[ImGuiTestGenericItemStatus]) {
    imgui.text(
        g,
        "Ret: %, Hovered: %, Active: %, Focused: %",
        status.ret_value,
        status.hovered,
        status.active,
        status.focused
    )
    imgui.text(g, "Clicked: %, Visible: %, Edited: %", status.clicked, status.visible, status.edited)
    imgui.text(
        g,
        "Activated: %, Deactivated: %, DeactivatedAfterEdit: %",
        status.activated,
        status.deactivated,
        status.deactivated_after_edit
    )
}

/** 1 for true, 0 for false. */
count_of :: fn(value : bool) -> i32 {
    return if value { 1 } else { 0 }
}

/** ImGuiTestGenericVars: variables any test can use, reset for each test (ctx.generic_vars). */
ImGuiTestGenericVars :: struct {
    step     : i32,
    count    : i32,
    dock_id  : imgui.ImGuiID,
    owner_id : imgui.ImGuiID,
    width    : f32,
    /** A position, in screen pixels unless the test says otherwise. */
    pos         : imgui.ImVec2,
    pivot       : imgui.ImVec2,
    item_size   : imgui.ImVec2,
    window_size : imgui.ImVec2,
    /** A condition for set_next_window_pos and the like; .None, which they take as .Always. */
    cond             : imgui.ImGuiCond = .None,
    window_flags     : imgui.ImGuiWindowFlags,
    table_flags      : imgui.ImGuiTableFlags,
    popup_flags      : imgui.ImGuiPopupFlags,
    input_flags      : imgui.ImGuiInputFlags,
    input_text_flags : imgui.ImGuiInputTextFlags,
    status           : ImGuiTestGenericItemStatus,
    show_window_1    : bool,
    show_window_2    : bool,
    use_clipper      : bool,
    use_viewports    : bool,
    /** Whether a test's widgets show a mixed value (ImGuiItemFlags_MixedValue). */
    use_mixed_value : bool,
    bool_1          : bool,
    bool_2          : bool,
    bool_array      : bool[16],
    int_1           : i32,
    int_2           : i32,
    int_array       : i32[16],
    float_1         : f32,
    float_2         : f32,
    float_array     : f32[16],
    vec2            : imgui.ImVec2,
    vec4            : imgui.ImVec4,
    vec4_array      : imgui.ImVec4[16],
    color_1         : imgui.ImVec4,
    color_2         : imgui.ImVec4,
    id              : imgui.ImGuiID,
    id_array        : imgui.ImGuiID[16],
    /** A text buffer, as upstream's char Str1[256]. */
    str_1 : u8[256],
    str_2 : u8[256],
}

/** ImGuiTestGenericVars::Clear(): every generic variable back to its first value. */
test_generic_vars_clear :: fn(vars : ptr[mut ImGuiTestGenericVars]) {
    vars^ = ImGuiTestGenericVars.{}
}

// [SECTION] Items

/** ImGuiTestItemInfo: what the hooks recorded about an item, as item_info gives it. */
ImGuiTestItemInfo :: struct {
    /** The item's ID; 0 when it wasn't found. */
    id : imgui.ImGuiID,
    /** The window it was added in. */
    window : ptr[mut imgui.ImGuiWindow]?,
    /** Which navigation layer of its window it's in. */
    nav_layer : imgui.ImGuiNavLayer,
    /** Its rectangle, in screen pixels. */
    rect_full : imgui.ImRect,
    /** The part of it inside its window's clip rectangle when it was added; empty when it's all clipped. */
    rect_clipped : imgui.ImRect,
    item_flags : imgui.ImGuiItemFlags,
    /** Its status flags, with the _Openable, _Opened, _Checkable and _Checked the widget reported. */
    status_flags : imgui.ImGuiItemStatusFlags,
    /** The context's frame_count when it was last added; -1 if never. */
    timestamp_main : i32 = -1,
    /** The context's frame_count when its label and status were last reported; -1 if never. */
    timestamp_status : i32 = -1,
    /** The label the widget reported, cut at its size; debug_label_count bytes of it. */
    debug_label_storage : u8[64],
    debug_label_count : usize,
    /**
     * In an item gather_items found, how many levels below the parent it gathered under it is: 1 for the parent's
     * own items (gather_depth); 0 in any other record.
     */
    depth : i32,
}

/** ImGuiTestItemInfo::DebugLabel: the item's label, as its widget reported it; "" if it didn't. */
test_item_info_debug_label :: fn(info : ptr[ImGuiTestItemInfo]) -> string {
    return string_of_bytes(info.debug_label_storage[0..<min(info.debug_label_count, info.debug_label_storage.count)])
}

/**
 * The driver's own state, which the context's hooks reach through g.test_engine: what the hooks recorded. It's on the
 * heap so the context can point at it.
 */
ImGuiTestEngine :: struct {
    /** Every item seen, by its ID. */
    items : maps.HashMap[imgui.ImGuiID, ImGuiTestItemInfo, maps.hash_integer[imgui.ImGuiID]],
    /** Whether get_id_wildcard is matching the items submitted (wildcard_match_item), for the frame it runs. */
    wildcard_active : bool,
    /** What it matches: the path after the "**", a copy, its first wildcard_rest_count bytes (cut at its size). */
    wildcard_rest : u8[256],
    wildcard_rest_count : usize,
    /** The ID of the path before the "**"; 0 for anywhere. */
    wildcard_root_id : imgui.ImGuiID,
    /** The first item that matched, not counting a child window's own item; 0 until one does. */
    wildcard_found_id : imgui.ImGuiID,
    /**
     * The first child window's own item that matched (wildcard_match_item), kept in case nothing else does; 0 if none.
     */
    wildcard_child_found_id : imgui.ImGuiID,
    /**
     * The test's log: the lines the library logged through the hook (hook_log), the debug log's among them, each
     * ending in "\n"; at most TEST_LOG_KEPT_MAX bytes, the lines past that dropped. Printed if the test fails.
     */
    test_log : u8[..],
    /** Whether lines were dropped from test_log for its size. */
    test_log_cut : bool,
}

/** How many bytes of a test's log the driver keeps (ImGuiTestEngine.test_log). */
TEST_LOG_KEPT_MAX : usize : 64 * 1024

/** The item an ID names, if one was ever seen: good until another item is added. */
engine_find_item :: fn(engine : ptr[mut ImGuiTestEngine], id : imgui.ImGuiID) -> ptr[mut ImGuiTestItemInfo]? {
    return maps.map_get_pointer(&engine.items, id)
}

/**
 * The item an ID names, added (all its fields defaults but the ID) if it was never seen: good until another item is
 * added.
 */
engine_item :: fn(engine : ptr[mut ImGuiTestEngine], id : imgui.ImGuiID) -> ptr[mut ImGuiTestItemInfo] {
    return maps.map_get_or_put(&engine.items, id, ImGuiTestItemInfo.{id = id})
}

/** The hooks' engine, from the context they're called with. */
engine_of :: fn(g : ptr[mut imgui.ImGuiContext]) -> ptr[mut ImGuiTestEngine] {
    return cast[ptr[mut ImGuiTestEngine]](g.test_engine)
}

/** ImGuiTestEngineHook_ItemAdd: record an item's ID, window and rectangles. */
hook_item_add :: fn(
    g : ptr[mut imgui.ImGuiContext],
    id : imgui.ImGuiID,
    bb : imgui.ImRect,
    item_data : ptr[imgui.ImGuiLastItemData]?
) {
    engine :: engine_of(g)
    info :: engine_item(engine, id)
    info.window = g.current_window
    info.rect_full = bb
    info.rect_clipped = bb
    match g.current_window {
        case Some(window) => {
            info.rect_clipped = clip_rect(bb, window.clip_rect)
            info.nav_layer = window.dc.nav_layer_current
            if engine.wildcard_active {
                wildcard_match_item(g, engine, window, id)
            }
        }
        case None => {}
    }
    match item_data {
        case Some(data) => {
            info.item_flags = data.item_flags
            info.status_flags = data.status_flags
        }
        case None => {
            info.item_flags = imgui.ImGuiItemFlags_None
            info.status_flags = imgui.ImGuiItemStatusFlags_None
        }
    }
    info.timestamp_main = g.frame_count
}

/** ImGuiTestEngineHook_ItemInfo: record an item's label and status flags. */
hook_item_info :: fn(
    g : ptr[mut imgui.ImGuiContext],
    id : imgui.ImGuiID,
    label : string,
    flags : imgui.ImGuiItemStatusFlags
) {
    engine :: engine_of(g)
    info :: engine_item(engine, id)
    info.status_flags = flags
    info.timestamp_status = g.frame_count
    bytes :: string_bytes(label)
    count :: min(bytes.count, info.debug_label_storage.count)
    for i in 0..<count {
        info.debug_label_storage[i] = bytes[i]
    }
    info.debug_label_count = count
}

/** ImGuiTestEngineHook_Log: a line the library logged, without its "\n", kept in the test's log (test_log). */
hook_log :: fn(g : ptr[mut imgui.ImGuiContext], text : string) {
    engine :: engine_of(g)
    bytes :: string_bytes(text)
    if engine.test_log.count + bytes.count + 1 > TEST_LOG_KEPT_MAX {
        engine.test_log_cut = true
        return void
    }
    for byte in bytes {
        runtime.array_add(&engine.test_log, byte)
    }
    runtime.array_add(&engine.test_log, 0x0A)
}

/** ImGuiTestEngine_FindItemDebugLabel: the label an item's widget reported. */
hook_find_item_debug_label :: fn(g : ptr[mut imgui.ImGuiContext], id : imgui.ImGuiID) -> string? {
    info :: engine_find_item(engine_of(g), id) or_return null
    if info.debug_label_count == 0 {
        return null
    }
    return test_item_info_debug_label(info)
}

/** ImRect::ClipWithFull: a rectangle cut to another, empty where they don't overlap. */
clip_rect :: fn(rect : imgui.ImRect, clip : imgui.ImRect) -> imgui.ImRect {
    result := imgui.ImRect.{
        min = f32.[max(rect.min.x, clip.min.x), max(rect.min.y, clip.min.y)],
        max = f32.[min(rect.max.x, clip.max.x), min(rect.max.y, clip.max.y)],
    }
    result.max = f32.[max(result.max.x, result.min.x), max(result.max.y, result.min.y)]
    return result
}

// [SECTION] The context

/**
 * ImGuiTestContext: what a test's functions are given, the driver's state for one test. It's on the heap, so what it
 * holds can be kept by the Dear ImGui context; the #test function's own state is on the runner's stack and can't be,
 * so checks record into t, the context's own, and run_test passes what they recorded on.
 */
ImGuiTestContext :: struct {
    /** Where the test's checks record their failures, until run_test passes them on to the #test function's. */
    t : testing.T,
    /** SetVarsDataType<T>(): the test's own variables, on the heap, which get_vars gives; null if it has none. */
    vars : rawptr,
    /** What the hooks recorded. */
    engine : ptr[mut ImGuiTestEngine],
    /** The Dear ImGui context the test drives. */
    ui_context : ptr[mut imgui.ImGuiContext],
    /**
     * This context, set by run_test: loaded through ctx, it's a pointer GUI functions can give to what keeps it past
     * the call (set_next_window_size_constraints' user data), where ctx itself, a parameter, can't be.
     */
    heap_self : rawptr,
    /** The test being run. */
    test : ImGuiTest,
    /** Variables any test can use. */
    generic_vars : ImGuiTestGenericVars,
    /** Frames since the test function started: the warm-up frames are below 0, and the test function starts at 0. */
    frame_count : i32,
    /** Options for the actions that follow, as a test sets them. */
    op_flags : ImGuiTestOpFlags,
    /** The reference relative paths start from. */
    ref_id : imgui.ImGuiID,
    /** The window set_ref named, if it named one: what a path starting with "/" starts from. */
    ref_window_id : imgui.ImGuiID,
    /** How items are acted on: with the mouse, or the keyboard or gamepad's navigation. */
    input_mode : imgui.ImGuiInputSource = .Mouse,
    /** Where the driver last put the mouse; -FLT_MAX on both axes, a backend's "no mouse", until it's placed. */
    mouse_pos : imgui.ImVec2 = f32.[-imgui.FLT_MAX, -imgui.FLT_MAX],
    /**
     * The viewport the mouse is reported over, by its ID, where its platform window has the point (MouseSetViewport,
     * or the item mouse_move goes to); 0 for the front-most platform window there, as the OS stacks them.
     */
    mouse_viewport_id : imgui.ImGuiID,
    /** io.delta_time of the next frames. */
    frame_delta_time : f32 = FRAME_DELTA_TIME,
    /** Whether a frame is begun and not yet rendered. */
    frame_open : bool,
    /** Whether the GUI function is on its first frame. */
    first_gui_frame : bool,
    /** Whether the GUI function is running, for a path starting with "/" to start from the window it's in. */
    in_gui_func : bool,
    /** Set by finish. */
    finished : bool,
    /** Upstream's suite app's state, for ImGuiTestFlags_ShowAppUi; null without it. */
    app : ptr[mut TestSuiteApp]?,
    /** What the last perf_calc_ref measured, which perf_capture compares with; null before one. */
    perf_ref : PerfTimes?,
}

/** What upstream's suite app keeps for its own windows (TestSuite_ShowUI's statics, and its ClearColor). */
TestSuiteApp :: struct {
    show_demo_window    : bool   = true,
    show_another_window : bool,
    f                   : f32,
    counter             : i32,
    clear_color         : f32[3] = f32.[0.45, 0.55, 0.60],
    /** The demo window's statics. */
    demo : imgui_demo.DemoState,
}

/**
 * TestSuite_ShowUI(), the suite app's own windows (imgui_test_suite.cpp, MIT), as ImGuiTestFlags_ShowAppUi shows them
 * each frame; the test engine's own windows, which it shows first, aren't the port's.
 */
show_app_ui :: fn(g : ptr[mut imgui.ImGuiContext], app : ptr[mut TestSuiteApp]) {
    // 1. Show the big demo window
    if app.show_demo_window {
        imgui_demo.show_demo_window(g, &app.demo, &app.show_demo_window)
    }

    // 2. Show a simple window that we create ourselves. We use a Begin/End pair to created a named window.
    {
        _ = imgui.begin(g, "Hello, world!")
        imgui.text(g, "This is some useful text.")
        _ = imgui.checkbox(g, "Demo Window", &app.show_demo_window)
        _ = imgui.checkbox(g, "Another Window", &app.show_another_window)
        _ = imgui.slider_float(g, "float", &app.f, 0.0, 1.0)
        _ = imgui.color_edit3(g, "clear color", &app.clear_color)
        if imgui.button(g, "Button") {
            app.counter += 1
        }
        imgui.same_line(g)
        imgui.text(g, "counter = %", app.counter)
        framerate :: g.io.framerate
        imgui.text(g, "Application average %{.3} ms/frame (%{.1} FPS)", 1000.0 / framerate, framerate)
        imgui.end(g)
    }

    // 3. Show another simple window.
    if app.show_another_window {
        _ = imgui.begin(g, "Another Window", &app.show_another_window)
        imgui.text(g, "Hello from another window!")
        if imgui.button(g, "Close Me") {
            app.show_another_window = false
        }
        imgui.end(g)
    }
}

/**
 * Make the context a test runs in: the default font (ProggyClean, in the context's own atlas), upstream's suite
 * settings, the driver's hooks, and a clipboard of the test's own, in memory and empty, never the user's, as upstream's
 * engine gives each test. There's no renderer: the atlas's textures are left as they're asked for.
 *
 * @param engine Where the hooks record items; kept by the context until it's destroyed.
 * @return The context, on the heap; destroy_context frees it, with the clipboard's text.
 */
make_ui_context :: fn(engine #escaping : ptr[mut ImGuiTestEngine]) -> ptr[mut imgui.ImGuiContext] {
    g :: imgui.create_context()
    // No imgui.ini read or written beside the tests: each starts from no settings
    g.io.ini_filename = ""
    g.io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasTextures
    /*
     * As upstream's suite app's renderer has it: drawlist_font_scale_stress takes a draw list past 64K vertices, which
     * without it is an error
     */
    g.io.backend_flags |= imgui.ImGuiBackendFlags_RendererHasVtxOffset
    match g.io.fonts {
        case Some(atlas) => {
            font_cfg := imgui.ImFontConfig.{}
            font_cfg.size_pixels = FONT_SIZE
            _ = imgui.font_atlas_add_font_default_bitmap(atlas, &font_cfg)
        }
        case None => {}
    }
    g.io.display_size = DISPLAY_SIZE
    g.io.delta_time = FRAME_DELTA_TIME
    g.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableKeyboard | imgui.ImGuiConfigFlags_DockingEnable
    // The suite's tests send gamepad keys without SetInputMode(.Gamepad) (window_size_auto_with_manual_resize)
    g.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableGamepad
    g.io.backend_flags |= imgui.ImGuiBackendFlags_HasGamepad
    // The clipboard's text is kept in g.clipboard_handler_data, which the context frees with itself
    g.platform_io.platform_get_clipboard_text_fn = test_clipboard_get_text
    g.platform_io.platform_set_clipboard_text_fn = test_clipboard_set_text
    g.test_engine = engine
    g.test_engine_hook_items = true
    /*
     * The debug log goes to the test's log, not standard output: the error-recovery tests' errors would fill a run's
     * output, and a test's own lines matter only if it fails, when run_test prints them. The debug log's buffer, which
     * the Debug Log window shows and copies, keeps them either way.
     */
    g.debug_log_flags &= ~imgui.ImGuiDebugLogFlags_OutputToTTY
    g.debug_log_flags |= imgui.ImGuiDebugLogFlags_OutputToTestEngine
    g.test_engine_hooks = imgui.ImGuiTestEngineHooks.{
        item_add = hook_item_add,
        item_info = hook_item_info,
        log = hook_log,
        find_item_debug_label = hook_find_item_debug_label,
    }
    return g
}

/**
 * IM_REGISTER_TEST and the run that follows: run a test in a context of its own. The GUI function runs on warm-up
 * frames -2 and -1 (unless ImGuiTestFlags_NoGuiWarmUp) and frame 0, then the test function runs, then one more frame
 * ends it; with ImGuiTestFlags_NoAutoFinish, frames run until finish is called. A test with a prior_gui_func runs it
 * first, as ImGuiTest says.
 *
 * @param t The #test function's state, which every failure the test's checks record is passed on to.
 * @param test The test, its strings constants and its functions named ones, as IM_REGISTER_TEST's are.
 * @return Ok, or Failed if a check failed (the failures are in t either way); a skip, without running it, for a test
 *     that needs multiple viewports.
 */
run_test :: fn(t : ptr[mut testing.T], test #escaping : ImGuiTest) -> testing.Outcome {
    return run_test_with_vars(t, test, ImGuiTestNoVars.{})
}

/** The variables of a test that has none of its own. */
ImGuiTestNoVars :: struct {}

/**
 * run_test for a test with variables of its own, SetVarsDataType<T>(): a copy of vars, on the heap for the run, is
 * what get_vars[V] gives its functions.
 *
 * @param t The #test function's state.
 * @param test The test.
 * @param vars The variables' first values, as upstream's struct's defaults. They may hold pointers, to the heap or to
 *     constants, as what they point to outlives the run; the copy is freed after it, and what it holds with it if
 *     free_vars is given.
 * @param free_vars Upstream's destructor of the variables' type: frees what the copy holds (an
 *     ImGuiSelectionBasicStorage's storage, say), after the test's last frame and before its context is destroyed.
 *     Null when they hold nothing to free.
 * @return As run_test's.
 */
run_test_with_vars :: fn[V](
    t : ptr[mut testing.T],
    test #escaping : ImGuiTest,
    vars #escaping : V,
    free_vars : (fn(vars : ptr[mut V]))? = null
) -> testing.Outcome {
    if (test.flags & ImGuiTestFlags_RequireViewports) != 0 && !DRIVER_MOCK_VIEWPORTS {
        return testing.skip(t, "needs multiple viewports, which aren't ported yet")
    }
    own_vars :: new(V)
    own_vars^ = vars
    engine :: new(ImGuiTestEngine)
    ctx :: new(ImGuiTestContext)
    ctx.heap_self = ctx
    ctx.engine = engine
    ctx.ui_context = make_ui_context(engine)
    if (test.flags & ImGuiTestFlags_RequireViewports) != 0 {
        viewports_mock_install(ctx.ui_context)
        /*
         * The driver is the platform's mouse, and says which platform window it's over (mouse_report_viewport), as a
         * backend that knows does
         */
        ctx.ui_context.io.backend_flags |= imgui.ImGuiBackendFlags_HasMouseHoveredViewport
    }
    ctx.test = test
    ctx.vars = own_vars
    if (test.flags & ImGuiTestFlags_ShowAppUi) != 0 {
        // new gives the defaults
        ctx.app = new(TestSuiteApp)
        /*
         * Upstream's suite app has shown its windows long before a test starts, so they're there for its GUI function's
         * first frame, which runs before the app's own windows in each frame: a frame of the app alone, as before the
         * test
         */
        gui_func :: ctx.test.gui_func
        ctx.test.gui_func = null
        yield(ctx)
        ctx.test.gui_func = gui_func
    }
    match test.prior_gui_func {
        case Some(prior_gui_func) => run_prior_gui_func(ctx, prior_gui_func)
        case None => {}
    }
    ctx.first_gui_frame = true
    ctx.frame_count = if (test.flags & ImGuiTestFlags_NoGuiWarmUp) != 0 { -1 } else { -WARM_UP_FRAMES - 1 }
    loop {
        yield(ctx)
    }
    while ctx.frame_count < 0
    match test.test_func {
        case Some(test_func) => _ = test_func(ctx)
        case None => {}
    }
    if (test.flags & ImGuiTestFlags_NoAutoFinish) != 0 {
        waited := 0
        loop {
            yield(ctx)
            waited += 1
        }
        while !ctx.finished && waited < FINISH_WAIT_FRAMES
        _ = testing.expect(&ctx.t, ctx.finished, "a NoAutoFinish test calls finish")
    }
    else {
        yield(ctx)
    }
    if ctx.frame_open {
        imgui.render(ctx.ui_context)
        viewports_mock_after_render(ctx.ui_context)
    }
    match free_vars {
        case Some(free_own_vars) => free_own_vars(own_vars)
        case None => {}
    }
    viewports_mock_shutdown(ctx.ui_context)
    imgui.destroy_context(ctx.ui_context)
    match ctx.app {
        case Some(app) => {
            imgui_demo.free_demo_state(&app.demo)
            free(app)
        }
        case None => {}
    }
    if ctx.t.failure_count > 0 && engine.test_log.count > 0 {
        io.eprintf("--- %'s log ---\n%", test.name, string_of_bytes(engine.test_log[0..<engine.test_log.count]))
        if engine.test_log_cut {
            io.eprintf("(cut at % bytes)\n", TEST_LOG_KEPT_MAX)
        }
    }
    runtime.array_free(&engine.test_log)
    maps.map_free(&engine.items)
    free(engine)
    passed :: pass_failures_on(t, &ctx.t)
    free(own_vars)
    free(ctx)
    return testing.outcome_of(passed)
}

/**
 * Run a test's prior_gui_func for PRIOR_GUI_FRAMES frames, then a frame with no GUI, as ImGuiTest says, leaving the
 * test's own GUI function to run next. Its frames aren't the test's: frame_count and first_gui_frame are as before.
 */
run_prior_gui_func :: fn(ctx : ptr[mut ImGuiTestContext], prior_gui_func : ImGuiTestFunc) {
    gui_func :: ctx.test.gui_func
    ctx.test.gui_func = prior_gui_func
    yield(ctx, PRIOR_GUI_FRAMES)
    ctx.test.gui_func = null
    yield(ctx)
    ctx.test.gui_func = gui_func
}

/**
 * Pass the failures a test's checks recorded in the context's own state on to the #test function's, as if recorded
 * there.
 *
 * @param t The #test function's state.
 * @param own The context's.
 * @return Whether there were none.
 */
pass_failures_on :: fn(t : ptr[mut testing.T], own : ptr[testing.T]) -> bool {
    for failure, i in own.failures {
        if i >= own.failure_count {
            break
        }
        index :: t.failure_count + i
        if index < t.failures.count {
            t.failures[index] = failure
        }
    }
    t.failure_count += own.failure_count
    return own.failure_count == 0
}

/**
 * Skip a test whose sections of the port aren't all ported yet: needs(t, IMGUI_POPUPS_PORTED)? first in it.
 *
 * @param t The test's state.
 * @param ported The constant of the section the test needs, true once it's all ported.
 * @param location Where the test asks, named in the reason.
 * @return Ok if it's ported; the skip otherwise, for ? to return.
 */
needs :: fn(t : ptr[mut testing.T], ported : bool, location := #caller_location) -> testing.Outcome {
    if ported {
        return .Ok
    }
    storage : u8[160]
    reason := text_buffer.make(storage)
    text_buffer.append_format(&reason, "needs a section that isn't ported yet (%:%)", location.file_path, location.line)
    return testing.skip(t, text_buffer.as_string(&reason))
}

/** GetVars<T>(): the test's own variables, the copy run_test_with_vars made; T must be the type it was given. */
get_vars :: fn[T](ctx : ptr[mut ImGuiTestContext]) -> ptr[mut T] {
    return cast[ptr[mut T]](ctx.vars)
}

/** Finish(): end a NoAutoFinish test after this frame. */
finish :: fn(ctx : ptr[mut ImGuiTestContext]) {
    ctx.finished = true
}

/** IsFirstGuiFrame(): whether the GUI function is on its first frame. */
is_first_gui_frame :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.first_gui_frame
}

/**
 * IsFirstTestFrame(): whether the GUI function is on the first frame the test function runs in, frame 0, after the
 * warm-up frames.
 */
is_first_test_frame :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.frame_count == 0
}

/** IsWarmUpGuiFrame(): whether the GUI function is on a warm-up frame, before the test function starts. */
is_warm_up_gui_frame :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.frame_count < 0
}

/** IsGuiFuncOnly(): whether the test has a GUI function and no test function. */
is_gui_func_only :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.test.gui_func != null && ctx.test.test_func == null
}

/** IsError(): whether a check of the test has failed (is_error is Hemera's). */
test_is_error :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.t.failure_count > 0
}

/** LogInfo(): a line for the test's log, at debug level so a passing run stays quiet. */
log_info :: fn(ctx : ptr[ImGuiTestContext], format_string : string, args : any...) {
    log_line(format_string, args)
}

/** LogDebug(): a line for the test's log, at debug level. */
log_debug :: fn(ctx : ptr[ImGuiTestContext], format_string : string, args : any...) {
    log_line(format_string, args)
}

/** A log line, formatted. */
log_line :: fn(format_string : string, args : any[]) {
    storage : u8[512]
    line := text_buffer.make(storage)
    text_buffer.append_format(&line, format_string, args)
    runtime.log_debug("%", text_buffer.as_string(&line))
}

// [SECTION] Frames

/**
 * Yield(): end the open frame, start the next, and run the GUI function in it, count times. The test function goes on
 * in the middle of the last frame, after its GUI.
 */
yield :: fn(ctx : ptr[mut ImGuiTestContext], count : i32 = 1) {
    g :: ctx.ui_context
    for repeat in 0..<count {
        if ctx.frame_open {
            imgui.render(g)
            viewports_mock_after_render(g)
            ctx.frame_open = false
        }
        g.io.delta_time = ctx.frame_delta_time
        imgui.new_frame(g)
        /*
         * The item picker never breaks into the debugger, which would end the run: a test may start it and click on
         * ("ItemPicker is forcefully disabled by TestEngine", demo_cov_apps). It still picks, and ends on the click.
         */
        g.debug_item_picker_break_id = 0
        ctx.frame_open = true
        ctx.frame_count += 1
        // The test's GUI before the app's windows: a dockspace takes only windows begun after it
        match ctx.test.gui_func {
            case Some(gui_func) => run_gui_func(ctx, gui_func)
            case None => {}
        }
        match ctx.app {
            case Some(app) => show_app_ui(g, app)
            case None => {}
        }
        ctx.first_gui_frame = false
    }
}

/** Run the GUI function, and if a check ended it, recover what it left open so the frame can end. */
run_gui_func :: fn(ctx : ptr[mut ImGuiTestContext], gui_func : ImGuiTestFunc) {
    g :: ctx.ui_context
    /*
     * Recovery needs a current window between frames: new_frame's fallback window, which comes with the main section.
     * Until then a GUI function a check ends early may leave its frame unbalanced.
     */
    recover :: imgui.IMGUI_ERROR_CHECKING_PORTED && imgui.IMGUI_MAIN_PORTED
    state := imgui.ImGuiErrorRecoveryState.{}
    if recover {
        imgui.error_recovery_store_state(g, &state)
    }
    ctx.in_gui_func = true
    outcome :: gui_func(ctx)
    ctx.in_gui_func = false
    if outcome is_error {
        /*
         * The check that ended it already failed the test: what it left open, closed here or by end_frame's recovery,
         * is closed without asserting, so the run goes on to the next test. The context is the test's own.
         */
        g.io.config_error_recovery_enable_assert = false
        g.io.config_error_recovery_enable_debug_log = true
        if recover {
            imgui.error_recovery_try_to_recover_state(g, &state)
        }
    }
}

/** SleepNoSkip(): run frames of frame_seconds each until seconds have passed. */
sleep_no_skip :: fn(ctx : ptr[mut ImGuiTestContext], seconds : f32, frame_seconds : f32) {
    saved :: ctx.frame_delta_time
    ctx.frame_delta_time = frame_seconds
    remaining := seconds
    loop {
        yield(ctx)
        remaining -= frame_seconds
    }
    while remaining > 0
    ctx.frame_delta_time = saved
}

/** Sleep(): run frames until seconds have passed. */
sleep :: fn(ctx : ptr[mut ImGuiTestContext], seconds : f32) {
    sleep_no_skip(ctx, seconds, ctx.frame_delta_time)
}

/** SleepStandard(): the pause between a test's steps, there for a watching user; here, a frame. */
sleep_standard :: fn(ctx : ptr[mut ImGuiTestContext]) {
    yield(ctx)
}

/** SleepShort(): a shorter pause, a frame here too. */
sleep_short :: fn(ctx : ptr[mut ImGuiTestContext]) {
    yield(ctx)
}

/**
 * Yield(), with the open frame's draw callbacks run as a renderer backend runs them while drawing it: render the open
 * frame, call every command's user callback in order, then start the next frame as yield does. While a callback runs,
 * draw_callback_test_context gives it the test's context.
 */
yield_with_draw_callbacks :: fn(ctx : ptr[mut ImGuiTestContext]) {
    g :: ctx.ui_context
    if ctx.frame_open {
        imgui.render(g)
        viewports_mock_after_render(g)
        ctx.frame_open = false
        match imgui.get_draw_data(g) {
            case Some(draw_data) => {
                // The callbacks reach the context through io.user_data, which the suite's tests leave alone
                previous_user_data :: g.io.user_data
                g.io.user_data = ctx.heap_self
                for list in draw_data.cmd_lists {
                    for i in 0..<list.cmd_buffer.count {
                        // A callback may change the list: check each index anew
                        if i >= list.cmd_buffer.count {
                            break
                        }
                        cmd :: &list.cmd_buffer[i]
                        match cmd.user_callback {
                            case Some(callback) => callback(list, cmd)
                            case None => {}
                        }
                    }
                }
                g.io.user_data = previous_user_data
            }
            case None => {}
        }
    }
    yield(ctx)
}

/**
 * The test's context, for a draw callback yield_with_draw_callbacks runs, from the draw list it's in; null if the list
 * has no Dear ImGui context or none is running callbacks.
 */
draw_callback_test_context :: fn(parent_list : ptr[imgui.ImDrawList]) -> ptr[mut ImGuiTestContext]? {
    data :: parent_list.data or_return null
    g :: data.context_ or_return null
    if g.io.user_data == null {
        return null
    }
    return cast[ptr[mut ImGuiTestContext]](g.io.user_data)
}

// [SECTION] References

/**
 * SetRef(): the reference relative paths start from, from nothing (a leading "//" changes nothing), so "" clears it to
 * 0; if it names a window, uncollapse it (unless NoAutoUncollapse). The reference's window, which a path starting with
 * "/" starts from, is read from the path without running a frame: the window its longest leading part names
 * ("//Window/Item" is in "Window", "Parent\/Child_1234/Item" in that child window), whether or not the item exists.
 */
set_ref :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    set_ref_and_window(ctx, get_id_seed(ctx, ref, 0), ref_path_window_id(ctx, ref))
}

/** SetRef(ImGuiWindow*): a window as the reference, uncollapsed (unless NoAutoUncollapse). */
set_ref_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {
    set_ref_and_window(ctx, window.id, window.id)
}

/**
 * SetRef(ImGuiID): an ID as the reference; if it's a window's, uncollapse it (unless NoAutoUncollapse). Otherwise the
 * reference's window is the window of the item with that ID, looked up after a frame and waited for as item_info waits;
 * none if there's no such item, which isn't a failure.
 */
set_ref_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    window_id : imgui.ImGuiID = 0
    if id != 0 {
        if imgui.find_window_by_id(ctx.ui_context, id) != null {
            window_id = id
        }
        else {
            yield(ctx)
            match item_info_id(ctx, id, ImGuiTestOpFlags_NoError).window {
                case Some(window) => window_id = window.id
                case None => {}
            }
        }
    }
    set_ref_and_window(ctx, id, window_id)
}

/** Set the reference and its window, uncollapsing the window if the reference is the window itself. */
set_ref_and_window :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, window_id : imgui.ImGuiID) {
    ctx.ref_id = id
    ctx.ref_window_id = window_id
    if id == 0 || id != window_id {
        return void
    }
    match imgui.find_window_by_id(ctx.ui_context, id) {
        case Some(window) => uncollapse_ref_window(ctx, window)
        case None => {}
    }
}

/**
 * The window a reference path is in, as set_ref reads it, without a frame: the window named by its longest leading
 * part (whole segments, from nothing, after "//" or "//$FOCUSED", which names the focused window); 0 if no part names a
 * window, or the path has a wildcard.
 */
ref_path_window_id :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> imgui.ImGuiID {
    g :: ctx.ui_context
    path := ref
    seed : imgui.ImGuiID = 0
    found : imgui.ImGuiID = 0
    if strings.starts_with(path, "//$FOCUSED") {
        path = strings.slice(path, 10, path.count)
        match g.nav_window {
            case Some(window) => {
                seed = window.id
                found = window.id
            }
            case None => return 0
        }
    }
    else if strings.starts_with(path, "//") {
        path = strings.slice(path, 2, path.count)
    }
    if find_wildcard(path) != null {
        return found
    }
    bytes :: string_bytes(path)
    for i in 0..=bytes.count {
        // Each end of a segment: an unescaped "/", or the path's end
        if i < bytes.count && (bytes[i] != 0x2F || (i > 0 && bytes[i - 1] == 0x5C)) {
            continue
        }
        id :: hash_path(strings.slice(path, 0, i), seed)
        if i > 0 && imgui.find_window_by_id(g, id) != null {
            found = id
        }
    }
    return found
}

/** Uncollapse the window set_ref named, unless the test asked not to. */
uncollapse_ref_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {
    if window.collapsed && (ctx.op_flags & ImGuiTestOpFlags_NoAutoUncollapse) == 0 {
        window_collapse_window(ctx, window, false)
    }
}

/** GetID(): a reference's ID, relative paths from the current reference, as get_id_seed resolves it. */
get_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> imgui.ImGuiID {
    return get_id_seed(ctx, ref, ctx.ref_id, flags)
}

/** Upstream's GetID(ref, seed): a reference's ID from an ID, not the current reference. */
get_id_from :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, seed : imgui.ImGuiID) -> imgui.ImGuiID {
    return get_id_seed(ctx, ref, seed)
}

/**
 * GetID(ref, seed_ref): a reference's ID, relative paths from seed, as the header says paths go. A "**" segment is
 * resolved against the items being submitted, which may run frames (get_id_wildcard).
 *
 * @param ctx The test's context.
 * @param ref The reference; "" is seed itself.
 * @param seed The ID a relative path starts from; 0 for none.
 * @param flags NoError: don't record a failure when "//$FOCUSED" has no window or a wildcard matches nothing.
 * @param child_windows Whether a segment naming a child window continues from the child window's own ID, as hash_path
 *     does given a context: for a window's reference (window_info), not an item's.
 * @return The ID; 0 for a wildcard that matches nothing.
 */
get_id_seed :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    seed : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None,
    child_windows : bool = false
) -> imgui.ImGuiID {
    path := ref
    id := seed
    if strings.starts_with(path, "//$FOCUSED") {
        path = strings.slice(path, 10, path.count)
        id = 0
        match ctx.ui_context.nav_window {
            case Some(window) => id = window.id
            case None => report(ctx, "//$FOCUSED with no window focused", flags)
        }
    }
    else if strings.starts_with(path, "//") {
        path = strings.slice(path, 2, path.count)
        id = 0
    }
    else if strings.starts_with(path, "/") && ctx.in_gui_func {
        // In the GUI function, the window it's submitting
        path = strings.slice(path, 1, path.count)
        id = 0
        match ctx.ui_context.current_window {
            case Some(window) => id = window.id
            case None => {}
        }
    }
    else if strings.starts_with(path, "/") && ctx.ref_window_id != 0 {
        path = strings.slice(path, 1, path.count)
        id = ctx.ref_window_id
    }
    match find_wildcard(path) {
        case Some(at) => {
            rest :: if at + 3 <= path.count { strings.slice(path, at + 3, path.count) } else { "" }
            return get_id_wildcard(ctx, strings.slice(path, 0, at), rest, id, flags)
        }
        case None => {}
    }
    if child_windows {
        return hash_path(path, id, ctx.ui_context)
    }
    return hash_path(path, id)
}

/**
 * Where a path's wildcard segment starts: a "**" that is a whole segment, the path's start or after a "/", and
 * followed by a "/" or the path's end. Null if there's none.
 */
find_wildcard :: fn(path : string) -> usize? {
    bytes :: string_bytes(path)
    for c, i in bytes {
        if c != 0x2A || i + 1 >= bytes.count || bytes[i + 1] != 0x2A {
            continue
        }
        starts_segment :: i == 0 || (bytes[i - 1] == 0x2F && (i < 2 || bytes[i - 2] != 0x5C))
        ends_segment :: i + 2 == bytes.count || bytes[i + 2] == 0x2F
        if starts_segment && ends_segment {
            return i
        }
    }
    return null
}

/**
 * ImHashDecoratedPath(): a reference's ID as the driver hashes it, from seed, without a context: a leading "//" starts
 * from nothing, then each segment is hashed onto the last, as hash_path does. Wildcards and "//$FOCUSED" need a
 * context: get_id.
 */
im_hash_decorated_path :: fn(path : string, seed : imgui.ImGuiID = 0) -> imgui.ImGuiID {
    if strings.starts_with(path, "//") {
        return hash_path(strings.slice(path, 2, path.count), 0)
    }
    return hash_path(path, seed)
}

/**
 * A path's ID from a seed, with no wildcard: each "/"-separated segment hashed onto the last, as push_id would, and an
 * empty segment (a trailing "/", say) adding nothing. "\/" is a slash in a segment and "\$" a dollar sign; a segment
 * starting with an unescaped "$$" is a literal (hash_segment).
 *
 * @param path The path, without a leading "//" or "//$FOCUSED" (get_id_seed takes those off).
 * @param seed The ID the path starts from; 0 for none.
 * @param g If given, a segment naming a child window, by the ID BeginChild gave it in its parent, continues from the
 *     child window's own ID, as the items in it are hashed: "Parent/Child/Grandchild" names a window two levels down.
 *     Null to hash the path as it is.
 * @return The ID.
 */
hash_path :: fn(path : string, seed : imgui.ImGuiID, g : ptr[mut imgui.ImGuiContext]? = null) -> imgui.ImGuiID {
    id := seed
    bytes :: string_bytes(path)
    segment : u8[256]
    length : usize = 0
    // Whether the segment's first two bytes came from "\$", so it isn't a literal
    escaped_start := false
    i : usize = 0
    loop {
        if i == bytes.count || bytes[i] == 0x2F {
            id = hash_segment(segment[0..<length], id, !escaped_start)
            match g {
                case Some(context) => {
                    match find_child_window(context, id) {
                        case Some(child) => id = child.id
                        case None => {}
                    }
                }
                case None => {}
            }
            length = 0
            escaped_start = false
            i += 1
            continue
        }
        c := bytes[i]
        if c == 0x5C && i + 1 < bytes.count && (bytes[i + 1] == 0x2F || bytes[i + 1] == 0x24) {
            c = bytes[i + 1]
            if c == 0x24 && length < 2 {
                escaped_start = true
            }
            i += 1
        }
        if length < segment.count {
            segment[length] = c
            length += 1
        }
        i += 1
    }
    while i <= bytes.count
    return id
}

/** The child window BeginChild made with an ID in its parent (its child_id), if there's one; null otherwise. */
find_child_window :: fn(g : ptr[mut imgui.ImGuiContext], child_id : imgui.ImGuiID) -> ptr[mut imgui.ImGuiWindow]? {
    if child_id == 0 {
        return null
    }
    for window in g.windows {
        if (window.flags & imgui.ImGuiWindowFlags_ChildWindow) != 0 && window.child_id == child_id {
            return window
        }
    }
    return null
}

/**
 * One segment's ID from a seed: nothing for an empty one; if literal_allowed, "$$n" as push_id_int hashes the integer
 * n (decimal, a leading "-" for a negative one) and "$$(ptr)0xN" as push_id_ptr hashes the pointer N (hexadecimal, its
 * eight bytes); anything else as push_id hashes a name ("###" restarting the hash, as there).
 */
hash_segment :: fn(segment : u8[], seed : imgui.ImGuiID, literal_allowed : bool = true) -> imgui.ImGuiID {
    if segment.count == 0 {
        return seed
    }
    text :: string_of_bytes(segment)
    if literal_allowed && segment.count >= 9 && strings.starts_with(text, "$$(ptr)0x") {
        value : u64 = 0
        for c in segment[9..<segment.count] {
            value = value * 16 + hex_digit_value(c)
        }
        // As push_id_ptr hashes it: the pointer's eight bytes, little-endian
        data : u8[8]
        for k in 0..<8 {
            data[k] = cast[u8]((value >> (cast[u64](k) * 8)) & 0xFF)
        }
        return imgui.im_hash_data(data[0..<8], seed)
    }
    if literal_allowed && strings.starts_with(text, "$$") {
        n : i32 = 0
        negative := false
        for c, i in segment {
            if i == 2 && c == 0x2D {
                negative = true
            }
            else if i >= 2 {
                n = n * 10 + cast[i32](c) - 0x30
            }
        }
        if negative {
            n = -n
        }
        // As push_id_int hashes it: the int's four bytes, little-endian
        bits :: bit_cast[u32](n)
        data :: u8.[
            cast[u8](bits & 0xFF),
            cast[u8]((bits >> 8) & 0xFF),
            cast[u8]((bits >> 16) & 0xFF),
            cast[u8]((bits >> 24) & 0xFF)
        ]
        return imgui.im_hash_data(data[0..<4], seed)
    }
    return imgui.im_hash_str(text, seed)
}

/** A hexadecimal digit's value, either case: 0 to 15; 0 for a byte that isn't one. */
hex_digit_value :: fn(c : u8) -> u64 {
    if c >= 0x30 && c <= 0x39 {
        return cast[u64](c - 0x30)
    }
    if c >= 0x41 && c <= 0x46 {
        return cast[u64](c - 0x41) + 10
    }
    if c >= 0x61 && c <= 0x66 {
        return cast[u64](c - 0x61) + 10
    }
    return 0
}

/**
 * A wildcard reference, base then a "**" segment then rest: the item (or window) rest names below base, at any depth
 * of the ID stack and in any child window. An item matches if its ID is rest hashed onto an ID of the stack it was
 * submitted in (its window's own included), and base's ID is that ID, one below it in the stack, or a window the item
 * is in; with base "" and no seed, any item matches. rest naming base's own window (or, with no base, a window) is that
 * window. Items are matched as they're submitted, over up to ITEM_WAIT_FRAMES frames.
 *
 * A child window's own item, the one BeginChild submits for it in its parent, is matched only if nothing else is:
 * the wildcard then "ChildD" names the button "ChildD" in the child window "ChildD", as the suite's tests mean it,
 * not the child window.
 *
 * @param base The path before the "**", hashed from seed; "" for seed itself.
 * @param rest The path after it, with no wildcard; "" for base itself.
 * @param flags NoError: don't record a failure when nothing matches.
 * @return The ID found; 0 if nothing matched.
 */
get_id_wildcard :: fn(
    ctx : ptr[mut ImGuiTestContext],
    base : string,
    rest : string,
    seed : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> imgui.ImGuiID {
    g :: ctx.ui_context
    root_id :: hash_path(base, seed)
    if rest.count == 0 {
        return root_id
    }
    // rest naming a window: a window, not an item
    window_id :: hash_path(rest, root_id)
    if imgui.find_window_by_id(g, window_id) != null {
        return window_id
    }
    // Without a frame, if the item is right below a window of base's tree and was submitted this frame or the last
    root_window :: imgui.find_window_by_id(g, root_id)
    child_found_id : imgui.ImGuiID = 0
    for window in g.windows {
        match root_window {
            case Some(r) => {
                if !is_window_within(window, r) {
                    continue
                }
            }
            case None => {
                if root_id != 0 {
                    break
                }
            }
        }
        id :: hash_path(rest, window.id)
        if current_item(ctx, id) != null {
            if find_child_window(g, id) == null {
                return id
            }
            if child_found_id == 0 {
                child_found_id = id
            }
        }
    }
    engine :: ctx.engine
    rest_bytes :: string_bytes(rest)
    engine.wildcard_rest_count = min(rest_bytes.count, engine.wildcard_rest.count)
    for i in 0..<engine.wildcard_rest_count {
        engine.wildcard_rest[i] = rest_bytes[i]
    }
    for attempt in 0..<ITEM_WAIT_FRAMES {
        engine.wildcard_root_id = root_id
        engine.wildcard_found_id = 0
        engine.wildcard_child_found_id = 0
        engine.wildcard_active = true
        // The frame open now has its items submitted already: match over the next whole one
        yield(ctx)
        engine.wildcard_active = false
        if engine.wildcard_found_id != 0 {
            return engine.wildcard_found_id
        }
        if engine.wildcard_child_found_id != 0 {
            return engine.wildcard_child_found_id
        }
        if child_found_id != 0 {
            return child_found_id
        }
    }
    report(ctx, "no item matches the wildcard reference", flags)
    return 0
}

/**
 * While get_id_wildcard looks: whether an item submitted now, in the current window with its ID stack as it is,
 * matches the wildcard, as get_id_wildcard says; the first that does is kept, in wildcard_found_id, or if it's a child
 * window's own item, in wildcard_child_found_id.
 */
wildcard_match_item :: fn(
    g : ptr[mut imgui.ImGuiContext],
    engine : ptr[mut ImGuiTestEngine],
    window : ptr[mut imgui.ImGuiWindow],
    id : imgui.ImGuiID
) {
    if engine.wildcard_found_id != 0 {
        return void
    }
    root_id :: engine.wildcard_root_id
    // Below the root if it's the window, or a window the window is in
    under_root := root_id == 0 || window.id == root_id
    parent := window.parent_window
    loop {
        match parent {
            case Some(p) => {
                under_root = p.id == root_id
                parent = p.parent_window
            }
            case None => break
        }
    }
    while !under_root
    rest :: string_of_bytes(engine.wildcard_rest[0..<min(engine.wildcard_rest_count, engine.wildcard_rest.count)])
    count :: window.id_stack.count
    for i in 0..<count {
        stack_id :: window.id_stack[i]
        if stack_id == root_id {
            under_root = true
        }
        if under_root && hash_path(rest, stack_id) == id {
            if find_child_window(g, id) == null {
                engine.wildcard_found_id = id
            }
            else if engine.wildcard_child_found_id == 0 {
                engine.wildcard_child_found_id = id
            }
            return void
        }
    }
}

/** Whether a window is another, or a child window in it at any depth (its parent_window chain). */
is_window_within :: fn(window : ptr[mut imgui.ImGuiWindow], outer : ptr[mut imgui.ImGuiWindow]) -> bool {
    current : ptr[mut imgui.ImGuiWindow]? = window
    loop {
        match current {
            case Some(w) => {
                if w == outer {
                    return true
                }
                current = w.parent_window
            }
            case None => return false
        }
    }
    while true
    return false
}

/** A window's root window, or itself if it's one. */
root_window_of :: fn(window : ptr[mut imgui.ImGuiWindow]) -> ptr[mut imgui.ImGuiWindow] {
    return window.root_window or_else window
}

/**
 * Record a failure for an action, unless flags or the context's op_flags have NoError.
 *
 * @param message What went wrong, a constant.
 * @param flags The action's flags.
 */
report :: fn(
    ctx : ptr[mut ImGuiTestContext],
    message : string,
    flags : ImGuiTestOpFlags,
    location := #caller_location
) {
    if ((flags | ctx.op_flags) & ImGuiTestOpFlags_NoError) == 0 {
        testing.record(&ctx.t, message, "", location)
    }
}

// [SECTION] Checks

/*
 * IM_CHECK and the rest: a failed check is recorded in the test's state and, followed by ?, ends the function it's in,
 * as upstream's returns; the _no_ret forms go on. Each failure points at the line that checked.
 */

/** IM_CHECK():a condition that has to hold. */
im_check :: fn(ctx : ptr[mut ImGuiTestContext], condition : bool, location := #caller_location) -> testing.Outcome {
    return testing.require(&ctx.t, condition, "IM_CHECK", location)
}

/** IM_CHECK_NO_RET(): a condition that has to hold; the function goes on either way. */
im_check_no_ret :: fn(ctx : ptr[mut ImGuiTestContext], condition : bool, location := #caller_location) {
    _ = testing.expect(&ctx.t, condition, "IM_CHECK_NO_RET", location)
}

/** IM_CHECK_SILENT(): as im_check. */
im_check_silent :: fn(
    ctx : ptr[mut ImGuiTestContext],
    condition : bool,
    location := #caller_location
) -> testing.Outcome {
    return testing.require(&ctx.t, condition, "IM_CHECK_SILENT", location)
}

/** IM_CHECK_EQ(): two values equal. */
im_check_eq :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    expected : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_eq(&ctx.t, actual, expected, "IM_CHECK_EQ", location)
}

/** IM_CHECK_EQ_NO_RET(). */
im_check_eq_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, expected : V, location := #caller_location) {
    _ = testing.expect_eq(&ctx.t, actual, expected, "IM_CHECK_EQ_NO_RET", location)
}

/** IM_CHECK_NE(): two values differ. */
im_check_ne :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    unexpected : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_ne(&ctx.t, actual, unexpected, "IM_CHECK_NE", location)
}

/** IM_CHECK_NE_NO_RET(). */
im_check_ne_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, unexpected : V, location := #caller_location) {
    _ = testing.expect_ne(&ctx.t, actual, unexpected, "IM_CHECK_NE_NO_RET", location)
}

/** IM_CHECK_LT(). */
im_check_lt :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    bound : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_lt(&ctx.t, actual, bound, "IM_CHECK_LT", location)
}

/** IM_CHECK_LT_NO_RET(). */
im_check_lt_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_lt(&ctx.t, actual, bound, "IM_CHECK_LT_NO_RET", location)
}

/** IM_CHECK_LE(). */
im_check_le :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    bound : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_le(&ctx.t, actual, bound, "IM_CHECK_LE", location)
}

/** IM_CHECK_LE_NO_RET(). */
im_check_le_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_le(&ctx.t, actual, bound, "IM_CHECK_LE_NO_RET", location)
}

/** IM_CHECK_GT(). */
im_check_gt :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    bound : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_gt(&ctx.t, actual, bound, "IM_CHECK_GT", location)
}

/** IM_CHECK_GT_NO_RET(). */
im_check_gt_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_gt(&ctx.t, actual, bound, "IM_CHECK_GT_NO_RET", location)
}

/** IM_CHECK_GE(). */
im_check_ge :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    bound : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_ge(&ctx.t, actual, bound, "IM_CHECK_GE", location)
}

/** IM_CHECK_GE_NO_RET(). */
im_check_ge_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_ge(&ctx.t, actual, bound, "IM_CHECK_GE_NO_RET", location)
}

/** IM_CHECK_STR_EQ(): two strings equal, byte for byte. */
im_check_str_eq :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : string,
    expected : string,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_eq(&ctx.t, actual, expected, "IM_CHECK_STR_EQ", location)
}

/** IM_CHECK_STR_EQ_NO_RET(). */
im_check_str_eq_no_ret :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : string,
    expected : string,
    location := #caller_location
) {
    _ = testing.expect_eq(&ctx.t, actual, expected, "IM_CHECK_STR_EQ_NO_RET", location)
}

/** How near IM_CHECK_FLOAT_EQ wants two floats: f32's epsilon. */
FLOAT_EQ_EPSILON : f32 : 1.1920929e-7

/** IM_CHECK_FLOAT_EQ(): two floats equal but for rounding, within 1e-5 of the larger one's magnitude (at least 1). */
im_check_float_eq :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : f32,
    expected : f32,
    location := #caller_location
) -> testing.Outcome {
    tolerance :: 1e-5 * max(1.0, max(abs(actual), abs(expected)))
    if abs(actual - expected) <= tolerance {
        return .Ok
    }
    return testing.require_eq(&ctx.t, actual, expected, "IM_CHECK_FLOAT_EQ", location)
}

/** IM_CHECK_FLOAT_NE(): two floats further apart than FLOAT_EQ_EPSILON. */
im_check_float_ne :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : f32,
    unexpected : f32,
    location := #caller_location
) -> testing.Outcome {
    return testing.require(&ctx.t, abs(actual - unexpected) > FLOAT_EQ_EPSILON, "IM_CHECK_FLOAT_NE", location)
}

/** IM_CHECK_FLOAT_NEAR_EQ(): two floats at most epsilon apart. */
im_check_float_near_eq :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : f32,
    expected : f32,
    epsilon : f32,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_within(
        &ctx.t,
        actual,
        expected - epsilon,
        expected + epsilon,
        "IM_CHECK_FLOAT_NEAR_EQ",
        location
    )
}

// [SECTION] Performance

/*
 * The driver's performance captures: PerfStressAmount, PerfCalcRef and PerfCapture, the methods imgui_tests_perf.hsc
 * calls. They're the port's own, written from the suite's
 * calls alone. A capture times frames and logs what it measured; it compares it with nothing, since there are no
 * reference captures to compare against, so a perf test fails only if its checks or its GUI do.
 *
 * The perf tests run with every run of the suite, so by default they're cheap: a stress amount of 1, and
 * PERF_CAPTURE_FRAMES frames to a capture. A developer measuring raises them with two environment variables, read when
 * a test asks for them:
 *
 * - IMGUI_PERF_STRESS_AMOUNT: the stress amount, the factor on how much each test draws (an integer, 1 or more).
 * - IMGUI_PERF_FRAMES: how many frames a capture, or a reference, times (an integer, 1 or more).
 *
 * With either one set, the captures are logged at INFO, so the run shows them; without, at DEBUG, so a passing run
 * stays quiet. For example, in a Git Bash in vendor/imgui:
 *
 *     IMGUI_PERF_STRESS_AMOUNT=5 IMGUI_PERF_FRAMES=200 hemera --test test_suite --test-filter=perf_
 *
 * A value that isn't a whole number from 1 to PERF_SETTING_MAX is ignored, and the default used.
 */

/** The stress amount without IMGUI_PERF_STRESS_AMOUNT: each test's smallest load, upstream's default. */
PERF_STRESS_AMOUNT : i32 : 1

/** How many frames a capture times without IMGUI_PERF_FRAMES: enough to run each test's GUI a few times. */
PERF_CAPTURE_FRAMES : i32 : 3

/** The largest value either variable is taken at, so a typo can't make a run that never ends. */
PERF_SETTING_MAX : i32 : 10000

/** The variable giving the stress amount. */
PERF_STRESS_AMOUNT_VARIABLE :: "IMGUI_PERF_STRESS_AMOUNT"

/** The variable giving the frames to a capture. */
PERF_FRAMES_VARIABLE :: "IMGUI_PERF_FRAMES"

/**
 * An environment variable's value as a whole number of the perf settings.
 *
 * @param name The variable's name.
 * @return The value, from 1 to PERF_SETTING_MAX; null if the variable isn't set, or isn't a number in that range.
 */
perf_setting :: fn(name : string) -> i32? {
    match os.get_environment(name) {
        case Ok(value) => {
            defer strings.free_string(value)
            match strings.parse_signed(value) {
                case Some(number) => {
                    if number >= 1 && number <= cast[i64](PERF_SETTING_MAX) {
                        return cast[i32](number)
                    }
                    return null
                }
                case None => return null
            }
        }
        case Error(_) => return null
    }
}

/**
 * PerfStressAmount: the factor on how much a perf test draws.
 *
 * @param ctx The test's context (unused: the amount is the run's, as perf_stress_amount_setting gives it).
 * @return As perf_stress_amount_setting's.
 */
perf_stress_amount :: fn(ctx : ptr[ImGuiTestContext]) -> i32 {
    return perf_stress_amount_setting()
}

/**
 * The run's stress amount, for what sets a test up before it has a context (upstream's SetVarsDataType functions).
 *
 * @return IMGUI_PERF_STRESS_AMOUNT's value if it's set to a valid one, PERF_STRESS_AMOUNT otherwise; 1 or more.
 */
perf_stress_amount_setting :: fn() -> i32 {
    return perf_setting(PERF_STRESS_AMOUNT_VARIABLE) or_else PERF_STRESS_AMOUNT
}

/** How many frames a capture times: IMGUI_PERF_FRAMES's value if valid, PERF_CAPTURE_FRAMES otherwise; 1 or more. */
perf_capture_frames :: fn() -> i32 {
    return perf_setting(PERF_FRAMES_VARIABLE) or_else PERF_CAPTURE_FRAMES
}

/** Whether a developer is measuring, by setting either variable: the captures are logged at INFO then. */
perf_measuring :: fn() -> bool {
    return perf_setting(PERF_STRESS_AMOUNT_VARIABLE) != null || perf_setting(PERF_FRAMES_VARIABLE) != null
}

/** What timing a run of frames measured, in milliseconds a frame. */
PerfTimes :: struct {
    /** How many frames were timed, 1 or more. */
    frames : i32,
    /** The mean over them. */
    mean_ms : f64,
    /** The fastest frame's. */
    min_ms : f64,
    /** The slowest frame's. */
    max_ms : f64,
}

/**
 * Time frames as yield runs them: each ends the open frame (render) and runs the next one's GUI, the test's and the
 * suite app's. The test function goes on after the last, as after yield.
 *
 * @param ctx The test's context.
 * @param frames How many frames, 1 or more.
 * @return Their times.
 */
perf_time_frames :: fn(ctx : ptr[mut ImGuiTestContext], frames : i32) -> PerfTimes {
    times := PerfTimes.{frames = frames, min_ms = 1.0e300}
    total_ms := 0.0
    for frame in 0..<frames {
        watch := time.start_stopwatch()
        yield(ctx)
        frame_ms :: cast[f64](time.stopwatch_nanoseconds(&watch)) / 1.0e6
        total_ms += frame_ms
        times.min_ms = min(times.min_ms, frame_ms)
        times.max_ms = max(times.max_ms, frame_ms)
    }
    times.mean_ms = total_ms / cast[f64](frames)
    return times
}

/**
 * Log what a run of frames measured, with the test's name, at INFO while a developer is measuring and at DEBUG
 * otherwise (the file's comment).
 *
 * @param ctx The test's context.
 * @param what What was timed: "capture" or "reference".
 * @param times What it measured.
 */
perf_log :: fn(ctx : ptr[ImGuiTestContext], what : string, times : PerfTimes) {
    format_string :: "perf: %: % over % frames, stress amount %: %{.3} ms a frame (min %{.3}, max %{.3})"
    stress_amount :: perf_stress_amount(ctx)
    if perf_measuring() {
        runtime.log_info(
            format_string,
            ctx.test.name,
            what,
            times.frames,
            stress_amount,
            times.mean_ms,
            times.min_ms,
            times.max_ms
        )
    }
    else {
        runtime.log_debug(
            format_string,
            ctx.test.name,
            what,
            times.frames,
            stress_amount,
            times.mean_ms,
            times.min_ms,
            times.max_ms
        )
    }
}

/**
 * PerfCalcRef(): time the frames as they are before the test changes what they draw, as the reference its capture is
 * read against: logged, and kept in the context (perf_ref) for perf_capture.
 *
 * @param ctx The test's context.
 */
perf_calc_ref :: fn(ctx : ptr[mut ImGuiTestContext]) {
    times :: perf_time_frames(ctx, perf_capture_frames())
    perf_log(ctx, "reference", times)
    ctx.perf_ref = times
}

/**
 * PerfCapture(): time perf_capture_frames() frames of the test's GUI as it is now, and log the result, and after a
 * perf_calc_ref, how much longer its mean is than the reference's, in milliseconds and as a ratio.
 *
 * @param ctx The test's context.
 */
perf_capture :: fn(ctx : ptr[mut ImGuiTestContext]) {
    times :: perf_time_frames(ctx, perf_capture_frames())
    perf_log(ctx, "capture", times)
    reference :: ctx.perf_ref or_return void
    format_string :: "perf: %: capture minus reference: %{+.3} ms a frame (x%{.2})"
    delta_ms :: times.mean_ms - reference.mean_ms
    ratio :: if reference.mean_ms > 0.0 { times.mean_ms / reference.mean_ms } else { 0.0 }
    if perf_measuring() {
        runtime.log_info(format_string, ctx.test.name, delta_ms, ratio)
    }
    else {
        runtime.log_debug(format_string, ctx.test.name, delta_ms, ratio)
    }
}
