package imgui_test_suite

import maps from "std:maps"
import strings from "std:strings"
import testing from "std:testing"
import text_buffer from "std:text_buffer"
import imgui from ".."

/*
 * The driver's methods imgui_tests_widgets.hsc and imgui_tests_inputs.hsc call that context.hsc and driver_core.hsc
 * don't have yet, the port's own as the rest of the driver is, written from what the suite's tests ask of them. The
 * review folds them into context.hsc.
 */

// [SECTION] Flags and settings

/**
 * How long item_drag_over_and_hold holds the mouse over its target, in seconds: past upstream's
 * DRAGDROP_HOLD_TO_OPEN_TIMER (0.70), so a tree node or tab under it opens.
 */
DRAG_HOLD_SECONDS : f32 : 1.0

/** Whether keyboard and gamepad navigation, which nav_move_to and item_nav_activate go through, is ported. */
DRIVER_NAV_PORTED :: imgui.IMGUI_NAVIGATION_PORTED

// [SECTION] Text buffers

/**
 * ImStrncpy(buf, text, count): copy text into a byte buffer as a C string, cut to leave room for its 0, and zero what
 * follows.
 */
buffer_set :: fn(buf : mut u8[], text : string) {
    if buf.count == 0 {
        return void
    }
    bytes :: string_bytes(text)
    count :: min(bytes.count, buf.count - 1)
    for i in 0..<buf.count {
        buf[i] = if i < count { bytes[i] } else { 0 }
    }
}

/**
 * Str30f(format, ...).c_str(): text formatted into storage the caller owns, cut to its size.
 *
 * @param storage Where the text is written; the result is a view of it.
 * @param format_string A format string, Hemera's, as the port's are.
 * @param args The format's values.
 * @return The formatted text, in storage.
 */
format_into :: fn(storage : mut u8[], format_string : string, args : any...) -> string {
    buffer := text_buffer.make(storage)
    text_buffer.append_format(&buffer, format_string, args)
    return text_buffer.as_string(&buffer)
}

// [SECTION] Checks

/** IM_CHECK_STR_EQ_NO_RET(). */
im_check_str_eq_no_ret :: fn(
    ctx : ptr[mut ImGuiTestContext],
    actual : string,
    expected : string,
    location := #caller_location
) {
    _ = testing.expect_eq(&ctx.t, actual, expected, "IM_CHECK_STR_EQ_NO_RET", location)
}

/** IM_CHECK_LT_NO_RET(). */
im_check_lt_no_ret :: fn[V](ctx : ptr[mut ImGuiTestContext], actual : V, bound : V, location := #caller_location) {
    _ = testing.expect_lt(&ctx.t, actual, bound, "IM_CHECK_LT_NO_RET", location)
}

/** How near IM_CHECK_FLOAT_EQ wants two floats: f32's epsilon. */
FLOAT_EQ_EPSILON : f32 : 1.1920929e-7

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

// [SECTION] Frames

/** SleepShort(): a shorter pause, a frame here too. */
sleep_short :: fn(ctx : ptr[mut ImGuiTestContext]) {
    yield(ctx)
}

// [SECTION] Keyboard

/** KeyHold(): press a key or chord, hold it for seconds, a frame at a time, and let go. */
key_hold :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, seconds : f32) {
    key_down(ctx, key_chord)
    sleep_no_skip(ctx, seconds, ctx.frame_delta_time)
    key_up(ctx, key_chord)
}

/**
 * KeySetEx(): press or let go of a key or chord, run a frame, then run frames for seconds more if it's above 0.
 */
key_set_ex :: fn(ctx : ptr[mut ImGuiTestContext], key_chord : imgui.ImGuiKeyChord, down : bool, seconds : f32) {
    key_chord_events(ctx, key_chord, down)
    yield(ctx)
    if seconds > 0 {
        sleep_no_skip(ctx, seconds, ctx.frame_delta_time)
    }
}

// [SECTION] Mouse

/** MouseLiftDragThreshold(): move the mouse just past the drag threshold, so a press becomes a drag. */
mouse_lift_drag_threshold :: fn(ctx : ptr[mut ImGuiTestContext]) {
    threshold :: ctx.ui_context.io.mouse_drag_threshold
    mouse_move_to_pos(ctx, ctx.mouse_pos + f32.[threshold + 1, 0])
}

/** FindExistingVoidPosOnViewport(): a point of the display no window covers, as mouse_move_to_void finds one. */
find_existing_void_pos_on_viewport :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    return find_void_pos(ctx)
}

/** MouseSetViewportID(): the viewport the mouse is over. There's one viewport until viewports are ported. */
mouse_set_viewport_id :: fn(ctx : ptr[mut ImGuiTestContext], viewport_id : imgui.ImGuiID) {}

/** GetMainMonitorWorkPos(): where the main viewport's work area starts. */
get_main_monitor_work_pos :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    match imgui.get_main_viewport(ctx.ui_context) {
        case Some(viewport) => return viewport.work_pos
        case None => return f32.[0, 0]
    }
}

/** GetMainMonitorWorkSize(): the main viewport's work area's size. */
get_main_monitor_work_size :: fn(ctx : ptr[mut ImGuiTestContext]) -> imgui.ImVec2 {
    match imgui.get_main_viewport(ctx.ui_context) {
        case Some(viewport) => return viewport.work_size
        case None => return ctx.ui_context.io.display_size
    }
}

// [SECTION] Items

/** ItemIsOpened(): whether a tree node, collapsing header or menu is open. */
item_is_opened :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) -> bool {
    info :: item_info(ctx, ref)
    return (info.status_flags & imgui.ImGuiItemStatusFlags_Opened) != 0
}

/** ItemDragAndDrop(ImGuiID, ImGuiID). */
item_drag_and_drop_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src_id : imgui.ImGuiID,
    dst_id : imgui.ImGuiID,
    button : imgui.ImGuiMouseButton = .Left
) {
    if !item_drag_onto(ctx, src_id, dst_id, button) {
        return void
    }
    mouse_up(ctx, button)
}

/** ItemDragOverAndHold(): drag one item over another, and hold it there a while before letting go. */
item_drag_over_and_hold :: fn(ctx : ptr[mut ImGuiTestContext], ref_src : string, ref_dst : string) {
    if !item_drag_onto(ctx, get_id(ctx, ref_src), get_id(ctx, ref_dst), .Left) {
        return void
    }
    sleep_no_skip(ctx, DRAG_HOLD_SECONDS, ctx.frame_delta_time)
    mouse_up(ctx, .Left)
}

/** Press a button over one item, drag past the threshold and move over another; whether both were there. */
item_drag_onto :: fn(
    ctx : ptr[mut ImGuiTestContext],
    src_id : imgui.ImGuiID,
    dst_id : imgui.ImGuiID,
    button : imgui.ImGuiMouseButton
) -> bool {
    if !mouse_move_item(ctx, src_id) {
        return false
    }
    mouse_down(ctx, button)
    mouse_lift_drag_threshold(ctx)
    // While something is dragged, the target isn't the hovered item, and its window mustn't be brought to the front
    flags :: ImGuiTestOpFlags_NoCheckHoveredId | ImGuiTestOpFlags_NoFocusWindow
    if !mouse_move_item(ctx, dst_id, flags) {
        mouse_up(ctx, button)
        return false
    }
    return true
}

/** TabClose(): close a tab with its close button. */
tab_close :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    item_click_id(ctx, imgui.im_hash_str("#CLOSE", get_id(ctx, ref)))
}

// [SECTION] Navigation

/** ItemNavActivate(): move the navigation cursor to an item and activate it with Space. Needs navigation. */
item_nav_activate :: fn(ctx : ptr[mut ImGuiTestContext], ref : string) {
    nav_activate_id(ctx, get_id(ctx, ref))
}

// [SECTION] Generic variables and statuses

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

/** ImGuiTestGenericVars::Clear(): every generic variable back to its first value. */
test_generic_vars_clear :: fn(vars : ptr[mut ImGuiTestGenericVars]) {
    vars^ = ImGuiTestGenericVars.{}
}

// [SECTION] Runs

/**
 * run_test_with_vars for variables that hold pointers, like an ImGuiSelectionBasicStorage (its storage's array): vars
 * is #escaping, so it may hold them. Otherwise as run_test_with_vars, whose vars can't (it's copied into the heap,
 * and a pointer it held could be into the caller's stack).
 *
 * @param t The #test function's state.
 * @param test The test.
 * @param vars The variables' first values; what they point to must outlive the run (the heap, or nothing).
 * @return As run_test's.
 */
run_test_with_vars_escaping :: fn[V](
    t : ptr[mut testing.T],
    test #escaping : ImGuiTest,
    vars #escaping : V
) -> testing.Outcome {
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

// [SECTION] Tables
/**
 * TableDiscardInstanceAndSettings(): forget a table, as if it had never been submitted: its instance is removed and
 * its saved settings, if any, are discarded (their ID cleared, so no table finds them), so the next begin_table makes
 * it anew from its flags.
 *
 * @param g The context.
 * @param table_id The table's ID, as begin_table's str_id hashes it in its window.
 */
table_discard_instance_and_settings :: fn(g : ptr[mut imgui.ImGuiContext], table_id : imgui.ImGuiID) {
    match imgui.table_find_by_id(g, table_id) {
        case Some(table) => imgui.table_remove(g, table)
        case None => {}
    }
    match imgui.table_settings_find_by_id(g, table_id) {
        case Some(settings) => settings.id = 0
        case None => {}
    }
}

/**
 * TableGetHeaderID(): the ID of a table's column header, as table_headers_row submits it (the column's index pushed,
 * then its name), by the column's name.
 *
 * @param ctx The test's context; a failure is recorded if the table has no such column.
 * @param table The table.
 * @param column The column's name, as table_setup_column gave it.
 * @param instance_no Which of the table's instances, 0 for the first.
 * @return The header's ID; 0 if there's no such column.
 */
table_get_header_id :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column : string,
    instance_no : i32 = 0
) -> imgui.ImGuiID {
    for column_n in 0..<table.columns_count {
        if strings.equal(imgui.table_get_column_name_table(table, column_n), column) {
            return table_get_header_id_int(ctx, table, column_n, instance_no)
        }
    }
    report(ctx, "TableGetHeaderID: the table has no column of that name", ImGuiTestOpFlags_None)
    return 0
}

/** TableGetHeaderID(table, column_n, instance_no): a header's ID by its column's index. */
table_get_header_id_int :: fn(
    ctx : ptr[mut ImGuiTestContext],
    table : ptr[mut imgui.ImGuiTable],
    column_n : i32,
    instance_no : i32 = 0
) -> imgui.ImGuiID {
    g :: ctx.ui_context
    seed :: if instance_no > 0 { imgui.table_get_instance_id(table, instance_no) } else { table.id }
    column_id :: imgui.get_id_with_seed_int(g, column_n, seed)
    return imgui.im_hash_str(imgui.table_get_column_name_table(table, column_n), column_id)
}

// [SECTION] Splitter

/** How thick splitter's bar is, in pixels. */
SPLITTER_THICKNESS : f32 : 8.0

/**
 * Splitter(): a bar between two sizes laid along an axis, dragging which moves size from one to the other, their sum
 * kept. The bar sits at the cursor, size_1 along the axis, across the space left on the other axis; it adds no layout.
 *
 * @param g The context, in a window.
 * @param str_id The bar's ID, in the window's ID stack.
 * @param size_1 The first size, in pixels, which dragging toward the axis's end grows.
 * @param size_2 The second size, which dragging toward the axis's end shrinks.
 * @param axis The axis the sizes are along.
 * @param anchor Which size the bar follows when the window resizes: +1 the first, -1 the second. Only +1 is laid out
 *     here, with the bar after size_1.
 * @param min_size_1 The least the first size may be dragged to.
 * @param min_size_2 The least the second may be.
 * @return Whether it was dragged this frame.
 */
splitter :: fn(
    g : ptr[mut imgui.ImGuiContext],
    str_id : string,
    size_1 : ptr[mut f32],
    size_2 : ptr[mut f32],
    axis : imgui.ImGuiAxis,
    anchor : i32 = 0,
    min_size_1 : f32 = 0.0,
    min_size_2 : f32 = 0.0
) -> bool {
    window :: imgui.get_current_window(g)
    id :: imgui.window_get_id(g, window, str_id)
    origin :: window.dc.cursor_pos
    avail :: imgui.get_content_region_avail(g)
    bb := imgui.ImRect.{}
    if axis == .X {
        bb.min = origin + f32.[size_1^, 0]
        bb.max = bb.min + f32.[SPLITTER_THICKNESS, avail.y]
    }
    else {
        bb.min = origin + f32.[0, size_1^]
        bb.max = bb.min + f32.[avail.x, SPLITTER_THICKNESS]
    }
    return imgui.splitter_behavior(g, bb, id, axis, size_1, size_2, min_size_1, min_size_2, 0.0, 0.0, 0)
}

// [SECTION] Windows (by ID)
/** GetWindowTitlebarPoint(ImGuiID): a point on the title bar of the window with an ID, past its collapse button. */
get_window_titlebar_point_id :: fn(ctx : ptr[mut ImGuiTestContext], id : imgui.ImGuiID) -> imgui.ImVec2 {
    window :: window_info_id(ctx, id).window or_return f32.[0, 0]
    height :: window.title_bar_height
    x :: min(height * 2, max(window.size.x * 0.5, window.size.x - height * 0.5))
    return window.pos + f32.[x, height * 0.5]
}
