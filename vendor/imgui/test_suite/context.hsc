package imgui_test_suite

import runtime from "base:runtime"
import maps from "std:maps"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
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
 * References are paths of IDs separated by "/", hashed as push_id would: "Window/Item" from the reference set_ref set,
 * "//Window/Item" from nothing, "//$FOCUSED/Item" from the focused window, "$$5" the integer 5 as push_id_int hashes
 * it, "\/" a slash inside a name, and "**" + "/Item" an item anywhere in the window or its child windows.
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
/** Needs multiple viewports: skipped until they're ported. */
ImGuiTestFlags_RequireViewports : ImGuiTestFlags : 1 << 3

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
/** Don't wait for a moving window to stop before acting. Every move is a teleport here, so it changes nothing. */
ImGuiTestOpFlags_NoWaitWhenMoving : ImGuiTestOpFlags : 1 << 10

/** The GUI function's warm-up frames, numbered -2 and -1, before frame 0 and the test function. */
WARM_UP_FRAMES :: 2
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

/** Whether the demo window (imgui_demo.cpp) is ported: a test with no GUI function of its own runs over it upstream. */
DEMO_PORTED :: false
/**
 * Whether the IO event queue the driver's mouse and keyboard go through is ported: the io_add_*_event functions, which
 * came with the inputs section.
 */
DRIVER_INPUT_PORTED :: imgui.IMGUI_INPUTS_PORTED

/** Whether multiple viewports are ported, for ImGuiTestFlags_RequireViewports. */
VIEWPORTS_PORTED :: imgui.IMGUI_VIEWPORTS_PORTED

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

/** 1 for true, 0 for false. */
count_of :: fn(value : bool) -> i32 {
    return if value { 1 } else { 0 }
}

/** ImGuiTestGenericVars: variables any test can use, reset for each test (ctx.generic_vars). */
ImGuiTestGenericVars :: struct {
    step          : i32,
    count         : i32,
    dock_id       : imgui.ImGuiID,
    owner_id      : imgui.ImGuiID,
    width         : f32,
    pivot         : imgui.ImVec2,
    item_size     : imgui.ImVec2,
    window_size   : imgui.ImVec2,
    window_flags  : imgui.ImGuiWindowFlags,
    table_flags   : imgui.ImGuiTableFlags,
    popup_flags   : imgui.ImGuiPopupFlags,
    input_flags   : imgui.ImGuiInputFlags,
    status        : ImGuiTestGenericItemStatus,
    show_window_1 : bool,
    show_window_2 : bool,
    use_clipper   : bool,
    use_viewports : bool,
    bool_1        : bool,
    bool_2        : bool,
    bool_array    : bool[16],
    int_1         : i32,
    int_2         : i32,
    int_array     : i32[16],
    float_1       : f32,
    float_2       : f32,
    float_array   : f32[16],
    vec2          : imgui.ImVec2,
    vec4          : imgui.ImVec4,
    vec4_array    : imgui.ImVec4[16],
    color_1       : imgui.ImVec4,
    color_2       : imgui.ImVec4,
    id            : imgui.ImGuiID,
    id_array      : imgui.ImGuiID[16],
    /** A text buffer, as upstream's char Str1[256]. */
    str_1 : u8[256],
    str_2 : u8[256],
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
}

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

/** ImGuiTestEngineHook_Log: the library's log lines, at debug level. */
hook_log :: fn(g : ptr[mut imgui.ImGuiContext], text : string) {
    runtime.log_debug("%", text)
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
    /** Where the driver last put the mouse. */
    mouse_pos : imgui.ImVec2 = f32.[-1, -1],
    /** io.delta_time of the next frames. */
    frame_delta_time : f32 = FRAME_DELTA_TIME,
    /** Whether a frame is begun and not yet rendered. */
    frame_open : bool,
    /** Whether the GUI function is on its first frame. */
    first_gui_frame : bool,
    /** Set by finish. */
    finished : bool,
}

/**
 * Make the context a test runs in: the default font (ProggyClean, in the context's own atlas), upstream's suite
 * settings, and the driver's hooks. There's no renderer: the atlas's textures are left as they're asked for.
 */
make_ui_context :: fn(engine #escaping : ptr[mut ImGuiTestEngine]) -> ptr[mut imgui.ImGuiContext] {
    g :: imgui.create_context()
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
    g.test_engine = engine
    g.test_engine_hook_items = true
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
 * ends it; with ImGuiTestFlags_NoAutoFinish, frames run until finish is called.
 *
 * @param t The #test function's state, which every failure the test's checks record is passed on to.
 * @param test The test, its strings constants and its functions named ones, as IM_REGISTER_TEST's are.
 * @return Ok, or Failed if a check failed; the failures are in t either way.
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
 * @param vars The variables' first values, as upstream's struct's defaults; copied, so they hold no pointers.
 * @return As run_test's.
 */
run_test_with_vars :: fn[V](t : ptr[mut testing.T], test #escaping : ImGuiTest, vars : V) -> testing.Outcome {
    if (test.flags & ImGuiTestFlags_RequireViewports) != 0 && !VIEWPORTS_PORTED {
        return testing.skip(t, "needs multiple viewports, which aren't ported")
    }
    own_vars :: new(V)
    own_vars^ = vars
    engine :: new(ImGuiTestEngine)
    ctx :: new(ImGuiTestContext)
    ctx.heap_self = ctx
    ctx.engine = engine
    ctx.ui_context = make_ui_context(engine)
    ctx.test = test
    ctx.vars = own_vars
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
    }
    imgui.destroy_context(ctx.ui_context)
    maps.map_free(&engine.items)
    free(engine)
    passed :: pass_failures_on(t, &ctx.t)
    free(own_vars)
    free(ctx)
    return testing.outcome_of(passed)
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

/** IsWarmUpGuiFrame(): whether the GUI function is on a warm-up frame, before the test function starts. */
is_warm_up_gui_frame :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.frame_count < 0
}

/** IsGuiFuncOnly(): whether the test has a GUI function and no test function. */
is_gui_func_only :: fn(ctx : ptr[ImGuiTestContext]) -> bool {
    return ctx.test.gui_func != null && ctx.test.test_func == null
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
            ctx.frame_open = false
        }
        g.io.delta_time = ctx.frame_delta_time
        imgui.new_frame(g)
        ctx.frame_open = true
        ctx.frame_count += 1
        match ctx.test.gui_func {
            case Some(gui_func) => run_gui_func(ctx, gui_func)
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
    if gui_func(ctx) is_error {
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

// [SECTION] References

/** SetRef(): the reference relative paths start from; if it's a window, uncollapse it (unless NoAutoUncollapse). */
set_ref :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    ctx.ref_id = get_id_seed(ctx, ref, 0)
    ctx.ref_window_id = ctx.ref_id
    match imgui.find_window_by_id(ctx.ui_context, ctx.ref_id) {
        case Some(window) => uncollapse_ref_window(ctx, window)
        case None => ctx.ref_window_id = 0
    }
}

/** SetRef(ImGuiWindow*): a window as the reference. */
set_ref_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {
    ctx.ref_id = window.id
    ctx.ref_window_id = window.id
    uncollapse_ref_window(ctx, window)
}

/** SetRef(ImGuiID): an ID as the reference. */
set_ref_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    ctx.ref_id = id
    ctx.ref_window_id = 0
}

/** Uncollapse the window set_ref named, unless the test asked not to. */
uncollapse_ref_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {
    if window.collapsed && (ctx.op_flags & ImGuiTestOpFlags_NoAutoUncollapse) == 0 {
        window_collapse_window(ctx, window, false)
    }
}

/** GetID(): a reference's ID, relative paths from the current reference. */
get_id :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> imgui.ImGuiID {
    return get_id_seed(ctx, ref, ctx.ref_id)
}

/**
 * GetID(ref, seed_ref): a reference's ID, relative paths from seed. A path starting with "//" starts from nothing,
 * "//$FOCUSED" from the focused window, and "/" from the reference's window; "$$n" is the integer n; "\/" is a slash
 * in a name. A "**" segment is resolved against the items seen, waiting a few frames for one.
 */
get_id_seed :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, seed : imgui.ImGuiID) -> imgui.ImGuiID {
    path := ref
    id := seed
    if strings.starts_with(path, "//$FOCUSED") {
        path = strings.slice(path, 10, path.count)
        id = 0
        match ctx.ui_context.nav_window {
            case Some(window) => id = window.id
            case None => testing.fail(&ctx.t, "//$FOCUSED with no window focused")
        }
    }
    else if strings.starts_with(path, "//") {
        path = strings.slice(path, 2, path.count)
        id = 0
    }
    else if strings.starts_with(path, "/") && ctx.ref_window_id != 0 {
        path = strings.slice(path, 1, path.count)
        id = ctx.ref_window_id
    }
    match strings.find(path, "**/") {
        case Some(
            at
        ) => return get_id_wildcard(ctx, strings.slice(path, 0, at), strings.slice(path, at + 3, path.count), id)
        case None => {}
    }
    return hash_path(path, id)
}

/** A path's ID from a seed: each segment hashed onto the last, as push_id would. */
hash_path :: fn(path : string, seed : imgui.ImGuiID) -> imgui.ImGuiID {
    id := seed
    bytes :: string_bytes(path)
    segment : u8[256]
    length : usize = 0
    i : usize = 0
    loop {
        c :: bytes[i]
        if c == 0x5C && i + 1 < bytes.count && bytes[i + 1] == 0x2F {
            if length < segment.count {
                segment[length] = 0x2F
                length += 1
            }
            i += 2
            continue
        }
        if c == 0x2F {
            id = hash_segment(segment[0..<length], id)
            length = 0
        }
        else if length < segment.count {
            segment[length] = c
            length += 1
        }
        i += 1
    }
    while i < bytes.count
    return hash_segment(segment[0..<length], id)
}

/** One segment's ID from a seed: nothing for an empty one, "$$n" as push_id_int hashes n, a name as push_id does. */
hash_segment :: fn(segment : u8[], seed : imgui.ImGuiID) -> imgui.ImGuiID {
    if segment.count == 0 {
        return seed
    }
    text :: string_of_bytes(segment)
    if strings.starts_with(text, "$$") {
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

/**
 * A wildcard reference, base then a "**" segment then rest: rest's item in base's window or any of its child windows,
 * or in any window if base is empty and there's no seed, found among the items added last frame. Waits a few frames
 * for one.
 */
get_id_wildcard :: fn(
    ctx : ptr[mut ImGuiTestContext],
    base : string,
    rest : string,
    seed : imgui.ImGuiID
) -> imgui.ImGuiID {
    g :: ctx.ui_context
    root_id :: hash_path(base, seed)
    for attempt in 0..=ITEM_WAIT_FRAMES {
        root :: imgui.find_window_by_id(g, root_id)
        for window in g.windows {
            match root {
                case Some(r) => {
                    if root_window_of(window) != root_window_of(r) {
                        continue
                    }
                }
                case None => {}
            }
            id :: hash_path(rest, window.id)
            match engine_find_item(ctx.engine, id) {
                case Some(info) => {
                    if info.timestamp_main >= g.frame_count - 1 {
                        return id
                    }
                }
                case None => {}
            }
        }
        if attempt < ITEM_WAIT_FRAMES {
            yield(ctx)
        }
    }
    report(ctx, "no item matches the wildcard reference", ImGuiTestOpFlags_None)
    return 0
}

/** A window's root window, or itself if it's one. */
root_window_of :: fn(window : ptr[mut imgui.ImGuiWindow]) -> ptr[mut imgui.ImGuiWindow] {
    return window.root_window or_else window
}

/** Record a failure for an action, unless its flags say not to. */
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

// [SECTION] Windows

/** GetWindowByRef(): the window a reference names; "" for the current reference. */
get_window_by_ref :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiWindow]? {
    return imgui.find_window_by_id(ctx.ui_context, get_id(ctx, ref))
}

/**
 * WindowInfo(): a window by reference, a child window as well: "Parent/Child" names the child window Parent's
 * BeginChild("Child") makes, whose own ID isn't the path's. Its id and window are set; id is 0 if there's none.
 */
window_info :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    return window_info_id(ctx, get_id(ctx, ref), flags)
}

/** WindowInfo(ImGuiID): a window by ID, or the child window whose ID within its parent that is. */
window_info_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    g :: ctx.ui_context
    found := imgui.find_window_by_id(g, id)
    if found == null {
        // A child window is named "Parent/Name_XXXXXXXX", or "Parent/XXXXXXXX", by its ID within its parent
        storage : u8[16]
        suffix := text_buffer.make(storage)
        text_buffer.append_format(&suffix, "%{08X}", id)
        hex :: text_buffer.as_string(&suffix)
        for window in g.windows {
            // The name up to its terminating 0, as upstream's strings end
            name :: imgui.window_name(window)
            if window.parent_window != null && strings.ends_with(name, hex) && name.count > hex.count {
                at :: name.count - hex.count - 1
                // Bounds: at is below name.count, as name.count > hex.count
                if at < window.name.count && (window.name[at] == 0x5F || window.name[at] == 0x2F) {
                    found = window
                    break
                }
            }
        }
    }
    match found {
        case Some(window) => return window_item_info(window)
        case None => {
            report(ctx, "no window has that reference", flags)
            return ImGuiTestItemInfo.{}
        }
    }
}

/** A window as an item: its ID, and its rectangle. */
window_item_info :: fn(window : ptr[mut imgui.ImGuiWindow]) -> ImGuiTestItemInfo {
    rect :: imgui.ImRect.{min = window.pos, max = window.pos + window.size}
    return ImGuiTestItemInfo.{id = window.id, window = window, rect_full = rect, rect_clipped = rect}
}

/** The window a reference names, recording a failure if there's none. */
require_window :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> ptr[mut imgui.ImGuiWindow]? {
    window :: window_info(ctx, ref).window
    return window
}

/** GetWindowTitlebarPoint(): a point on a window's title bar, past its collapse button. */
get_window_titlebar_point :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> imgui.ImVec2 {
    window :: require_window(ctx, ref) or_return f32.[0, 0]
    height :: window.title_bar_height
    x :: min(height * 2, max(window.size.x * 0.5, window.size.x - height * 0.5))
    return window.pos + f32.[x, height * 0.5]
}

/** WindowFocus(): focus a window, as clicking it would. */
window_focus :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    window :: require_window(ctx, ref) or_return void
    window_focus_window(ctx, window)
}

/** WindowFocus(ImGuiID). */
window_focus_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) {
    window :: window_info_id(ctx, id).window or_return void
    window_focus_window(ctx, window)
}

/** WindowFocus(ImGuiWindow*). */
window_focus_window :: fn(ctx : ptr[mut ImGuiTestContext], window #escaping : ptr[mut imgui.ImGuiWindow]) {
    imgui.focus_window(ctx.ui_context, window)
    yield(ctx)
}

/** WindowCollapse(): collapse or uncollapse a window with its title bar's button, checking it took. */
window_collapse :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, collapsed : bool) {
    window :: require_window(ctx, ref) or_return void
    window_collapse_window(ctx, window, collapsed)
}

/** WindowCollapse(ImGuiID). */
window_collapse_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, collapsed : bool) {
    window :: window_info_id(ctx, id).window or_return void
    window_collapse_window(ctx, window, collapsed)
}

/** WindowCollapse(ImGuiWindow*). */
window_collapse_window :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow], collapsed : bool) {
    if window.collapsed == collapsed {
        return void
    }
    flags :: ctx.op_flags
    ctx.op_flags |= ImGuiTestOpFlags_NoAutoUncollapse
    item_click_id(ctx, imgui.im_hash_str("#COLLAPSE", window.id))
    ctx.op_flags = flags
    _ = testing.expect_eq(&ctx.t, window.collapsed, collapsed, "WindowCollapse: the window is collapsed as asked")
}

/**
 * WindowResize(): resize a window by dragging its lower right grip; a size of 0 on both axes double-clicks the grip
 * instead, fitting the window to its contents. A size below the window's least is clamped by it, as a user's drag is.
 */
window_resize :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, size : imgui.ImVec2) {
    window :: require_window(ctx, ref) or_return void
    grip :: imgui.get_window_resize_handle_id(window, 7)
    if size.x == 0 && size.y == 0 {
        item_double_click_id(ctx, grip)
        return void
    }
    // To the grip, as an item: its window focused first, so no other window covers it
    if !mouse_move_item(ctx, grip) {
        report(ctx, "WindowResize: the window has no resize grip", ImGuiTestOpFlags_None)
        return void
    }
    mouse_down(ctx)
    mouse_move_to_pos(ctx, ctx.mouse_pos + size - window.size)
    mouse_up(ctx)
}

/** MenuClick(): click each menu of a path in turn, "Menu/Submenu/Item", the last the item clicked. */
menu_click :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    path := ref
    prefix := ""
    if strings.starts_with(path, "//$FOCUSED/") {
        path = strings.slice(path, 11, path.count)
        prefix = "//$FOCUSED/"
    }
    else if strings.starts_with(path, "//") {
        path = strings.slice(path, 2, path.count)
        prefix = "//"
    }
    storage : u8[512]
    first := true
    start : usize = 0
    loop {
        end :: strings.find(path, "/", start) or_else path.count
        segment :: strings.slice(path, start, end)
        start = end + 1
        item := text_buffer.make(storage)
        text_buffer.append(&item, if first { prefix } else { "//$FOCUSED/" })
        text_buffer.append(&item, segment)
        item_ref :: text_buffer.as_string(&item)
        info :: item_info(ctx, item_ref)
        if info.id == 0 {
            return void
        }
        // An open menu is entered by hovering; clicking it again would close it
        if (info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0 {
            mouse_move(ctx, item_ref)
        }
        else {
            item_click(ctx, item_ref)
        }
        first = false
    }
    while start <= path.count
}

// [SECTION] Items

/**
 * ItemInfo(): what the hooks recorded about an item, waiting a few frames for it to be added. Its id is 0, and a
 * failure is recorded unless flags has NoError, if it isn't.
 */
item_info :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    return item_info_id(ctx, get_id(ctx, ref), flags)
}

/** ItemInfo(ImGuiID). */
item_info_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> ImGuiTestItemInfo {
    if id != 0 {
        for attempt in 0..=ITEM_WAIT_FRAMES {
            match current_item(ctx, id) {
                case Some(info) => return info
                case None => {}
            }
            if attempt < ITEM_WAIT_FRAMES {
                yield(ctx)
            }
        }
    }
    report(ctx, "ItemInfo: no item has that reference", flags)
    return ImGuiTestItemInfo.{}
}

/** The item with an ID, if it was added this frame or the last. */
current_item :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> ImGuiTestItemInfo? {
    info :: engine_find_item(ctx.engine, id) or_return null
    if info.timestamp_main >= 0 && info.timestamp_main >= ctx.ui_context.frame_count - 1 {
        return info^
    }
    return null
}

/** ItemExists(): whether an item was added this frame or the last, without waiting for it. */
item_exists :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    return item_exists_id(ctx, get_id(ctx, ref))
}

/** ItemExists(ImGuiID). */
item_exists_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> bool {
    return current_item(ctx, id) != null
}

/** ItemClick(): move the mouse to an item and click it. */
item_click :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    button : imgui.ImGuiMouseButton = .Left,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_click_id(ctx, get_id(ctx, ref), button, flags)
}

/** ItemClick(ImGuiID). */
item_click_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    button : imgui.ImGuiMouseButton = .Left,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    if !mouse_move_item(ctx, id, flags) {
        return void
    }
    mouse_click(ctx, button)
}

/** ItemDoubleClick(): move the mouse to an item and double-click it. */
item_double_click :: fn(
    ctx : ptr[mut ImGuiTestContext],
    ref : string,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    item_double_click_id(ctx, get_id(ctx, ref), flags)
}

/** ItemDoubleClick(ImGuiID). */
item_double_click_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    if !mouse_move_item(ctx, id, flags) {
        return void
    }
    mouse_double_click(ctx)
}

/** ItemDragWithDelta(): press an item, drag it by delta and let go. */
item_drag_with_delta :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, delta : imgui.ImVec2) {
    item_drag_with_delta_id(ctx, get_id(ctx, ref), delta)
}

/** ItemDragWithDelta(ImGuiID). */
item_drag_with_delta_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID, delta : imgui.ImVec2) {
    if !mouse_move_item(ctx, id) {
        return void
    }
    mouse_drag_with_delta(ctx, delta)
}

/** ItemOpen(): open a tree node, collapsing header or menu, if it isn't open. */
item_open :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_opened(ctx, ref, true, flags)
}

/** ItemClose(): close one, if it's open. */
item_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    item_set_opened(ctx, ref, false, flags)
}

/** Open or close an openable item by clicking it, if it isn't already, checking it took. */
item_set_opened :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, opened : bool, flags : ImGuiTestOpFlags) {
    info :: item_info(ctx, ref, flags)
    if info.id == 0 {
        return void
    }
    if ((info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0) == opened {
        return void
    }
    item_click_id(ctx, info.id, .Left, flags)
    after :: item_info_id(ctx, info.id, flags)
    if ((after.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0) != opened {
        report(ctx, "ItemOpen/ItemClose: the item isn't as asked after clicking it", flags)
    }
}

// [SECTION] Mouse

/**
 * MouseMove(): move the mouse over an item: its window focused first (unless NoFocusWindow), and the item's middle,
 * or an edge the flags ask for. Checks that the item is the one hovered, unless NoCheckHoveredId.
 */
mouse_move :: fn(ctx : ptr[mut ImGuiTestContext], ref : string, flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None) {
    mouse_move_id(ctx, get_id(ctx, ref), flags)
}

/** MouseMove(ImGuiID). */
mouse_move_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    _ = mouse_move_item(ctx, id, flags)
}

/** MouseMove(ImGuiID), and whether there was such an item (or window) to move to: what the item actions go on from. */
mouse_move_item :: fn(
    ctx : ptr[mut ImGuiTestContext],
    id : imgui.ImGuiID,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) -> bool {
    g :: ctx.ui_context
    all_flags :: flags | ctx.op_flags
    info := item_info_id(ctx, id, flags)
    /*
     * Begin registers a window's own ID as an item for the test engine, but nothing hovers it: it's moved over as a
     * window
     */
    is_item :: info.id != 0 && imgui.find_window_by_id(g, id) == null
    if !is_item {
        // A window's own ID isn't an item: move over the window
        info = window_info_id(ctx, id, flags)
        if info.id == 0 {
            return false
        }
    }
    match info.window {
        case Some(window) => {
            if (all_flags & ImGuiTestOpFlags_NoFocusWindow) == 0 && !is_focused_tree(g, window) {
                window_focus_window(ctx, root_window_of(window))
                refreshed :: current_item(ctx, info.id)
                if refreshed != null {
                    info = refreshed or_else info
                }
            }
            // A window that just appeared is placed and fitted by its next Begin: read the item where it settles
            if window.appearing {
                yield(ctx)
                refreshed :: current_item(ctx, info.id)
                if refreshed != null {
                    info = refreshed or_else info
                }
            }
        }
        case None => {}
    }
    rect := info.rect_clipped
    if rect.max.x <= rect.min.x || rect.max.y <= rect.min.y {
        rect = info.rect_full
    }
    pos := (rect.min + rect.max) * 0.5
    if (all_flags & ImGuiTestOpFlags_MoveToEdgeL) != 0 {
        pos.x = rect.min.x + 1
    }
    if (all_flags & ImGuiTestOpFlags_MoveToEdgeR) != 0 {
        pos.x = rect.max.x - 1
    }
    if (all_flags & ImGuiTestOpFlags_MoveToEdgeU) != 0 {
        pos.y = rect.min.y + 1
    }
    if (all_flags & ImGuiTestOpFlags_MoveToEdgeD) != 0 {
        pos.y = rect.max.y - 1
    }
    mouse_move_to_pos(ctx, pos)
    /*
     * An item has to be hovered once the mouse is over it; over a window, only no other item may be. While another
     * item is active (held), nothing else is hovered: the mouse is moved without the check.
     */
    if (all_flags & ImGuiTestOpFlags_NoCheckHoveredId) == 0
        && (g.active_id == 0 || g.active_id == info.id)
        && g.hovered_id != info.id
        && (is_item || g.hovered_id != 0) {
        report(ctx, "MouseMove: the item isn't hovered", flags)
    }
    return true
}

/** Whether a window is in the focused window's tree, so moving to it needn't focus it. */
is_focused_tree :: fn(g : ptr[mut imgui.ImGuiContext], window : ptr[mut imgui.ImGuiWindow]) -> bool {
    match g.nav_window {
        case Some(focused) => return root_window_of(focused) == root_window_of(window)
        case None => return false
    }
}

/** MouseMoveToPos(): move the mouse to a point, in screen pixels, and run a frame. */
mouse_move_to_pos :: fn(ctx : ptr[mut ImGuiTestContext], pos : imgui.ImVec2) {
    mouse_teleport_to_pos(ctx, pos)
}

/** MouseTeleportToPos(): move the mouse to a point at once, and run a frame unless NoYield. */
mouse_teleport_to_pos :: fn(
    ctx : ptr[mut ImGuiTestContext],
    pos : imgui.ImVec2,
    flags : ImGuiTestOpFlags = ImGuiTestOpFlags_None
) {
    ctx.mouse_pos = pos
    imgui.io_add_mouse_pos_event(&ctx.ui_context.io, pos.x, pos.y)
    if ((flags | ctx.op_flags) & ImGuiTestOpFlags_NoYield) == 0 {
        yield(ctx)
    }
}

/** MouseSetViewport(): the viewport the mouse is over. There's one viewport until viewports are ported. */
mouse_set_viewport :: fn(ctx : ptr[mut ImGuiTestContext], window : ptr[mut imgui.ImGuiWindow]) {}

/**
 * MouseDown(): press a button where the mouse is, and run a frame. It never makes a double click with a click before.
 */
mouse_down :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    g :: ctx.ui_context
    index :: cast[usize](button)
    // As if a while had passed since an earlier click, without running the frames
    if g.time - g.io.mouse_clicked_time[index] < cast[f64](g.io.mouse_double_click_time) {
        g.io.mouse_clicked_time[index] = g.time - cast[f64](g.io.mouse_double_click_time) - 1
    }
    mouse_button_event(ctx, button, true)
    yield(ctx)
}

/** MouseUp(): let go of a button, and run a frame. */
mouse_up :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    mouse_button_event(ctx, button, false)
    yield(ctx)
}

/** Queue a button's event. */
mouse_button_event :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton, down : bool) {
    g :: ctx.ui_context
    imgui.io_add_mouse_button_event(&g.io, cast[i32](button), down)
}

/** MouseClick(): press and let go of a button where the mouse is, a frame each. */
mouse_click :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    mouse_down(ctx, button)
    mouse_up(ctx, button)
    /*
     * What the click did shows a frame later: a collapse or a scroll it asked for is applied at the next Begin, and
     * the focus a closed popup had goes back at the next NewFrame
     */
    yield(ctx)
}

/** MouseClickMulti(): click count times quickly, so the clicks count as one multi-click. */
mouse_click_multi :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton, count : i32) {
    for n in 0..<count {
        if n == 0 {
            mouse_down(ctx, button)
        }
        else {
            mouse_button_event(ctx, button, true)
            yield(ctx)
        }
        mouse_up(ctx, button)
    }
}

/** MouseDoubleClick(): two clicks, quickly. */
mouse_double_click :: fn(ctx : ptr[mut ImGuiTestContext], button : imgui.ImGuiMouseButton = .Left) {
    mouse_click_multi(ctx, button, 2)
}

/** MouseDragWithDelta(): press the left button where the mouse is, move by delta, and let go. */
mouse_drag_with_delta :: fn(ctx : ptr[mut ImGuiTestContext], delta : imgui.ImVec2) {
    start :: ctx.mouse_pos
    mouse_down(ctx)
    mouse_move_to_pos(ctx, start + delta)
    mouse_up(ctx)
}

// [SECTION] Keyboard

/** KeyDown(): press a key or chord, its modifiers first, as a backend would, and run a frame. */
key_down :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord) {
    key_chord_events(ctx, key_chord, true)
    yield(ctx)
}

/** KeyUp(): let go of a key or chord, its modifiers last, and run a frame. */
key_up :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord) {
    key_chord_events(ctx, key_chord, false)
    yield(ctx)
}

/** KeyPress(): press and let go of a key or chord, count times, a frame for each. */
key_press :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, count : i32 = 1) {
    for repeat in 0..<count {
        key_down(ctx, key_chord)
        key_up(ctx, key_chord)
    }
}

/** The key of a single key, as a chord: KeyPress(ImGuiKey_Enter) is key_press(ctx, key(.Enter)). */
key :: fn(k : imgui.ImGuiKey) -> imgui.ImGuiKeyChord {
    return cast[imgui.ImGuiKeyChord](cast[u32](k))
}

/**
 * Queue a chord's events: its modifiers, as both the modifier and its left key, then its key; the reverse to let go.
 */
key_chord_events :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, down : bool) {
    io :: &ctx.ui_context.io
    mods :: key_chord & imgui.ImGuiMod_Mask_
    k :: cast[imgui.ImGuiKey](cast[u32](key_chord & ~imgui.ImGuiMod_Mask_))
    if !down && k != .None {
        imgui.io_add_key_event(io, k, false)
    }
    if (mods & imgui.ImGuiMod_Ctrl) != 0 {
        imgui.io_add_key_event(io, .ReservedForModCtrl, down)
        imgui.io_add_key_event(io, .LeftCtrl, down)
    }
    if (mods & imgui.ImGuiMod_Shift) != 0 {
        imgui.io_add_key_event(io, .ReservedForModShift, down)
        imgui.io_add_key_event(io, .LeftShift, down)
    }
    if (mods & imgui.ImGuiMod_Alt) != 0 {
        imgui.io_add_key_event(io, .ReservedForModAlt, down)
        imgui.io_add_key_event(io, .LeftAlt, down)
    }
    if (mods & imgui.ImGuiMod_Super) != 0 {
        imgui.io_add_key_event(io, .ReservedForModSuper, down)
        imgui.io_add_key_event(io, .LeftSuper, down)
    }
    if down && k != .None {
        imgui.io_add_key_event(io, k, true)
    }
}

/** SetInputMode(): act on items with the mouse, or with navigation (keyboard or gamepad). */
set_input_mode :: fn(ctx : ptr[mut ImGuiTestContext], input_mode : imgui.ImGuiInputSource) {
    g :: ctx.ui_context
    ctx.input_mode = input_mode
    if input_mode == .Mouse {
        imgui.io_add_mouse_pos_event(&g.io, ctx.mouse_pos.x, ctx.mouse_pos.y)
        g.nav_cursor_visible = false
    }
    else {
        if input_mode == .Gamepad {
            g.io.config_flags |= imgui.ImGuiConfigFlags_NavEnableGamepad
            g.io.backend_flags |= imgui.ImGuiBackendFlags_HasGamepad
        }
        g.nav_input_source = input_mode
        g.nav_cursor_visible = true
    }
    yield(ctx)
}

// [SECTION] Checks

/*
 * IM_CHECK and the rest: a failed check is recorded in the test's state and, followed by ?, ends the function it's in,
 * as upstream's returns; the _no_ret forms go on. Each failure points at the line that checked.
 */

/** IM_CHECK(): a condition that has to hold. */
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

/** IM_CHECK_LT(). */
im_check_lt :: fn[V](
    ctx : ptr[mut ImGuiTestContext],
    actual : V,
    bound : V,
    location := #caller_location
) -> testing.Outcome {
    return testing.require_lt(&ctx.t, actual, bound, "IM_CHECK_LT", location)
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
